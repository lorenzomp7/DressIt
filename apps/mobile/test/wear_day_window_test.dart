// Finestra «non indossato da N giorni» sui giorni di calendario locali. Dati sintetici.
import 'package:dressit/wear_day.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 11, 9, 30);

void main() {
  test('wornBeforeWindow: oggi−N fermo, oggi−(N−1) no', () {
    // 2026-12-11 meno 60 giorni = 2026-10-12.
    expect(wornBeforeWindow('2026-10-12', _now, 60), isTrue);
    expect(wornBeforeWindow('2026-10-13', _now, 60), isFalse);
    expect(wornBeforeWindow('2026-11-11', _now, 30), isTrue);
    expect(wornBeforeWindow('2026-11-12', _now, 30), isFalse);
    expect(wornBeforeWindow('2026-09-12', _now, 90), isTrue);
    expect(wornBeforeWindow('2026-09-13', _now, 90), isFalse);
  });

  test('null, malformato, futuro → false', () {
    expect(wornBeforeWindow(null, _now, 60), isFalse);
    expect(wornBeforeWindow('', _now, 60), isFalse);
    expect(wornBeforeWindow('ieri', _now, 60), isFalse);
    expect(wornBeforeWindow('2026-1-5', _now, 60), isFalse);
    expect(wornBeforeWindow('2026-12-11 ', _now, 60), isFalse);
    expect(wornBeforeWindow('2027-01-01', _now, 60), isFalse);
    expect(wornBeforeWindow('2026-12-11', _now, 60), isFalse);
  });

  test('il cambio d\'ora non sposta il confine', () {
    final spring = DateTime(2027, 3, 28, 12); // inizio ora legale
    final boundarySpring = dayAfter(spring, -60);
    expect(wornBeforeWindow(boundarySpring, spring, 60), isTrue);
    expect(wornBeforeWindow(dayAfter(spring, -59), spring, 60), isFalse);
    final autumn = DateTime(2026, 10, 25, 12); // fine ora legale
    expect(wornBeforeWindow(dayAfter(autumn, -60), autumn, 60), isTrue);
    expect(wornBeforeWindow(dayAfter(autumn, -59), autumn, 60), isFalse);
    expect(dayAfter(autumn, -60), '2026-08-26');
  });

  test('isDayString', () {
    expect(isDayString('2026-12-11'), isTrue);
    expect(isDayString(null), isFalse);
    expect(isDayString('2026-12-1'), isFalse);
    expect(isDayString('ieri'), isFalse);
    expect(isDayString(''), isFalse);
  });
}
