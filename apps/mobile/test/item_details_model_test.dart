import 'package:dressit/models.dart';
import 'package:flutter_test/flutter_test.dart';

Item _base() => const Item(
      id: 'a',
      imageUrl: '',
      name: 'Prova',
      category: 'top',
      subcategory: 'maglione',
      colors: [],
      pattern: '',
      material: '',
      seasons: [],
      formality: 'casual',
      warmth: 3,
      tags: [],
      description: '',
      lastWornAt: null,
      createdAt: '2026-01-01T00:00:00Z',
      brand: 'Marca',
      size: 'M',
      notes: 'Una nota',
      care: 'A 30 gradi',
    );

void main() {
  test('normalizeDetail: vuoto o non testo è null, spazi tolti, lunghezza tagliata', () {
    expect(normalizeDetail(null, 60), isNull);
    expect(normalizeDetail(5, 60), isNull);
    expect(normalizeDetail('', 60), isNull);
    expect(normalizeDetail('   ', 60), isNull);
    expect(normalizeDetail('  Zara  ', 60), 'Zara');
    expect(normalizeDetail('a' * 100, 60), 'a' * 60);
    expect(normalizeDetail('${'a' * 59} bbb', 60), 'a' * 59);
    expect([maxBrandLength, maxSizeLength, maxNotesLength, maxCareLength], [60, 20, 500, 200]);
  });

  test('fromJson normalizza i quattro dettagli', () {
    final item = Item.fromJson({'id': 'x', 'brand': ' Zara ', 'size': '', 'notes': 'n' * 600, 'care': 3});
    expect(item.brand, 'Zara');
    expect(item.size, isNull);
    expect(item.notes!.length, maxNotesLength);
    expect(item.care, isNull);
  });

  test('ogni with* e copyWith conserva marca, taglia, note e cura', () {
    final variants = <String, Item>{
      'copyWith': _base().copyWith(name: 'Altro', status: itemStatusLavanderia),
      'withLove': _base().withLove(2),
      'withStoredUntil': _base().withStoredUntil('2026-12-01'),
      'withLastWornAt': _base().withLastWornAt('2026-11-01'),
      'withTemperatureLimits': _base().withTemperatureLimits(minC: 1, maxC: 9),
      'withPurchase': _base().withPurchase(priceCents: 1000),
    };
    for (final e in variants.entries) {
      expect([e.value.brand, e.value.size, e.value.notes, e.value.care], ['Marca', 'M', 'Una nota', 'A 30 gradi'],
          reason: e.key);
    }
  });

  test('withDetails sostituisce, normalizza e può azzerare', () {
    final changed = _base().withDetails(brand: '  Nuova ', size: null, notes: '   ', care: 'Lavare a mano');
    expect(changed.brand, 'Nuova');
    expect(changed.size, isNull);
    expect(changed.notes, isNull);
    expect(changed.care, 'Lavare a mano');
    expect(changed.name, 'Prova');
    expect(_base().withDetails().brand, isNull);
  });
}
