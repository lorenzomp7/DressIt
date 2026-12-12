// Scheda del capo: con che tempo è stato indossato. Armadio in memoria, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);
const _section = ValueKey('meteo-utilizzi');

Future<void> _open(WidgetTester tester, MemoryWardrobe w) async {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    w,
    child: MaterialApp(home: ItemScreen(itemId: '1', now: () => _clock)),
  ));
  await tester.pumpAndSettle();
}

MemoryWardrobe _wardrobe() => MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);

List<String> _rows(WidgetTester tester) => [
      for (final t in tester.widgetList<Text>(find.descendant(of: find.byKey(_section), matching: find.byType(Text))))
        t.data!,
    ];

void main() {
  testWidgets('mostra i giorni con il meteo e dice che gli altri utilizzi non ce l\'hanno', (tester) async {
    final w = _wardrobe()
      ..wear['1'] = {'2026-12-03', '2026-12-05', '2026-11-20'}
      ..dayWeather['2026-12-03'] = const WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true)
      ..dayWeather['2026-12-05'] = const WearWeather(feelsLikeC: 20, minC: 14, maxC: 24, rain: false);
    await _open(tester, w);

    expect(_rows(tester), [
      'Con che tempo l\'hai indossato',
      'sab 05/12 · percepiti 20 °C · min 14 / max 24 °C · senza pioggia',
      'gio 03/12 · percepiti 8 °C · min 5 / max 11 °C · pioggia',
      'Gli altri utilizzi non hanno il meteo',
    ]);
    // La riga degli utilizzi di sempre non cambia.
    expect(find.text('Indossato 3 volte · ultima volta 05/12/2026'), findsOneWidget);
  });

  testWidgets('al massimo gli ultimi 5 giorni con il meteo, e niente riga finale se tutti ce l\'hanno', (tester) async {
    final w = _wardrobe();
    final days = [for (var d = 1; d <= 7; d++) '2026-12-0$d'];
    w.wear['1'] = {...days};
    for (final day in days) {
      w.dayWeather[day] = const WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true);
    }
    await _open(tester, w);

    final rows = _rows(tester);
    expect(rows, hasLength(6));
    expect(rows[1], startsWith('lun 07/12'));
    expect(rows.last, startsWith('gio 03/12'));
    expect(find.text('Gli altri utilizzi non hanno il meteo'), findsNothing);
  });

  testWidgets('nessun utilizzo con il meteo: la sezione non c\'è', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-03'};
    await _open(tester, w);
    expect(find.byKey(_section), findsNothing);
    expect(find.text('Indossato 1 volta · ultima volta 03/12/2026'), findsOneWidget);
  });

  testWidgets('mai indossato: la sezione non c\'è', (tester) async {
    await _open(tester, _wardrobe());
    expect(find.byKey(_section), findsNothing);
    expect(find.text('Mai indossato'), findsOneWidget);
  });

  testWidgets('lettura del meteo non riuscita: la sezione non c\'è e la scheda si apre', (tester) async {
    final w = _wardrobe()
      ..wear['1'] = {'2026-12-03'}
      ..dayWeather['2026-12-03'] = const WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true)
      ..failWeatherRead = true;
    await _open(tester, w);
    expect(tester.takeException(), isNull);
    expect(find.byKey(_section), findsNothing);
    expect(find.text('Maglione blu'), findsOneWidget);
  });
}
