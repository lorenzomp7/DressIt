import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

MemoryWardrobe wardrobe() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker', seasons: ['summer'], warmth: 1)),
      Item.fromJson(itemJson('3', name: 'Felpa vecchia', status: 'archiviato')),
      Item.fromJson(itemJson('4', category: 'bottom', name: 'Jeans', status: 'lavanderia', warmth: 3)),
    ]);

Future<void> open(WidgetTester tester, MemoryWardrobe w) async {
  await tester.pumpWidget(DressItApp(wardrobe: w, services: fakeServices()));
  await tester.pumpAndSettle();
}

/// Lascia l'armadio e ci torna: HomeShell chiama reload().
Future<void> leaveAndReturn(WidgetTester tester) async {
  final bar = find.byType(NavigationBar);
  await tester.tap(find.descendant(of: bar, matching: find.text('Look')));
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: bar, matching: find.text('Armadio')));
  await tester.pumpAndSettle();
}

bool selected(WidgetTester tester, String label) =>
    tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label)).selected;

void main() {
  testWidgets('reload() dal cambio scheda: ricerca, categoria e filtri del pannello restano', (tester) async {
    final w = wardrobe();
    await open(tester, w);
    await tester.tap(find.text('Sopra'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'maglione');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filtri'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Inverno'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Un nuovo capo che soddisfa tutto: dopo il reload compare, e i filtri sono ancora lì.
    w.items['9'] = Item.fromJson(itemJson('9', name: 'Maglione verde'));
    await leaveAndReturn(tester);

    expect(find.text('Maglione verde'), findsOneWidget);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'maglione');
    expect(selected(tester, 'Sopra'), isTrue);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);
  });

  testWidgets('la categoria selezionata sparisce dopo il reload: si torna a Tutti', (tester) async {
    final w = wardrobe();
    await open(tester, w);
    await tester.tap(find.text('Scarpe'));
    await tester.pumpAndSettle();
    expect(selected(tester, 'Scarpe'), isTrue);

    w.items.remove('2');
    await leaveAndReturn(tester);

    expect(find.widgetWithText(ChoiceChip, 'Scarpe'), findsNothing);
    expect(selected(tester, 'Tutti (2)'), isTrue);
    expect(find.text('Maglione blu'), findsOneWidget);
  });

  testWidgets('Archiviati sparisce dopo il reload: si torna a Tutti', (tester) async {
    final w = wardrobe();
    await open(tester, w);
    await tester.tap(find.text('Archiviati (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Felpa vecchia'), findsOneWidget);

    w.items.remove('3');
    await leaveAndReturn(tester);

    expect(find.textContaining('Archiviati'), findsNothing);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(selected(tester, 'Tutti (3)'), isTrue);
  });

  testWidgets('categoria selezionata che resta: non viene resettata dal reload', (tester) async {
    final w = wardrobe();
    await open(tester, w);
    await tester.tap(find.text('Sotto'));
    await tester.pumpAndSettle();
    await leaveAndReturn(tester);
    expect(selected(tester, 'Sotto'), isTrue);
    expect(find.text('Jeans'), findsOneWidget);
    expect(find.text('Maglione blu'), findsNothing);
  });

  testWidgets('ricerca con accento e spazi doppi dalla schermata', (tester) async {
    final w = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Gonna  Plissé')),
      Item.fromJson(itemJson('2', name: 'Camicia')),
    ]);
    await open(tester, w);
    await tester.enterText(find.byType(TextField), '  GONNA plisse ');
    await tester.pumpAndSettle();
    expect(find.text('Gonna  Plissé'), findsOneWidget);
    expect(find.text('Camicia'), findsNothing);
  });

  testWidgets('ricerca: l\'a capo digitato diventa uno spazio e la tastiera è di testo', (tester) async {
    await open(tester, wardrobe());
    expect(tester.widget<TextField>(find.byType(TextField)).keyboardType, TextInputType.text);
    await tester.enterText(find.byType(TextField), 'jeans\n');
    await tester.pumpAndSettle();
    final text = tester.widget<TextField>(find.byType(TextField)).controller!.text;
    expect(text.contains('\n'), isFalse);
    expect(text, 'jeans ');
    expect(find.text('Jeans'), findsOneWidget);
  });

  testWidgets('calore: il massimo scende e il minimo sale, la lista segue i valori esatti', (tester) async {
    // Il pannello filtri ora è più lungo: schermo alto perché tutti i controlli siano visibili senza scorrere.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, wardrobe());
    await tester.tap(find.byTooltip('Filtri'));
    await tester.pumpAndSettle();
    final slider = find.byType(RangeSlider);
    final box = tester.getRect(slider);

    // Massimo: da 5 verso sinistra. Visibili solo i capi con calore <= massimo scelto.
    await tester.dragFrom(Offset(box.right - 24, box.center.dy), Offset(-box.width * 0.6, 0));
    await tester.pumpAndSettle();
    var v = tester.widget<RangeSlider>(slider).values;
    expect(v.start, 1);
    expect(v.end, lessThan(5));
    expect(v.end, greaterThanOrEqualTo(1));
    expect(v.end, v.end.roundToDouble());
    final max = v.end.round();
    expect(find.text('Calore: da 1 a $max'), findsOneWidget);
    // calore: Maglione 4, Jeans 3, Sneaker 1.
    expect(find.text('Maglione blu'), max >= 4 ? findsOneWidget : findsNothing);
    expect(find.text('Jeans'), max >= 3 ? findsOneWidget : findsNothing);
    expect(find.text('Sneaker'), findsOneWidget);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);

    // Minimo: da 1 verso destra, ma senza superare il massimo. Sneaker (calore 1) sparisce.
    await tester.dragFrom(Offset(box.left + 24, box.center.dy), Offset(box.width * 0.2, 0));
    await tester.pumpAndSettle();
    v = tester.widget<RangeSlider>(slider).values;
    expect(v.start, greaterThan(1));
    expect(v.start, lessThanOrEqualTo(v.end));
    expect(find.text('Calore: da ${v.start.round()} a ${v.end.round()}'), findsOneWidget);
    expect(find.text('Sneaker'), findsNothing);

    // «Azzera» riporta tutto a 1-5 e toglie il badge.
    await tester.tap(find.text('Azzera'));
    await tester.pumpAndSettle();
    expect(find.text('Calore: da 1 a 5'), findsOneWidget);
    expect(find.text('Sneaker'), findsOneWidget);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsNothing);
  });

  testWidgets('stato attivo + passaggio ad Archiviati: gli archiviati si vedono comunque', (tester) async {
    await open(tester, wardrobe());
    await tester.tap(find.byTooltip('Filtri'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'In lavanderia'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Archiviati (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Felpa vecchia'), findsOneWidget);
    expect(find.text('Nessun capo corrisponde alla ricerca o ai filtri'), findsNothing);
    // Lo stato è ignorato in Archiviati: nessun badge visibile.
    expect(find.descendant(of: find.byType(Badge), matching: find.byType(Text)), findsNothing);
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
  });

  testWidgets('soli capi archiviati e nessun filtro: niente messaggio «Nessun capo corrisponde»', (tester) async {
    await open(
        tester,
        MemoryWardrobe([
          Item.fromJson(itemJson('1', name: 'Felpa vecchia', status: 'archiviato')),
        ]));
    expect(find.text('Nessun capo corrisponde alla ricerca o ai filtri'), findsNothing);
    expect(find.text('Azzera filtri'), findsNothing);
  });

  testWidgets('Azzera filtri: azzera anche stato e stagione e riporta il badge a zero', (tester) async {
    await open(tester, wardrobe());
    await tester.tap(find.byTooltip('Filtri'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'In lavanderia'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Estate'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    // Lavanderia (Jeans, stagione invernale) + estate: nessun capo.
    expect(find.text('Nessun capo corrisponde alla ricerca o ai filtri'), findsOneWidget);

    await tester.tap(find.text('Azzera filtri'));
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsOneWidget);
    expect(find.text('Jeans'), findsOneWidget);
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    expect(find.descendant(of: find.byType(Badge), matching: find.byType(Text)), findsNothing);
  });

  testWidgets('320 px, testo 200%, ricerca lunga e nessun risultato: nessun overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await open(tester, wardrobe());
    await tester.enterText(find.byType(TextField), 'una ricerca molto lunga che non trova nulla di nulla');
    await tester.pumpAndSettle();
    expect(find.text('Nessun capo corrisponde alla ricerca o ai filtri'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Cancella ricerca'), findsOneWidget);
    expect(find.byTooltip('Filtri'), findsOneWidget);
    // A 320 px con testo al 200% il pulsante sta sotto la piega: va raggiunto scorrendo.
    await tester.ensureVisible(find.text('Azzera filtri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Azzera filtri'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Nessun capo corrisponde alla ricerca o ai filtri'), findsNothing);
  });
}
