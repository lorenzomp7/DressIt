// «Mescola» nella scheda Stylist e nella pagina di un giorno: tutto sul telefono, nessuna rete.
import 'dart:io';
import 'dart:math';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item _g(String id, String category, {String? colour, String? lastWornAt, String? status}) => Item.fromJson({
      ...itemJson(id, category: category, name: 'Capo $id', warmth: 3, status: status),
      'colors': colour == null ? const <String>[] : [colour],
      'lastWornAt': lastWornAt,
    });

/// 3 top, 3 bottom, 2 scarpe e un capo in lavanderia: tante combinazioni.
List<Item> _wide() => [
      _g('t1', 'top', lastWornAt: '2026-11-01'),
      _g('t2', 'top', lastWornAt: '2026-11-02'),
      _g('t3', 'top', lastWornAt: '2026-11-03'),
      _g('b1', 'bottom', lastWornAt: '2026-11-01'),
      _g('b2', 'bottom', lastWornAt: '2026-11-02'),
      _g('b3', 'bottom', lastWornAt: '2026-11-03'),
      _g('s1', 'shoes', lastWornAt: '2026-11-01'),
      _g('s2', 'shoes', lastWornAt: '2026-11-02'),
      _g('x1', 'top', status: itemStatusLavanderia),
    ];

const _none = {SettingsRepository.weatherSourceKey: 'nessuna'};

Future<void> _pump(
  WidgetTester tester,
  List<Item> items, {
  FakeWeather? weather,
  FakeLocation? location,
  String? planDay,
  bool disableAnimations = false,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final wardrobe = MemoryWardrobe(items);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(settings: MemorySettings(_none), weather: weather, location: location),
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: Scaffold(body: StylistScreen(onAddItems: () {}, random: Random(7), planDay: planDay)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  if (planDay == null) {
    await tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
    await tester.pumpAndSettle();
  }
}

/// Gli id dei capi mostrati nella proposta (il nome è «Capo» seguito dall'id).
List<String> _shown(WidgetTester tester, List<Item> items) => [
      for (final i in items)
        if (find.text(i.name).evaluate().isNotEmpty) i.id,
    ];

Future<void> _mescola(WidgetTester tester) async {
  final button = find.text('Mescola');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('un tocco su «Mescola» cambia i capi mostrati, con il testo dedicato, e usa solo capi disponibili',
      (tester) async {
    final items = _wide();
    await _pump(tester, items);
    final before = _shown(tester, items);
    expect(before, isNotEmpty);
    expect(find.text('Ti propongo questi capi, tra quelli che metti da più tempo.'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      final previous = _shown(tester, items);
      await _mescola(tester);
      final now = _shown(tester, items);
      expect(now, isNot(previous));
      expect(now, isNot(contains('x1')));
      expect(find.text('Ti propongo un\'altra combinazione con i capi adatti di oggi.'), findsOneWidget);
    }
  });

  testWidgets('nessuna richiesta di rete: né meteo né posizione né client HTTP, e nessun testo su AI', (tester) async {
    final weather = FakeWeather(coldWeather);
    final location = FakeLocation(const LocationResult.ok(45.0, 9.0));
    var clients = 0;
    final items = _wide();
    await HttpOverrides.runZoned(() async {
      await _pump(tester, items, weather: weather, location: location);
      for (var i = 0; i < 3; i++) {
        await _mescola(tester);
      }
    }, createHttpClient: (context) {
      clients++;
      throw StateError('Mescola non deve usare la rete');
    });
    expect(clients, 0);
    expect(weather.calls, isEmpty);
    expect(weather.dayCalls, isEmpty);
    expect(location.asked, isEmpty);
    final texts = [for (final t in tester.widgetList<Text>(find.byType(Text))) t.data ?? ''];
    for (final text in texts) {
      expect(text, isNot(matches(RegExp(r'\bAI\b'))));
      expect(text.toLowerCase(), isNot(contains('intelligenza artificiale')));
      expect(text.toLowerCase(), isNot(contains('gemini')));
    }
  });

  testWidgets('arancione + viola: compare «Colori poco armonici»; nero + rosso no', (tester) async {
    await _pump(tester, [
      _g('t1', 'top', colour: 'arancione'),
      _g('b1', 'bottom', colour: 'viola'),
      _g('s1', 'shoes', colour: 'nero'),
    ]);
    expect(find.text('Colori poco armonici: «Capo t1» con «Capo b1». Prova «Mescola».'), findsOneWidget);
  });

  testWidgets('nero + rosso: nessuna segnalazione', (tester) async {
    await _pump(tester, [
      _g('t1', 'top', colour: 'nero'),
      _g('b1', 'bottom', colour: 'rosso'),
      _g('s1', 'shoes', colour: 'bianco'),
    ]);
    expect(find.textContaining('Colori poco armonici'), findsNothing);
  });

  testWidgets('una sola combinazione: snackbar e proposta invariata', (tester) async {
    final items = [_g('t1', 'top'), _g('b1', 'bottom'), _g('s1', 'shoes')];
    await _pump(tester, items);
    final before = _shown(tester, items);
    await _mescola(tester);
    expect(find.text('Con i capi adatti di oggi non ci sono altre combinazioni.'), findsOneWidget);
    expect(_shown(tester, items), before);
    expect(find.text('Ti propongo questi capi, tra quelli che metti da più tempo.'), findsOneWidget);
  });

  testWidgets('con le animazioni disattivate il cambio avviene in un solo pump', (tester) async {
    final items = _wide();
    await _pump(tester, items, disableAnimations: true);
    final before = _shown(tester, items);
    final button = find.text('Mescola');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(_shown(tester, items), isNot(before));
  });

  testWidgets('il pulsante è letto «Mescola» e rispetta l\'area di tocco', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _wide());
    expect(find.bySemanticsLabel('Mescola'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('la pagina di un giorno ha «Mescola» prima di «Pianifica per …»', (tester) async {
    final items = _wide();
    await _pump(tester, items, planDay: '2026-12-20');
    expect(find.text('Mescola'), findsOneWidget);
    final before = _shown(tester, items);
    await _mescola(tester);
    expect(_shown(tester, items), isNot(before));
    expect(find.textContaining('Pianifica per'), findsOneWidget);
  });
}
