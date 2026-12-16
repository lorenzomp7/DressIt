// Armadio: filtri Colore, Stile, «Non indossati da» e ordine «Non indossati da più tempo». Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/wear_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);

Item _capo(String id, String name, String color, String formality, {String? last, int wears = 0, String? status}) =>
    Item.fromJson({
      ...itemJson(id, name: name, status: status),
      'colors': [color],
      'formality': formality,
      'lastWornAt': last,
      'wearCount': wears,
    });

// MemoryWardrobe elenca per primo l'ultimo aggiunto: in griglia 3, 2, 1.
MemoryWardrobe _wardrobe() => MemoryWardrobe([
      _capo('1', 'Maglia blu', 'Blu', 'casual'),
      _capo('2', 'Camicia rossa', 'rosso', 'formal', last: dayAfter(_clock, -70), wears: 2),
      _capo('3', 'Felpa verde', 'verde', 'sport', last: dayAfter(_clock, -1), wears: 1),
      _capo('4', 'Cappotto vecchio', 'blu', 'formal', last: '2026-01-01', wears: 1, status: itemStatusArchiviato),
    ]);

const _names = ['Maglia blu', 'Camicia rossa', 'Felpa verde', 'Cappotto vecchio'];

Future<void> _open(WidgetTester tester, MemoryWardrobe w, {Size size = const Size(800, 1600), double scale = 1}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    w,
    child: ServicesScope(
      services: fakeServices(),
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: WardrobeScreen(onAddFirst: () {}, now: () => _clock)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

List<String> _order(WidgetTester tester) {
  final shown = [for (final n in _names) if (find.text(n).evaluate().isNotEmpty) n];
  // Si ordina per la posizione della card, non del nome: l'etichetta di utilizzo cambia l'altezza della foto.
  Offset at(String n) => tester.getTopLeft(find.ancestor(of: find.text(n), matching: find.byType(Card)).first);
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

Future<void> _tapChip(WidgetTester tester, Type type, String label) async {
  final chip = find.widgetWithText(type == FilterChip ? FilterChip : ChoiceChip, label);
  await tester.ensureVisible(chip);
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

Finder _badge(String n) => find.descendant(of: find.byType(Badge), matching: find.text(n));

void main() {
  testWidgets('chip Colore: filtra la griglia (maiuscole ignorate) e il badge conta 1', (tester) async {
    await _open(tester, _wardrobe());
    expect(_order(tester), ['Felpa verde', 'Camicia rossa', 'Maglia blu']);
    await _openFilters(tester);
    expect(find.text('Colore'), findsOneWidget);
    // Un solo chip per colore, normalizzato; i colori degli archiviati non ci sono fuori da Archiviati.
    expect(find.widgetWithText(FilterChip, 'blu'), findsOneWidget);
    await _tapChip(tester, FilterChip, 'blu');
    await _tapChip(tester, FilterChip, 'rosso');
    await _closeSheet(tester);
    expect(_order(tester), ['Camicia rossa', 'Maglia blu']);
    expect(_badge('1'), findsOneWidget);
  });

  testWidgets('chip Stile: filtra la griglia e il badge conta', (tester) async {
    await _open(tester, _wardrobe());
    await _openFilters(tester);
    expect(find.text('Stile'), findsOneWidget);
    await _tapChip(tester, FilterChip, 'Sportivo');
    await _closeSheet(tester);
    expect(_order(tester), ['Felpa verde']);
    expect(_badge('1'), findsOneWidget);
  });

  testWidgets('«Non indossati da»: 60 giorni filtra, ritoccare lo toglie', (tester) async {
    await _open(tester, _wardrobe());
    await _openFilters(tester);
    expect(find.text('Non indossati da'), findsOneWidget);
    await _tapChip(tester, ChoiceChip, '60 giorni');
    await _closeSheet(tester);
    expect(_order(tester), ['Camicia rossa', 'Maglia blu']);
    expect(_badge('1'), findsOneWidget);

    await _openFilters(tester);
    await _tapChip(tester, ChoiceChip, '60 giorni');
    await _closeSheet(tester);
    expect(_order(tester), ['Felpa verde', 'Camicia rossa', 'Maglia blu']);
    expect(_badge('1'), findsNothing);
  });

  testWidgets('30, 60 e 90 giorni sono scelte esclusive', (tester) async {
    await _open(tester, _wardrobe());
    await _openFilters(tester);
    await _tapChip(tester, ChoiceChip, '30 giorni');
    await _tapChip(tester, ChoiceChip, '90 giorni');
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '30 giorni')).selected, isFalse);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '90 giorni')).selected, isTrue);
    await _closeSheet(tester);
    // Oltre 90 giorni nessuno ha l'ultimo utilizzo: resta il solo mai indossato.
    expect(_order(tester), ['Maglia blu']);
  });

  testWidgets('«Azzera» toglie colore, stile e giorni ma l\'ordinamento resta', (tester) async {
    await _open(tester, _wardrobe());
    await _openFilters(tester);
    await _tapChip(tester, ChoiceChip, 'Non indossati da più tempo');
    await _tapChip(tester, FilterChip, 'rosso');
    await _tapChip(tester, FilterChip, 'Elegante');
    await _tapChip(tester, ChoiceChip, '30 giorni');
    await tester.tap(find.text('Azzera'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'rosso')).selected, isFalse);
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Elegante')).selected, isFalse);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '30 giorni')).selected, isFalse);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Non indossati da più tempo')).selected, isTrue);
    await _closeSheet(tester);
    expect(_order(tester), ['Maglia blu', 'Camicia rossa', 'Felpa verde']);
    expect(_badge('1'), findsNothing);
  });

  testWidgets('«Azzera filtri» (nessun risultato) toglie colore, stile e giorni', (tester) async {
    await _open(tester, _wardrobe());
    await _openFilters(tester);
    await _tapChip(tester, FilterChip, 'blu');
    await _tapChip(tester, FilterChip, 'Sportivo');
    await _tapChip(tester, ChoiceChip, '90 giorni');
    await _closeSheet(tester);
    expect(find.text('Nessun capo corrisponde alla ricerca o ai filtri'), findsOneWidget);
    await tester.tap(find.text('Azzera filtri'));
    await tester.pumpAndSettle();
    expect(_order(tester), ['Felpa verde', 'Camicia rossa', 'Maglia blu']);
    await _openFilters(tester);
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Sportivo')).selected, isFalse);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '90 giorni')).selected, isFalse);
  });

  testWidgets('in Archiviati: niente «Non indossati da», colore e stile valgono', (tester) async {
    await _open(tester, _wardrobe());
    await tester.tap(find.widgetWithText(ChoiceChip, 'Archiviati (1)'));
    await tester.pumpAndSettle();
    await _openFilters(tester);
    expect(find.text('Non indossati da'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, '60 giorni'), findsNothing);
    expect(find.widgetWithText(FilterChip, 'blu'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'rosso'), findsNothing);
    await _tapChip(tester, FilterChip, 'Sportivo');
    await _closeSheet(tester);
    expect(_order(tester), isEmpty);
  });

  testWidgets('«Non indossati da più tempo» riordina la griglia', (tester) async {
    await _open(tester, _wardrobe());
    expect(_order(tester), ['Felpa verde', 'Camicia rossa', 'Maglia blu']);
    await _openFilters(tester);
    await _tapChip(tester, ChoiceChip, 'Non indossati da più tempo');
    await _closeSheet(tester);
    // Prima il mai indossato, poi dal più vecchio.
    expect(_order(tester), ['Maglia blu', 'Camicia rossa', 'Felpa verde']);
    expect(_badge('1'), findsNothing);
  });

  testWidgets('320 px con testo al 200%: pannello e griglia senza overflow', (tester) async {
    await _open(tester, _wardrobe(), size: const Size(320, 640), scale: 2);
    await _openFilters(tester);
    await _tapChip(tester, ChoiceChip, '60 giorni');
    expect(tester.takeException(), isNull);
    await _closeSheet(tester);
    expect(tester.takeException(), isNull);
  });
}
