// Il riordino dell'armadio (modulo puro): quali capi, quando, fino a quando in magazzino. Dati sintetici.
import 'package:dressit/models.dart';
import 'package:dressit/wardrobe_review.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

// Oggi: 13 dicembre 2026. 90 giorni prima: 14 settembre 2026.
final _now = DateTime(2026, 12, 13, 10);

Item _i(String id, {String? lastWornAt, String? status, String? storedUntil, String? createdAt, bool noDate = false}) =>
    Item.fromJson({
      ...itemJson(id,
          status: status,
          lastWornAt: lastWornAt,
          storedUntil: storedUntil,
          createdAt: createdAt ?? '2026-01-01T10:00:00Z'),
      if (noDate) 'createdAt': 'non è una data',
    });

List<String> _ids(Iterable<Item> items) => [for (final i in items) i.id];

void main() {
  test('costanti del riordino', () {
    expect(reviewUnwornDays, 90);
    expect(reviewEveryDays, 30);
    expect(reviewMaxCards, 20);
  });

  group('reviewCandidates', () {
    test('89 giorni non bastano, 90 sì', () {
      final items = [
        _i('89', lastWornAt: '2026-09-15'),
        _i('90', lastWornAt: '2026-09-14'),
        _i('91', lastWornAt: '2026-09-13'),
      ];
      expect(_ids(reviewCandidates(items, _now)), ['91', '90']);
    });

    test('un capo mai indossato conta dal giorno in cui è stato aggiunto', () {
      final items = [
        _i('recente', createdAt: '2026-12-01T10:00:00Z'),
        _i('89', createdAt: '2026-09-15T12:00:00Z'),
        _i('90', createdAt: '2026-09-14T12:00:00Z'),
        _i('vecchio', createdAt: '2026-01-01T10:00:00Z'),
      ];
      expect(_ids(reviewCandidates(items, _now)), ['90', 'vecchio']);
    });

    test('con la data di inserimento illeggibile un capo mai indossato resta fuori', () {
      expect(reviewCandidates([_i('x', noDate: true)], _now), isEmpty);
      // ...ma se è stato indossato la sua data non serve.
      expect(_ids(reviewCandidates([_i('y', noDate: true, lastWornAt: '2026-01-01')], _now)), ['y']);
    });

    test('restano fuori lavanderia, prestati, archiviati e quelli già in magazzino oggi', () {
      final items = [
        _i('ok', lastWornAt: '2026-01-01'),
        _i('lav', lastWornAt: '2026-01-01', status: 'lavanderia'),
        _i('pre', lastWornAt: '2026-01-01', status: 'prestato'),
        _i('arc', lastWornAt: '2026-01-01', status: 'archiviato'),
        _i('mag', lastWornAt: '2026-01-01', storedUntil: '2026-12-13'),
        _i('scaduto', lastWornAt: '2026-01-01', storedUntil: '2026-12-12'),
      ];
      expect(_ids(reviewCandidates(items, _now)), ['ok', 'scaduto']);
    });

    test('i capi in pausa per lo stylist sono inclusi', () {
      final paused = Item.fromJson({...itemJson('p', lastWornAt: '2026-01-01'), 'pausedForStylist': true});
      expect(_ids(reviewCandidates([paused], _now)), ['p']);
    });

    test('ordine dal meno recente, mai indossati prima, stabile; al massimo 20', () {
      final items = [
        _i('a', lastWornAt: '2026-06-01'),
        _i('b', createdAt: '2026-01-01T10:00:00Z'),
        _i('c', lastWornAt: '2026-03-01'),
        _i('d', createdAt: '2026-02-01T10:00:00Z'),
      ];
      expect(_ids(reviewCandidates(items, _now)), ['b', 'd', 'c', 'a']);

      final many = [for (var n = 0; n < 30; n++) _i('i${n.toString().padLeft(2, '0')}', lastWornAt: '2026-01-01')];
      final found = reviewCandidates(many, _now);
      expect(found.length, 20);
      expect(_ids(found), [for (var n = 0; n < 20; n++) 'i${n.toString().padLeft(2, '0')}']);
    });
  });

  group('reviewDue', () {
    test('mai fatto o valore non valido: è ora', () {
      expect(reviewDue(null, _now), isTrue);
      expect(reviewDue('ieri', _now), isTrue);
      expect(reviewDue('2026-02-30', _now), isTrue);
    });

    test('dopo 30 giorni di calendario sì, prima no', () {
      expect(reviewDue('2026-11-13', _now), isTrue); // esattamente 30 giorni
      expect(reviewDue('2026-11-14', _now), isFalse); // 29 giorni
      expect(reviewDue('2026-12-13', _now), isFalse); // oggi
      expect(reviewDue('2026-10-01', _now), isTrue);
    });

    test('un giorno nel futuro (orologio spostato) conta come ora', () {
      expect(reviewDue('2026-12-14', _now), isTrue);
    });
  });

  group('storageUntil', () {
    test('mesi di calendario', () {
      expect(storageUntil(_now, 1), '2027-01-13');
      expect(storageUntil(_now, 3), '2027-03-13');
      expect(storageUntil(_now, 6), '2027-06-13');
    });

    test('31 gennaio + 1 mese scende a fine febbraio', () {
      expect(storageUntil(DateTime(2026, 1, 31), 1), '2026-02-28');
      expect(storageUntil(DateTime(2028, 1, 31), 1), '2028-02-29');
      expect(storageUntil(DateTime(2026, 8, 31), 6), '2027-02-28');
    });
  });

  test('dayLabel', () {
    expect(dayLabel('2027-01-13'), '13/01/2027');
    expect(dayLabel('boh'), 'boh');
  });
}
