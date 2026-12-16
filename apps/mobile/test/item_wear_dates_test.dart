// Scheda del capo: «Date in cui l'hai indossato». Armadio in memoria, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);
const _section = ValueKey('date-utilizzi');
const _title = 'Date in cui l\'hai indossato';

Future<void> _open(WidgetTester tester, MemoryWardrobe w,
    {Size size = const Size(800, 3200), double scale = 1, bool disableAnimations = false}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    w,
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: disableAnimations),
        child: child!,
      ),
      home: ItemScreen(itemId: '1', now: () => _clock),
    ),
  ));
  await tester.pumpAndSettle();
}

MemoryWardrobe _wardrobe({String? status}) =>
    MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu', status: status))]);

Future<void> _expand(WidgetTester tester) async {
  // La lista costruisce anche le righe appena fuori schermo: si scorre finché il titolo si può toccare.
  await tester.dragUntilVisible(find.text(_title).hitTestable(), find.byType(ListView).first, const Offset(0, -80));
  await tester.tap(find.text(_title));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('l\'elenco è chiuso all\'apertura; aperto mostra le date dal più recente', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-01', '2026-12-10'};
    await _open(tester, w);
    expect(find.byKey(_section), findsOneWidget);
    expect(find.text(_title), findsOneWidget);
    expect(find.text('10/12/2026'), findsNothing);
    expect(find.text('01/12/2026'), findsNothing);

    await _expand(tester);
    expect(find.text('10/12/2026'), findsOneWidget);
    expect(find.text('01/12/2026'), findsOneWidget);
    expect(tester.getTopLeft(find.text('10/12/2026')).dy < tester.getTopLeft(find.text('01/12/2026')).dy, isTrue);
  });

  testWidgets('sta dopo la riga degli utilizzi e prima del meteo', (tester) async {
    final w = _wardrobe()
      ..wear['1'] = {'2026-12-10'}
      ..dayWeather['2026-12-10'] = const WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true);
    await _open(tester, w);
    final usage = tester.getTopLeft(find.byKey(const ValueKey('utilizzi-capo'))).dy;
    final dates = tester.getTopLeft(find.byKey(_section)).dy;
    final meteo = tester.getTopLeft(find.byKey(const ValueKey('meteo-utilizzi'))).dy;
    expect(usage < dates && dates < meteo, isTrue);
  });

  testWidgets('mai indossato: nessuna sezione', (tester) async {
    await _open(tester, _wardrobe());
    expect(find.byKey(_section), findsNothing);
    expect(find.text(_title), findsNothing);
  });

  testWidgets('una data malformata non compare e le valide sì', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10', 'ieri', '2026-12-1'};
    await _open(tester, w);
    await _expand(tester);
    expect(find.text('10/12/2026'), findsOneWidget);
    expect(find.text('ieri'), findsNothing);
    expect(find.text('2026-12-1'), findsNothing);
    final rows = find.descendant(of: find.byKey(_section), matching: find.byType(Text));
    expect([for (final t in tester.widgetList<Text>(rows)) t.data], [_title, '10/12/2026']);
  });

  testWidgets('solo date malformate: nessuna sezione', (tester) async {
    final w = _wardrobe()..wear['1'] = {'ieri'};
    await _open(tester, w);
    expect(find.byKey(_section), findsNothing);
  });

  testWidgets('lettura del meteo non riuscita: la scheda si apre senza sezione date', (tester) async {
    final w = _wardrobe()
      ..wear['1'] = {'2026-12-10'}
      ..failWeatherRead = true;
    await _open(tester, w);
    expect(tester.takeException(), isNull);
    expect(find.byKey(_section), findsNothing);
    expect(find.text('Maglione blu'), findsOneWidget);
  });

  testWidgets('capo archiviato: lo storico delle date è visibile', (tester) async {
    final w = _wardrobe(status: itemStatusArchiviato)..wear['1'] = {'2026-11-30'};
    await _open(tester, w);
    await _expand(tester);
    expect(find.text('30/11/2026'), findsOneWidget);
  });

  testWidgets('«riduci animazioni»: si apre senza animazione', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10'};
    await _open(tester, w, disableAnimations: true);
    await tester.ensureVisible(find.text(_title));
    await tester.tap(find.text(_title));
    await tester.pump();
    expect(find.text('10/12/2026'), findsOneWidget);
    final tile = tester.widget<ExpansionTile>(find.byType(ExpansionTile));
    expect(tile.expansionAnimationStyle, AnimationStyle.noAnimation);
  });

  testWidgets('animazioni normali: stile predefinito', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10'};
    await _open(tester, w);
    expect(tester.widget<ExpansionTile>(find.byType(ExpansionTile)).expansionAnimationStyle, isNull);
  });

  testWidgets('320 px con testo al 200%: nessun overflow', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10', '2026-12-01', '2026-11-01'};
    await _open(tester, w, size: const Size(320, 640), scale: 2);
    await _expand(tester);
    await tester.dragUntilVisible(find.text('01/11/2026').hitTestable(), find.byType(ListView).first, const Offset(0, -80));
    expect(tester.takeException(), isNull);
    expect(find.text('01/11/2026'), findsOneWidget);
  });

  testWidgets('«Salva modifiche» non fa perdere l\'elenco', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10', '2026-12-01'};
    await _open(tester, w);
    await tester.scrollUntilVisible(find.text('Salva modifiche'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(find.byKey(_section), findsOneWidget);
    await _expand(tester);
    expect(find.text('10/12/2026'), findsOneWidget);
    expect(find.text('01/12/2026'), findsOneWidget);
  });
}
