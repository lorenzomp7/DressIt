// savePhoto: file finale, sovrascrittura, .tmp residui e due salvataggi insieme. Solo byte sintetici.
import 'dart:io';
import 'dart:typed_data';

import 'package:dressit/photo_metadata.dart';
import 'package:dressit/storage/photo_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _jpeg(int side) => cleanPhoto(Uint8List.fromList(img.encodeJpg(img.Image(width: side, height: side))));

void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('dressit_photos_c_'));
  tearDown(() => temp.deleteSync(recursive: true));

  List<String> names() => temp.listSync().map((e) => e.path.split('/').last).toList()..sort();

  test('il file finale riletto dal disco non ha metadati ed è identico ai byte passati', () async {
    final bytes = _jpeg(12);
    final path = await savePhoto(bytes, id: 'capo', photosDirectory: () async => temp.path);
    final read = File(path).readAsBytesSync();
    expect(read, bytes);
    expect(hasPhotoMetadata(read), isFalse);
  });

  test('sovrascrive un <id>.jpg già esistente (anche con contenuto più lungo) senza resti', () async {
    File('${temp.path}/capo.jpg').writeAsBytesSync(List.filled(100000, 7));
    final bytes = _jpeg(8);
    final path = await savePhoto(bytes, id: 'capo', photosDirectory: () async => temp.path);
    expect(File(path).readAsBytesSync(), bytes);
    expect(names(), ['capo.jpg']);
  });

  test('una scrittura che fallisce non tocca il <id>.jpg che c\'era già', () async {
    final old = _jpeg(8);
    File('${temp.path}/capo.jpg').writeAsBytesSync(old);
    // Una cartella al posto del .tmp fa fallire la scrittura prima del rename.
    Directory('${temp.path}/capo.jpg.tmp').createSync();
    await expectLater(
      savePhoto(_jpeg(16), id: 'capo', photosDirectory: () async => temp.path),
      throwsA(isA<FileSystemException>()),
    );
    expect(File('${temp.path}/capo.jpg').readAsBytesSync(), old);
  });

  test('id diversi in parallelo: ogni file ha i suoi byte e non restano .tmp', () async {
    final a = _jpeg(8);
    final b = _jpeg(24);
    await Future.wait([
      savePhoto(a, id: 'a', photosDirectory: () async => temp.path),
      savePhoto(b, id: 'b', photosDirectory: () async => temp.path),
    ]);
    expect(File('${temp.path}/a.jpg').readAsBytesSync(), a);
    expect(File('${temp.path}/b.jpg').readAsBytesSync(), b);
    expect(names(), ['a.jpg', 'b.jpg']);
  });

  test('stesso id in parallelo: nessun .tmp resta e, se entrambi riescono, il file è uno dei due JPEG interi', () async {
    // Gli id dell'app sono casuali a 128 bit, quindi nel flusso reale non succede; qui si documenta cosa
    // succede se capitasse: l'unico requisito è non lasciare un .tmp né un file a metà.
    final a = _jpeg(8);
    final b = _jpeg(32);
    final results = await Future.wait([
      savePhoto(a, id: 'capo', photosDirectory: () async => temp.path).then<Object?>((v) => v, onError: (Object e) => e),
      savePhoto(b, id: 'capo', photosDirectory: () async => temp.path).then<Object?>((v) => v, onError: (Object e) => e),
    ]);
    expect(results.whereType<String>(), isNotEmpty, reason: 'almeno un salvataggio deve riuscire');
    expect(names(), ['capo.jpg']);
    final read = File('${temp.path}/capo.jpg').readAsBytesSync();
    expect(read, anyOf(equals(a), equals(b)), reason: 'mai un file mescolato o troncato');
  });
}
