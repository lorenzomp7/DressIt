import 'package:dressit/models.dart';
import 'package:dressit/wardrobe_filter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item item(String id,
        {String category = 'top',
        String name = 'Maglia',
        List<String> seasons = const ['winter'],
        int warmth = 4,
        String? status}) =>
    Item.fromJson(itemJson(id, category: category, name: name, seasons: seasons, warmth: warmth, status: status));

List<String> ids(List<Item> items, WardrobeFilter f) => filterWardrobe(items, f).map((i) => i.id).toList();

void main() {
  final sample = [
    item('1', name: 'Maglione blu'),
    item('2', category: 'shoes', name: 'Sneaker', seasons: ['summer', 'spring'], warmth: 1),
    item('3', name: 'Felpa vecchia', status: 'archiviato'),
    item('4', category: 'bottom', name: 'Jeans', status: 'lavanderia', seasons: [], warmth: 3),
    item('5', category: 'outerwear', name: 'Giacca', status: 'prestato', seasons: ['autumn'], warmth: 5),
  ];

  test('filtro di default: tutti tranne gli archiviati, ordine mantenuto', () {
    const f = WardrobeFilter();
    expect(f.activeCount, 0);
    expect(ids(sample, f), ['1', '2', '4', '5']);
  });

  test('archiviati: solo quelli, il filtro stato è ignorato', () {
    final f = const WardrobeFilter().copyWith(category: wardrobeFilterArchived, statuses: {'lavanderia'});
    expect(ids(sample, f), ['3']);
  });

  test('categoria', () {
    expect(ids(sample, const WardrobeFilter(category: 'shoes')), ['2']);
  });

  test('stati multipli', () {
    expect(ids(sample, const WardrobeFilter(statuses: {'lavanderia', 'prestato'})), ['4', '5']);
    expect(ids(sample, const WardrobeFilter(statuses: {'disponibile'})), ['1', '2']);
  });

  test('stagioni: capo senza stagioni passa sempre', () {
    expect(ids(sample, const WardrobeFilter(seasons: {'summer'})), ['2', '4']);
    expect(ids(sample, const WardrobeFilter(seasons: {'winter', 'autumn'})), ['1', '4', '5']);
  });

  test('calore: limiti inclusi e valori fuori scala portati in 1-5', () {
    expect(ids(sample, const WardrobeFilter(warmthMin: 3, warmthMax: 4)), ['1', '4']);
    expect(ids(sample, const WardrobeFilter(warmthMin: 1, warmthMax: 1)), ['2']);
    final odd = [item('a', warmth: 0), item('b', warmth: 9)];
    expect(ids(odd, const WardrobeFilter(warmthMin: 1, warmthMax: 1)), ['a']);
    expect(ids(odd, const WardrobeFilter(warmthMin: 5, warmthMax: 5)), ['b']);
  });

  test('filtri combinati in AND', () {
    final f = const WardrobeFilter(
        seasons: {'winter'}, statuses: {'disponibile', 'lavanderia'}, warmthMin: 3, query: 'MAGLI');
    expect(ids(sample, f), ['1']);
    expect(ids(sample, f.copyWith(category: 'shoes')), isEmpty);
  });

  test('ricerca: maiuscole, accenti, spazi, vuota', () {
    final items = [item('1', name: 'Gonna  Plissé'), item('2', name: 'Camicia')];
    expect(ids(items, const WardrobeFilter(query: 'PLISSE')), ['1']);
    expect(ids(items, const WardrobeFilter(query: '  gonna plissè ')), ['1']);
    expect(ids(items, const WardrobeFilter(query: '   ')), ['1', '2']);
    expect(ids(items, const WardrobeFilter(query: '')), ['1', '2']);
    expect(ids(items, const WardrobeFilter(query: 'zzz')), isEmpty);
  });

  test('capi orfani: da 0 a 2 combinazioni, 3 no, senza conteggio no', () {
    final items = [item('a'), item('b'), item('c'), item('d'), item('e'), item('f', status: 'archiviato')];
    final combinations = <String, int?>{'a': 0, 'b': 2, 'c': 3, 'd': null, 'f': 1};
    const f = WardrobeFilter(orphansOnly: true);
    expect(filterWardrobe(items, f, combinations: combinations).map((i) => i.id), ['a', 'b']);
    // Senza il filtro passano tutti i non archiviati.
    expect(filterWardrobe(items, const WardrobeFilter(), combinations: combinations).length, 5);
    // In vista Archiviati il filtro è ignorato.
    expect(
        filterWardrobe(items, f.copyWith(category: wardrobeFilterArchived), combinations: combinations)
            .map((i) => i.id),
        ['f']);
  });

  test('capi orfani: conta in activeCount (non in Archiviati), copyWith lo conserva', () {
    expect(const WardrobeFilter(orphansOnly: true).activeCount, 1);
    expect(const WardrobeFilter(orphansOnly: true, seasons: {'summer'}).activeCount, 2);
    expect(const WardrobeFilter(orphansOnly: true, category: wardrobeFilterArchived).activeCount, 0);
    expect(const WardrobeFilter(orphansOnly: true).copyWith(query: 'a').orphansOnly, isTrue);
    expect(const WardrobeFilter(orphansOnly: true).copyWith(orphansOnly: false).orphansOnly, isFalse);
  });

  test('normalizeSearch', () {
    expect(normalizeSearch('  Città  É\tÙ  '), 'citta e u');
    expect(normalizeSearch('Perché'), 'perche');
    expect(normalizeSearch(''), '');
  });

  test('activeCount conta stato, stagione e calore; categoria e ricerca no', () {
    expect(const WardrobeFilter(category: 'top', query: 'a').activeCount, 0);
    expect(const WardrobeFilter(statuses: {'prestato'}).activeCount, 1);
    expect(const WardrobeFilter(statuses: {'prestato'}, seasons: {'summer'}).activeCount, 2);
    expect(const WardrobeFilter(warmthMin: 2).activeCount, 1);
    expect(const WardrobeFilter(warmthMax: 4).activeCount, 1);
    expect(
        const WardrobeFilter(statuses: {'prestato'}, seasons: {'summer'}, warmthMin: 2, warmthMax: 3).activeCount, 3);
    // In vista Archiviati lo stato è ignorato e non conta.
    expect(const WardrobeFilter(category: wardrobeFilterArchived, statuses: {'prestato'}).activeCount, 0);
    expect(
        const WardrobeFilter(category: wardrobeFilterArchived, statuses: {'prestato'}, seasons: {'summer'})
            .activeCount,
        1);
  });
}
