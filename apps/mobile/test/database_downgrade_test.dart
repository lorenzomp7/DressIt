// Un database più nuovo dell'app (archivio scritto da un DressIt più recente) viene rifiutato senza toccarlo,
// e l'app mostra una pagina chiara invece dell'armadio. Dati sintetici.
import 'dart:io';

import 'package:dressit/app.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/migrations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

void main() {
  late Directory dir;
  late String path;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('downgrade_');
    path = p.join(dir.path, 'dressit.db');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<Map<String, Object?>> snapshot(Database db) async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    return {
      for (final t in tables) '${t['name']}': await db.query('${t['name']}'),
    };
  }

  /// Un file della versione corrente con un capo sintetico, portato a mano a una versione più nuova.
  Future<int> writeNewerFile() async {
    final first = LocalDatabase(
      factory: databaseFactoryFfi,
      databasePath: path,
    );
    final db = await first.instance;
    await db.insert('items', {
      'id': 'capo-1',
      'image_path': 'capo-1.jpg',
      'name': 'Maglione di prova',
      'category': 'top',
      'subcategory': 'maglione',
      'colors': '["blu"]',
      'pattern': '',
      'material': '',
      'seasons': '[]',
      'formality': 'casual',
      'warmth': 4,
      'tags': '[]',
      'description': '',
      'created_at': '2026-11-09T10:00:00Z',
      'updated_at': '2026-11-09T10:00:00Z',
      'dominant_color': null,
    });
    await db.insert('settings', {'key': 'stylist.sensitivity', 'value': '2'});
    await first.close();
    final newer = LocalDatabase.version + 1;
    final raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute('PRAGMA user_version = $newer');
    await raw.close();
    return newer;
  }

  test('un file più nuovo dell\'app viene rifiutato e non è toccato', () async {
    final newer = await writeNewerFile();
    final before = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true),
    );
    final expected = await snapshot(before);
    await before.close();

    final database = LocalDatabase(
      factory: databaseFactoryFfi,
      databasePath: path,
    );
    addTearDown(database.close);
    await expectLater(
      database.instance,
      throwsA(
        isA<DatabaseTooNewException>()
            .having((e) => e.found, 'found', newer)
            .having((e) => e.supported, 'supported', LocalDatabase.version),
      ),
    );

    final after = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true),
    );
    expect(
      Sqflite.firstIntValue(await after.rawQuery('PRAGMA user_version')),
      newer,
    );
    expect(await snapshot(after), expected);
    await after.close();
  });

  test(
    'dopo il rifiuto una nuova chiamata a instance rifiuta di nuovo',
    () async {
      await writeNewerFile();
      final database = LocalDatabase(
        factory: databaseFactoryFfi,
        databasePath: path,
      );
      addTearDown(database.close);
      await expectLater(
        database.instance,
        throwsA(isA<DatabaseTooNewException>()),
      );
      await expectLater(
        database.instance,
        throwsA(isA<DatabaseTooNewException>()),
      );
    },
  );

  testWidgets(
    'DressItApp con un database più nuovo mostra la pagina di avviso e non l\'armadio',
    (tester) async {
      await tester.pumpWidget(
        DressItApp(
          wardrobe: MemoryWardrobe(),
          services: fakeServices(),
          databaseReady: Future<Object?>.error(
            const DatabaseTooNewException(found: 15, supported: 14),
          )..ignore(),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Questa versione di DressIt è più vecchia dei tuoi dati'),
        findsOneWidget,
      );
      expect(find.textContaining('15'), findsOneWidget);
      expect(find.textContaining('14'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    },
  );

  testWidgets(
    'con un altro errore o con il database pronto si vede l\'armadio',
    (tester) async {
      for (final ready in [
        Future<Object?>.error(StateError('x'))..ignore(),
        Future<Object?>.value(null),
      ]) {
        await tester.pumpWidget(
          DressItApp(
            wardrobe: MemoryWardrobe(),
            services: fakeServices(),
            databaseReady: ready,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(
          find.text('Questa versione di DressIt è più vecchia dei tuoi dati'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
