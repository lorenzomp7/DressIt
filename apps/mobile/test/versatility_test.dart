// Combinazioni per capo: formule, capi che non contano, coppie vietate, confronto con l'enumerazione bruta.
import 'dart:math';

import 'package:dressit/models.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/versatility.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item _item(String id, String category, {String? status, bool paused = false, String? lastWornAt}) =>
    Item.fromJson({
      ...itemJson(id, category: category, name: 'Capo $id', status: status),
      'pausedForStylist': paused,
      'lastWornAt': lastWornAt,
    });

List<Item> _wardrobe({int tops = 3, int bottoms = 2, int shoes = 4, int dresses = 1}) => [
      for (var i = 1; i <= tops; i++) _item('t$i', 'top'),
      for (var i = 1; i <= bottoms; i++) _item('b$i', 'bottom'),
      for (var i = 1; i <= shoes; i++) _item('s$i', 'shoes'),
      for (var i = 1; i <= dresses; i++) _item('d$i', 'dress'),
    ];

/// Enumerazione bruta: ogni combinazione valida come la intende lo stylist senza meteo.
Map<String, int> _brute(List<Item> items, List<ForbiddenPair> forbidden) {
  final avail = items.where((i) => i.status == 'disponibile' && !i.pausedForStylist).toList();
  List<Item> of(String c) => avail.where((i) => i.category == c).toList();
  final banned = {for (final (a, b) in forbidden) '$a|$b', for (final (a, b) in forbidden) '$b|$a'};
  bool ok(List<Item> combo) => [
        for (final a in combo)
          for (final b in combo)
            if (a.id != b.id) !banned.contains('${a.id}|${b.id}'),
      ].every((x) => x);
  final shoes = of('shoes');
  final counts = <String, int>{};
  void add(List<Item> combo) {
    if (!ok(combo)) return;
    for (final i in combo) {
      counts[i.id] = (counts[i.id] ?? 0) + 1;
    }
  }

  for (final t in of('top')) {
    for (final b in of('bottom')) {
      if (shoes.isEmpty) {
        add([t, b]);
      } else {
        for (final s in shoes) {
          add([t, b, s]);
        }
      }
    }
  }
  for (final d in of('dress')) {
    if (shoes.isEmpty) {
      add([d]);
    } else {
      for (final s in shoes) {
        add([d, s]);
      }
    }
  }
  return counts;
}

