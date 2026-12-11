import 'package:dressit/wear_day.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mese e giorno a due cifre, con gli zeri', () {
    expect(localDay(DateTime(2026, 1, 5)), '2026-01-05');
    expect(localDay(DateTime(2026, 12, 11)), '2026-12-11');
  });

  test('anno a quattro cifre', () {
    expect(localDay(DateTime(985, 3, 9)), '0985-03-09');
  });

  test("usa l'ora locale, non UTC", () {
    // Locale: 11 dicembre 23:30; l'ora legale del fuso del test non cambia il giorno locale.
    expect(localDay(DateTime(2026, 12, 11, 23, 30)), '2026-12-11');
    // Un istante UTC non si converte: si legge com'è (isUtc), senza passare al fuso del telefono.
    expect(localDay(DateTime.utc(2026, 12, 11, 23, 30)), '2026-12-11');
  });

  test('mezzanotte appartiene al giorno che comincia; un secondo prima al precedente', () {
    expect(localDay(DateTime(2026, 12, 12, 0, 0, 0)), '2026-12-12');
    expect(localDay(DateTime(2026, 12, 11, 23, 59, 59)), '2026-12-11');
    expect(localDay(DateTime(2027, 1, 1)), '2027-01-01');
  });

  test('wearCountLabel: mai, 1 volta, N volte', () {
    expect(wearCountLabel(0), 'Mai indossato');
    expect(wearCountLabel(1), 'Indossato 1 volta');
    expect(wearCountLabel(2), 'Indossato 2 volte');
    expect(wearCountLabel(37), 'Indossato 37 volte');
  });

  group('lastWornLabel', () {
    final now = DateTime(2026, 12, 11, 9, 30);

    test('oggi, ieri, un giorno più vecchio in gg/mm/aaaa', () {
      expect(lastWornLabel('2026-12-11', now), 'oggi');
      expect(lastWornLabel('2026-12-10', now), 'ieri');
      expect(lastWornLabel('2026-12-09', now), '09/12/2026');
      expect(lastWornLabel('2025-01-05', now), '05/01/2025');
    });

    test('un giorno futuro si mostra come data', () {
      expect(lastWornLabel('2026-12-12', now), '12/12/2026');
    });

    test('ieri a cavallo del cambio d\'ora e del 1 gennaio', () {
      // Ultima domenica di ottobre e di marzo: il giorno prima è comunque «ieri», qualunque sia il fuso del test.
      expect(lastWornLabel('2026-10-24', DateTime(2026, 10, 25, 0, 30)), 'ieri');
      expect(lastWornLabel('2026-10-25', DateTime(2026, 10, 26, 0, 30)), 'ieri');
      expect(lastWornLabel('2026-03-28', DateTime(2026, 3, 29, 23, 30)), 'ieri');
      expect(lastWornLabel('2026-03-29', DateTime(2026, 3, 30, 0, 30)), 'ieri');
      expect(lastWornLabel('2026-12-31', DateTime(2027, 1, 1, 8)), 'ieri');
      expect(lastWornLabel('2027-01-01', DateTime(2027, 1, 1, 8)), 'oggi');
    });

    test('mancante o in un formato diverso: nessuna etichetta', () {
      expect(lastWornLabel(null, now), isNull);
      expect(lastWornLabel('', now), isNull);
      expect(lastWornLabel('11/12/2026', now), isNull);
      expect(lastWornLabel('2026-12-1', now), isNull);
      expect(lastWornLabel('2026-12-11T10:00', now), isNull);
      expect(lastWornLabel('ieri', now), isNull);
    });
  });
}
