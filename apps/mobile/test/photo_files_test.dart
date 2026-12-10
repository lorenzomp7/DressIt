import 'dart:io';
import 'dart:typed_data';

import 'package:dressit/photo_metadata.dart';
import 'package:dressit/storage/photo_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  late Directory temp;
  late Uint8List clean;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('dressit_photos_');
    final image = img.Image(width: 8, height: 8);
    clean = cleanPhoto(Uint8List.fromList(img.encodeJpg(image)));
  });

  tearDown(() => temp.deleteSync(recursive: true));

  test('salva <id>.jpg nella cartella e restituisce il percorso assoluto', () async {
    final folder = '${temp.path}/photos';
    final path = await savePhoto(clean, id: 'capo-1', photosDirectory: () async => folder);
    expect(path, '$folder/capo-1.jpg');
    expect(File(path).isAbsolute, isTrue);
    expect(File(path).readAsBytesSync(), clean);
  });

  test('rifiuta byte con metadati (APP1) e non scrive nulla', () async {
    final withExif = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x04, 0x00, 0x00, ...clean.sublist(2)]);
    await expectLater(
      savePhoto(withExif, id: 'capo-2', photosDirectory: () async => temp.path),
      throwsA(isA<ArgumentError>()),
    );
    expect(File('${temp.path}/capo-2.jpg').existsSync(), isFalse);
  });

  test('rifiuta id con / o ..', () async {
    for (final id in ['../fuori', 'a/b', '..', 'a..b', '', 'a:b', 'a\u0000b']) {
      await expectLater(
        savePhoto(clean, id: id, photosDirectory: () async => temp.path),
        throwsA(isA<ArgumentError>()),
        reason: id,
      );
    }
    expect(temp.listSync(), isEmpty);
  });

  test('rifiuta id con backslash e non scrive nulla', () async {
    await expectLater(
      savePhoto(clean, id: r'a\b', photosDirectory: () async => temp.path),
      throwsA(isA<ArgumentError>()),
    );
    expect(temp.listSync(), isEmpty);
  });

  test('crea la cartella mancante e sovrascrive lo stesso id: resta un solo file con i byte nuovi', () async {
    final folder = '${temp.path}/a/b';
    final first = await savePhoto(clean, id: 'capo', photosDirectory: () async => folder);
    final newer = cleanPhoto(Uint8List.fromList(img.encodeJpg(img.Image(width: 16, height: 16))));
    final second = await savePhoto(newer, id: 'capo', photosDirectory: () async => folder);
    expect(second, first);
    expect(Directory(folder).listSync(), hasLength(1));
    expect(File(second).readAsBytesSync(), newer);
  });

  test('rename che fallisce (cartella al posto di <id>.jpg): nessun .tmp orfano e l\'errore arriva', () async {
    // Una cartella al posto di <id>.jpg fa fallire il rename anche se i test girano come root.
    Directory('${temp.path}/capo.jpg').createSync();
    await expectLater(
      savePhoto(clean, id: 'capo', photosDirectory: () async => temp.path),
      throwsA(isA<FileSystemException>()),
    );
    final names = temp.listSync().map((e) => e.path.split('/').last).toList();
    expect(names, ['capo.jpg'], reason: 'resta solo la cartella messa dal test, nessun .tmp');
  });

  test('un salvataggio riuscito non lascia .tmp suoi e non tocca quelli di altre scritture', () async {
    // Il nome temporaneo è unico per scrittura: i residui di scritture interrotte li pulisce cleanPhotoTempFiles.
    File('${temp.path}/capo.jpg.tmp').writeAsBytesSync([1, 2, 3]);
    final path = await savePhoto(clean, id: 'capo', photosDirectory: () async => temp.path);
    expect(File(path).readAsBytesSync(), clean);
    final names = temp.listSync().map((e) => e.path.split('/').last).toList()..sort();
    expect(names, ['capo.jpg', 'capo.jpg.tmp']);
    expect(File('${temp.path}/capo.jpg.tmp').readAsBytesSync(), [1, 2, 3]);
  });

  test('rifiuta byte non JPEG o vuoti', () async {
    for (final bytes in [Uint8List(0), Uint8List.fromList([1, 2, 3, 4, 5])]) {
      await expectLater(
        savePhoto(bytes, id: 'z', photosDirectory: () async => temp.path),
        throwsA(isA<ArgumentError>()),
      );
    }
    expect(File('${temp.path}/z.jpg').existsSync(), isFalse);
  });
}
