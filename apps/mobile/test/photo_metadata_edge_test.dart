import 'dart:io';
import 'dart:typed_data';

import 'package:dressit/photo_metadata.dart';
import 'package:dressit/storage/photo_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Gradiente sintetico: rosso cresce con x, verde con y. Nessuna foto vera.
img.Image gradient(int width, int height) {
  final image = img.Image(width: width, height: height);
  for (final p in image) {
    p
      ..r = (p.x * 255 ~/ width)
      ..g = (p.y * 255 ~/ height)
      ..b = 128;
  }
  return image;
}

Uint8List encoded(img.Image image) => Uint8List.fromList(img.encodeJpg(image, quality: 95));

/// Inserisce un segmento APPn/COM subito dopo SOI.
Uint8List withSegment(Uint8List jpeg, int marker, List<int> payload) {
  final length = payload.length + 2;
  return Uint8List.fromList([
    0xFF, 0xD8,
    0xFF, marker, length >> 8, length & 0xFF, ...payload,
    ...jpeg.sublist(2),
  ]);
}

List<int> ascii(String s) => s.codeUnits;

/// true se nel JPEG compare un marker (non nei dati compressi: i dati usano 0xFF00 come escape).
bool hasMarker(Uint8List jpeg, int marker) {
  for (var i = 0; i + 1 < jpeg.length; i++) {
    if (jpeg[i] == 0xFF && jpeg[i + 1] == marker) return true;
  }
  return false;
}

