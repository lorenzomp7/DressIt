import 'package:dressit/models.dart';
import 'package:dressit/wardrobe_filter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item item(String id, {int? price, int wears = 1, String currency = 'EUR', String category = 'top'}) => Item.fromJson({
      ...itemJson(id, category: category, priceCents: price, currency: currency),
      'wearCount': wears,
    });

List<String> ids(List<Item> items) => [for (final i in items) i.id];

void main() {
  test('recenti: ordine invariato (copia)', () {
    final input = [item('a', price: 100), item('b', price: 900)];
    final out = sortWardrobe(input, WardrobeSort.recenti);
    expect(ids(out), ['a', 'b']);
    expect(identical(out, input), isFalse);
  });

  test('costo per utilizzo: dal più alto, senza valore in fondo', () {
    final input = [
      item('senza'),
      item('basso', price: 1000),
      item('mai', price: 5000, wears: 0),
      item('alto', price: 9000),
    ];
    expect(ids(sortWardrobe(input, WardrobeSort.costoPerUtilizzo)), ['alto', 'basso', 'senza', 'mai']);
  });

  test('parità: resta l\'ordine originale, anche con molti capi', () {
    final input = [for (var i = 0; i < 40; i++) item('c$i', price: i.isEven ? 1000 : null)];
    final sorted = sortWardrobe(input, WardrobeSort.costoPerUtilizzo);
    expect(ids(sorted), [
      for (var i = 0; i < 40; i += 2) 'c$i',
      for (var i = 1; i < 40; i += 2) 'c$i',
    ]);
  });

  test('gruppi per valuta: EUR prima, poi le altre in ordine alfabetico', () {
    final input = [
      item('usd-alto', price: 99900, currency: 'USD'),
      item('chf', price: 500, currency: 'CHF'),
      item('eur-basso', price: 100),
      item('usd-basso', price: 100, currency: 'USD'),
      item('eur-alto', price: 800),
    ];
    expect(ids(sortWardrobe(input, WardrobeSort.costoPerUtilizzo)),
        ['eur-alto', 'eur-basso', 'chf', 'usd-alto', 'usd-basso']);
  });

  test('più versatili: conteggio decrescente, null in fondo, parità = ordine di partenza', () {
    final input = [item('senza'), item('a'), item('b'), item('c'), item('nuovo')];
    final combinations = <String, int?>{'a': 3, 'b': 8, 'c': 3, 'senza': null};
    final out = sortWardrobe(input, WardrobeSort.versatili, combinations: combinations);
    expect(ids(out), ['b', 'a', 'c', 'senza', 'nuovo']);
    expect(ids(input), ['senza', 'a', 'b', 'c', 'nuovo']);
  });

  test('più versatili senza mappa: ordine invariato', () {
    final input = [item('a'), item('b')];
    expect(ids(sortWardrobe(input, WardrobeSort.versatili)), ['a', 'b']);
  });

  test('non modifica l\'input e si combina con il filtro', () {
    final input = [
      item('a', price: 100, category: 'top'),
      item('b', price: 900, category: 'bottom'),
      item('c', price: 500, category: 'top'),
    ];
    final filtered = filterWardrobe(input, const WardrobeFilter(category: 'top'));
    expect(ids(sortWardrobe(filtered, WardrobeSort.costoPerUtilizzo)), ['c', 'a']);
    sortWardrobe(input, WardrobeSort.costoPerUtilizzo);
    expect(ids(input), ['a', 'b', 'c']);
  });
}
