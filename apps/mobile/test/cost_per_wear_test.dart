import 'package:dressit/cost_per_wear.dart';
import 'package:dressit/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item item({int? price, int wears = 0, String currency = 'EUR'}) => Item.fromJson(
    {...itemJson('1', priceCents: price, currency: currency), 'wearCount': wears});

void main() {
  group('costo per utilizzo', () {
    test('6000 centesimi e 4 giorni: 1500 e «Costo per utilizzo: 15,00 €»', () {
      final i = item(price: 6000, wears: 4);
      expect(i.costPerWearCents, 1500);
      expect(costPerWearLabel(i), 'Costo per utilizzo: 15,00 €');
    });

    test('mai indossato o senza prezzo: nessun valore', () {
      expect(item(price: 6000, wears: 0).costPerWearCents, isNull);
      expect(costPerWearLabel(item(price: 6000, wears: 0)), isNull);
      expect(item(wears: 3).costPerWearCents, isNull);
      expect(costPerWearLabel(item(wears: 3)), isNull);
    });

    test('arrotonda all\'intero più vicino; prezzo 0 è valido', () {
      expect(item(price: 1000, wears: 3).costPerWearCents, 333);
      expect(item(price: 1000, wears: 6).costPerWearCents, 167);
      expect(costPerWearLabel(item(price: 0, wears: 2)), 'Costo per utilizzo: 0,00 €');
    });

    test('altre valute con il codice', () {
      expect(costPerWearLabel(item(price: 6000, wears: 4, currency: 'USD')), 'Costo per utilizzo: 15,00 USD');
      expect(formatMoney(5, 'EUR'), '0,05 €');
      expect(formatMoney(123456, 'CHF'), '1234,56 CHF');
    });
  });

  group('parsePriceCents', () {
    test('accetta i formati validi', () {
      expect(parsePriceCents('60'), 6000);
      expect(parsePriceCents('60,5'), 6050);
      expect(parsePriceCents('60.50'), 6050);
      expect(parsePriceCents(' 60,00 '), 6000);
      expect(parsePriceCents('0'), 0);
      expect(parsePriceCents('1000000'), 100000000);
      expect(parsePriceCents(''), isNull);
      expect(parsePriceCents('   '), isNull);
    });

    test('rifiuta il resto', () {
      for (final bad in ['abc', '-5', '+5', '1,234,5', '1.234,50', '60,555', '6 0', '60,', ',5', '1e3', '1000000,01', '99999999999']) {
        expect(() => parsePriceCents(bad), throwsFormatException, reason: bad);
      }
    });
  });

  group('parsePurchaseDate', () {
    final now = DateTime(2026, 12, 11, 15);

    test('accetta date valide, anche senza zeri e il 29 febbraio bisestile', () {
      expect(parsePurchaseDate('1/3/2025', now: now), '2025-03-01');
      expect(parsePurchaseDate('01/03/2025', now: now), '2025-03-01');
      expect(parsePurchaseDate('29/02/2024', now: now), '2024-02-29');
      expect(parsePurchaseDate('11/12/2026', now: now), '2026-12-11');
      expect(parsePurchaseDate('  ', now: now), isNull);
    });

    test('rifiuta date inesistenti, future e malformate', () {
      for (final bad in ['30/02/2026', '29/02/2025', '31/12/2099', '12/12/2026', '2026-01-01', '1/1/26', 'ieri']) {
        expect(() => parsePurchaseDate(bad, now: now), throwsFormatException, reason: bad);
      }
    });

    test('formatPurchaseDate è l\'inverso', () {
      expect(formatPurchaseDate('2025-03-01'), '01/03/2025');
      expect(formatPurchaseDate(null), '');
      expect(formatPurchaseDate('boh'), '');
    });
  });
}
