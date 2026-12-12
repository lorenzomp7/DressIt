// Le ultime proposte dello stylist su un database SQLite vero (sqflite_common_ffi, in memoria). Dati sintetici.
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

Item garment(String id, String name) => Item.fromJson({...itemJson(id), 'name': name});

const cold = WearWeather(feelsLikeC: 6, minC: 3, maxC: 9, rain: false);

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;
  late LocalProposalsRepository proposals;
  late DateTime clock;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    clock = DateTime(2026, 12, 12, 9);
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('proposte_test_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    // Ogni lettura dell'orologio avanza di un secondo: l'ordine per data è sempre deciso.
    proposals = LocalProposalsRepository(database, now: () => clock = clock.add(const Duration(seconds: 1)));
    await wardrobe.saveItem(garment('a', 'Maglia A'));
    await wardrobe.saveItem(garment('b', 'Jeans B'));
    await wardrobe.saveItem(garment('c', 'Scarpe C'));
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<int> count(String table) async => (await (await database.instance).query(table)).length;

  test('registra la proposta: capi in ordine, nomi, giorno e meteo reale', () async {
    final written = await proposals.recordProposal(
        itemIds: ['c', 'a', 'b'], weatherKind: ProposalWeatherKind.reale, weather: cold);

    expect(written, isNotNull);
    final list = await proposals.listRecent();
    expect(list.length, 1);
    final p = list.single;
    expect(p.proposedOn, '2026-12-12');
    expect(p.weatherKind, ProposalWeatherKind.reale);
    expect(p.weather, cold);
    expect([for (final i in p.items) (i.itemId, i.name)], [('c', 'Scarpe C'), ('a', 'Maglia A'), ('b', 'Jeans B')]);
    expect((await proposals.getProposal(p.id))!.items.length, 3);
    expect(await proposals.getProposal('non-esiste'), isNull);
  });

  test('meteo nessuno: niente numeri, anche se passati; meteo manuale: numeri salvati', () async {
    await proposals.recordProposal(itemIds: ['a'], weatherKind: ProposalWeatherKind.nessuno, weather: cold);
    await proposals.recordProposal(itemIds: ['b'], weatherKind: ProposalWeatherKind.manuale, weather: cold);
    final list = await proposals.listRecent();
    expect(list[0].weatherKind, ProposalWeatherKind.manuale);
    expect(list[0].weather, cold);
    expect(list[1].weatherKind, ProposalWeatherKind.nessuno);
    expect(list[1].weather, isNull);
  });

  test('vuota o con capi ripetuti: rifiutata, niente scritto', () async {
    await expectLater(proposals.recordProposal(itemIds: [], weatherKind: ProposalWeatherKind.nessuno),
        throwsA(isA<ProposalException>()));
    await expectLater(proposals.recordProposal(itemIds: ['a', 'a'], weatherKind: ProposalWeatherKind.nessuno),
        throwsA(isA<ProposalException>()));
    expect(await count('stylist_proposals'), 0);
    expect(await count('stylist_proposal_items'), 0);
  });

  test('i capi inesistenti si saltano; se non ne resta nessuno non scrive', () async {
    await proposals.recordProposal(itemIds: ['a', 'fantasma', 'b'], weatherKind: ProposalWeatherKind.nessuno);
    expect([for (final i in (await proposals.listRecent()).single.items) i.itemId], ['a', 'b']);

    final none = await proposals.recordProposal(itemIds: ['fantasma'], weatherKind: ProposalWeatherKind.nessuno);
    expect(none, isNull);
    expect(await count('stylist_proposals'), 1);
  });

  test('stessa proposta dello stesso giorno, con gli stessi capi nello stesso ordine e lo stesso meteo: una volta sola', () async {
    await proposals.recordProposal(itemIds: ['a', 'b'], weatherKind: ProposalWeatherKind.reale, weather: cold);
    final again = await proposals.recordProposal(itemIds: ['a', 'b'], weatherKind: ProposalWeatherKind.reale, weather: cold);
    expect(again, isNull);
    expect(await count('stylist_proposals'), 1);

    // Un ordine, un meteo o un tipo di meteo diversi sono proposte diverse.
    await proposals.recordProposal(itemIds: ['b', 'a'], weatherKind: ProposalWeatherKind.reale, weather: cold);
    await proposals.recordProposal(
        itemIds: ['b', 'a'],
        weatherKind: ProposalWeatherKind.reale,
        weather: const WearWeather(feelsLikeC: 7, minC: 3, maxC: 9, rain: false));
    await proposals.recordProposal(itemIds: ['b', 'a'], weatherKind: ProposalWeatherKind.nessuno);
    expect(await count('stylist_proposals'), 4);
  });

  test('lo stesso insieme in un altro giorno si registra di nuovo', () async {
    await proposals.recordProposal(itemIds: ['a'], weatherKind: ProposalWeatherKind.nessuno);
    clock = DateTime(2026, 12, 13, 9);
    final next = await proposals.recordProposal(itemIds: ['a'], weatherKind: ProposalWeatherKind.nessuno);
    expect(next, isNotNull);
    expect([for (final p in await proposals.listRecent()) p.proposedOn], ['2026-12-13', '2026-12-12']);
  });

  test('la 21esima elimina la più vecchia, con i suoi capi, e l\'ordine è dal più recente', () async {
    // Venti proposte diverse (il meteo cambia di un grado ogni volta), poi la ventunesima.
    for (var i = 0; i < 21; i++) {
      await proposals.recordProposal(
          itemIds: i == 0 ? ['a', 'b', 'c'] : ['a'],
          weatherKind: ProposalWeatherKind.reale,
          weather: WearWeather(feelsLikeC: i, minC: 0, maxC: 30, rain: false));
    }
    final list = await proposals.listRecent();
    expect(list.length, LocalProposalsRepository.maxRecentProposals);
    expect([for (final p in list) p.weather!.feelsLikeC], [for (var i = 20; i >= 1; i--) i]);
    expect(await count('stylist_proposals'), 20);
    // La proposta 0 aveva 3 capi, le altre 1: restano 20 righe di capi, la cascata ha tolto le 3 della prima.
    expect(await count('stylist_proposal_items'), 20);
  });

  test('un capo eliminato resta con il nome e itemId null; con removeItem e restoreItem la proposta torna valida', () async {
    await proposals.recordProposal(itemIds: ['a', 'b'], weatherKind: ProposalWeatherKind.nessuno);
    final deleted = await wardrobe.removeItem('a');
    expect(deleted, isNotNull);

    var p = (await proposals.listRecent()).single;
    expect([for (final i in p.items) (i.itemId, i.name)], [(null, 'Maglia A'), ('b', 'Jeans B')]);
    expect(p.items.first.deleted, isTrue);
    expect(hasDeletedItems(p), isTrue);

    await wardrobe.restoreItem(deleted!);
    p = (await proposals.listRecent()).single;
    expect([for (final i in p.items) (i.itemId, i.name)], [('a', 'Maglia A'), ('b', 'Jeans B')]);
    expect(hasDeletedItems(p), isFalse);
  });

  test('un capo cancellato per sempre non fa sparire la proposta', () async {
    await proposals.recordProposal(itemIds: ['a', 'b'], weatherKind: ProposalWeatherKind.nessuno);
    await wardrobe.deleteItem('a');
    final p = (await proposals.listRecent()).single;
    expect(p.items.first.itemId, isNull);
    expect(p.items.first.name, 'Maglia A');
  });

  test('un capo rinominato mostra il nome attuale', () async {
    await proposals.recordProposal(itemIds: ['a'], weatherKind: ProposalWeatherKind.nessuno);
    await wardrobe.saveItem(garment('a', 'Maglia nuova'));
    expect((await proposals.listRecent()).single.items.single.name, 'Maglia nuova');
  });
}
