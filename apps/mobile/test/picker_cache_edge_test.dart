import 'dart:io';

import 'package:dressit/storage/photo_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const uuid = '123e4567-e89b-12d3-a456-426614174000';

  late Directory root;
  late Directory cache;

  setUp(() {
    root = Directory.systemTemp.createTempSync('dressit_cache_edge_');
    cache = Directory('${root.path}/cache')..createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));

  File file(String path) => File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync([1, 2, 3]);

  test('UUID maiuscolo e minuscolo: cartella e file si cancellano in entrambi i casi', () async {
    final upper = uuid.toUpperCase();
    final a = file('${cache.path}/$upper/a.jpg');
    final b = file('${cache.path}/$upper.jpg');
    final c = file('${cache.path}/$uuid.JPG');
    await cleanPickerCache(directory: cache);
    expect(a.existsSync(), isFalse);
    expect(b.existsSync(), isFalse);
    expect(c.existsSync(), isFalse);
  });

  test('file senza estensione .jpg o con nome UUID esatto: restano; cartella chiamata <uuid>.jpg: resta', () async {
    final keep = [
      file('${cache.path}/$uuid'),
      file('${cache.path}/$uuid.png'),
      file('${cache.path}/$uuid.jpg.tmp'),
      file('${cache.path}/${uuid.substring(1)}.jpg'),
      file('${cache.path}/$uuid.jpg/dentro.bin'),
      file('${cache.path}/scaled_dir/x.bin'),
    ];
    await cleanPickerCache(directory: cache);
    for (final f in keep) {
      expect(f.existsSync(), isTrue, reason: f.path);
    }
  });

  test('simboli di collegamento: si toglie il link, mai il contenuto di fuori', () async {
    final outsideDir = Directory('${root.path}/fuori')..createSync();
    final outsideFile = file('${outsideDir.path}/prezioso.jpg');
    // Il link ha nome UUID ma punta fuori dalla cache (per esempio verso app_flutter/photos).
    Link('${cache.path}/$uuid').createSync(outsideDir.path);
    Link('${cache.path}/scaled_x.jpg').createSync(outsideFile.path);
    await cleanPickerCache(directory: cache);
    expect(outsideFile.existsSync(), isTrue);
    expect(outsideDir.existsSync(), isTrue);
  }, skip: Platform.isWindows ? 'link simbolici non affidabili su Windows' : false);

  test('cartella con link verso fuori dentro una cartella UUID: il contenuto esterno resta', () async {
    final outsideDir = Directory('${root.path}/fuori2')..createSync();
    final outsideFile = file('${outsideDir.path}/prezioso.jpg');
    file('${cache.path}/$uuid/a.jpg');
    Link('${cache.path}/$uuid/collegamento').createSync(outsideDir.path);
    await cleanPickerCache(directory: cache);
    expect(outsideFile.existsSync(), isTrue);
    expect(Directory('${cache.path}/$uuid').existsSync(), isFalse);
  }, skip: Platform.isWindows ? 'link simbolici non affidabili su Windows' : false);

  test('cartelle sorelle (come app_flutter/photos e il database) non vengono toccate', () async {
    final photo = file('${root.path}/app_flutter/photos/$uuid.jpg');
    final db = file('${root.path}/databases/dressit.db');
    file('${cache.path}/$uuid/a.jpg');
    await cleanPickerCache(directory: cache);
    expect(photo.existsSync(), isTrue);
    expect(db.existsSync(), isTrue);
  });

  test('cartella non scrivibile: non lancia e pulisce il resto', () async {
    if (Platform.isWindows || Process.runSync('id', ['-u']).stdout.toString().trim() == '0') {
      return; // da root i permessi non bloccano: il caso non è riproducibile
    }
    final locked = Directory('${cache.path}/$uuid')..createSync();
    file('${locked.path}/a.jpg');
    Process.runSync('chmod', ['500', locked.path]);
    final other = file('${cache.path}/scaled_b.jpg');
    try {
      await cleanPickerCache(directory: cache);
      expect(other.existsSync(), isFalse);
    } finally {
      Process.runSync('chmod', ['700', locked.path]);
    }
  });

  test('chiamata ripetuta e in parallelo: nessun errore', () async {
    file('${cache.path}/$uuid/a.jpg');
    file('${cache.path}/scaled_a.jpg');
    await Future.wait([
      cleanPickerCache(directory: cache),
      cleanPickerCache(directory: cache),
      cleanPickerCache(directory: cache),
    ]);
    expect(cache.listSync(), isEmpty);
  });
}
