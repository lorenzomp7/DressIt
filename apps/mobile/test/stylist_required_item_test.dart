import 'package:dressit/models.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/required_item.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item _g(String id, String category, {int warmth = 3, String? lastWornAt}) =>
    Item.fromJson({...itemJson(id, category: category, name: id, warmth: warmth), 'lastWornAt': lastWornAt});

List<String> _ids(Iterable<Item> items) => [for (final i in items) i.id];

LayeringRules _rules({String outerwear = 'facoltativo'}) => LayeringRules(
      band: null,
      temperatureC: null,
      minCapospallaC: null,
      escursioneC: null,
      warmthMin: 1,
      warmthMax: 5,
      outerwear: outerwear,
      pioggia: false,
      neve: false,
      strati: false,
      capospallaPerFreddo: false,
      stratoRimovibile: false,
      perOccasione: false,
      occasione: null,
    );

final _wardrobe = [
  _g('t1', 'top'),
  _g('t2', 'top'),
  _g('b1', 'bottom'),
  _g('b2', 'bottom'),
  _g('d1', 'dress'),
  _g('s1', 'shoes'),
  _g('s2', 'shoes'),
  _g('o1', 'outerwear'),
  _g('a1', 'accessory'),
  _g('g1', 'bag'),
];

void _validStructure(List<Item> outfit) {
  final cats = [for (final i in outfit) i.category];
  final hasDress = cats.contains('dress');
  expect(hasDress || (cats.contains('top') && cats.contains('bottom')), isTrue, reason: '$cats');
  if (hasDress) {
    expect(cats.contains('top') || cats.contains('bottom'), isFalse, reason: '$cats');
  }
  expect(cats.contains('shoes'), isTrue, reason: '$cats');
}

void main() {
  test('per ogni categoria il capo vincolato è nell\'outfit e la struttura è valida', () {
    for (final id in ['t2', 'b2', 'd1', 's2', 'o1', 'a1', 'g1']) {
      final found = findCombination(_wardrobe, _rules(), requiredItemId: id);
      expect(found.items, isNotNull, reason: id);
      expect(_ids(found.items!), contains(id), reason: id);
      _validStructure(found.items!);
    }
  });

  test('capo vincolato non tra i capi adatti: nessuna combinazione', () {
    final eligible = _wardrobe.where((i) => i.id != 't2').toList();
    final found = findCombination(eligible, _rules(), requiredItemId: 't2');
    expect(found.items, isNull);
    expect(found.truncated, isFalse);
  });

  test('coppia vietata con l\'unico bottom: nessun outfit; con un secondo bottom si usa quello', () {
    final single = [_g('t1', 'top'), _g('b1', 'bottom'), _g('s1', 'shoes')];
    expect(findCombination(single, _rules(), requiredItemId: 't1', forbidden: [('t1', 'b1')]).items, isNull);
    final two = [...single, _g('b2', 'bottom')];
    final found = findCombination(two, _rules(), requiredItemId: 't1', forbidden: [('t1', 'b1')]);
    expect(_ids(found.items!), containsAll(['t1', 'b2']));
  });

  test('accessorio vincolato con coppia vietata con una scarpa: usa l\'altra scarpa', () {
    final found = findCombination(_wardrobe, _rules(), requiredItemId: 'a1', forbidden: [('a1', 's1')]);
    expect(_ids(found.items!), containsAll(['a1', 's2']));
  });

  test('requiredOutfit: capo fuori meteo proposto lo stesso con avviso', () {
    final wardrobe = [
      _g('t1', 'top', warmth: 2),
      _g('t2', 'top', warmth: 2),
      _g('b1', 'bottom', warmth: 2),
      _g('b2', 'bottom', warmth: 2),
      _g('s1', 'shoes', warmth: 2),
      _g('w1', 'top', warmth: 5),
    ];
    const hot = WeatherSummary(
        temperatureC: 28, description: 'sereno', feelsLikeC: 28, minC: 24, maxC: 30, precipitationProbability: 0);
    final cov = coverage(wardrobe, hot);
    expect(_ids(cov.eligible), isNot(contains('w1')));
    final out = requiredOutfit(cov, wardrobe.last);
    expect(_ids(out.outfit), contains('w1'));
    expect(out.warnings, isNotEmpty);
    expect(out.warnings.first, contains('w1'));
    expect(out.message, isNull);
  });

  test('requiredOutfit: outfit impossibile -> vuoto con messaggio', () {
    final wardrobe = [_g('t1', 'top'), _g('b1', 'bottom'), _g('s1', 'shoes')];
    final cov = coverage(wardrobe, null, forbidden: [('t1', 'b1')]);
    final out = requiredOutfit(cov, wardrobe.first, forbidden: [('t1', 'b1')]);
    expect(out.outfit, isEmpty);
    expect(out.message, isNotNull);
    expect(out.message, contains('t1'));
  });

  test('containsItem scarta un outfit senza il capo', () {
    final outfit = [_g('t1', 'top'), _g('b1', 'bottom')];
    expect(containsItem(outfit, 't1'), isTrue);
    expect(containsItem(outfit, 'x'), isFalse);
  });

  test('senza requiredItemId, order e dressFirst il risultato è quello di composeOutfit', () {
    final wardrobes = <List<Item>>[
      _wardrobe,
      [_g('t1', 'top', lastWornAt: '2026-12-01'), _g('t2', 'top'), _g('b1', 'bottom'), _g('s1', 'shoes')],
      [_g('d1', 'dress'), _g('s1', 'shoes'), _g('o1', 'outerwear')],
    ];
    for (final w in wardrobes) {
      for (final rules in [_rules(), _rules(outerwear: 'obbligatorio')]) {
        final a = composeOutfit(w, rules);
        final b = findCombination(w, rules, requiredItemId: null, dressFirst: false).items ?? const <Item>[];
        expect(_ids(b), _ids(a));
      }
    }
  });
}
