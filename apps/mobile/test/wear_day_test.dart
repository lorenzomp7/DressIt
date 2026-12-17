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

  group('dayAfter, planWindow, shortDayLabel', () {
    test('dayAfter conta sul calendario: fine mese, fine anno, anno bisestile', () {
      expect(dayAfter(DateTime(2026, 12, 11, 23, 59), 0), '2026-12-11');
      expect(dayAfter(DateTime(2026, 12, 11), 1), '2026-12-12');
      expect(dayAfter(DateTime(2026, 12, 28), 6), '2027-01-03');
      expect(dayAfter(DateTime(2026, 11, 29), 2), '2026-12-01');
      expect(dayAfter(DateTime(2028, 2, 28), 1), '2028-02-29');
      expect(dayAfter(DateTime(2026, 2, 28), 1), '2026-03-01');
    });

    test('dayAfter a cavallo del cambio d\'ora: sempre il giorno dopo', () {
      expect(dayAfter(DateTime(2026, 10, 24, 23, 30), 1), '2026-10-25');
      expect(dayAfter(DateTime(2026, 10, 25, 0, 30), 1), '2026-10-26');
      expect(dayAfter(DateTime(2026, 3, 28, 23, 30), 1), '2026-03-29');
      expect(dayAfter(DateTime(2026, 3, 29, 12), 1), '2026-03-30');
      expect(dayAfter(DateTime(2026, 10, 20), 7), '2026-10-27');
    });

    test('planWindow: 7 giorni da oggi in ordine, senza ieri', () {
      final days = planWindow(DateTime(2026, 12, 11, 9));
      expect(days, ['2026-12-11', '2026-12-12', '2026-12-13', '2026-12-14', '2026-12-15', '2026-12-16', '2026-12-17']);
      expect(days, isNot(contains('2026-12-10')));
      expect(planWindow(DateTime(2026, 12, 29)).last, '2027-01-04');
    });

    test('shortDayLabel: giorno della settimana e gg/mm', () {
      expect(shortDayLabel('2026-12-17'), 'gio 17/12');
      expect(shortDayLabel('2026-12-11'), 'ven 11/12');
      expect(shortDayLabel('2026-12-12'), 'sab 12/12');
      expect(shortDayLabel('2026-12-13'), 'dom 13/12');
      expect(shortDayLabel('2026-12-14'), 'lun 14/12');
      expect(shortDayLabel('2026-12-15'), 'mar 15/12');
      expect(shortDayLabel('2026-12-16'), 'mer 16/12');
      expect(shortDayLabel('2027-01-03'), 'dom 03/01');
    });

    test('shortDayLabel con un formato diverso restituisce il testo com\'è', () {
      expect(shortDayLabel('domani'), 'domani');
      expect(shortDayLabel(''), '');
    });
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

  group('isLoggableWearDay', () {
    final now = DateTime(2026, 12, 11, 9, 30);

    test('oggi e i giorni passati sì, domani no', () {
      expect(isLoggableWearDay('2026-12-11', now), isTrue);
      expect(isLoggableWearDay('2026-12-10', now), isTrue);
      expect(isLoggableWearDay('2025-12-11', now), isTrue);
      expect(isLoggableWearDay('2026-12-12', now), isFalse);
      expect(isLoggableWearDay('2027-01-01', now), isFalse);
    });

    test('alle 23:59 di oggi domani resta futuro', () {
      final late = DateTime(2026, 12, 11, 23, 59);
      expect(isLoggableWearDay('2026-12-11', late), isTrue);
      expect(isLoggableWearDay('2026-12-12', late), isFalse);
    });

    test('un testo che non è un giorno YYYY-MM-DD non è registrabile', () {
      expect(isLoggableWearDay('2026-12-1', now), isFalse);
      expect(isLoggableWearDay('', now), isFalse);
      expect(isLoggableWearDay('ieri', now), isFalse);
    });
  });

  group('relativeDayLabel', () {
    final now = DateTime(2026, 12, 11, 9, 30);

    test('oggi, ieri, altrimenti giorno della settimana e data', () {
      expect(relativeDayLabel('2026-12-11', now), 'oggi');
      expect(relativeDayLabel('2026-12-10', now), 'ieri');
      expect(relativeDayLabel('2026-12-08', now), 'mar 08/12');
    });

    test('ieri a cavallo del 1 gennaio e del cambio d\'ora', () {
      expect(relativeDayLabel('2026-12-31', DateTime(2027, 1, 1, 0, 10)), 'ieri');
      expect(relativeDayLabel('2026-03-29', DateTime(2026, 3, 30, 0, 30)), 'ieri');
      expect(relativeDayLabel('2026-10-25', DateTime(2026, 10, 26, 0, 30)), 'ieri');
      expect(relativeDayLabel('2026-10-24', DateTime(2026, 10, 26, 0, 30)), 'sab 24/10');
    });
  });

  group('earliestWearDay', () {
    test('un anno indietro sul calendario', () {
      expect(earliestWearDay(DateTime(2026, 12, 11, 9, 30)), '2025-12-11');
      expect(earliestWearDay(DateTime(2027, 1, 1)), '2026-01-01');
    });

    test('dal 29 febbraio si torna al 28 febbraio, non al 1 marzo', () {
      expect(earliestWearDay(DateTime(2028, 2, 29)), '2027-02-28');
      expect(earliestWearDay(DateTime(2029, 2, 28)), '2028-02-28');
    });
  });
}
