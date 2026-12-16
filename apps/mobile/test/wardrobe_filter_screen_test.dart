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

Future<void> openFilters(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Filtri'));
  await tester.pumpAndSettle();
}

Future<void> closeSheet(WidgetTester tester) async {
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('ricerca per nome e pulsante cancella', (tester) async {
    await open(tester, wardrobe());
    expect(find.byTooltip('Cancella ricerca'), findsNothing);

    await tester.enterText(find.byType(TextField), 'SNEA');
    await tester.pumpAndSettle();
    expect(find.text('Sneaker'), findsOneWidget);
    expect(find.text('Maglione blu'), findsNothing);
    expect(find.text('Tutti (3)'), findsOneWidget);

    await tester.tap(find.byTooltip('Cancella ricerca'));
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsOneWidget);
    expect(find.byTooltip('Cancella ricerca'), findsNothing);
  });

  testWidgets('«Costo per utilizzo» riordina la griglia e non conta nel badge né in Azzera', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // MemoryWardrobe elenca per primo l'ultimo aggiunto: ordine iniziale Economico, Senza prezzo, Costoso.
    final w = MemoryWardrobe([
      Item.fromJson(itemJson('3', name: 'Costoso', priceCents: 9000)),
      Item.fromJson(itemJson('1', name: 'Senza prezzo')),
      Item.fromJson(itemJson('2', name: 'Economico', priceCents: 1000)),
    ])
      ..wear['2'] = {'2026-12-01'}
      ..wear['3'] = {'2026-12-01'};
    await open(tester, w);
    List<String> order() {
      final names = ['Senza prezzo', 'Economico', 'Costoso'];
      double x(String n) => tester.getTopLeft(find.text(n)).dx;
      names.sort((a, b) => x(a).compareTo(x(b)));
      return names;
    }

    expect(order(), ['Economico', 'Senza prezzo', 'Costoso']);

    await openFilters(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Costo per utilizzo'));
    await tester.pumpAndSettle();
    await closeSheet(tester);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsNothing);
    expect(order(), ['Costoso', 'Economico', 'Senza prezzo']);

    // «Azzera» non tocca l'ordinamento.
    await openFilters(tester);
    await tester.tap(find.text('Azzera'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Costo per utilizzo')).selected, isTrue);
  });

  testWidgets('armadio vuoto: niente ricerca né filtri', (tester) async {
    await open(tester, MemoryWardrobe());
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Filtri'), findsNothing);
  });

  testWidgets('nessun risultato: messaggio e «Azzera filtri» tiene la categoria', (tester) async {
    await open(tester, wardrobe());
    await tester.tap(find.text('Sopra'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nessun capo corrisponde alla ricerca o ai filtri'), findsOneWidget);

    await tester.tap(find.text('Azzera filtri'));
    await tester.pumpAndSettle();
    expect(find.text('Nessun capo corrisponde alla ricerca o ai filtri'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsNothing);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Sopra')).selected, isTrue);
  });

  testWidgets('stato dal pannello: badge 1 e Azzera', (tester) async {
    // Il pannello filtri ora è più lungo: schermo alto perché tutti i controlli siano visibili senza scorrere.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, wardrobe());
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsNothing);

    await openFilters(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'In lavanderia'));
    await tester.pumpAndSettle();
    expect(find.text('Jeans'), findsOneWidget);
    expect(find.text('Maglione blu'), findsNothing);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);

    await tester.tap(find.text('Azzera'));
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsNothing);
  });

  testWidgets('stagione e calore dal pannello', (tester) async {
    // Il pannello filtri ora è più lungo: schermo alto perché tutti i controlli siano visibili senza scorrere.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, wardrobe());
    await openFilters(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Estate'));
    await tester.pumpAndSettle();
    expect(find.text('Sneaker'), findsOneWidget);
    expect(find.text('Maglione blu'), findsNothing);
    expect(find.text('Calore: da 1 a 5'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Estate'));
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsOneWidget);

    // Calore: sposta il massimo a 2 trascinando verso sinistra.
    final slider = find.byType(RangeSlider);
    final box = tester.getRect(slider);
    await tester.dragFrom(Offset(box.right - 24, box.center.dy), Offset(-box.width * 0.6, 0));
    await tester.pumpAndSettle();
    final values = tester.widget<RangeSlider>(slider).values;
    expect(values.end, lessThan(5));
    expect(find.text('Calore: da 1 a ${values.end.round()}'), findsOneWidget);
    expect(find.text('Maglione blu'), findsNothing);
    expect(find.text('Sneaker'), findsOneWidget);
  });

  testWidgets('la ricerca e i filtri sopravvivono al ritorno dalla scheda', (tester) async {
    await open(tester, wardrobe());
    await tester.enterText(find.byType(TextField), 'maglione');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'maglione');
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsNothing);
  });

  testWidgets('in Archiviati i chip di stato non ci sono', (tester) async {
    await open(tester, wardrobe());
    await openFilters(tester);
    expect(find.widgetWithText(FilterChip, 'Prestato'), findsOneWidget);
    await closeSheet(tester);

    await tester.tap(find.text('Archiviati (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Felpa vecchia'), findsOneWidget);
    await openFilters(tester);
    expect(find.widgetWithText(FilterChip, 'Prestato'), findsNothing);
    expect(find.widgetWithText(FilterChip, 'Estate'), findsOneWidget);
  });

  testWidgets('tooltip del pulsante filtri e della ricerca', (tester) async {
    await open(tester, wardrobe());
    expect(find.byTooltip('Filtri'), findsOneWidget);
    expect(find.text('Cerca per nome'), findsOneWidget);
  });

  testWidgets('320 px con testo al 200%: nessun overflow, anche nel pannello', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await open(tester, wardrobe());
    expect(tester.takeException(), isNull);
    await openFilters(tester);
    expect(find.text('Calore: da 1 a 5'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(FilterChip, 'In lavanderia'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
