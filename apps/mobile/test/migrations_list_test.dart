import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/migrations.dart';

void main() {
  sqfliteFfiInit();

  test('le migrazioni sono in ordine dalla 2 alla versione dello schema, senza buchi né doppioni', () {
    final versions = migrations.map((m) => m.version).toList();
    expect(versions, [for (var v = 2; v <= LocalDatabase.version; v++) v]);
    expect(migrations.last.version, LocalDatabase.version);
  });

  test('ogni migrazione ha una descrizione', () {
    for (final m in migrations) {
      expect(m.description.trim(), isNotEmpty, reason: 'versione ${m.version}');
    }
  });

  test('applyMigrations esegue solo i passi da from+1 a to, in ordine', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    final seen = <int>[];
    final list = [
      Migration(2, 'a', (_) async => seen.add(2)),
      Migration(3, 'b', (_) async => seen.add(3)),
      Migration(4, 'c', (_) async => seen.add(4)),
    ];
    await applyMigrations(db, from: 2, to: 4, list: list);
    expect(seen, [3, 4]);
    seen.clear();
    await applyMigrations(db, from: 4, to: 4, list: list);
    expect(seen, isEmpty);
    await applyMigrations(db, from: 1, to: 3, list: list);
    expect(seen, [2, 3]);
  });
}
