import 'dart:io';
import 'dart:typed_data';

import 'package:dressit/storage/photo_files.dart';
import 'package:flutter_test/flutter_test.dart';

// JPEG minimo senza metadati (basta che hasPhotoMetadata dica no).
Uint8List _jpeg() => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x04, 0x00, 0x00, 0xFF, 0xD9]);

void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('dressit_tmpname_'));
  tearDown(() => temp.deleteSync(recursive: true));

  List<String> names() => temp.listSync().map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last).toList()..sort();

  test('id inattesi ma ammessi: resta solo <id>.jpg direttamente nella cartella, nessun .tmp, nessuna sottocartella', () async {
    final ids = ['a.b', 'con spazio', 'x.jpg', 'a.jpg.tmp', '%2e%2e', '~', 'è', '.nascosto', 'a.b.c.d'];
    for (final id in ids) {
      final path = await savePhoto(_jpeg(), id: id, photosDirectory: () async => temp.path);
      expect(File(path).parent.path, temp.path, reason: id);
    }
    expect(names(), ([for (final id in ids) '$id.jpg']..sort()));
  });

  test('un id con separatori di percorso o NUL viene rifiutato prima di creare qualsiasi file', () async {
    for (final id in ['', 'a/b', r'a\b', '..', 'a..b', 'a:b', 'a\u0000b', '/abs']) {
      await expectLater(
        savePhoto(_jpeg(), id: id, photosDirectory: () async => temp.path),
        throwsA(isA<ArgumentError>()),
        reason: 'id "$id"',
      );
    }
    expect(names(), isEmpty);
  });

  test('i nomi temporanei di scritture interrotte (<id>.<suffisso>.jpg.tmp) vecchi vengono puliti, i recenti e i .jpg restano', () async {
    File('${temp.path}/capo.jpg').writeAsBytesSync(_jpeg());
    final old = File('${temp.path}/capo.1a2b3c4d5e6f.deadbeef.jpg.tmp')..writeAsBytesSync([1]);
    old.setLastModifiedSync(DateTime.now().subtract(const Duration(hours: 1)));
    File('${temp.path}/capo.ffff.cafe.jpg.tmp').writeAsBytesSync([2]);

    await cleanPhotoTempFiles(photosDirectory: () async => temp.path);

    expect(names(), ['capo.ffff.cafe.jpg.tmp', 'capo.jpg']);
  });

  test('un salvataggio che fallisce (rename su cartella non vuota) non lascia .tmp e lascia intatta la cartella', () async {
    final dir = Directory('${temp.path}/capo.jpg')..createSync();
    File('${dir.path}/x').writeAsBytesSync([9]);
    await expectLater(
      savePhoto(_jpeg(), id: 'capo', photosDirectory: () async => temp.path),
      throwsA(isA<FileSystemException>()),
    );
    expect(names(), ['capo.jpg']);
    expect(File('${dir.path}/x').readAsBytesSync(), [9]);
  });

  test('molti salvataggi in parallelo con lo stesso id: tutti riescono e non resta nessun .tmp', () async {
    await Future.wait([
      for (var i = 0; i < 50; i++) savePhoto(_jpeg(), id: 'capo', photosDirectory: () async => temp.path),
    ]);
    expect(names(), ['capo.jpg']);
  });
}
