// Scheda Stylist: un capo in magazzino non viene proposto; dopo la data rientra da solo.
// Le date usano anni lontani così il test non dipende dal giorno in cui gira.
import 'package:flutter_test/flutter_test.dart';

import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';
import 'stylist_screen_test.dart' show garment, pumpStylist, withoutWeather;

void main() {
  testWidgets('un capo in magazzino non viene proposto, anche se è il meno usato', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([
        garment('a', 'top', 'Maglia in magazzino').withStoredUntil('2999-12-31'),
        garment('b', 'bottom', 'Jeans in magazzino').withStoredUntil('2999-12-31'),
        garment('d', 'top', 'Maglia buona', lastWornAt: '2026-12-01'),
        garment('e', 'bottom', 'Jeans buoni', lastWornAt: '2026-12-01'),
      ]),
      fakeServices(settings: MemorySettings(withoutWeather)),
    );
    expect(find.text('Maglia buona'), findsOneWidget);
    expect(find.text('Jeans buoni'), findsOneWidget);
    expect(find.text('Maglia in magazzino'), findsNothing);
    expect(find.text('Jeans in magazzino'), findsNothing);
  });

  testWidgets('con la data passata il capo rientra da solo e, mai indossato, è il primo scelto', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([
        garment('a', 'top', 'Maglia rientrata').withStoredUntil('2000-01-01'),
        garment('b', 'bottom', 'Jeans rientrati').withStoredUntil('2000-01-01'),
        garment('d', 'top', 'Maglia buona', lastWornAt: '2026-12-01'),
        garment('e', 'bottom', 'Jeans buoni', lastWornAt: '2026-12-01'),
      ]),
      fakeServices(settings: MemorySettings(withoutWeather)),
    );
    expect(find.text('Maglia rientrata'), findsOneWidget);
    expect(find.text('Jeans rientrati'), findsOneWidget);
  });

  testWidgets('tutto in magazzino: messaggio di nessun capo disponibile', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([
        garment('a', 'top', 'Maglia A').withStoredUntil('2999-12-31'),
        garment('b', 'bottom', 'Jeans B').withStoredUntil('2999-12-31'),
      ]),
      fakeServices(settings: MemorySettings(withoutWeather)),
    );
    expect(find.text('Oggi nessun capo è disponibile: cambia lo stato di qualche capo dalla sua scheda.'),
        findsOneWidget);
    expect(find.text('Maglia A'), findsNothing);
  });

  testWidgets('a parità di utilizzo lo stylist propone il capo più amato', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([
        garment('a', 'top', 'Maglia poco amata', lastWornAt: '2026-12-01').withLove(1),
        garment('b', 'top', 'Maglia molto amata', lastWornAt: '2026-12-01').withLove(3),
        garment('c', 'bottom', 'Jeans', lastWornAt: '2026-12-01'),
      ]),
      fakeServices(settings: MemorySettings(withoutWeather)),
    );
    expect(find.text('Maglia molto amata'), findsOneWidget);
    expect(find.text('Maglia poco amata'), findsNothing);
  });
}
