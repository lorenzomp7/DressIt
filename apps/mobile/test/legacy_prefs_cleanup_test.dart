import 'dart:io';

import 'package:dressit/storage/legacy_prefs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory data;
  late Directory prefs;

  setUp(() {
    data = Directory.systemTemp.createTempSync('dressit_prefs_');
    prefs = Directory('${data.path}/shared_prefs')..createSync();
  });

  tearDown(() => data.deleteSync(recursive: true));

  Future<void> run() => cleanLegacyPrefsFile(dataDirectory: () async => data.path);

  test('cancella FlutterSharedPreferences.xml e lascia gli altri file', () async {
    File('${prefs.path}/FlutterSharedPreferences.xml').writeAsStringSync('<map/>');
    File('${prefs.path}/altro.xml').writeAsStringSync('<map/>');
    File('${prefs.path}/FlutterSharedPreferences.xml.bak').writeAsStringSync('<map/>');

    await run();

    expect(File('${prefs.path}/FlutterSharedPreferences.xml').existsSync(), isFalse);
    expect(File('${prefs.path}/altro.xml').existsSync(), isTrue);
    expect(File('${prefs.path}/FlutterSharedPreferences.xml.bak').existsSync(), isFalse);
  });

  test('solo il .bak presente: viene cancellato', () async {
    File('${prefs.path}/FlutterSharedPreferences.xml.bak').writeAsStringSync('<map/>');
    await run();
    expect(File('${prefs.path}/FlutterSharedPreferences.xml.bak').existsSync(), isFalse);
  });

  test('un .bak che è una cartella non viene toccato e l\'xml viene comunque cancellato', () async {
    final dir = Directory('${prefs.path}/FlutterSharedPreferences.xml.bak')..createSync();
    File('${dir.path}/dentro.txt').writeAsStringSync('x');
    File('${prefs.path}/FlutterSharedPreferences.xml').writeAsStringSync('<map/>');

    await run();

    expect(File('${dir.path}/dentro.txt').existsSync(), isTrue);
    expect(File('${prefs.path}/FlutterSharedPreferences.xml').existsSync(), isFalse);
  });

  test('un .bak che è un link non viene seguito né cancellato', () async {
    final target = File('${data.path}/esterno.bak')..writeAsStringSync('<map/>');
    Link('${prefs.path}/FlutterSharedPreferences.xml.bak').createSync(target.path);

    await run();

    expect(target.existsSync(), isTrue);
    expect(Link('${prefs.path}/FlutterSharedPreferences.xml.bak').existsSync(), isTrue);
  }, skip: Platform.isWindows ? 'link non disponibili' : false);

  test('altri file simili restano', () async {
    final names = ['FlutterSharedPreferences.xml.bak2', 'x.xml.bak', 'FlutterSharedPreferences.xml.bak.old'];
    for (final name in names) {
      File('${prefs.path}/$name').writeAsStringSync('<map/>');
    }

    await run();

    for (final name in names) {
      expect(File('${prefs.path}/$name').existsSync(), isTrue, reason: name);
    }
  });

  test('è idempotente: la seconda volta il file non c\'è e non succede nulla', () async {
    File('${prefs.path}/FlutterSharedPreferences.xml').writeAsStringSync('<map/>');
    await run();
    await run();
    expect(prefs.existsSync(), isTrue);
  });

  test('cartella shared_prefs assente: nessun errore', () async {
    prefs.deleteSync();
    await run();
  });

  test('cartella dati assente: nessun errore', () async {
    await cleanLegacyPrefsFile(dataDirectory: () async => '${data.path}/non_esiste');
  });

  test('il fornitore della cartella lancia: nessun errore', () async {
    await cleanLegacyPrefsFile(dataDirectory: () async => throw StateError('plugin assente'));
  });

  test('senza argomenti (senza path_provider) non lancia', () async {
    await cleanLegacyPrefsFile();
  });

  test('non tocca app_flutter, databases né un FlutterSharedPreferences.xml fuori da shared_prefs', () async {
    File('${prefs.path}/FlutterSharedPreferences.xml').writeAsStringSync('<map/>');
    final docs = Directory('${data.path}/app_flutter/photos')..createSync(recursive: true);
    final photo = File('${docs.path}/a.jpg')..writeAsBytesSync([1]);
    final stray = File('${data.path}/FlutterSharedPreferences.xml')..writeAsStringSync('<map/>');
    final db = Directory('${data.path}/databases')..createSync();
    final dbFile = File('${db.path}/dressit.db')..writeAsBytesSync([1]);

    await run();

    expect(photo.existsSync(), isTrue);
    expect(stray.existsSync(), isTrue);
    expect(dbFile.existsSync(), isTrue);
    expect(prefs.existsSync(), isTrue);
  });

  test('shared_prefs è un link a una cartella: non viene seguito', () async {
    prefs.deleteSync();
    final outside = Directory('${data.path}/esterna')..createSync();
    final victim = File('${outside.path}/FlutterSharedPreferences.xml')..writeAsStringSync('<map/>');
    Link('${data.path}/shared_prefs').createSync(outside.path);

    await run();

    expect(victim.existsSync(), isTrue);
  }, skip: Platform.isWindows ? 'link non disponibili' : false);

  test('shared_prefs è un link rotto: nessun errore e il link resta', () async {
    prefs.deleteSync();
    Link('${data.path}/shared_prefs').createSync('${data.path}/non_esiste');

    await run();

    expect(Link('${data.path}/shared_prefs').existsSync(), isTrue);
  }, skip: Platform.isWindows ? 'link non disponibili' : false);

  test('shared_prefs è un file: nessun errore e il file resta', () async {
    prefs.deleteSync();
    final file = File('${data.path}/shared_prefs')..writeAsStringSync('x');

    await run();

    expect(file.existsSync(), isTrue);
  });

  test('una cartella con quel nome non viene toccata', () async {
    final dir = Directory('${prefs.path}/FlutterSharedPreferences.xml')..createSync();
    File('${dir.path}/dentro.txt').writeAsStringSync('x');

    await run();

    expect(File('${dir.path}/dentro.txt').existsSync(), isTrue);
  });

  test('un link con quel nome non viene seguito né cancellato', () async {
    final target = File('${data.path}/esterno.xml')..writeAsStringSync('<map/>');
    Link('${prefs.path}/FlutterSharedPreferences.xml').createSync(target.path);

    await run();

    expect(target.existsSync(), isTrue);
    expect(Link('${prefs.path}/FlutterSharedPreferences.xml').existsSync(), isTrue);
  }, skip: Platform.isWindows ? 'link non disponibili' : false);
}
