import 'dart:io';
import 'dart:typed_data';

import 'package:dressit/photo_metadata.dart';
import 'package:dressit/screens/add.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

void main() {
  late Directory temp;
  late Uint8List valid;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('dressit_picked_');
    valid = Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 8)));
  });

  tearDown(() => temp.deleteSync(recursive: true));

  File write(String name, Uint8List bytes) => File('${temp.path}/$name')..writeAsBytesSync(bytes);

  test('foto valide: restituite ripulite e file temporanei cancellati', () async {
    final files = [write('a.jpg', valid), write('b.jpg', valid)];
    final photos = await cleanPickedFiles([for (final f in files) XFile(f.path)]);
    expect(photos, hasLength(2));
    for (final f in files) {
      expect(f.existsSync(), isFalse);
    }
  });

  test('una foto non leggibile in mezzo: errore, ma TUTTI i temporanei vengono cancellati', () async {
    final files = [
      write('1.jpg', valid),
      write('2.jpg', Uint8List.fromList([1, 2, 3, 4])),
      write('3.jpg', valid),
    ];
    await expectLater(
      cleanPickedFiles([for (final f in files) XFile(f.path)]),
      throwsA(isA<PhotoFormatException>()),
    );
    for (final f in files) {
      expect(f.existsSync(), isFalse, reason: f.path);
    }
  });

  test('lista vuota: nessuna foto e nessun errore', () async {
    expect(await cleanPickedFiles(const []), isEmpty);
  });

  test('lettura che fallisce (file già sparito) in mezzo: errore non-PhotoFormat, gli altri temporanei cancellati', () async {
    final first = write('1.jpg', valid);
    final last = write('3.jpg', valid);
    await expectLater(
      cleanPickedFiles([XFile(first.path), XFile('${temp.path}/sparito.jpg'), XFile(last.path)]),
      throwsA(isNot(isA<PhotoFormatException>())),
    );
    expect(first.existsSync(), isFalse);
    expect(last.existsSync(), isFalse);
  });

  test('un file già cancellato dopo la lettura non fa fallire la pulizia', () async {
    final f = write('a.jpg', valid);
    final photos = await cleanPickedFiles([XFile(f.path), XFile(f.path)]);
    expect(photos, hasLength(2));
    expect(f.existsSync(), isFalse);
  });

  test('foto vuota (0 byte): PhotoFormatException e temporaneo cancellato', () async {
    final f = write('vuota.jpg', Uint8List(0));
    await expectLater(cleanPickedFiles([XFile(f.path)]), throwsA(isA<PhotoFormatException>()));
    expect(f.existsSync(), isFalse);
  });

  test('un percorso che non si può cancellare (cartella non vuota) non nasconde le foto lette', () async {
    final good = write('ok.jpg', valid);
    final dir = Directory('${temp.path}/dir')..createSync();
    File('${dir.path}/x').writeAsBytesSync([1]);
    // readAsBytes su una cartella fallisce: l'errore arriva, ma il file valido va comunque cancellato.
    await expectLater(cleanPickedFiles([XFile(good.path), XFile(dir.path)]), throwsA(anything));
    expect(good.existsSync(), isFalse);
    expect(dir.existsSync(), isTrue);
  });
}
