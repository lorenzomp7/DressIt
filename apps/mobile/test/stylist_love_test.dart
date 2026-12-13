// «Quanto lo ami»: a parità di ultimo utilizzo lo stylist preferisce i capi più amati; senza valori
// l'ordine è identico a prima. Dati sintetici; l'oracolo è solo letto.
import 'dart:convert';
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item _i(String id, {String? lastWornAt, int? love, String category = 'top'}) =>
    Item.fromJson(itemJson(id, category: category, lastWornAt: lastWornAt, love: love));

List<String> _ids(Iterable<Item> items) => [for (final i in items) i.id];

void main() {
  final plain = [
    _i('a', lastWornAt: '2026-12-03'),
    _i('b'),
    _i('c', lastWornAt: '2026-12-01'),
    _i('d', lastWornAt: '2026-12-05'),
    _i('e'),
    _i('f', lastWornAt: '2026-12-02'),
  ];

  test('senza valori l\'ordine è quello di sempre', () {
    expect(_ids(byLeastRecent(plain)), ['b', 'e', 'c', 'f', 'a', 'd']);
  });

  test('con lo stesso valore per tutti l\'ordine non cambia', () {
    for (final love in [1, 2, 3]) {
      final all = [
        for (final i in plain) _i(i.id, lastWornAt: i.lastWornAt, love: love),
      ];
      expect(_ids(byLeastRecent(all)), ['b', 'e', 'c', 'f', 'a', 'd'], reason: 'love $love');
    }
  });

  test('a parità di giorno vengono prima i più amati; senza valore vale 2', () {
    final items = [
      _i('x', lastWornAt: '2026-12-01', love: 1),
      _i('y', lastWornAt: '2026-12-01'),
      _i('z', lastWornAt: '2026-12-01', love: 3),
      _i('w', lastWornAt: '2026-12-01', love: 2),
    ];
    expect(_ids(byLeastRecent(items)), ['z', 'y', 'w', 'x']);
  });

  test('il valore non scavalca il giorno: un capo meno recente viene prima anche se amato meno', () {
    final items = [
      _i('amato', lastWornAt: '2026-12-05', love: 3),
      _i('vecchio', lastWornAt: '2026-11-01', love: 1),
    ];
    expect(_ids(byLeastRecent(items)), ['vecchio', 'amato']);
  });

  test('anche i mai indossati si ordinano per valore', () {
    final items = [_i('p', love: 1), _i('q', love: 3), _i('r')];
    expect(_ids(byLeastRecent(items)), ['q', 'r', 'p']);
  });

  test('composeOutfit sceglie il più amato a parità di utilizzo', () {
    final wardrobe = [
      _i('t1', lastWornAt: '2026-12-01', love: 1),
      _i('t2', lastWornAt: '2026-12-01', love: 3),
      _i('b1', category: 'bottom', lastWornAt: '2026-12-01'),
    ];
    final cov = coverage(wardrobe, null);
    expect(_ids(composeOutfit(cov.eligible, cov.rules)), ['t2', 'b1']);
  });

  test('l\'oracolo di composizione dà gli stessi risultati con lo stesso valore per tutti i capi', () {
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
      final forbidden = [
        for (final pair in input['forbidden'] as List) ((pair as List)[0] as String, pair[1] as String),
      ];
      for (final love in [1, 2, 3]) {
        final wardrobe = [
          for (final e in input['wardrobe'] as List)
            Item.fromJson({
              'id': (e as Map)['id'],
              'name': e['name'],
              'category': e['category'],
              'warmth': e['warmth'],
              'lastWornAt': e['lastWornAt'],
              'createdAt': '2026-01-01T00:00:00Z',
              'love': love,
            }),
        ];
        final cov = coverage(wardrobe, weather, forbidden: forbidden);
        final composed = composeOutfit(cov.eligible, cov.rules, forbidden: forbidden, rescuedIds: cov.rescuedIds);
        expect(_ids(composed), expected['compose'], reason: '$reason (love $love)');
      }
    }
  });
}
