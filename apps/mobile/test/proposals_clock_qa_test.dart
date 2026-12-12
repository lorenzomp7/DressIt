// Ripasso QA: limite 20 delle proposte con orologio indietro, created_at uguali e doppioni consecutivi.
// Database SQLite vero in memoria, dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/recent_proposals.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_proposals_repository.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalProposalsRepository repo;
  late DateTime clock;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('proposte_clock_');
    final wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    for (final id in ['a', 'b']) {
      await wardrobe.saveItem(Item.fromJson({...itemJson(id), 'name': 'Capo $id'}));
    }
    clock = DateTime(2026, 12, 12, 9);
    repo = LocalProposalsRepository(database, now: () => clock);
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<int> count() async => (await (await database.instance).query('stylist_proposals')).length;

  Future<int> orphanRows() async => (await (await database.instance).rawQuery(
          'SELECT COUNT(*) AS n FROM stylist_proposal_items WHERE proposal_id NOT IN (SELECT id FROM stylist_proposals)'))
      .first['n']! as int;

  WearWeather w(int feels) => WearWeather(feelsLikeC: feels, minC: 0, maxC: 30, rain: false);

  Future<StylistProposal?> write(int feels, {String item = 'a'}) =>
      repo.recordProposal(itemIds: [item], weatherKind: ProposalWeatherKind.reale, weather: w(feels));

  test('20 esatte: nessuna sparisce; la 21esima toglie la più vecchia e le righe dei capi vanno via', () async {
    for (var i = 0; i < 20; i++) {
      clock = clock.add(const Duration(minutes: 1));
      await write(i);
    }
    expect(await count(), 20);
    clock = clock.add(const Duration(minutes: 1));
    await write(20);
    final list = await repo.listRecent();
    expect([for (final p in list) p.weather!.feelsLikeC], [for (var i = 20; i >= 1; i--) i]);
    expect(await orphanRows(), 0);
  });

  test('orologio indietro: la nuova ha sempre il suo id leggibile e il totale non supera mai 20', () async {
    for (var i = 0; i < 20; i++) {
      clock = clock.add(const Duration(minutes: 1));
      await write(i);
    }
    clock = DateTime(2020, 1, 1);
    for (var i = 40; i < 45; i++) {
      final written = await write(i);
      expect(written, isNotNull);
      expect(await repo.getProposal(written!.id), isNotNull);
      expect(await count(), lessThanOrEqualTo(20));
      expect(await orphanRows(), 0);
    }
  });

  test('orologio indietro con created_at tutti uguali: la nuova resta, totale 20', () async {
    clock = DateTime(2026, 12, 12, 9);
    for (var i = 0; i < 20; i++) {
      await write(i);
    }
    final written = await write(59);
    expect(written, isNotNull);
    expect(await count(), 20);
    final list = await repo.listRecent();
    expect(list.map((p) => p.id), contains(written!.id));
    // La più vecchia (0) è uscita.
    expect([for (final p in list) p.weather!.feelsLikeC].contains(0), isFalse);
  });

  test('doppione consecutivo con orologio che avanza: il secondo non si scrive e non pota nulla', () async {
    for (var i = 0; i < 20; i++) {
      clock = clock.add(const Duration(minutes: 1));
      await write(i);
    }
    clock = clock.add(const Duration(minutes: 1));
    expect(await write(19), isNull);
    expect(await count(), 20);
    expect([for (final p in await repo.listRecent()) p.weather!.feelsLikeC].last, 0);
  });

  test('orologio indietro nello stesso giorno: due scritture identiche di seguito danno una sola riga', () async {
    // Oggi 09:00 scrive A; poi l'orologio torna a 08:00 dello stesso giorno e si scrive di nuovo A uguale.
    await write(5);
    clock = DateTime(2026, 12, 12, 8);
    final second = await write(5);
    expect(second, isNull);
    expect(await count(), 1);
  });

  test('orologio indietro: due scritture identiche di seguito (la seconda con orologio ancora indietro) '
      'danno una sola riga in più', () async {
    for (var i = 0; i < 3; i++) {
      clock = clock.add(const Duration(minutes: 1));
      await write(i);
    }
    clock = DateTime(2020, 1, 1);
    await write(50, item: 'b');
    final again = await write(50, item: 'b');
    expect(again, isNull, reason: 'il doppione di quella appena scritta non va registrato');
    expect(await count(), 4);
  });

  test('orologio indietro ripetuto: le proposte scritte con data passata non si cancellano a vicenda', () async {
    for (var i = 0; i < 20; i++) {
      clock = clock.add(const Duration(minutes: 1));
      await write(i);
    }
    clock = DateTime(2020, 1, 1);
    final first = await write(40);
    clock = DateTime(2020, 1, 1, 0, 1);
    final second = await write(41);
    expect(await repo.getProposal(first!.id), isNotNull,
        reason: 'la proposta appena scritta con data passata non deve sparire alla scrittura successiva');
    expect(await count(), 20);
    // Ordine di scrittura: le due ultime in cima, poi le più recenti rimaste; sono uscite 0 e 1.
    expect([for (final p in await repo.listRecent()) p.weather!.feelsLikeC],
        [41, 40, for (var i = 19; i >= 2; i--) i]);
    expect((await repo.listRecent()).first.id, second!.id);
    expect(await orphanRows(), 0);
  });
}
