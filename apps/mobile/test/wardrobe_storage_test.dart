// Magazzino («In magazzino fino al») e «Quanto lo ami»: lettura e scrittura sul database, esclusione dallo
// stylist, da «Pronti per oggi» e dalle combinazioni. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/ready_looks.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/stylist/availability.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/versatility.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures.dart';

Item _i(String id, {String category = 'top', String? storedUntil, int? love}) =>
    Item.fromJson(itemJson(id, category: category, storedUntil: storedUntil, love: love));

List<String> _ids(Iterable<Item> items) => [for (final i in items) i.id];

void main() {
  group('storedOn e availableForStylist', () {
    test('in magazzino fino al 20/12: escluso il 20, incluso il 21', () {
      final stored = _i('a', storedUntil: '2026-12-20');
      expect(stored.storedOn('2026-12-19'), isTrue);
      expect(stored.storedOn('2026-12-20'), isTrue);
      expect(stored.storedOn('2026-12-21'), isFalse);
      expect(_ids(availableForStylist([stored], today: '2026-12-20')), isEmpty);
      expect(_ids(availableForStylist([stored], today: '2026-12-21')), ['a']);
    });

    test('una data passata non esclude, senza data nemmeno', () {
      expect(_ids(availableForStylist([_i('a', storedUntil: '2026-01-01'), _i('b')], today: '2026-12-20')), ['a', 'b']);
      expect(_i('b').storedOn('2026-12-20'), isFalse);
    });

    test('senza today si usa il giorno di oggi', () {
      expect(_ids(availableForStylist([_i('a', storedUntil: '2000-01-01'), _i('b', storedUntil: '2999-12-31')])), ['a']);
    });
  });

  test('coverage e composeOutfit non usano un capo in magazzino', () {
    final wardrobe = [
      _i('t1', storedUntil: '2026-12-20'),
      _i('t2'),
      _i('b1', category: 'bottom'),
    ];
    final during = coverage(availableForStylist(wardrobe, today: '2026-12-20'), null);
    expect(_ids(during.eligible), ['t2', 'b1']);
    expect(_ids(composeOutfit(during.eligible, during.rules)), ['t2', 'b1']);
    final after = coverage(availableForStylist(wardrobe, today: '2026-12-21'), null);
    expect(_ids(after.eligible), ['t1', 't2', 'b1']);
  });

  test('«Pronti per oggi»: un look con un capo in magazzino non compare, dopo la data sì', () {
    final top = _i('t', storedUntil: '2026-12-20');
    final bottom = _i('b', category: 'bottom');
    final look = Look(
      id: 'l',
      title: 'Look di prova',
      source: lookSourceManual,
      favourite: false,
      createdAt: '2026-12-01T10:00:00Z',
      updatedAt: '2026-12-01T10:00:00Z',
      items: [LookItem(itemId: 't', name: 'Maglia'), LookItem(itemId: 'b', name: 'Maglia')],
    );
    const weather = WeatherSummary(
        temperatureC: 15, description: 'sereno', feelsLikeC: 15, minC: 12, maxC: 18, precipitationProbability: 0);
    expect(readyLooks(looks: [look], items: [top, bottom], weather: weather, today: '2026-12-20'), isEmpty);
    expect(readyLooks(looks: [look], items: [top, bottom], weather: weather, today: '2026-12-21').length, 1);
  });

  test('computeVersatility: un capo in magazzino non conta e non fa contare gli altri', () {
    final items = [
      _i('t1', storedUntil: '2026-12-20'),
      _i('t2'),
      _i('b1', category: 'bottom'),
    ];
    final during = computeVersatility(items, today: '2026-12-20');
    expect(during.counts['t1'], isNull);
    expect(during.counts['t2'], 1);
    expect(during.counts['b1'], 1);
    final after = computeVersatility(items, today: '2026-12-21');
    expect(after.counts['t1'], 1);
    expect(after.counts['b1'], 2);
  });

  group('su SQLite', () {
    late LocalDatabase database;
    late Directory photos;
    late LocalWardrobeRepository repository;

    setUpAll(sqfliteFfiInit);

    setUp(() async {
      database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
      photos = await Directory.systemTemp.createTemp('magazzino_test_');
      repository = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    });

    tearDown(() async {
      await database.close();
      await photos.delete(recursive: true);
    });

    test('love e storedUntil fanno il giro: salvati, letti, tolti e rimessi', () async {
      await repository.saveItem(_i('a', love: 3, storedUntil: '2027-01-13'));
      var read = (await repository.getItem('a'))!;
      expect(read.love, 3);
      expect(read.storedUntil, '2027-01-13');
      expect((await repository.listItems()).single.love, 3);

      await repository.saveItem(read.withStoredUntil(null).withLove(null));
      read = (await repository.getItem('a'))!;
      expect(read.love, isNull);
      expect(read.storedUntil, isNull);

      await repository.saveItem(read.withStoredUntil('2027-02-01'));
      expect((await repository.getItem('a'))!.storedUntil, '2027-02-01');
    });

    test('salvare altro non cancella love e magazzino, né lo storico', () async {
      await repository.saveItem(_i('a', love: 2, storedUntil: '2027-01-13'));
      await repository.markWorn('a', '2026-12-01');
      final read = (await repository.getItem('a'))!;
      await repository.saveItem(read.copyWith(name: 'Nuovo nome'));
      final again = (await repository.getItem('a'))!;
      expect(again.name, 'Nuovo nome');
      expect(again.love, 2);
      expect(again.storedUntil, '2027-01-13');
      expect(again.wearCount, 1);
    });

    test('archiviare dal riordino toglie anche il magazzino', () async {
      await repository.saveItem(_i('a', storedUntil: '2027-01-13'));
      final item = (await repository.getItem('a'))!;
      await repository.saveItem(item.copyWith(status: itemStatusArchiviato).withStoredUntil(null));
      final read = (await repository.getItem('a'))!;
      expect(read.status, itemStatusArchiviato);
      expect(read.storedUntil, isNull);
    });

    test('un valore non valido nel database si legge come assente', () {
      final row = LocalWardrobeRepository.rowForTest(_i('a', love: 2, storedUntil: '2027-01-13'));
      expect(row['love'], 2);
      expect(row['stored_until'], '2027-01-13');
      for (final bad in <Object?>[0, 4, 2.5, 'x']) {
        expect(LocalWardrobeRepository.itemFromRowForTest({...row, 'love': bad}).love, isNull, reason: '$bad');
      }
      expect(LocalWardrobeRepository.itemFromRowForTest({...row, 'stored_until': '2027-02-30'}).storedUntil, isNull);
    });

    test('eliminare e ripristinare un capo conserva love e magazzino', () async {
      await repository.saveItem(_i('a', love: 3, storedUntil: '2027-01-13'));
      final deleted = (await repository.removeItem('a'))!;
      expect(await repository.getItem('a'), isNull);
      expect(await repository.restoreItem(deleted), isTrue);
      final read = (await repository.getItem('a'))!;
      expect(read.love, 3);
      expect(read.storedUntil, '2027-01-13');
    });
  });
}