void main() {
  test('3 sopra, 2 sotto, 4 scarpe, 1 abito', () {
    final c = computeVersatility(_wardrobe()).counts;
    expect([c['t1'], c['t2'], c['t3']], [8, 8, 8]);
    expect([c['b1'], c['b2']], [12, 12]);
    expect([for (var i = 1; i <= 4; i++) c['s$i']], [7, 7, 7, 7]);
    expect(c['d1'], 4);
  });

  test('senza scarpe: sopra 2, sotto 3, abito 1', () {
    final c = computeVersatility(_wardrobe(shoes: 0)).counts;
    expect(c['t1'], 2);
    expect(c['b1'], 3);
    expect(c['d1'], 1);
  });

  test('capi non disponibili: null e non contano come compagni', () {
    for (final (status, paused) in [('lavanderia', false), ('prestato', false), ('archiviato', false), (null, true)]) {
      final items = [
        _item('t1', 'top'),
        _item('t2', 'top', status: status, paused: paused),
        _item('b1', 'bottom'),
        _item('s1', 'shoes'),
      ];
      final c = computeVersatility(items).counts;
      expect(c['t2'], isNull, reason: '$status $paused');
      expect(c.containsKey('t2'), isTrue);
      expect(c['t1'], 1);
      expect(c['b1'], 1);
      expect(c['s1'], 1);
    }
  });

  test('capospalla, accessori e borse: null', () {
    final items = [..._wardrobe(), _item('o1', 'outerwear'), _item('a1', 'accessory'), _item('g1', 'bag')];
    final c = computeVersatility(items).counts;
    expect([c['o1'], c['a1'], c['g1']], [null, null, null]);
    expect(c['t1'], 8);
  });

  test('coppia vietata sopra1-sotto1', () {
    final c = computeVersatility(_wardrobe(), forbidden: [('t1', 'b1')]).counts;
    expect(c['t1'], (2 - 1) * 4);
    expect(c['b1'], (3 - 1) * 4);
    expect(c['t2'], 8);
  });

  test('un capo senza compagni ha 0 combinazioni ed è orfano', () {
    final c = computeVersatility([_item('t1', 'top'), _item('s1', 'shoes')]).counts;
    expect(c['t1'], 0);
    expect(c['s1'], 0);
  });

  test('confronto con l\'enumerazione bruta su 20 armadi piccoli', () {
    final random = Random(45);
    const categories = ['top', 'bottom', 'shoes', 'dress', 'outerwear', 'accessory', 'bag'];
    for (var round = 0; round < 20; round++) {
      final items = [
        for (var i = 0; i < 4 + random.nextInt(9); i++)
          _item('i$i', categories[random.nextInt(categories.length)],
              status: random.nextInt(5) == 0 ? 'lavanderia' : null, paused: random.nextInt(8) == 0),
      ];
      for (final withForbidden in [false, true]) {
        final forbidden = <ForbiddenPair>[
          if (withForbidden)
            for (var k = 0; k < 3; k++) ('i${random.nextInt(items.length)}', 'i${random.nextInt(items.length)}'),
        ];
        final expected = _brute(items, forbidden);
        final counts = computeVersatility(items, forbidden: forbidden).counts;
        for (final i in items) {
          final roles = {'top', 'bottom', 'shoes', 'dress'}.contains(i.category);
          final usable = i.status == 'disponibile' && !i.pausedForStylist && roles;
          expect(counts[i.id], usable ? (expected[i.id] ?? 0) : isNull, reason: 'round $round ${i.id}');
        }
      }
    }
  });

  test('l\'ordine dell\'input non cambia il risultato', () {
    final items = _wardrobe();
    final a = computeVersatility(items).counts;
    final b = computeVersatility(items.reversed.toList()).counts;
    final c = computeVersatility([...items]..shuffle(Random(45)), forbidden: [('t1', 'b1')]).counts;
    final d = computeVersatility(items, forbidden: [('t1', 'b1')]).counts;
    expect(b, a);
    expect(c, d);
  });

  test('bestFor segue lastWornAt, al massimo 3, e conta come composeOutfit', () {
    final items = [
      _item('t1', 'top', lastWornAt: '2026-12-01'),
      _item('b1', 'bottom', lastWornAt: '2026-12-05'),
      _item('b2', 'bottom', lastWornAt: '2026-11-01'),
      _item('b3', 'bottom'),
      _item('b4', 'bottom', lastWornAt: '2026-12-09'),
      _item('s1', 'shoes'),
    ];
    final v = computeVersatility(items);
    final best = v.bestFor('t1');
    expect(best.length, 3);
    // Mai indossato prima, poi dal meno recente.
    expect([for (final o in best) o.map((i) => i.id).toList()], [
      ['b3', 's1'],
      ['b2', 's1'],
      ['b1', 's1'],
    ]);
    expect(v.bestFor('t1', max: 1).length, 1);
    final composed = composeOutfit(items, layeringRules(null));
    expect({for (final i in composed) i.id}, {'t1', 'b3', 's1'});
    expect({for (final i in v.bestFor('s1').first) i.id}, {'t1', 'b3'});
  });

  test('bestFor: scarpe prima base poi abiti; capo che non conta: vuoto', () {
    final items = [
      _item('t1', 'top'),
      _item('b1', 'bottom'),
      _item('d1', 'dress'),
      _item('s1', 'shoes'),
      _item('x1', 'accessory'),
      _item('l1', 'top', status: 'lavanderia'),
    ];
    final v = computeVersatility(items);
    expect([for (final o in v.bestFor('s1')) o.map((i) => i.id).toList()], [
      ['t1', 'b1'],
      ['d1'],
    ]);
    expect(v.bestFor('x1'), isEmpty);
    expect(v.bestFor('l1'), isEmpty);
    expect(v.bestFor('assente'), isEmpty);
  });

  test('soglia orfani: 2 sì, 3 no', () {
    expect(orphanMaxCombinations, 2);
    final two = computeVersatility(_wardrobe(tops: 1, bottoms: 2, shoes: 1, dresses: 0)).counts;
    expect(two['t1'], 2);
    final three = computeVersatility(_wardrobe(tops: 1, bottoms: 3, shoes: 1, dresses: 0)).counts;
    expect(three['t1'], 3);
  });
}
