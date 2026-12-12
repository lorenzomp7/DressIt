import 'dart:convert';
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:flutter_test/flutter_test.dart';

Item _item(Map<String, dynamic> e) => Item.fromJson({
      'id': e['id'],
      'imageUrl': '',
      'name': e['name'],
      'category': e['category'],
      'subcategory': '',
      'colors': const [],
      'pattern': '',
      'material': '',
      'seasons': const [],
      'formality': 'casual',
      'warmth': e['warmth'],
      'tags': const [],
      'description': '',
      'lastWornAt': e['lastWornAt'],
      'createdAt': '2026-01-01T00:00:00Z',
    });

Item _garment(String id, String category, {int warmth = 3, String? lastWornAt}) =>
    _item({'id': id, 'name': id, 'category': category, 'warmth': warmth, 'lastWornAt': lastWornAt});

List<String> _ids(Iterable<Item> items) => [for (final i in items) i.id];

void main() {
  test('copertura e composizione corrispondono all\'oracolo (derivato a mano dal TypeScript, vedi README_oracolo)', () {
    final fixture =
        jsonDecode(File('test/fixtures/stylist_compose_oracle.json').readAsStringSync()) as Map<String, dynamic>;
    expect(fixture['version'], 1);
    final cases = fixture['cases'] as List<dynamic>;
    expect(cases.length, greaterThanOrEqualTo(25));

    for (final rawCase in cases) {
      final testCase = rawCase as Map<String, dynamic>;
      final reason = 'Scenario: ${testCase['name']}';
      final input = testCase['input'] as Map<String, dynamic>;
      final expected = testCase['expected'] as Map<String, dynamic>;
      final weatherJson = input['weather'];
      final weather =
          weatherJson == null ? null : WeatherSummary.fromJson(Map<String, dynamic>.from(weatherJson as Map));
      final wardrobe = [for (final e in input['wardrobe'] as List) _item(Map<String, dynamic>.from(e as Map))];
      final forbidden = [
        for (final pair in input['forbidden'] as List) ((pair as List)[0] as String, pair[1] as String),
      ];
      final maxNodes = input['maxNodes'] as int?;

      final cov = coverage(wardrobe, weather, forbidden: forbidden);
      final want = expected['coverage'] as Map<String, dynamic>;
      expect(cov.ok, want['ok'], reason: reason);
      expect(cov.possible, want['possible'], reason: reason);
      expect(cov.missing, want['missing'], reason: reason);
      expect(cov.message, want['message'], reason: reason);
      expect(cov.warnings, want['warnings'], reason: reason);
      expect(cov.rescuedIds, want['rescuedIds'], reason: reason);
      expect(cov.rulesBlocked, want['rulesBlocked'], reason: reason);
      expect(cov.counts, want['counts'], reason: reason);
      expect(_ids(cov.eligible), want['eligibleIds'], reason: reason);

      final composed = composeOutfit(cov.eligible, cov.rules, forbidden: forbidden, rescuedIds: cov.rescuedIds);
      expect(_ids(composed), expected['compose'], reason: reason);

      final found = maxNodes == null
          ? findCombination(cov.eligible, cov.rules, forbidden: forbidden, rescuedIds: cov.rescuedIds)
          : findCombination(cov.eligible, cov.rules,
              forbidden: forbidden, rescuedIds: cov.rescuedIds, maxNodes: maxNodes);
      final wantFind = expected['find'] as Map<String, dynamic>;
      expect(found.items == null ? null : _ids(found.items!), wantFind['ids'], reason: reason);
      expect(found.truncated, wantFind['truncated'], reason: reason);
    }
  });

  test('con sensibilità 0 passata come baseRules l\'oracolo di composizione dà lo stesso risultato', () {
    final fixture =
        jsonDecode(File('test/fixtures/stylist_compose_oracle.json').readAsStringSync()) as Map<String, dynamic>;
    for (final rawCase in fixture['cases'] as List<dynamic>) {
      final testCase = rawCase as Map<String, dynamic>;
      final reason = 'Scenario: ${testCase['name']}';
      final input = testCase['input'] as Map<String, dynamic>;
      final expected = testCase['expected'] as Map<String, dynamic>;
      final weatherJson = input['weather'];
      final weather =
          weatherJson == null ? null : WeatherSummary.fromJson(Map<String, dynamic>.from(weatherJson as Map));
      final wardrobe = [for (final e in input['wardrobe'] as List) _item(Map<String, dynamic>.from(e as Map))];
      final forbidden = [
        for (final pair in input['forbidden'] as List) ((pair as List)[0] as String, pair[1] as String),
      ];
      final cov = coverage(wardrobe, weather,
          forbidden: forbidden, baseRules: layeringRules(weather, sensitivityC: 0));
      final want = expected['coverage'] as Map<String, dynamic>;
      expect(cov.ok, want['ok'], reason: reason);
      expect(cov.possible, want['possible'], reason: reason);
      expect(cov.missing, want['missing'], reason: reason);
      expect(cov.message, want['message'], reason: reason);
      expect(cov.warnings, want['warnings'], reason: reason);
      expect(cov.rescuedIds, want['rescuedIds'], reason: reason);
      expect(_ids(cov.eligible), want['eligibleIds'], reason: reason);
      final composed = composeOutfit(cov.eligible, cov.rules, forbidden: forbidden, rescuedIds: cov.rescuedIds);
      expect(_ids(composed), expected['compose'], reason: reason);
    }
  });

  group('ordinamento stabile', () {
    test('byLeastRecent: mai indossati prima, poi le date; a parità resta l\'ordine dato', () {
      final items = [
        _garment('a', 'top', lastWornAt: '2026-12-01'),
        _garment('b', 'top'),
        _garment('c', 'top', lastWornAt: '2026-11-01'),
        _garment('d', 'top', lastWornAt: '2026-12-01'),
        _garment('e', 'top'),
        _garment('f', 'top', lastWornAt: '2026-11-01'),
      ];
      expect(_ids(byLeastRecent(items)), ['b', 'e', 'c', 'f', 'a', 'd']);
    });

    test('byLeastRecent resta stabile anche con tanti capi (List.sort di Dart non lo è)', () {
      // Con più di 32 elementi List.sort usa un algoritmo non stabile: qui tutti pari, l'ordine non deve cambiare.
      final items = [for (var i = 0; i < 200; i++) _garment('capo$i', 'top', lastWornAt: i.isEven ? null : '2026-12-01')];
      final sorted = byLeastRecent(items);
      expect(_ids(sorted.take(100)), [for (var i = 0; i < 200; i += 2) 'capo$i']);
      expect(_ids(sorted.skip(100)), [for (var i = 1; i < 200; i += 2) 'capo$i']);
    });

    test('byClosestWarmth: calore più vicino, a parità il meno usato di recente, poi l\'ordine dato', () {
      final target = _garment('x', 'top', warmth: 3);
      final items = [
        _garment('w5', 'top', warmth: 5, lastWornAt: '2026-01-01'),
        _garment('w3new', 'top', warmth: 3, lastWornAt: '2026-12-01'),
        _garment('w2old', 'top', warmth: 2, lastWornAt: '2026-02-01'),
        _garment('w4never', 'top', warmth: 4),
        _garment('w3old', 'top', warmth: 3, lastWornAt: '2026-03-01'),
        _garment('w4same', 'top', warmth: 4),
      ];
      // Distanza 0: w3old (più vecchio), w3new. Distanza 1: w4never e w4same (mai indossati, ordine dato) e w2old
      // (data), con i mai indossati prima. Distanza 2: w5.
      expect(_ids(byClosestWarmth(items, target)), ['w3old', 'w3new', 'w4never', 'w4same', 'w2old', 'w5']);
    });
  });

  group('regole «Non abbinare»', () {
    test('bannedPartners è simmetrica', () {
      final banned = bannedPartners([('a', 'b'), ('a', 'c')]);
      expect(banned['a'], {'b', 'c'});
      expect(banned['b'], {'a'});
      expect(banned['c'], {'a'});
    });

    test('arcConsistent toglie i candidati senza compagno e dà null se un ruolo si svuota', () {
      final t1 = _garment('t1', 'top');
      final t2 = _garment('t2', 'top');
      final b1 = _garment('b1', 'bottom');
      final banned = bannedPartners([('t1', 'b1')]);
      final kept = arcConsistent([
        [t1, t2],
        [b1],
      ], banned);
      expect(kept!.map(_ids), [
        ['t2'],
        ['b1'],
      ]);
      expect(
          arcConsistent([
            [t1],
            [b1],
          ], banned),
          isNull);
    });

    test('senza regole il risultato è il capo meno usato di ogni ruolo; con le regole uno diverso', () {
      final eligible = [
        _garment('t1', 'top', lastWornAt: '2026-10-01'),
        _garment('t2', 'top', lastWornAt: '2026-11-01'),
        _garment('b1', 'bottom', lastWornAt: '2026-10-01'),
        _garment('b2', 'bottom', lastWornAt: '2026-11-01'),
      ];
      final rules = layeringRules(null);
      expect(_ids(composeOutfit(eligible, rules)), ['t1', 'b1']);
      expect(_ids(composeOutfit(eligible, rules, forbidden: [('b1', 't1')])), ['t1', 'b2']);
    });
  });

  test('un tetto di nodi basso ferma la ricerca e lo dice (truncated), senza dire che non ci sono outfit', () {
    final eligible = [
      _garment('t1', 'top'),
      _garment('b1', 'bottom'),
    ];
    final rules = layeringRules(null);
    final stopped = findCombination(eligible, rules, maxNodes: 1);
    expect(stopped.items, isNull);
    expect(stopped.truncated, isTrue);
    expect(_ids(findCombination(eligible, rules, maxNodes: 2).items!), ['t1', 'b1']);
    // Nessuna combinazione possibile: null ma non troncato.
    final none = findCombination([_garment('t1', 'top')], rules);
    expect(none.items, isNull);
    expect(none.truncated, isFalse);
  });

  test('le soglie sono quelle dell\'API', () {
    expect(maxSearchNodes, 20000);
    expect(minTops, 2);
    expect(minBottoms, 2);
    expect(minDresses, 1);
  });
}
