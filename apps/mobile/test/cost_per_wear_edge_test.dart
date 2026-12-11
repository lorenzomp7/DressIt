// Casi limite del costo per utilizzo: arrotondamento, lettura di prezzo e data, ordinamento con
// valute miste, parità e valori a zero.
import 'package:dressit/cost_per_wear.dart';
import 'package:dressit/models.dart';
import 'package:dressit/wardrobe_filter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item item(String id, {int? price, int wears = 1, String? currency}) =>
    Item.fromJson({...itemJson(id, priceCents: price, currency: currency), 'wearCount': wears});

List<String> ids(List<Item> items) => [for (final i in items) i.id];

void main() {
  group('arrotondamento', () {
    test('la metà sale: 1 centesimo in 2 giorni = 1, 5 in 2 = 3; sotto la metà scende', () {
      expect(item('a', price: 1, wears: 2).costPerWearCents, 1);
      expect(item('a', price: 5, wears: 2).costPerWearCents, 3);
      expect(item('a', price: 1, wears: 3).costPerWearCents, 0);
      expect(item('a', price: 2, wears: 3).costPerWearCents, 1);
    });

    test('un utilizzo solo: costo = prezzo; prezzo massimo non va in overflow', () {
      expect(item('a', price: 5990, wears: 1).costPerWearCents, 5990);
      expect(item('a', price: maxPriceCents, wears: 1).costPerWearCents, maxPriceCents);
      expect(item('a', price: maxPriceCents, wears: 3).costPerWearCents, 33333333);
      expect(item('a', price: maxPriceCents, wears: 100000).costPerWearCents, 1000);
    });

    test('wearCount negativo o non intero dal JSON: nessun valore, niente eccezioni', () {
      expect(Item.fromJson({...itemJson('a', priceCents: 100), 'wearCount': -2}).costPerWearCents, isNull);
      expect(Item.fromJson({...itemJson('a', priceCents: 100), 'wearCount': 'x'}).costPerWearCents, isNull);
    });

    test('formatMoney: zero, massimo, centesimi con zero iniziale', () {
      expect(formatMoney(0, 'EUR'), '0,00 €');
      expect(formatMoney(100000000, 'EUR'), '1000000,00 €');
      expect(formatMoney(1005, 'GBP'), '10,05 GBP');
    });
  });

  group('parsePriceCents: casi limite', () {
    test('zeri iniziali, decimali corti, tabulazioni ai bordi', () {
      expect(parsePriceCents('007'), 700);
      expect(parsePriceCents('0,5'), 50);
      expect(parsePriceCents('1.5'), 150);
      expect(parsePriceCents('0,00'), 0);
      expect(parsePriceCents('\t60\n'), 6000);
      expect(parsePriceCents('1000000,00'), maxPriceCents);
      expect(parsePriceCents('1000000,0'), maxPriceCents);
    });

    test('cifre non ASCII, simboli, separatori doppi e numeri enormi sono rifiutati', () {
      for (final bad in [
        '٦٠', // cifre arabo-indiche
        '６０', // cifre a larghezza piena
        '60 €',
        '€60',
        '60\n5',
        '60,5,0',
        '60.5.0',
        '60,,5',
        '1 000',
        '999999999', // 9 cifre ma sopra il massimo
        '9999999999', // 10 cifre
        '1000000,001',
        'NaN',
        'Infinity',
        '0x10',
      ]) {
        expect(() => parsePriceCents(bad), throwsFormatException, reason: bad);
      }
    });
  });

  group('parsePurchaseDate: casi limite', () {
    final now = DateTime(2026, 12, 11, 23, 59);

    test('oggi è valido anche a fine giornata; domani no', () {
      expect(parsePurchaseDate('11/12/2026', now: now), '2026-12-11');
      expect(parsePurchaseDate('11/12/2026', now: DateTime(2026, 12, 11)), '2026-12-11');
      expect(() => parsePurchaseDate('12/12/2026', now: now), throwsFormatException);
    });

    test('bisestili: 2000 sì, 2100 no', () {
      expect(parsePurchaseDate('29/02/2000', now: now), '2000-02-29');
      expect(() => parsePurchaseDate('29/02/2100', now: DateTime(2200)), throwsFormatException);
    });

    test('giorno o mese a zero o fuori scala, separatori sbagliati, spazi interni, cifre non ASCII', () {
      for (final bad in [
        '0/1/2026',
        '1/0/2026',
        '32/1/2026',
        '31/04/2026',
        '1/13/2026',
        '2026/01/01',
        '1-1-2026',
        '1 /3/2025',
        '1/3/25',
        '1/3/20255',
        '１/３/2025',
        '١/٣/2025',
        '01/03/2025 10:00',
      ]) {
        expect(() => parsePurchaseDate(bad, now: now), throwsFormatException, reason: bad);
      }
    });

    test('lettura e scrittura sono inverse', () {
      final stored = parsePurchaseDate('5/6/2024', now: now);
      expect(stored, '2024-06-05');
      expect(formatPurchaseDate(stored), '05/06/2024');
      expect(parsePurchaseDate(formatPurchaseDate(stored), now: now), stored);
    });
  });

  group('ordinamento per costo per utilizzo: casi limite', () {
    test('lista vuota e un solo capo', () {
      expect(sortWardrobe(const [], WardrobeSort.costoPerUtilizzo), isEmpty);
      expect(ids(sortWardrobe([item('a')], WardrobeSort.costoPerUtilizzo)), ['a']);
    });

    test('costo 0 (prezzo 0 indossato) viene dopo i costi positivi e prima di chi non ha valore', () {
      final input = [item('senza'), item('zero', price: 0, wears: 2), item('basso', price: 100)];
      expect(ids(sortWardrobe(input, WardrobeSort.costoPerUtilizzo)), ['basso', 'zero', 'senza']);
    });

    test('lo stesso costo con prezzi e utilizzi diversi è una parità: resta l\'ordine originale', () {
      final input = [item('x', price: 600, wears: 3), item('y', price: 200, wears: 1), item('z', price: 400, wears: 2)];
      expect(ids(sortWardrobe(input, WardrobeSort.costoPerUtilizzo)), ['x', 'y', 'z']);
      expect(ids(sortWardrobe(input.reversed.toList(), WardrobeSort.costoPerUtilizzo)), ['z', 'y', 'x']);
    });

    test('valuta minuscola o non valida diventa EUR e si ordina con gli euro', () {
      final input = [
        item('usd', price: 900, currency: 'USD'),
        item('minuscola', price: 100, currency: 'usd'),
        item('eur', price: 500),
      ];
      expect(item('minuscola', price: 100, currency: 'usd').currency, 'EUR');
      expect(ids(sortWardrobe(input, WardrobeSort.costoPerUtilizzo)), ['eur', 'minuscola', 'usd']);
    });

    test('tre valute con lo stesso costo: EUR, poi alfabetico; un capo senza valore non si mescola', () {
      final input = [
        item('usd', price: 100, currency: 'USD'),
        item('senza-gbp', currency: 'GBP'),
        item('gbp', price: 100, currency: 'GBP'),
        item('eur', price: 100),
      ];
      expect(ids(sortWardrobe(input, WardrobeSort.costoPerUtilizzo)), ['eur', 'gbp', 'usd', 'senza-gbp']);
    });

    test('ordinare due volte dà lo stesso risultato e l\'input non cambia', () {
      final input = [item('a', price: 100), item('b', price: 900), item('c'), item('d', price: 900)];
      final once = sortWardrobe(input, WardrobeSort.costoPerUtilizzo);
      expect(ids(once), ['b', 'd', 'a', 'c']);
      expect(ids(sortWardrobe(once, WardrobeSort.costoPerUtilizzo)), ids(once));
      expect(ids(input), ['a', 'b', 'c', 'd']);
    });
  });
}
