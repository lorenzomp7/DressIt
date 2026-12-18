import 'dart:math';

import 'package:dressit/models.dart';
import 'package:dressit/stylist/colour_harmony.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/shuffle.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item _g(String id, String category, {String? colour}) =>
    Item.fromJson({...itemJson(id, category: category, name: id), 'colors': colour == null ? const [] : [colour]});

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
  for (var i = 1; i <= 3; i++) _g('t$i', 'top'),
  for (var i = 1; i <= 3; i++) _g('b$i', 'bottom'),
  _g('s1', 'shoes'),
  _g('s2', 'shoes'),
  _g('o1', 'outerwear'),
];

void _valid(List<Item> outfit, List<Item> eligible, LayeringRules rules, List<ForbiddenPairAlias> forbidden) {
  for (final i in outfit) {
    expect(eligible.any((e) => e.id == i.id), isTrue);
  }
  final cats = [for (final i in outfit) i.category];
  expect(cats.contains('dress') || (cats.contains('top') && cats.contains('bottom')), isTrue);
  expect(cats.contains('shoes'), isTrue);
  if (rules.outerwear == 'obbligatorio') expect(cats.contains('outerwear'), isTrue);
  final ids = _ids(outfit);
  for (final (a, b) in forbidden) {
    expect(ids.contains(a) && ids.contains(b), isFalse);
  }
}

typedef ForbiddenPairAlias = (String, String);

void main() {
  test('stesso seme, stesso risultato; outfit validi, senza doppioni e senza chiavi escluse', () {
    final rules = _rules(outerwear: 'obbligatorio');
    final forbidden = [('t1', 'b1')];
    final a = shuffledOutfits(_wardrobe, rules, random: Random(3), forbidden: forbidden);
    final b = shuffledOutfits(_wardrobe, rules, random: Random(3), forbidden: forbidden);
    expect([for (final o in a) outfitKey(o)], [for (final o in b) outfitKey(o)]);
    expect(a, isNotEmpty);
    final keys = {for (final o in a) outfitKey(o)};
    expect(keys.length, a.length);
    for (final o in a) {
      _valid(o, _wardrobe, rules, forbidden);
    }
    final excluded = {outfitKey(a.first)};
    final c = shuffledOutfits(_wardrobe, rules, random: Random(3), forbidden: forbidden, exclude: excluded);
    for (final o in c) {
      expect(excluded.contains(outfitKey(o)), isFalse);
    }
  });

  test('chiamate ripetute con exclude crescente danno almeno 2 outfit diversi', () {
    final rules = _rules();
    final random = Random(11);
    final seen = <String>{};
    for (var i = 0; i < 4; i++) {
      final list = shuffledOutfits(_wardrobe, rules, random: random, exclude: seen);
      if (list.isEmpty) break;
      seen.add(outfitKey(list.first));
    }
    expect(seen.length, greaterThanOrEqualTo(2));
    for (var seed = 0; seed < 5; seed++) {
      final all = {
        for (final o in shuffledOutfits(_wardrobe, rules, random: Random(seed))) outfitKey(o),
      };
      expect(all.length, greaterThanOrEqualTo(2), reason: 'seme $seed');
    }
  });

  double score(List<Item> o) => colourScore(o) ?? unknownColourScore;

  test('i risultati sono ordinati per punteggio colori non crescente', () {
    final wardrobe = [
      _g('t1', 'top', colour: 'arancione'),
      _g('t2', 'top', colour: 'viola'),
      _g('t3', 'top'),
      _g('b1', 'bottom', colour: 'blu'),
      _g('b2', 'bottom', colour: 'nero'),
      _g('s1', 'shoes', colour: 'nero'),
    ];
    for (var seed = 0; seed < 5; seed++) {
      final list = shuffledOutfits(wardrobe, _rules(), random: Random(seed));
      expect(list, isNotEmpty);
      for (var i = 1; i < list.length; i++) {
        expect(score(list[i - 1]), greaterThanOrEqualTo(score(list[i])), reason: 'seme $seed');
      }
      expect(score(list.first), greaterThanOrEqualTo(score(list.last)));
    }
  });

  test('con requiredItemId ogni outfit contiene il capo', () {
    for (final id in ['t2', 'b3', 's2', 'o1']) {
      final list = shuffledOutfits(_wardrobe, _rules(), random: Random(5), requiredItemId: id);
      expect(list, isNotEmpty, reason: id);
      for (final o in list) {
        expect(_ids(o), contains(id));
      }
    }
  });

  test('una sola combinazione ed exclude = quella: lista vuota', () {
    final wardrobe = [_g('t1', 'top'), _g('b1', 'bottom'), _g('s1', 'shoes')];
    final only = shuffledOutfits(wardrobe, _rules(), random: Random(1));
    expect(only.length, 1);
    expect(shuffledOutfits(wardrobe, _rules(), random: Random(1), exclude: {outfitKey(only.first)}), isEmpty);
  });

  test('N tocchi danno N combinazioni distinte prima della prima ripetizione (3 top, 3 bottom, 2 scarpe)', () {
    final eligible = [
      for (var i = 1; i <= 3; i++) _g('t$i', 'top'),
      for (var i = 1; i <= 3; i++) _g('b$i', 'bottom'),
      _g('s1', 'shoes'),
      _g('s2', 'shoes'),
    ];
    for (var seed = 1; seed <= 20; seed++) {
      final random = Random(seed);
      final seen = <String>{};
      var current = outfitKey(composeOutfit(eligible, _rules()));
      for (var tap = 1; tap <= 17; tap++) {
        seen.add(current);
        final next = shuffledOutfits(eligible, _rules(), random: random, exclude: seen);
        expect(next, isNotEmpty, reason: 'seme $seed, tocco $tap: ne restano ${18 - seen.length} mai viste');
        current = outfitKey(next.first);
        expect(seen.contains(current), isFalse, reason: 'seme $seed, tocco $tap: ripetuta');
      }
      seen.add(current);
      expect(seen.length, 18);
      expect(shuffledOutfits(eligible, _rules(), random: random, exclude: seen), isEmpty);
    }
  });
}
