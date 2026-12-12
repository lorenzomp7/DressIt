// Casi limite delle ultime proposte: stesso istante, orologio indietro, doppioni non consecutivi, scritture in
// parallelo, doppio tap. Database SQLite vero in memoria e schermate con armadio in memoria. Dati sintetici.
import 'dart:async';
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/recent_proposals.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_proposals_repository.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter/material.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';
import 'recent_proposals_screen_test.dart' show Setup, button, openFirstProposal, pumpLooks;

Item garment(String id, String name) => Item.fromJson({...itemJson(id), 'name': name});

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('proposte_edge_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    await wardrobe.saveItem(garment('a', 'Maglia A'));
    await wardrobe.saveItem(garment('b', 'Jeans B'));
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<int> count(String table) async => (await (await database.instance).query(table)).length;

  WearWeather w(int feels) => WearWeather(feelsLikeC: feels, minC: 0, maxC: 30, rain: false);

  test('stesso istante (created_at uguale) per tutte: l\'ordine è quello di scrittura e la 21esima toglie la prima',
      () async {
    final frozen = DateTime(2026, 12, 12, 9);
    final repo = LocalProposalsRepository(database, now: () => frozen);
    for (var i = 0; i < 21; i++) {
      await repo.recordProposal(itemIds: ['a'], weatherKind: ProposalWeatherKind.reale, weather: w(i));
    }
    final list = await repo.listRecent();
    expect([for (final p in list) p.weather!.feelsLikeC], [for (var i = 20; i >= 1; i--) i]);
    expect(await count('stylist_proposals'), 20);
  });

  test('A, B, A: il doppione non consecutivo si registra (si confronta solo con la più recente)', () async {
    var clock = DateTime(2026, 12, 12, 9);
    final repo = LocalProposalsRepository(database, now: () => clock = clock.add(const Duration(seconds: 1)));
    await repo.recordProposal(itemIds: ['a'], weatherKind: ProposalWeatherKind.nessuno);
    await repo.recordProposal(itemIds: ['b'], weatherKind: ProposalWeatherKind.nessuno);
    final third = await repo.recordProposal(itemIds: ['a'], weatherKind: ProposalWeatherKind.nessuno);
    expect(third, isNotNull);
    expect(await count('stylist_proposals'), 3);
  });

  test('due scritture identiche in parallelo: una sola proposta', () async {
    var clock = DateTime(2026, 12, 12, 9);
    final repo = LocalProposalsRepository(database, now: () => clock = clock.add(const Duration(seconds: 1)));
    final results = await Future.wait([
      repo.recordProposal(itemIds: ['a', 'b'], weatherKind: ProposalWeatherKind.nessuno),
      repo.recordProposal(itemIds: ['a', 'b'], weatherKind: ProposalWeatherKind.nessuno),
    ]);
    expect(results.where((r) => r != null).length, 1);
    expect(await count('stylist_proposals'), 1);
    expect(await count('stylist_proposal_items'), 2);
  });

  test('una proposta con meteo ma senza numeri (weather null) con tipo reale: si legge come «Meteo non salvato»',
      () async {
    final repo = LocalProposalsRepository(database, now: () => DateTime(2026, 12, 12, 9));
    await repo.recordProposal(itemIds: ['a'], weatherKind: ProposalWeatherKind.reale);
    final p = (await repo.listRecent()).single;
    expect(p.weather, isNull);
    expect(proposalWeatherText(p), 'Meteo non salvato');
  });

  test('un capo cancellato per sempre e poi un nuovo capo con lo stesso id: la proposta lo vede come valido',
      () async {
    final repo = LocalProposalsRepository(database, now: () => DateTime(2026, 12, 12, 9));
    await repo.recordProposal(itemIds: ['a'], weatherKind: ProposalWeatherKind.nessuno);
    await wardrobe.deleteItem('a');
    expect((await repo.listRecent()).single.items.single.deleted, isTrue);
    // Gli id sono UUID: il caso si ha solo se l'id viene riusato (per esempio da un ripristino). Il nome mostrato
    // è quello nuovo, il collegamento resta per id.
    await wardrobe.saveItem(garment('a', 'Altra maglia'));
    final item = (await repo.listRecent()).single.items.single;
    expect(item.deleted, isFalse);
    expect(item.name, 'Altra maglia');
  });

  test('orologio indietro: la nuova proposta si salva, resta al massimo 20 e sparisce la più vecchia delle altre',
      () async {
    var clock = DateTime(2026, 12, 12, 9);
    final repo = LocalProposalsRepository(database, now: () => clock = clock.add(const Duration(seconds: 1)));
    for (var i = 0; i < 20; i++) {
      await repo.recordProposal(itemIds: ['a'], weatherKind: ProposalWeatherKind.reale, weather: w(i));
    }
    clock = DateTime(2026, 1, 1); // l'utente ha spostato la data del telefono indietro
    final written = await repo.recordProposal(itemIds: ['b'], weatherKind: ProposalWeatherKind.nessuno);
    expect(written, isNotNull);
    expect(await count('stylist_proposals'), 20);
    final all = await repo.listRecent();
    expect(all.length, 20);
    expect(all.any((p) => p.id == written!.id), isTrue);
    expect(await repo.getProposal(written!.id), isNotNull);
    // La più vecchia delle altre (la prima, meteo 0) è uscita; la seconda c'è ancora.
    final weathers = [for (final p in all) p.weather?.feelsLikeC];
    expect(weathers.contains(w(0).feelsLikeC), isFalse);
    expect(weathers.contains(w(1).feelsLikeC), isTrue);
  });

  testWidgets('doppio tap veloce su «L\'ho indossata oggi»: una sola scrittura', (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a', 'b']);
    await pumpLooks(tester, s);
    await openFirstProposal(tester);

    // La lettura dell'armadio resta in attesa (come un database lento): il secondo tap arriva con la prima
    // scrittura ancora in corso.
    final gate = Completer<void>();
    s.wardrobe.listGate = gate;
    final finder = find.text('L\'ho indossata oggi');
    await tester.tap(finder);
    await tester.pump();
    await tester.tap(finder, warnIfMissed: false);
    await tester.pump();
    gate.complete();
    s.wardrobe.listGate = null;
    await tester.pumpAndSettle();

    expect(s.wardrobe.setWornOnCalls.length, 1);
  });

  testWidgets('doppio tap veloce su «Salva come look»: un solo look', (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a', 'b']);
    await pumpLooks(tester, s);
    await openFirstProposal(tester);

    final finder = find.text('Salva come look');
    await tester.tap(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();

    expect(s.looks.all.length, 1);
    expect(button(tester, 'Look salvato').onPressed, isNull);
  });

  testWidgets('capo eliminato e poi ripristinato: tornando dalla proposta la scheda Look non segnala più problemi',
      (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a', 'b']);
    final removed = s.wardrobe.items['a']!;
    await s.wardrobe.removeItem('a');
    await pumpLooks(tester, s);
    expect(find.text('Contiene capi eliminati o non disponibili'), findsOneWidget);
    s.wardrobe.items['a'] = removed;
    await openFirstProposal(tester);
    expect(button(tester, 'L\'ho indossata oggi').onPressed, isNotNull);
    expect(find.textContaining('Non si può segnare'), findsNothing);
  });

  testWidgets('schermo stretto (320 px) e testo grande: la proposta con un capo eliminato non va in overflow',
      (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a', 'b']);
    await s.wardrobe.removeItem('a');
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpLooks(tester, s);
    tester.view.physicalSize = const Size(960, 9000);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Contiene capi eliminati o non disponibili'), findsOneWidget);
    await openFirstProposal(tester);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Capo eliminato: Maglia A'), findsWidgets);
  });
}
