import 'dart:io';

import 'package:dressit/storage/photo_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late Directory photos;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('dressit_tmpclean_');
    photos = Directory('${temp.path}/photos')..createSync();
  });

  tearDown(() => temp.deleteSync(recursive: true));

  File write(String path) => File(path)..writeAsBytesSync([1, 2, 3]);

  /// File vecchio di un'ora: oltre la soglia dei 10 minuti, quindi pulibile.
  File writeOld(String path) {
    final file = write(path);
    file.setLastModifiedSync(DateTime.now().subtract(const Duration(hours: 1)));
    return file;
  }

  test('cancella i .jpg.tmp vecchi e lascia i .jpg', () async {
    writeOld('${photos.path}/a.jpg.tmp');
    writeOld('${photos.path}/b.jpg.tmp');
    write('${photos.path}/a.jpg');
    write('${photos.path}/b.jpg');

    await cleanPhotoTempFiles(photosDirectory: () async => photos.path);

    expect(File('${photos.path}/a.jpg.tmp').existsSync(), isFalse);
    expect(File('${photos.path}/b.jpg.tmp').existsSync(), isFalse);
    expect(File('${photos.path}/a.jpg').existsSync(), isTrue);
    expect(File('${photos.path}/b.jpg').existsSync(), isTrue);
  });

  test('un .jpg.tmp recente (meno di 10 minuti) resta, uno vecchio viene cancellato', () async {
    write('${photos.path}/nuovo.jpg.tmp');
    File('${photos.path}/quasi.jpg.tmp')
      ..writeAsBytesSync([1])
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(minutes: 9)));
    writeOld('${photos.path}/vecchio.jpg.tmp');

    await cleanPhotoTempFiles(photosDirectory: () async => photos.path);

    expect(File('${photos.path}/nuovo.jpg.tmp').existsSync(), isTrue);
    expect(File('${photos.path}/quasi.jpg.tmp').existsSync(), isTrue);
    expect(File('${photos.path}/vecchio.jpg.tmp').existsSync(), isFalse);
  });

  test('now e minAge sono iniettabili', () async {
    final file = write('${photos.path}/a.jpg.tmp');
    final modified = file.lastModifiedSync();

    await cleanPhotoTempFiles(
      photosDirectory: () async => photos.path,
      now: () => modified.add(const Duration(minutes: 5)),
    );
    expect(file.existsSync(), isTrue);

    await cleanPhotoTempFiles(
      photosDirectory: () async => photos.path,
      now: () => modified.add(const Duration(minutes: 11)),
    );
    expect(file.existsSync(), isFalse);
  });

  test('soglia: a esattamente 10 minuti viene cancellato, un istante prima resta', () async {
    final file = write('${photos.path}/a.jpg.tmp');
    final modified = file.lastModifiedSync();

    await cleanPhotoTempFiles(
      photosDirectory: () async => photos.path,
      now: () => modified.add(const Duration(minutes: 10)).subtract(const Duration(milliseconds: 1)),
    );
    expect(file.existsSync(), isTrue);

    await cleanPhotoTempFiles(
      photosDirectory: () async => photos.path,
      now: () => modified.add(const Duration(minutes: 10)),
    );
    expect(file.existsSync(), isFalse);
  });

  test('file con data di modifica nel futuro: resta (potrebbe essere una scrittura in corso)', () async {
    final file = write('${photos.path}/futuro.jpg.tmp');
    file.setLastModifiedSync(DateTime.now().add(const Duration(days: 1)));

    await cleanPhotoTempFiles(photosDirectory: () async => photos.path);

    expect(file.existsSync(), isTrue);
  });

  test('orologio indietro rispetto ai file: niente viene cancellato', () async {
    final file = write('${photos.path}/a.jpg.tmp');

    await cleanPhotoTempFiles(
      photosDirectory: () async => photos.path,
      now: () => DateTime.now().subtract(const Duration(days: 30)),
    );

    expect(file.existsSync(), isTrue);
  });

  test('minAge zero cancella anche un file appena scritto', () async {
    final file = write('${photos.path}/a.jpg.tmp');

    await cleanPhotoTempFiles(
      photosDirectory: () async => photos.path,
      now: () => DateTime.now().add(const Duration(seconds: 1)),
      minAge: Duration.zero,
    );

    expect(file.existsSync(), isFalse);
  });

  test('lascia altri file, cartelle e sottocartelle', () async {
    writeOld('${photos.path}/x.tmp');
    writeOld('${photos.path}/x.jpg.tmp.bak');
    writeOld('${photos.path}/nota.txt');
    Directory('${photos.path}/c.jpg.tmp').createSync();
    Directory('${photos.path}/sub').createSync();
    writeOld('${photos.path}/sub/d.jpg.tmp');

    await cleanPhotoTempFiles(photosDirectory: () async => photos.path);

    expect(File('${photos.path}/x.tmp').existsSync(), isTrue);
    expect(File('${photos.path}/x.jpg.tmp.bak').existsSync(), isTrue);
    expect(File('${photos.path}/nota.txt').existsSync(), isTrue);
    expect(Directory('${photos.path}/c.jpg.tmp').existsSync(), isTrue);
    expect(File('${photos.path}/sub/d.jpg.tmp').existsSync(), isTrue);
  });

  test('un link .jpg.tmp non viene seguito: il bersaglio e il link restano intatti', () async {
    final target = writeOld('${temp.path}/esterno.bin');
    Link('${photos.path}/e.jpg.tmp').createSync(target.path);

    await cleanPhotoTempFiles(photosDirectory: () async => photos.path);

    expect(target.existsSync(), isTrue);
    expect(target.readAsBytesSync(), [1, 2, 3]);
    expect(Link('${photos.path}/e.jpg.tmp').existsSync(), isTrue);
  }, skip: Platform.isWindows ? 'link non disponibili' : false);

  test('cartella inesistente: nessun errore', () async {
    await cleanPhotoTempFiles(photosDirectory: () async => '${temp.path}/non_esiste');
  });

  test('la cartella foto è in realtà un file: nessun errore e il file resta', () async {
    final file = write('${temp.path}/foto_file');

    await cleanPhotoTempFiles(photosDirectory: () async => file.path);

    expect(file.readAsBytesSync(), [1, 2, 3]);
  });

  test('il fornitore della cartella lancia: nessun errore', () async {
    await cleanPhotoTempFiles(photosDirectory: () async => throw StateError('plugin assente'));
  });

  test('nome esatto .jpg.tmp senza id: cancellato; maiuscole e .jpeg.tmp restano', () async {
    writeOld('${photos.path}/.jpg.tmp');
    writeOld('${photos.path}/A.JPG.TMP');
    writeOld('${photos.path}/a.jpeg.tmp');
    writeOld('${photos.path}/a.jpg.tmp ');

    await cleanPhotoTempFiles(photosDirectory: () async => photos.path);

    expect(File('${photos.path}/.jpg.tmp').existsSync(), isFalse);
    expect(File('${photos.path}/A.JPG.TMP').existsSync(), isTrue);
    expect(File('${photos.path}/a.jpeg.tmp').existsSync(), isTrue);
    expect(File('${photos.path}/a.jpg.tmp ').existsSync(), isTrue);
  });

  test('file in sola lettura e link rotto non fermano la pulizia degli altri', () async {
    final ro = writeOld('${photos.path}/ro.jpg.tmp');
    Process.runSync('chmod', ['444', ro.path]);
    Link('${photos.path}/rotto.jpg.tmp').createSync('${temp.path}/inesistente');
    writeOld('${photos.path}/z.jpg.tmp');

    await cleanPhotoTempFiles(photosDirectory: () async => photos.path);

    expect(File('${photos.path}/z.jpg.tmp').existsSync(), isFalse);
    expect(File('${photos.path}/ro.jpg.tmp').existsSync(), isFalse);
    expect(Link('${photos.path}/rotto.jpg.tmp').existsSync(), isTrue);
  }, skip: Platform.isWindows ? 'chmod/link non disponibili' : false);

  test('senza argomenti (senza path_provider) non lancia', () async {
    await cleanPhotoTempFiles();
  });
}
