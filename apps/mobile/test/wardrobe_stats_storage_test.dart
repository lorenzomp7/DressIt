// Statistiche su un database SQLite vero: segnare e togliere giorni indossati, eliminare un capo.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/wardrobe_stats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures.dart';

final _today = DateTime(2026, 12, 11, 9, 30);

Item _item(String id, [Map<String, dynamic> overrides = const {}]) =>
    Item.fromJson({...itemJson(id, name: 'Capo $id'), ...overrides});

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('statistiche_test_');
    repository = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<WardrobeStats> stats() async => WardrobeStats.compute(await repository.listItems(), today: _today);

  test('segnare un giorno sposta il capo tra «non indossati» e «usati di recente»; toglierlo lo riporta', () async {
    await repository.saveItem(_item('a', {'priceCents': 6000}));
    var s = await stats();
    expect(s.wornInRecentDays, 0);
    expect(s.notWornInIdleDays.map((i) => i.id), ['a']);
    expect(s.costPerWear, isEmpty);

    await repository.markWorn('a', '2026-12-10');
    await repository.markWorn('a', '2026-12-01');
    s = await stats();
    expect(s.wornInRecentDays, 1);
    expect(s.percentWornInRecentDays, 100);
    expect(s.notWornInIdleDays, isEmpty);
    expect(s.mostWorn.single.wearCount, 2);
    expect(s.costPerWear.single.best.costPerWearCents, 3000);

    await repository.unmarkWorn('a', '2026-12-10');
    s = await stats();
    expect(s.mostWorn.single.wearCount, 1);
    expect(s.mostWorn.single.lastWornAt, '2026-12-01');
    expect(s.wornInRecentDays, 1);

    await repository.unmarkWorn('a', '2026-12-01');
    s = await stats();
    expect(s.wornInRecentDays, 0);
    expect(s.mostWorn, isEmpty);
    expect(s.notWornInIdleDays.map((i) => i.id), ['a']);
  });

  test('un capo archiviato non compare; eliminarlo toglie anche i suoi giorni dalle statistiche', () async {
    await repository.saveItem(_item('a'));
    await repository.saveItem(_item('b', {'status': itemStatusArchiviato}));
    await repository.markWorn('a', '2026-12-10');
    await repository.markWorn('b', '2026-12-10');
    var s = await stats();
    expect(s.totalItems, 1);
    expect(s.wornInRecentDays, 1);

    final deleted = await repository.removeItem('a');
    expect(deleted, isNotNull);
    s = await stats();
    expect(s.totalItems, 0);
    expect(s.percentWornInRecentDays, isNull);
    expect(s.mostWorn, isEmpty);
    expect(s.byCategory, isEmpty);
  });
}
