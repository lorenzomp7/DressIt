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
}
