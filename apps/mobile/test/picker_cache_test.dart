import 'dart:io';

import 'package:dressit/storage/photo_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const uuid1 = '123e4567-e89b-12d3-a456-426614174000';
  const uuid2 = 'AAAAAAAA-bbbb-4ccc-8ddd-eeeeeeeeeeee';

  late Directory cache;

  setUp(() => cache = Directory.systemTemp.createTempSync('dressit_cache_'));
  tearDown(() => cache.deleteSync(recursive: true));

  File file(String relative) => File('${cache.path}/$relative')
    ..createSync(recursive: true)
    ..writeAsBytesSync([1, 2, 3]);

  test('galleria: cancella l\'originale in <uuid>/ e la copia scaled_', () async {
    final original = file('$uuid1/IMG_0001.jpg');
    final scaled = file('scaled_IMG_0001.jpg');
    await cleanPickerCache(directory: cache);
    expect(original.existsSync(), isFalse);
    expect(Directory('${cache.path}/$uuid1').existsSync(), isFalse);
    expect(scaled.existsSync(), isFalse);
  });

  test('fotocamera: cancella <uuid>.jpg e scaled_<uuid>.jpg', () async {
    final shot = file('$uuid2.jpg');
    final scaled = file('scaled_$uuid2.jpg');
    await cleanPickerCache(directory: cache);
    expect(shot.existsSync(), isFalse);
    expect(scaled.existsSync(), isFalse);
  });

  test('cancella anche cartelle UUID con sottocartelle', () async {
    file('$uuid1/a/b/foto.jpg');
    await cleanPickerCache(directory: cache);
    expect(cache.listSync(), isEmpty);
  });

  test('non tocca ciò che non ha la forma del plugin', () async {
    final keep = [
      file('altro.jpg'),
      file('foto_$uuid1.jpg'),
      file('$uuid1.txt'),
      file('dati/$uuid1.txt'),
      file('cartella/foto.jpg'),
      file('${uuid1}x/foto.jpg'),
      file('not-a-uuid/foto.jpg'),
      file('libCachedImageData/x.bin'),
      file('xscaled_a.jpg'),
    ];
    final scaled = file('scaled_a.jpg');
    final original = file('$uuid1/a.jpg');
    await cleanPickerCache(directory: cache);
    for (final f in keep) {
      expect(f.existsSync(), isTrue, reason: f.path);
    }
    expect(scaled.existsSync(), isFalse);
    expect(original.existsSync(), isFalse);
  });

  test('cartella inesistente o vuota: nessun errore', () async {
    await cleanPickerCache(directory: Directory('${cache.path}/non_esiste'));
    await cleanPickerCache(directory: cache);
    expect(cache.listSync(), isEmpty);
  });

  test('senza plugin (nei test) e senza cartella: non lancia', () async {
    await cleanPickerCache();
  });
}
