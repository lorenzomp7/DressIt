import 'dart:convert';
import 'dart:typed_data';

import 'package:dressit/photo_metadata.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Immagine sintetica con un gradiente: nessuna foto vera nei test.
img.Image synthetic(int width, int height) {
  final image = img.Image(width: width, height: height);
  for (final p in image) {
    p
      ..r = (p.x * 255 ~/ width)
      ..g = (p.y * 255 ~/ height)
      ..b = 128;
  }
  return image;
}

/// JPEG 8x4 con EXIF: orientamento 6 (da ruotare di 90 gradi) e una posizione GPS inventata.
Uint8List jpegWithExif() {
  final image = synthetic(8, 4);
  image.exif.imageIfd.orientation = 6;
  image.exif.imageIfd.make = 'TelefonoDiProva';
  image.exif.gpsIfd.gpsLatitudeRef = 'N';
  image.exif.gpsIfd.gpsLatitude = 45.0;
  image.exif.gpsIfd.gpsLongitudeRef = 'E';
  image.exif.gpsIfd.gpsLongitude = 9.0;
  return Uint8List.fromList(img.encodeJpg(image));
}

bool contains(Uint8List bytes, String text) => latin1.decode(bytes, allowInvalid: true).contains(text);

void main() {
  test('il JPEG di partenza ha davvero i metadati (il test non è vuoto)', () {
    final input = jpegWithExif();
    expect(hasPhotoMetadata(input), isTrue);
    expect(contains(input, 'Exif'), isTrue);
  });

  test('cleanPhoto toglie l\'EXIF e applica la rotazione ai pixel', () {
    final output = cleanPhoto(jpegWithExif());
    expect(hasPhotoMetadata(output), isFalse);
    expect(contains(output, 'Exif'), isFalse);
    expect(contains(output, 'TelefonoDiProva'), isFalse);

    final decoded = img.decodeJpg(output)!;
    expect(decoded.width, 4);
    expect(decoded.height, 8);
  });

  test('il lato lungo si riduce a 1600 px mantenendo le proporzioni', () {
    final big = Uint8List.fromList(img.encodeJpg(synthetic(3200, 1600)));
    final decoded = img.decodeJpg(cleanPhoto(big))!;
    expect(decoded.width, 1600);
    expect(decoded.height, 800);
  });

  test('una foto già piccola non viene ingrandita', () {
    final decoded = img.decodeJpg(cleanPhoto(Uint8List.fromList(img.encodeJpg(synthetic(40, 20)))))!;
    expect(decoded.width, 40);
    expect(decoded.height, 20);
  });

  test('byte che non sono un\'immagine: PhotoFormatException, mai i byte originali', () {
    expect(() => cleanPhoto(Uint8List.fromList([1, 2, 3, 4, 5])), throwsA(isA<PhotoFormatException>()));
    expect(() => cleanPhoto(Uint8List(0)), throwsA(isA<PhotoFormatException>()));
  });

  test('un PNG diventa un JPEG pulito', () {
    final png = Uint8List.fromList(img.encodePng(synthetic(16, 8)));
    final output = cleanPhoto(png);
    expect(output[0], 0xFF);
    expect(output[1], 0xD8);
    expect(hasPhotoMetadata(output), isFalse);
    final decoded = img.decodeJpg(output)!;
    expect(decoded.width, 16);
    expect(decoded.height, 8);
  });

  test('hasPhotoMetadata: commento e byte non JPEG', () {
    final clean = cleanPhoto(Uint8List.fromList(img.encodePng(synthetic(8, 8))));
    expect(hasPhotoMetadata(clean), isFalse);
    // Un segmento COM inserito subito dopo SOI.
    final withComment = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xFE, 0x00, 0x04, 0x68, 0x69, ...clean.sublist(2)]);
    expect(hasPhotoMetadata(withComment), isTrue);
    expect(hasPhotoMetadata(Uint8List.fromList([1, 2, 3, 4])), isTrue);
  });

  test('cleanPhotoInBackground dà lo stesso risultato su un isolate', () async {
    final output = await cleanPhotoInBackground(jpegWithExif());
    expect(hasPhotoMetadata(output), isFalse);
    await expectLater(cleanPhotoInBackground(Uint8List.fromList([0, 1, 2])), throwsA(isA<PhotoFormatException>()));
  });
}
