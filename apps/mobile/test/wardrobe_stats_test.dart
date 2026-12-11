// Statistiche dell'armadio: logica pura su capi sintetici, giorno «oggi» fissato all'11/12/2026.
import 'package:dressit/models.dart';
import 'package:dressit/wardrobe_stats.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

final _today = DateTime(2026, 12, 11, 9, 30);

Item _item(
  String id, {
  int wear = 0,
  String? last,
  String status = itemStatusDisponibile,
  String category = 'top',
  List<String> colors = const ['blu'],
  int? price,
  String? currency,
}) =>
    Item.fromJson({
      ...itemJson(id, name: 'Capo $id', category: category, status: status, priceCents: price, currency: currency),
      'colors': colors,
      'wearCount': wear,
      'lastWornAt': last,
    });

List<String> _ids(Iterable<Item> items) => [for (final i in items) i.id];

WardrobeStats _stats(List<Item> items, {DateTime? today, int topN = statsTopN}) =>
    WardrobeStats.compute(items, today: today ?? _today, topN: topN);

void main() {
  test('armadio vuoto: tutto vuoto e nessuna percentuale', () {
    final s = _stats([]);
    expect(s.totalItems, 0);
    expect(s.percentWornInRecentDays, isNull);
    expect(s.wornInRecentDays, 0);
    expect(s.mostWorn, isEmpty);
    expect(s.leastWorn, isEmpty);
    expect(s.notWornInIdleDays, isEmpty);
    expect(s.byCategory, isEmpty);
    expect(s.byColor, isEmpty);
    expect(s.costPerWear, isEmpty);
  });

  test('i capi archiviati sono esclusi ovunque; lavanderia e prestato contano', () {
    final s = _stats([
      _item('a', wear: 9, last: '2026-12-10', status: itemStatusArchiviato, price: 1000, category: 'shoes'),
      _item('b', wear: 1, last: '2026-12-10', status: itemStatusLavanderia, price: 1000),
      _item('c', status: itemStatusPrestato, colors: ['rosso']),
    ]);
    expect(s.totalItems, 2);
    expect(_ids(s.mostWorn), ['b']);
    expect(_ids(s.leastWorn), ['c', 'b']);
    expect(_ids(s.notWornInIdleDays), ['c']);
    expect(s.wornInRecentDays, 1);
    expect([for (final c in s.byCategory) c.key], ['top']);
    expect([for (final c in s.byColor) c.key], ['blu', 'rosso']);
    expect(_ids([s.costPerWear.single.best]), ['b']);
  });

  group('finestre', () {
    test('30 giorni: l\'11/11 è fuori, il 12/11 è dentro', () {
      expect(_stats([_item('a', wear: 1, last: '2026-11-12')]).wornInRecentDays, 1);
      expect(_stats([_item('a', wear: 1, last: '2026-11-11')]).wornInRecentDays, 0);
    });

    test('90 giorni: il 12/09 è fuori (non usato), il 13/09 è dentro', () {
      expect(_ids(_stats([_item('a', wear: 1, last: '2026-09-12')]).notWornInIdleDays), ['a']);
      expect(_stats([_item('a', wear: 1, last: '2026-09-13')]).notWornInIdleDays, isEmpty);
    });

    test('attraversa il cambio di mese e di anno (5 gennaio 2027)', () {
      final today = DateTime(2027, 1, 5);
      expect(_stats([_item('a', wear: 1, last: '2026-12-07')], today: today).wornInRecentDays, 1);
      expect(_stats([_item('a', wear: 1, last: '2026-12-06')], today: today).wornInRecentDays, 0);
      expect(_stats([_item('a', wear: 1, last: '2026-10-08')], today: today).notWornInIdleDays, isEmpty);
      expect(_ids(_stats([_item('a', wear: 1, last: '2026-10-07')], today: today).notWornInIdleDays), ['a']);
    });

    test('29 febbraio 2028', () {
      final today = DateTime(2028, 2, 29);
      expect(_stats([_item('a', wear: 1, last: '2028-01-31')], today: today).wornInRecentDays, 1);
      expect(_stats([_item('a', wear: 1, last: '2028-01-30')], today: today).wornInRecentDays, 0);
      expect(_stats([_item('a', wear: 1, last: '2027-12-02')], today: today).notWornInIdleDays, isEmpty);
      expect(_ids(_stats([_item('a', wear: 1, last: '2027-12-01')], today: today).notWornInIdleDays), ['a']);
    });

    test('cambio d\'ora: il 28 ottobre 2026 la finestra di 30 giorni parte dal 29 settembre', () {
      final today = DateTime(2026, 10, 28, 0, 30);
      expect(_stats([_item('a', wear: 1, last: '2026-09-29')], today: today).wornInRecentDays, 1);
      expect(_stats([_item('a', wear: 1, last: '2026-09-28')], today: today).wornInRecentDays, 0);
    });

    test('giorno del cambio d\'ora (25 ottobre 2026, ora solare): 30 giorni dal 26/09, 90 dal 28/07', () {
      final today = DateTime(2026, 10, 25, 12);
      expect(_stats([_item('a', wear: 1, last: '2026-09-26')], today: today).wornInRecentDays, 1);
      expect(_stats([_item('a', wear: 1, last: '2026-09-25')], today: today).wornInRecentDays, 0);
      expect(_stats([_item('a', wear: 1, last: '2026-07-28')], today: today).notWornInIdleDays, isEmpty);
      expect(_ids(_stats([_item('a', wear: 1, last: '2026-07-27')], today: today).notWornInIdleDays), ['a']);
    });

    test('giorno del cambio d\'ora (29 marzo 2026, ora legale): 30 giorni dal 28/02', () {
      final today = DateTime(2026, 3, 29, 3, 30);
      expect(_stats([_item('a', wear: 1, last: '2026-02-28')], today: today).wornInRecentDays, 1);
      expect(_stats([_item('a', wear: 1, last: '2026-02-27')], today: today).wornInRecentDays, 0);
    });

    test('oggi a mezzanotte e a fine giornata: stessa finestra', () {
      for (final t in [DateTime(2026, 12, 11), DateTime(2026, 12, 11, 23, 59, 59)]) {
        expect(_stats([_item('a', wear: 1, last: '2026-11-12')], today: t).wornInRecentDays, 1);
        expect(_stats([_item('a', wear: 1, last: '2026-11-11')], today: t).wornInRecentDays, 0);
      }
    });

    test('un giorno futuro conta come usato', () {
      final s = _stats([_item('a', wear: 1, last: '2026-12-25')]);
      expect(s.wornInRecentDays, 1);
      expect(s.notWornInIdleDays, isEmpty);
    });

    test('mai indossato: non usato; la data di creazione non conta', () {
      final s = _stats([_item('a')]);
      expect(s.wornInRecentDays, 0);
      expect(_ids(s.notWornInIdleDays), ['a']);
    });
  });

  group('classifiche', () {
    test('più indossati decrescente e meno indossati crescente, con limite topN', () {
      final items = [
        _item('a', wear: 3, last: '2026-12-01'),
        _item('b', wear: 7, last: '2026-12-01'),
        _item('c'),
        _item('d', wear: 1, last: '2026-12-01'),
      ];
      final s = _stats(items, topN: 2);
      expect(_ids(s.mostWorn), ['b', 'a']);
      expect(_ids(s.leastWorn), ['c', 'd']);
      final all = _stats(items);
      expect(_ids(all.leastWorn), ['c', 'd', 'a', 'b']);
    });

    test('pari merito: ultimo utilizzo più recente, poi posizione nella lista', () {
      final s = _stats([
        _item('a', wear: 2, last: '2026-11-01'),
        _item('b', wear: 2, last: '2026-12-01'),
        _item('c', wear: 2, last: '2026-12-01'),
        _item('d'),
        _item('e'),
      ]);
      expect(_ids(s.mostWorn), ['b', 'c', 'a']);
      expect(_ids(s.leastWorn), ['d', 'e', 'b', 'c', 'a']);
    });

    test('«non indossati»: prima i mai indossati, poi il meno recente', () {
      final s = _stats([
        _item('a', wear: 1, last: '2026-06-01'),
        _item('b'),
        _item('c', wear: 1, last: '2026-05-01'),
      ]);
      expect(_ids(s.notWornInIdleDays), ['b', 'c', 'a']);
    });

    test('la classifica mostra l\'intero storico, non solo le finestre', () {
      final s = _stats([_item('a', wear: 4, last: '2025-01-01')]);
      expect(_ids(s.mostWorn), ['a']);
    });
  });

  test('percentuali intere arrotondate: 1/3 -> 33, 2/3 -> 67, 1/1 -> 100', () {
    final third = _stats([_item('a', wear: 1, last: '2026-12-10'), _item('b'), _item('c')]);
    expect(third.percentWornInRecentDays, 33);
    final twoThirds =
        _stats([_item('a', wear: 1, last: '2026-12-10'), _item('b', wear: 1, last: '2026-12-10'), _item('c')]);
    expect(twoThirds.percentWornInRecentDays, 67);
    expect(twoThirds.byCategory.single.percent, 100);
    expect(_stats([_item('a', wear: 1, last: '2026-12-10')]).percentWornInRecentDays, 100);
  });

  test('categorie: ordine di categoryLabels, sconosciute alfabetiche in fondo', () {
    final s = _stats([
      _item('1', category: 'zaino'),
      _item('2', category: 'shoes'),
      _item('3', category: 'top'),
      _item('4', category: 'abito-strano'),
      _item('5', category: 'top'),
    ]);
    expect([for (final c in s.byCategory) c.key], ['top', 'shoes', 'abito-strano', 'zaino']);
    expect(s.byCategory.first.label, categoryLabel('top'));
    expect(s.byCategory.first.count, 2);
    expect(s.byCategory.first.percent, 40);
    expect(s.byCategory[2].label, 'abito-strano');
  });

  test('colori: unificati (spazi, maiuscole), una volta per capo, «Senza colore», ordine per conteggio', () {
    final s = _stats([
      _item('1', colors: [' Blu ', 'blu', 'BLU  scuro']),
      _item('2', colors: ['blu', 'rosso']),
      _item('3', colors: []),
      _item('4', colors: ['  ']),
      _item('5', colors: ['blu   scuro']),
    ]);
    expect([for (final c in s.byColor) '${c.label}:${c.count}'],
        ['Senza colore:2', 'blu:2', 'blu scuro:2', 'rosso:1']);
    expect(s.byColor.first.percent, 40);
  });

  group('costo per utilizzo', () {
    test('euro prima delle altre valute, poi alfabetico; mai indossato escluso; prezzo 0 incluso', () {
      final s = _stats([
        _item('usd1', wear: 1, last: '2026-12-01', price: 5000, currency: 'USD'),
        _item('eur1', wear: 2, last: '2026-12-01', price: 6000),
        _item('eur2', wear: 1, last: '2026-12-01', price: 0),
        _item('chf', wear: 1, last: '2026-12-01', price: 100, currency: 'CHF'),
        _item('mai', price: 99999),
      ]);
      expect([for (final c in s.costPerWear) c.currency], ['EUR', 'CHF', 'USD']);
      final eur = s.costPerWear.first;
      expect(eur.best.id, 'eur2');
      expect(eur.worst.id, 'eur1');
      expect(eur.best.costPerWearCents, 0);
      expect(eur.worst.costPerWearCents, 3000);
    });

    test('un solo capo: best e worst sono lo stesso capo e usano costPerWearCents', () {
      final item = _item('a', wear: 4, last: '2026-12-01', price: 6000);
      final c = _stats([item]).costPerWear.single;
      expect(identical(c.best, c.worst), isTrue);
      expect(c.best.costPerWearCents, item.costPerWearCents);
      expect(c.best.costPerWearCents, 1500);
    });

    test('pari costo: vince il primo della lista; archiviati e senza prezzo non contano', () {
      final s = _stats([
        _item('x', wear: 1, last: '2026-12-01', price: 1000),
        _item('y', wear: 1, last: '2026-12-01', price: 1000),
        _item('z', wear: 1, last: '2026-12-01', price: 1, status: itemStatusArchiviato),
        _item('w', wear: 1, last: '2026-12-01'),
      ]);
      final c = s.costPerWear.single;
      expect(c.best.id, 'x');
      expect(c.worst.id, 'x');
    });

    test('senza prezzi nessuna voce', () {
      expect(_stats([_item('a', wear: 3, last: '2026-12-01')]).costPerWear, isEmpty);
    });
  });

  test('compute non modifica la lista ricevuta', () {
    final items = [
      _item('a', wear: 1, last: '2026-12-01'),
      _item('b', wear: 5, last: '2026-12-02', status: itemStatusArchiviato),
      _item('c'),
    ];
    final before = List<Item>.of(items);
    _stats(items);
    expect(items.length, before.length);
    for (var i = 0; i < items.length; i++) {
      expect(identical(items[i], before[i]), isTrue);
    }
  });
}
