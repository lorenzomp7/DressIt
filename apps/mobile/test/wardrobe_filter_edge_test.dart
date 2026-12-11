import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/wardrobe_filter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

const noMatch = 'Nessun capo corrisponde alla ricerca o ai filtri';

MemoryWardrobe wardrobe() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker', seasons: ['summer'], warmth: 1)),
      Item.fromJson(itemJson('3', name: 'Felpa vecchia', status: 'archiviato')),
      Item.fromJson(itemJson('4', category: 'bottom', name: 'Jeans', status: 'lavanderia', warmth: 3)),
    ]);

MemoryWardrobe onlyArchived() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Felpa vecchia', status: 'archiviato')),
    ]);

Future<void> open(WidgetTester tester, MemoryWardrobe w) async {
  await tester.pumpWidget(DressItApp(wardrobe: w, services: fakeServices()));
  await tester.pumpAndSettle();
}

Future<void> toggleChip(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Filtri'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilterChip, label));
  await tester.pumpAndSettle();
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
}

bool badgeVisible(WidgetTester tester) => tester.widget<Badge>(find.byType(Badge)).isLabelVisible;

void main() {
  test('modello: soli spazi non filtrano; stato in Archiviati non conta', () {
    expect(const WardrobeFilter(query: '   ').activeCount, 0);
    expect(normalizeSearch('   \t '), '');
    expect(const WardrobeFilter(category: wardrobeFilterArchived, statuses: {'prestato', 'lavanderia'}).activeCount, 0);
    expect(const WardrobeFilter(category: 'top', statuses: {'prestato'}).activeCount, 1);
  });

  testWidgets('solo archiviati e ricerca di soli spazi: nessun messaggio', (tester) async {
    await open(tester, onlyArchived());
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pumpAndSettle();
    expect(find.text(noMatch), findsNothing);
    expect(find.text('Azzera filtri'), findsNothing);
  });

  testWidgets('ricerca di soli spazi con capi: la lista resta intera e nessun messaggio', (tester) async {
    await open(tester, wardrobe());
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsOneWidget);
    expect(find.text('Jeans'), findsOneWidget);
    expect(find.text(noMatch), findsNothing);
  });

  testWidgets('ricerca senza risultati con spazi attorno: messaggio e Azzera filtri', (tester) async {
    await open(tester, wardrobe());
    await tester.enterText(find.byType(TextField), '  zzz  ');
    await tester.pumpAndSettle();
    expect(find.text(noMatch), findsOneWidget);
    await tester.tap(find.text('Azzera filtri'));
    await tester.pumpAndSettle();
    expect(find.text(noMatch), findsNothing);
    expect(find.text('Maglione blu'), findsOneWidget);
  });

  testWidgets('filtro attivo + lista vuota (solo archiviati): messaggio, poi Azzera lo toglie', (tester) async {
    await open(tester, onlyArchived());
    expect(find.text(noMatch), findsNothing);
    await toggleChip(tester, 'Prestato');
    expect(badgeVisible(tester), isTrue);
    expect(find.text(noMatch), findsOneWidget);

    await tester.tap(find.text('Azzera filtri'));
    await tester.pumpAndSettle();
    expect(find.text(noMatch), findsNothing);
    expect(badgeVisible(tester), isFalse);
  });

  testWidgets('filtro stagione in Archiviati che esclude il capo: messaggio e badge 1', (tester) async {
    await open(tester, wardrobe());
    await tester.tap(find.text('Archiviati (1)'));
    await tester.pumpAndSettle();
    await toggleChip(tester, 'Estate');
    expect(find.text('Felpa vecchia'), findsNothing);
    expect(find.text(noMatch), findsOneWidget);
    expect(badgeVisible(tester), isTrue);
  });

  testWidgets('stato selezionato, Archiviati (badge 0, nessun messaggio), ritorno a Tutti: badge 1', (tester) async {
    await open(tester, wardrobe());
    await toggleChip(tester, 'In lavanderia');
    expect(badgeVisible(tester), isTrue);
    expect(find.text('Maglione blu'), findsNothing);

    await tester.tap(find.text('Archiviati (1)'));
    await tester.pumpAndSettle();
    expect(badgeVisible(tester), isFalse);
    expect(find.text('Felpa vecchia'), findsOneWidget);
    expect(find.text(noMatch), findsNothing);

    await tester.tap(find.text('Tutti (3)'));
    await tester.pumpAndSettle();
    expect(badgeVisible(tester), isTrue);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);
    expect(find.text('Jeans'), findsOneWidget);
    expect(find.text('Maglione blu'), findsNothing);
  });

  testWidgets('a capo incollato nella ricerca diventa spazio e non crea risultati vuoti', (tester) async {
    await open(tester, wardrobe());
    await tester.enterText(find.byType(TextField), 'maglione\nblu');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'maglione blu');
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text(noMatch), findsNothing);
  });
}