void main() {
  final base = encoded(gradient(16, 8));

  group('hasPhotoMetadata', () {
    test('solo APP0/JFIF non è un metadato', () {
      final jfif = withSegment(base, 0xE0, [...ascii('JFIF'), 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]);
      expect(hasPhotoMetadata(jfif), isFalse);
    });

    test('XMP, ICC, APP15 e COM sono metadati', () {
      expect(hasPhotoMetadata(withSegment(base, 0xE1, [...ascii('http://ns.adobe.com/xap/1.0/'), 0, 60])), isTrue);
      expect(hasPhotoMetadata(withSegment(base, 0xE2, [...ascii('ICC_PROFILE'), 0, 1, 1])), isTrue);
      expect(hasPhotoMetadata(withSegment(base, 0xEF, [1, 2])), isTrue);
      expect(hasPhotoMetadata(withSegment(base, 0xFE, ascii('gps 45N 9E'))), isTrue);
    });

    test('metadato dopo un APP0 valido viene trovato', () {
      final jfif = withSegment(base, 0xE0, [...ascii('JFIF'), 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]);
      // Si inserisce un COM subito dopo l'APP0 (offset 2 + 2 + 16).
      final at = 2 + 2 + 16;
      final both = Uint8List.fromList([...jfif.sublist(0, at), 0xFF, 0xFE, 0x00, 0x03, 0x41, ...jfif.sublist(at)]);
      expect(hasPhotoMetadata(both), isTrue);
    });

    test('byte di riempimento 0xFF prima del marker non nascondono un APP1', () {
      final padded = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xFF, 0xFF, 0xE1, 0x00, 0x04, 0, 0, ...base.sublist(2)]);
      expect(hasPhotoMetadata(padded), isTrue);
    });

    test('JPEG troncato, vuoto o corto: nessuna eccezione', () {
      expect(hasPhotoMetadata(Uint8List(0)), isTrue);
      expect(hasPhotoMetadata(Uint8List.fromList([0xFF, 0xD8])), isTrue);
      expect(() => hasPhotoMetadata(base.sublist(0, 5)), returnsNormally);
      expect(() => hasPhotoMetadata(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0xFF, 0xFF])), returnsNormally);
    });

    test('lunghezza di segmento 0 o 1 è struttura non valida', () {
      expect(hasPhotoMetadata(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x00, 0xFF, 0xD9])), isTrue);
    });
  });

  group('cleanPhoto con metadati inseriti a mano', () {
    test('EXIF con miniatura, XMP, COM e ICC in ingresso: in uscita nessuno', () {
      var input = withSegment(base, 0xFE, ascii('posizione-segreta'));
      input = withSegment(input, 0xE2, [...ascii('ICC_PROFILE'), 0, 1, 1]);
      input = withSegment(input, 0xE1, [...ascii('http://ns.adobe.com/xap/1.0/'), 0, ...ascii('<x:xmpmeta>gps</x:xmpmeta>')]);
      // EXIF con una "miniatura" JPEG incorporata (contiene a sua volta SOI/EOI).
      input = withSegment(input, 0xE1, [...ascii('Exif'), 0, 0, 0xFF, 0xD8, 0xFF, 0xD9]);
      final out = cleanPhoto(input);
      expect(hasPhotoMetadata(out), isFalse);
      expect(hasMarker(out, 0xE1), isFalse);
      expect(hasMarker(out, 0xE2), isFalse);
      expect(hasMarker(out, 0xFE), isFalse);
      final text = String.fromCharCodes(out);
      expect(text.contains('posizione-segreta'), isFalse);
      expect(text.contains('xmpmeta'), isFalse);
      expect(text.contains('Exif'), isFalse);
      expect(img.decodeJpg(out), isNotNull);
    });

    test('il JPEG con solo APP0 viene accettato e ripulito (non rifiutato)', () {
      final jfif = withSegment(base, 0xE0, [...ascii('JFIF'), 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]);
      final out = cleanPhoto(jfif);
      expect(hasPhotoMetadata(out), isFalse);
      expect(img.decodeJpg(out)!.width, 16);
    });

    test('JPEG troncato con un commento: il decoder lo legge, il risultato è un JPEG pulito', () {
      // Comportamento attuale di package:image: un JPEG con la coda mancante si decodifica comunque.
      var input = withSegment(base, 0xFE, ascii('segreto'));
      input = input.sublist(0, input.length - 20);
      final out = cleanPhoto(input);
      expect(hasPhotoMetadata(out), isFalse);
      expect(String.fromCharCodes(out).contains('segreto'), isFalse);
      expect(img.decodeJpg(out), isNotNull);
    });

    test('JPEG troncato nell\'intestazione (nessun pixel): PhotoFormatException', () {
      final input = withSegment(base, 0xFE, ascii('segreto')).sublist(0, 30);
      expect(() => cleanPhoto(input), throwsA(isA<PhotoFormatException>()));
    });

    test('GIF e BMP sintetici diventano JPEG puliti', () {
      final gif = Uint8List.fromList(img.encodeGif(gradient(10, 6)));
      final bmp = Uint8List.fromList(img.encodeBmp(gradient(10, 6)));
      for (final bytes in [gif, bmp]) {
        final out = cleanPhoto(bytes);
        expect(out[0], 0xFF);
        expect(out[1], 0xD8);
        expect(hasPhotoMetadata(out), isFalse);
      }
    });

    test('PNG con trasparenza: JPEG valido', () {
      final image = img.Image(width: 8, height: 8, numChannels: 4);
      final out = cleanPhoto(Uint8List.fromList(img.encodePng(image)));
      expect(img.decodeJpg(out), isNotNull);
      expect(hasPhotoMetadata(out), isFalse);
    });
  });

  group('orientamento EXIF', () {
    Uint8List withOrientation(int o) {
      final image = gradient(16, 8);
      image.exif.imageIfd.orientation = o;
      return encoded(image);
    }

    for (final o in [1, 2, 3, 4, 5, 6, 7, 8]) {
      test('orientamento $o: dimensioni giuste e nessun EXIF', () {
        final out = cleanPhoto(withOrientation(o));
        final d = img.decodeJpg(out)!;
        final swapped = o >= 5;
        expect(d.width, swapped ? 8 : 16, reason: 'larghezza con orientamento $o');
        expect(d.height, swapped ? 16 : 8, reason: 'altezza con orientamento $o');
        expect(hasPhotoMetadata(out), isFalse);
        // L'orientamento non deve restare nemmeno come tag: nessun APP1.
        expect(hasMarker(out, 0xE1), isFalse);
      });
    }

    test('orientamento 3 (180 gradi): l\'angolo in alto a sinistra era in basso a destra', () {
      final d = img.decodeJpg(cleanPhoto(withOrientation(3)))!;
      // Nell'originale in basso a destra il rosso e il verde sono alti.
      expect(d.getPixel(0, 0).r, greaterThan(150));
      expect(d.getPixel(0, 0).g, greaterThan(100));
    });

    test('orientamento 2 (specchio): in alto a sinistra ora il rosso è alto', () {
      final d = img.decodeJpg(cleanPhoto(withOrientation(2)))!;
      expect(d.getPixel(0, 0).r, greaterThan(150));
      expect(d.getPixel(0, 0).g, lessThan(60));
    });

    test('orientamento 6 con riduzione: ruota prima, poi il lato lungo è 1600', () {
      final image = gradient(3200, 1000);
      image.exif.imageIfd.orientation = 6;
      final d = img.decodeJpg(cleanPhoto(encoded(image)))!;
      expect(d.height, 1600);
      expect(d.width, 500);
    });
  });

  group('dimensioni', () {
    test('1600 esatti non si toccano, 1601 si riducono', () {
      final exact = img.decodeJpg(cleanPhoto(encoded(gradient(1600, 10))))!;
      expect(exact.width, 1600);
      final over = img.decodeJpg(cleanPhoto(encoded(gradient(1601, 10))))!;
      expect(over.width, 1600);
      expect(over.height, greaterThanOrEqualTo(1));
    });

    test('verticale e quadrata grandi', () {
      final tall = img.decodeJpg(cleanPhoto(encoded(gradient(800, 3200))))!;
      expect(tall.height, 1600);
      expect(tall.width, 400);
      final square = img.decodeJpg(cleanPhoto(encoded(gradient(2000, 2000))))!;
      expect(square.width, 1600);
      expect(square.height, 1600);
    });

    test('immagine molto allungata: l\'altro lato non diventa 0', () {
      final out = img.decodeJpg(cleanPhoto(encoded(gradient(6400, 2))))!;
      expect(out.width, 1600);
      expect(out.height, greaterThanOrEqualTo(1));
    });
  });

  group('savePhoto', () {
    late Directory temp;
    late Uint8List clean;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('dressit_photos_edge_');
      clean = cleanPhoto(base);
    });
    tearDown(() => temp.deleteSync(recursive: true));

    test('rifiuta byte non JPEG e JPEG con solo un commento', () async {
      await expectLater(
        savePhoto(Uint8List.fromList([1, 2, 3, 4, 5]), id: 'x', photosDirectory: () async => temp.path),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        savePhoto(withSegment(clean, 0xFE, ascii('c')), id: 'y', photosDirectory: () async => temp.path),
        throwsA(isA<ArgumentError>()),
      );
      expect(temp.listSync(), isEmpty);
    });

    test('accetta un JPEG con solo APP0', () async {
      final jfif = withSegment(clean, 0xE0, [...ascii('JFIF'), 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]);
      final path = await savePhoto(jfif, id: 'jfif', photosDirectory: () async => temp.path);
      expect(File(path).existsSync(), isTrue);
    });

    test('id con spazi, punti singoli e UUID restano nella cartella', () async {
      for (final id in ['a b', 'v1.2', '123e4567-e89b-12d3-a456-426614174000', 'è']) {
        final path = await savePhoto(clean, id: id, photosDirectory: () async => temp.path);
        expect(File(path).parent.path, temp.path, reason: id);
      }
    });
  });
}
