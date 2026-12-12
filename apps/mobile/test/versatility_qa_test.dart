// QA del Punto 45: casi limite del conteggio, coerenza con findCombination/composeOutfit, cache dell'armadio
// e robustezza della scheda.
import 'dart:math';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/versatility.dart';
import 'package:dressit/wardrobe_filter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item _item(String id, String category, {String? status, bool paused = false, String? name}) => Item.fromJson({
      ...itemJson(id, category: category, name: name ?? 'Capo $id', status: status),
      'pausedForStylist': paused,
    });

void main() {
  group('casi limite', () {
    test('armadio vuoto: nessun conteggio, bestFor vuoto', () {
      final v = computeVersatility(const []);
      expect(v.counts, isEmpty);
      expect(v.bestFor('x'), isEmpty);
    });

    test('solo scarpe: 0 combinazioni (orfane)', () {
      final c = computeVersatility([_item('s1', 'shoes'), _item('s2', 'shoes')]).counts;
      expect([c['s1'], c['s2']], [0, 0]);
    });

    test('solo abiti, senza scarpe: 1 ciascuno', () {
      final v = computeVersatility([_item('d1', 'dress'), _item('d2', 'dress')]);
      expect([v.counts['d1'], v.counts['d2']], [1, 1]);
      expect(v.bestFor('d1'), [<Item>[]]);
    });

    test('abito e scarpe: abito = n. scarpe, scarpe = n. abiti', () {
      final c = computeVersatility([_item('d1', 'dress'), _item('d2', 'dress'), _item('s1', 'shoes')]).counts;
      expect([c['d1'], c['d2'], c['s1']], [1, 1, 2]);
    });

    test('sopra senza sotto ma con abiti: i sopra restano a 0, le scarpe contano gli abiti', () {
      final c = computeVersatility([_item('t1', 'top'), _item('d1', 'dress'), _item('s1', 'shoes')]).counts;
      expect([c['t1'], c['d1'], c['s1']], [0, 1, 1]);
    });

    test('capi con lo stesso nome ma id diversi: conteggi separati', () {
      final c = computeVersatility([
        _item('t1', 'top', name: 'Maglia'),
        _item('t2', 'top', name: 'Maglia'),
        _item('b1', 'bottom'),
      ]).counts;
      expect([c['t1'], c['t2'], c['b1']], [1, 1, 2]);
    });

    test('coppie vietate: duplicate, invertite, con capi non disponibili o inesistenti non cambiano il conteggio',
        () {
      final items = [_item('t1', 'top'), _item('b1', 'bottom'), _item('b2', 'bottom'), _item('l1', 'top', status: 'lavanderia')];
      final base = computeVersatility(items).counts;
      final noise = computeVersatility(items, forbidden: [('t1', 'zzz'), ('l1', 'b1'), ('zzz', 'yyy')]).counts;
      expect(noise, base);
      final once = computeVersatility(items, forbidden: [('t1', 'b1')]).counts;
      final dup = computeVersatility(items, forbidden: [('t1', 'b1'), ('b1', 't1'), ('t1', 'b1')]).counts;
      expect(dup, once);
      expect([once['t1'], once['b1'], once['b2']], [1, 0, 1]);
    });

    test('coppia vietata abito-scarpe', () {
      final v = computeVersatility([_item('d1', 'dress'), _item('s1', 'shoes'), _item('s2', 'shoes')],
          forbidden: [('d1', 's1')]);
      expect([v.counts['d1'], v.counts['s1'], v.counts['s2']], [1, 0, 1]);
    });

    test('coppie vietate che escludono tutto: tutti a 0, non null', () {
      final v = computeVersatility([_item('t1', 'top'), _item('b1', 'bottom')], forbidden: [('t1', 'b1')]);
      expect([v.counts['t1'], v.counts['b1']], [0, 0]);
      expect(v.bestFor('t1'), isEmpty);
    });

    test('capo in pausa e non disponibile: bestFor vuoto e mai tra i compagni', () {
      final v = computeVersatility([
        _item('t1', 'top'),
        _item('b1', 'bottom'),
        _item('b2', 'bottom', paused: true),
        _item('b3', 'bottom', status: 'prestato'),
      ]);
      expect(v.bestFor('b2'), isEmpty);
      expect(v.bestFor('b3'), isEmpty);
      expect([for (final o in v.bestFor('t1')) o.map((i) => i.id).toList()], [
        ['b1'],
      ]);
    });

    test('categoria sconosciuta: null, non rompe il conteggio', () {
      final c = computeVersatility([_item('t1', 'top'), _item('b1', 'bottom'), _item('x1', 'cappello')]).counts;
      expect(c['x1'], isNull);
      expect(c['t1'], 1);
    });
  });

  group('coerenza con lo stylist', () {
    test('composeOutfit trova un look se e solo se qualche capo ha combinazioni', () {
      final random = Random(450);
      const categories = ['top', 'bottom', 'shoes', 'dress', 'outerwear', 'accessory', 'bag'];
      for (var round = 0; round < 60; round++) {
        final items = [
          for (var i = 0; i < 3 + random.nextInt(9); i++)
            _item('i$i', categories[random.nextInt(categories.length)],
                status: random.nextInt(6) == 0 ? 'lavanderia' : null, paused: random.nextInt(8) == 0),
        ];
        final forbidden = <ForbiddenPair>[
          for (var k = 0; k < random.nextInt(5); k++) ('i${random.nextInt(items.length)}', 'i${random.nextInt(items.length)}'),
        ];
        final v = computeVersatility(items, forbidden: forbidden);
        final avail = items.where((i) => i.status == 'disponibile' && !i.pausedForStylist).toList();
        final composed = composeOutfit(avail, layeringRules(null), forbidden: forbidden);
        final anyCount = v.counts.values.any((n) => n != null && n > 0);
        expect(composed.isNotEmpty, anyCount, reason: 'round $round');
        // Ogni capo del look composto ha almeno una combinazione (se conta come ruolo).
        for (final i in composed) {
          if (v.counts[i.id] != null) expect(v.counts[i.id], greaterThan(0), reason: 'round $round ${i.id}');
        }
        // bestFor: al massimo 3 righe e mai più del conteggio.
        for (final i in items) {
          final n = v.counts[i.id];
          expect(v.bestFor(i.id).length, n == null ? 0 : min(3, n), reason: 'round $round ${i.id}');
        }
      }
    });

    test('la somma dei conteggi sopra = quella dei sotto (ogni look ha un sopra e un sotto)', () {
      final items = [
        for (var i = 0; i < 4; i++) _item('t$i', 'top'),
        for (var i = 0; i < 3; i++) _item('b$i', 'bottom'),
        for (var i = 0; i < 2; i++) _item('s$i', 'shoes'),
      ];
      final c = computeVersatility(items, forbidden: [('t0', 'b0'), ('t1', 's1')]).counts;
      int sum(String p) => c.entries.where((e) => e.key.startsWith(p)).fold(0, (a, e) => a + (e.value ?? 0));
      expect(sum('t'), sum('b'));
      expect(sum('t'), sum('s'));
    });
  });

  group('armadio e scheda', () {
    // 1 sopra, 1 sotto, 1 scarpe: tutti a 1 (orfani).
    MemoryWardrobe small() => MemoryWardrobe([
          _item('t1', 'top', name: 'Maglia'),
          _item('b1', 'bottom', name: 'Jeans'),
          _item('s1', 'shoes', name: 'Sneaker'),
        ]);

    Future<void> open(WidgetTester tester, MemoryWardrobe w, {Size size = const Size(800, 1600)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(DressItApp(wardrobe: w, services: fakeServices()));
      await tester.pumpAndSettle();
    }

    testWidgets('«Capi orfani» dopo reload() usa i dati nuovi (cache invalidata)', (tester) async {
      final w = small();
      await open(tester, w);
      await tester.tap(find.byTooltip('Filtri'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Capi orfani'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Maglia'), findsOneWidget);
      expect(find.text('Jeans'), findsOneWidget);
      expect(find.text('Sneaker'), findsOneWidget);

      // Due sopra e due sotto in più: 1 sopra ora ha 2*1=2... aggiungo tre sotto: la maglia passa a 4 combinazioni.
      for (final id in ['b2', 'b3', 'b4']) {
        w.items[id] = _item(id, 'bottom', name: 'Gonna $id');
      }
      await tester.state<WardrobeScreenState>(find.byType(WardrobeScreen)).reload();
      await tester.pumpAndSettle();
      expect(find.text('Maglia'), findsNothing);
      expect(find.text('Sneaker'), findsNothing);
      expect(find.text('Gonna b2'), findsOneWidget);
    });

    testWidgets('senza «Più versatili» né «Capi orfani» l\'armadio si apre e si usa normalmente', (tester) async {
      final w = small();
      await open(tester, w);
      expect(find.text('Maglia'), findsOneWidget);
      expect(find.text('Jeans'), findsOneWidget);
      expect(w.listCalls, greaterThan(0));
    });

    testWidgets('schermo stretto (320 px): filtri e scheda senza overflow', (tester) async {
      final w = small();
      await open(tester, w, size: const Size(320, 640));
      await tester.tap(find.byTooltip('Filtri'));
      await tester.pumpAndSettle();
      expect(find.text('Capi orfani'), findsOneWidget);
      expect(find.text('Più versatili'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('scheda a 320 px con nomi lunghi: nessun overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final long = 'Nome molto lungo ' * 6;
      final w = MemoryWardrobe([
        _item('t1', 'top', name: 'Maglia'),
        _item('b1', 'bottom', name: long),
        _item('s1', 'shoes', name: long),
      ]);
      await tester.pumpWidget(WardrobeScope.scope(w, child: const MaterialApp(home: ItemScreen(itemId: 't1'))));
      await tester.pumpAndSettle();
      expect(find.textContaining('Si abbina in 1 look'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('salvataggio riuscito ma lista illeggibile dopo: «Salvato», senza errore e senza sezione',
        (tester) async {
      tester.view.physicalSize = const Size(800, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = small();
      await tester.pumpWidget(WardrobeScope.scope(w, child: const MaterialApp(home: ItemScreen(itemId: 't1'))));
      await tester.pumpAndSettle();
      expect(find.text('Si abbina in 1 look'), findsOneWidget);
      w.failList = true;
      await tester.tap(find.text('Salva modifiche'));
      await tester.pumpAndSettle();
      expect(find.text('Salvato ✓'), findsOneWidget);
      expect(find.textContaining('non riuscito'), findsNothing);
      expect(find.textContaining('Si abbina in'), findsNothing);
    });

    testWidgets('orfano in scheda: «Si abbina in 1 look» al singolare comporta il testo atteso', (tester) async {
      tester.view.physicalSize = const Size(800, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(WardrobeScope.scope(small(), child: const MaterialApp(home: ItemScreen(itemId: 'b1'))));
      await tester.pumpAndSettle();
      expect(find.text('Si abbina in 1 look'), findsOneWidget);
      expect(find.text('con Maglia e Sneaker'), findsOneWidget);
    });
  });

  test('sortWardrobe versatili con tutti i conteggi uguali o tutti null conserva l\'ordine', () {
    final items = [for (final id in ['a', 'b', 'c']) _item(id, 'top')];
    expect(sortWardrobe(items, WardrobeSort.versatili, combinations: {'a': 2, 'b': 2, 'c': 2}).map((i) => i.id),
        ['a', 'b', 'c']);
    expect(sortWardrobe(items, WardrobeSort.versatili, combinations: {'a': null, 'b': null}).map((i) => i.id),
        ['a', 'b', 'c']);
  });
}
