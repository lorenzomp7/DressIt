// Armadio: ordine «Più versatili» e filtro «Capi orfani».
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

// 1 sopra, 3 sotto, 1 scarpe: sopra 3, scarpe 3, ogni sotto 1 (orfano).
// MemoryWardrobe elenca per primo l'ultimo aggiunto.
MemoryWardrobe _wardrobe() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglia sola')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker', warmth: 2)),
      Item.fromJson(itemJson('3', category: 'bottom', name: 'Jeans A', warmth: 3)),
      Item.fromJson(itemJson('4', category: 'bottom', name: 'Jeans B', warmth: 3)),
      Item.fromJson(itemJson('5', category: 'bottom', name: 'Jeans C', warmth: 3)),
      Item.fromJson(itemJson('6', name: 'Felpa vecchia', status: 'archiviato')),
    ]);

const _names = ['Maglia sola', 'Sneaker', 'Jeans A', 'Jeans B', 'Jeans C'];

Future<void> _open(WidgetTester tester, MemoryWardrobe w) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(DressItApp(wardrobe: w, services: fakeServices()));
  await tester.pumpAndSettle();
}

List<String> _order(WidgetTester tester) {
  final shown = [for (final n in _names) if (find.text(n).evaluate().isNotEmpty) n];
  Offset at(String n) => tester.getTopLeft(find.text(n));
  shown.sort((a, b) {
    final dy = at(a).dy.compareTo(at(b).dy);
    return dy != 0 ? dy : at(a).dx.compareTo(at(b).dx);
  });
  return shown;
}

Future<void> _openFilters(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Filtri'));
  await tester.pumpAndSettle();
}

Future<void> _closeSheet(WidgetTester tester) async {
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('«Più versatili» riordina la griglia e non conta nel badge', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    expect(_order(tester), ['Jeans C', 'Jeans B', 'Jeans A', 'Sneaker', 'Maglia sola']);
    await _openFilters(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Più versatili'));
    await tester.pumpAndSettle();
    await _closeSheet(tester);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsNothing);
    expect(_order(tester), ['Sneaker', 'Maglia sola', 'Jeans C', 'Jeans B', 'Jeans A']);
  });

  testWidgets('«Capi orfani» mostra solo i capi con al massimo 2 combinazioni; Azzera lo toglie', (tester) async {
    await _open(tester, _wardrobe());
    await _openFilters(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Capi orfani'));
    await tester.pumpAndSettle();
    await _closeSheet(tester);
    expect(_order(tester), ['Jeans C', 'Jeans B', 'Jeans A']);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);

    await _openFilters(tester);
    await tester.tap(find.text('Azzera'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Capi orfani')).selected, isFalse);
    await _closeSheet(tester);
    expect(_order(tester).length, 5);
  });

  testWidgets('in Archiviati non c\'è il chip «Capi orfani»', (tester) async {
    await _open(tester, _wardrobe());
    await _openFilters(tester);
    expect(find.widgetWithText(FilterChip, 'Capi orfani'), findsOneWidget);
    await _closeSheet(tester);

    await tester.tap(find.text('Archiviati (1)'));
    await tester.pumpAndSettle();
    await _openFilters(tester);
    expect(find.text('Capi orfani'), findsNothing);
    expect(find.text('Più versatili'), findsOneWidget);
  });
}
