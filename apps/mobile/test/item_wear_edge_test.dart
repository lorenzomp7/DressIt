// Scheda del capo: casi limite di «Indossato N volte · ultima volta …» (fixture sintetiche, orologio fisso).
import 'dart:io';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';
import 'memory_wardrobe.dart';

const _usage = ValueKey('utilizzi-capo');

Widget _screen(MemoryWardrobe w, DateTime clock, {String id = '1'}) => WardrobeScope.scope(
      w,
      child: MaterialApp(home: ItemScreen(itemId: id, now: () => clock)),
    );

MemoryWardrobe _wardrobe([Map<String, dynamic> overrides = const {}]) =>
    MemoryWardrobe([Item.fromJson({...itemJson('1', name: 'Maglione blu'), ...overrides})]);

String _usageText(WidgetTester tester) => tester.widget<Text>(find.byKey(_usage)).data!;

void main() {
  final clock = DateTime(2026, 12, 11, 9, 30);

  testWidgets('wearCount 0 con lastWornAt valorizzato (JSON vecchio): «Mai indossato», senza data', (tester) async {
    final w = _wardrobe({'lastWornAt': '2026-12-10'});
    await tester.pumpWidget(_screen(w, clock));
    await tester.pumpAndSettle();
    expect(_usageText(tester), 'Mai indossato');
  });

  testWidgets('giorno futuro nello storico: si mostra la data, mai «oggi» o «ieri»', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-12'};
    await tester.pumpWidget(_screen(w, clock));
    await tester.pumpAndSettle();
    expect(_usageText(tester), 'Indossato 1 volta · ultima volta 12/12/2026');
  });

  testWidgets('capo archiviato con storico: la riga si vede e «Salva modifiche» non la perde', (tester) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final w = _wardrobe({'status': 'archiviato'})..wear['1'] = {'2026-12-11', '2026-12-01'};
    await tester.pumpWidget(_screen(w, clock));
    await tester.pumpAndSettle();
    expect(_usageText(tester), 'Indossato 2 volte · ultima volta oggi');
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.status, itemStatusArchiviato);
    expect(_usageText(tester), 'Indossato 2 volte · ultima volta oggi');
  });

  testWidgets('data dello storico malformata: solo il conteggio, nessun testo strano né errori', (tester) async {
    final w = _wardrobe()..wear['1'] = {'ieri'};
    await tester.pumpWidget(_screen(w, clock));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_usageText(tester), 'Indossato 1 volta');
  });

  testWidgets('1 gennaio: il 31 dicembre è «ieri», il 1 gennaio è «oggi»', (tester) async {
    final newYear = DateTime(2027, 1, 1, 0, 5);
    final w = _wardrobe()..wear['1'] = {'2026-12-31'};
    await tester.pumpWidget(_screen(w, newYear));
    await tester.pumpAndSettle();
    expect(_usageText(tester), 'Indossato 1 volta · ultima volta ieri');

    w.wear['1']!.add('2027-01-01');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_screen(w, newYear));
    await tester.pumpAndSettle();
    expect(_usageText(tester), 'Indossato 2 volte · ultima volta oggi');
  });

  testWidgets('capo inesistente: «Capo non trovato.», nessuna riga di utilizzo', (tester) async {
    await tester.pumpWidget(_screen(_wardrobe(), clock, id: 'non-c-e'));
    await tester.pumpAndSettle();
    expect(find.text('Capo non trovato.'), findsOneWidget);
    expect(find.byKey(_usage), findsNothing);
  });

  testWidgets('eliminare il capo dalla scheda: si torna indietro senza errori e lo storico non resta in vista',
      (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10'};
    await tester.pumpWidget(WardrobeScope.scope(
      w,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => ItemScreen(itemId: '1', now: () => clock)),
            ),
            child: const Text('Apri'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    expect(_usageText(tester), 'Indossato 1 volta · ultima volta ieri');

    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(w.deleted, isEmpty);
    expect(find.byKey(_usage), findsOneWidget);

    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Elimina').last);
    await tester.pumpAndSettle();
    expect(w.deleted, ['1']);
    expect(find.byType(ItemScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('flusso deterministico: «Oggi ho indossato» e scheda con lo stesso orologio fisso', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final w = _wardrobe();
    // Poco prima della mezzanotte: con l'orologio fisso il giorno resta quello, anche se il test girasse a cavallo.
    final lateEvening = DateTime(2026, 12, 11, 23, 59, 58);
    await tester.pumpWidget(WardrobeScope.scope(
      w,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Column(children: [
            TextButton(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => WornTodayScreen(now: () => lateEvening))),
              child: const Text('Segna'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => ItemScreen(itemId: '1', now: () => lateEvening))),
              child: const Text('Apri'),
            ),
          ]),
        ),
      ),
    ));
    await tester.tap(find.text('Segna'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Maglione blu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
    await tester.pumpAndSettle();
    expect(w.wear['1'], {'2026-12-11'});

    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    expect(_usageText(tester), 'Indossato 1 volta · ultima volta oggi');
  });

  group('database vero', () {
    late LocalDatabase database;
    late Directory photos;
    late LocalWardrobeRepository repository;

    setUpAll(sqfliteFfiInit);

    setUp(() async {
      database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
      photos = await Directory.systemTemp.createTemp('armadio_wear_');
      repository = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    });

    tearDown(() async {
      await database.close();
      await photos.delete(recursive: true);
    });

    Item item(String id, [Map<String, dynamic> o = const {}]) => Item.fromJson({...itemJson(id), ...o});

    test('capo archiviato: conteggio e ultimo giorno restano, in getItem e listItems', () async {
      await repository.saveItem(item('a', {'status': 'archiviato'}));
      await repository.markWorn('a', '2026-12-01');
      await repository.markWorn('a', '2026-12-09');
      final one = (await repository.getItem('a'))!;
      expect((one.status, one.wearCount, one.lastWornAt), (itemStatusArchiviato, 2, '2026-12-09'));
      final listed = (await repository.listItems()).single;
      expect((listed.wearCount, listed.lastWornAt), (2, '2026-12-09'));
    });

    test('giorno futuro: conta e diventa l\'ultimo giorno', () async {
      await repository.saveItem(item('a'));
      await repository.markWorn('a', '2026-12-01');
      await repository.markWorn('a', '2099-01-01');
      final got = (await repository.getItem('a'))!;
      expect((got.wearCount, got.lastWornAt), (2, '2099-01-01'));
    });

    test('capo eliminato e ricreato con lo stesso id: ricomincia da zero, nessuna riga orfana', () async {
      await repository.saveItem(item('a'));
      await repository.markWorn('a', '2026-12-01');
      await repository.deleteItem('a');
      expect(await repository.getItem('a'), isNull);
      expect(await (await database.instance).query('wear_history'), isEmpty);

      await repository.saveItem(item('a'));
      final again = (await repository.getItem('a'))!;
      expect(again.wearCount, 0);
      expect(again.lastWornAt, isNull);
    });

    test('cambiare lo stato (lavanderia, archiviato) non tocca il conteggio', () async {
      await repository.saveItem(item('a'));
      await repository.markWorn('a', '2026-12-01');
      for (final status in [itemStatusLavanderia, itemStatusArchiviato, itemStatusDisponibile]) {
        await repository.saveItem(item('a', {'status': status}));
        expect((await repository.getItem('a'))!.wearCount, 1, reason: status);
      }
    });
  });
}
