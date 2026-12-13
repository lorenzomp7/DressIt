// Item: «Quanto lo ami» (1-3) e «In magazzino fino al»: normalizzazione e conservazione nei costruttori.
import 'package:dressit/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test('love: solo interi da 1 a 3, il resto è assente', () {
    for (final v in [1, 2, 3]) {
      expect(Item.fromJson({...itemJson('a'), 'love': v}).love, v);
    }
    for (final v in <Object?>[0, 4, -1, 2.5, 'x', null, double.nan]) {
      expect(Item.fromJson({...itemJson('a'), 'love': v}).love, isNull, reason: '$v');
    }
    expect(Item.fromJson(itemJson('a')).love, isNull);
  });

  test('storedUntil: solo giorni YYYY-MM-DD che esistono', () {
    expect(Item.fromJson({...itemJson('a'), 'storedUntil': '2027-02-28'}).storedUntil, '2027-02-28');
    for (final v in <Object?>['2027-02-30', '2027-13-01', '13/01/2027', '2027-1-3', '', 5, null]) {
      expect(Item.fromJson({...itemJson('a'), 'storedUntil': v}).storedUntil, isNull, reason: '$v');
    }
  });

  test('withLove e withStoredUntil sostituiscono (anche con null) e normalizzano', () {
    final item = Item.fromJson(itemJson('a', love: 2, storedUntil: '2027-01-13'));
    expect(item.withLove(3).love, 3);
    expect(item.withLove(null).love, isNull);
    expect(item.withLove(7).love, isNull);
    expect(item.withLove(3).storedUntil, '2027-01-13');
    expect(item.withStoredUntil('2027-05-01').storedUntil, '2027-05-01');
    expect(item.withStoredUntil(null).storedUntil, isNull);
    expect(item.withStoredUntil('2027-02-30').storedUntil, isNull);
    expect(item.withStoredUntil(null).love, 2);
  });

  test('copyWith, withPurchase e withTemperatureLimits conservano love e magazzino', () {
    final item = Item.fromJson(itemJson('a', love: 3, storedUntil: '2027-01-13', minTempC: 2, maxTempC: 12));
    for (final changed in [
      item.copyWith(name: 'Altro', status: itemStatusLavanderia, pausedForStylist: true),
      item.withPurchase(priceCents: 1000, currency: 'EUR', purchasedOn: '2026-10-01'),
      item.withTemperatureLimits(minC: 0, maxC: 20),
      item.withLove(3),
      item.withStoredUntil('2027-01-13'),
    ]) {
      expect(changed.love, 3);
      expect(changed.storedUntil, '2027-01-13');
    }
    // E gli altri campi non vengono persi da withLove / withStoredUntil.
    final other = item.withLove(1).withStoredUntil(null);
    expect(other.minTempC, 2);
    expect(other.maxTempC, 12);
    expect(other.name, item.name);
  });

  test('storedOn confronta i giorni come testo', () {
    final item = Item.fromJson(itemJson('a', storedUntil: '2026-12-20'));
    expect(item.storedOn('2026-12-20'), isTrue);
    expect(item.storedOn('2026-12-21'), isFalse);
    expect(item.storedOn('2026-11-30'), isTrue);
  });
}
