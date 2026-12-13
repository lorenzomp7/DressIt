// Il riordino dell'armadio: la scheda in home («Inizia», «Non ora») e le schede dei capi
// («Tienilo», «In magazzino», «Dona o vendi»). Armadio e impostazioni in memoria, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/screens/wardrobe_review.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

final _now = DateTime(2026, 12, 13, 10);

Item _old(String id, {String? name, String? lastWornAt = '2026-01-10'}) =>
    Item.fromJson(itemJson(id, name: name ?? 'Capo $id', lastWornAt: lastWornAt));

void _size(WidgetTester tester, {double width = 800, double height = 2400}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _pumpHome(WidgetTester tester, MemoryWardrobe w, MemorySettings settings) async {
  _size(tester, height: 3000);
  await tester.pumpWidget(WardrobeScope.scope(
    w,
    child: ServicesScope(
      services: fakeServices(settings: settings),
      child: MaterialApp(home: Scaffold(body: WardrobeScreen(onAddFirst: () {}, now: () => _now))),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _pumpReview(WidgetTester tester, MemoryWardrobe w, List<Item> items,
    {double width = 800, double height = 2400, double textScale = 1}) async {
  _size(tester, width: width, height: height);
  await tester.pumpWidget(WardrobeScope.scope(
    w,
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
      home: WardrobeReviewScreen(items: items, now: () => _now),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('scheda in home', () {
    testWidgets('compare con i capi non indossati da 90 giorni e il conteggio', (tester) async {
      final w = MemoryWardrobe([_old('1'), _old('2'), _old('3', lastWornAt: '2026-12-01')]);
      await _pumpHome(tester, w, MemorySettings());
      expect(find.text('Riordina l\'armadio'), findsOneWidget);
      expect(find.text('2 capi non li metti da almeno 90 giorni'), findsOneWidget);
      expect(tester.getSize(find.widgetWithText(FilledButton, 'Inizia')).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(find.widgetWithText(TextButton, 'Non ora')).height, greaterThanOrEqualTo(48));
    });

    testWidgets('senza capi da riordinare non compare', (tester) async {
      await _pumpHome(tester, MemoryWardrobe([_old('1', lastWornAt: '2026-12-01')]), MemorySettings());
      expect(find.text('Riordina l\'armadio'), findsNothing);
    });

    testWidgets('prima dei 30 giorni dall\'ultimo riordino non compare', (tester) async {
      await _pumpHome(
          tester, MemoryWardrobe([_old('1')]), MemorySettings({SettingsRepository.wardrobeReviewLastOnKey: '2026-11-20'}));
      expect(find.text('Riordina l\'armadio'), findsNothing);
    });

    testWidgets('dopo 30 giorni dall\'ultimo riordino ricompare', (tester) async {
      await _pumpHome(
          tester, MemoryWardrobe([_old('1')]), MemorySettings({SettingsRepository.wardrobeReviewLastOnKey: '2026-11-13'}));
      expect(find.text('1 capo non lo metti da almeno 90 giorni'), findsOneWidget);
    });

    testWidgets('«Non ora» salva oggi e nasconde la scheda', (tester) async {
      final settings = MemorySettings();
      await _pumpHome(tester, MemoryWardrobe([_old('1')]), settings);
      await tester.tap(find.text('Non ora'));
      await tester.pumpAndSettle();
      expect(settings.store[SettingsRepository.wardrobeReviewLastOnKey], '2026-12-13');
      expect(find.text('Riordina l\'armadio'), findsNothing);
    });

    testWidgets('«Inizia» salva oggi e apre le schede; tornando indietro la scheda non c\'è più', (tester) async {
      final settings = MemorySettings();
      await _pumpHome(tester, MemoryWardrobe([_old('1', name: 'Giacca verde')]), settings);
      await tester.tap(find.text('Inizia'));
      await tester.pumpAndSettle();
      expect(settings.store[SettingsRepository.wardrobeReviewLastOnKey], '2026-12-13');
      expect(find.byType(WardrobeReviewScreen), findsOneWidget);
      expect(find.text('Giacca verde'), findsOneWidget);

      await tester.tap(find.text('Fatto'));
      await tester.pumpAndSettle();
      expect(find.byType(WardrobeReviewScreen), findsNothing);
      expect(find.text('Riordina l\'armadio'), findsNothing);
    });

    testWidgets('se le impostazioni non si leggono la scheda non compare', (tester) async {
      final settings = MemorySettings()..failing = true;
      await _pumpHome(tester, MemoryWardrobe([_old('1')]), settings);
      expect(find.text('Riordina l\'armadio'), findsNothing);
    });

    testWidgets('se non si salva il giorno «Inizia» apre comunque', (tester) async {
      final ok = MemorySettings();
      await _pumpHome(tester, MemoryWardrobe([_old('1')]), ok);
      ok.failing = true;
      await tester.tap(find.text('Inizia'));
      await tester.pumpAndSettle();
      expect(find.byType(WardrobeReviewScreen), findsOneWidget);
    });

    testWidgets('un capo già in magazzino o archiviato non fa comparire la scheda', (tester) async {
      final w = MemoryWardrobe([
        Item.fromJson(itemJson('1', lastWornAt: '2026-01-10', storedUntil: '2026-12-13')),
        Item.fromJson(itemJson('2', lastWornAt: '2026-01-10', status: 'archiviato')),
      ]);
      await _pumpHome(tester, w, MemorySettings());
      expect(find.text('Riordina l\'armadio'), findsNothing);
    });
  });

  group('schede dei capi', () {
    testWidgets('mostra nome, ultimo utilizzo o «Mai indossato» e «Scheda X di N»', (tester) async {
      final w = MemoryWardrobe();
      await _pumpReview(tester, w, [_old('1', name: 'Giacca verde'), _old('2', name: 'Gonna rossa', lastWornAt: null)]);
      expect(find.text('Giacca verde'), findsOneWidget);
      expect(find.text('Ultimo utilizzo: 10/01/2026'), findsOneWidget);
      expect(find.bySemanticsLabel('Scheda 1 di 2'), findsOneWidget);

      await tester.drag(find.byType(PageView), const Offset(-800, 0));
      await tester.pumpAndSettle();
      expect(find.text('Gonna rossa'), findsOneWidget);
      expect(find.text('Mai indossato'), findsOneWidget);
      expect(find.bySemanticsLabel('Scheda 2 di 2'), findsOneWidget);
    });

    testWidgets('«Tienilo» non scrive nulla e passa alla scheda dopo', (tester) async {
      final w = MemoryWardrobe([_old('1', name: 'Giacca verde'), _old('2', name: 'Gonna rossa')]);
      await _pumpReview(tester, w, w.items.values.toList());
      await tester.tap(find.text('Tienilo'));
      await tester.pumpAndSettle();
      expect(w.saveCalls, 0);
      expect(find.text('Gonna rossa'), findsOneWidget);
    });

    testWidgets('«In magazzino» propone 1, 3 e 6 mesi con la data e salva la scelta', (tester) async {
      final w = MemoryWardrobe([_old('1', name: 'Giacca verde'), _old('2', name: 'Gonna rossa')]);
      await _pumpReview(tester, w, w.items.values.toList());
      await tester.tap(find.text('In magazzino'));
      await tester.pumpAndSettle();
      expect(find.text('1 mese'), findsOneWidget);
      expect(find.text('fino al 13/01/2027'), findsOneWidget);
      expect(find.text('3 mesi'), findsOneWidget);
      expect(find.text('fino al 13/03/2027'), findsOneWidget);
      expect(find.text('6 mesi'), findsOneWidget);
      expect(find.text('fino al 13/06/2027'), findsOneWidget);

      await tester.tap(find.text('3 mesi'));
      await tester.pumpAndSettle();
      expect(w.items['1']!.storedUntil, '2027-03-13');
      expect(w.items['1']!.status, itemStatusDisponibile);
      expect(find.text('Gonna rossa'), findsOneWidget);
    });

    testWidgets('chiudere il foglio senza scegliere non salva', (tester) async {
      final w = MemoryWardrobe([_old('1')]);
      await _pumpReview(tester, w, w.items.values.toList());
      await tester.tap(find.text('In magazzino'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(w.saveCalls, 0);
    });

    testWidgets('«Dona o vendi» chiede conferma e archivia; «Annulla» non fa nulla', (tester) async {
      final w = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Giacca verde', lastWornAt: '2026-01-10', storedUntil: '2026-12-01'))]);
      await _pumpReview(tester, w, w.items.values.toList());
      await tester.tap(find.widgetWithText(OutlinedButton, 'Dona o vendi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(w.saveCalls, 0);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Dona o vendi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archivia'));
      await tester.pumpAndSettle();
      expect(w.items['1']!.status, itemStatusArchiviato);
      expect(w.items['1']!.storedUntil, isNull);
      expect(find.text('Archiviato'), findsOneWidget);
    });

    testWidgets('se il salvataggio fallisce compare «Non riuscito. Riprova.» e la scheda resta', (tester) async {
      final w = MemoryWardrobe([_old('1', name: 'Giacca verde'), _old('2', name: 'Gonna rossa')]);
      await _pumpReview(tester, w, w.items.values.toList());
      w.failSave = true;
      await tester.tap(find.text('In magazzino'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 mese'));
      await tester.pumpAndSettle();
      expect(find.text('Non riuscito. Riprova.'), findsOneWidget);
      expect(find.text('Giacca verde'), findsOneWidget);
      expect(w.items['1']!.storedUntil, isNull);

      // Riprovando funziona.
      w.failSave = false;
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(find.text('In magazzino'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 mese'));
      await tester.pumpAndSettle();
      expect(w.items['1']!.storedUntil, '2027-01-13');
    });

    testWidgets('nessun overflow con schermo stretto e testo grande; i pulsanti sono alti almeno 48', (tester) async {
      final w = MemoryWardrobe([_old('1', name: 'Una giacca invernale con un nome molto molto lungo da leggere')]);
      await _pumpReview(tester, w, w.items.values.toList(), width: 320, height: 568, textScale: 2);
      expect(tester.takeException(), isNull);
      for (final label in ['Tienilo', 'In magazzino', 'Dona o vendi']) {
        final button =
            find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
        await tester.ensureVisible(button);
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48), reason: label);
      }
      await tester.ensureVisible(find.text('Fatto'));
      expect(tester.takeException(), isNull);
    });
  });
}
