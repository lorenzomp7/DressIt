// QA indipendente: «Mescola» rispetta il meteo e ricomincia il giro; «Abbinalo ora» ignora la capsula.
import 'dart:math';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_capsules.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item _g(String id, String category, String name, {int warmth = 3, String? lastWornAt}) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': warmth, 'lastWornAt': lastWornAt});

Future<void> _pump(
  WidgetTester tester,
  MemoryWardrobe wardrobe,
  AppServices services, {
  String? requiredItemId,
  bool reload = true,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: services,
      child: MaterialApp(
        home: Scaffold(
          body: StylistScreen(onAddItems: () {}, random: Random(3), requiredItemId: requiredItemId),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  if (reload && requiredItemId == null) {
    await tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
    await tester.pumpAndSettle();
  }
}

Future<void> _mescola(WidgetTester tester) async {
  final button = find.text('Mescola');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Mescola con meteo caldo non propone mai capi troppo caldi (né il capospalla)', (tester) async {
    final wardrobe = MemoryWardrobe([
      _g('t1', 'top', 'Maglia 1', warmth: 1, lastWornAt: '2026-11-03'),
      _g('t2', 'top', 'Maglia 2', warmth: 2, lastWornAt: '2026-11-02'),
      _g('t3', 'top', 'Maglia 3', warmth: 1, lastWornAt: '2026-11-04'),
      _g('hot', 'top', 'Felpone pesante', warmth: 5, lastWornAt: '2026-01-01'),
      _g('b1', 'bottom', 'Pantalone 1', warmth: 1, lastWornAt: '2026-11-03'),
      _g('b2', 'bottom', 'Pantalone 2', warmth: 2, lastWornAt: '2026-11-02'),
      _g('s1', 'shoes', 'Scarpe 1', warmth: 1, lastWornAt: '2026-11-01'),
      _g('s2', 'shoes', 'Scarpe 2', warmth: 2, lastWornAt: '2026-11-02'),
      _g('k', 'outerwear', 'Cappotto pesante', warmth: 5, lastWornAt: '2026-01-01'),
    ]);
    final settings = MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'});
    await _pump(
      tester,
      wardrobe,
      fakeServices(
        settings: settings,
        location: FakeLocation(const LocationResult.ok(41.9, 12.5)),
        weather: FakeWeather(hotWeather),
        looks: MemoryLooks(wardrobe),
      ),
    );
    expect(find.text('Felpone pesante'), findsNothing);
    for (var i = 0; i < 8; i++) {
      await _mescola(tester);
      expect(find.text('Felpone pesante'), findsNothing, reason: 'tocco ${i + 1}');
      expect(find.text('Cappotto pesante'), findsNothing, reason: 'tocco ${i + 1}');
      // Ogni tocco deve dare davvero un'altra combinazione valida (non scartata in silenzio).
      expect(find.text('Ti propongo un\'altra combinazione con i capi adatti di oggi.'), findsOneWidget,
          reason: 'tocco ${i + 1}');
    }
  });

  testWidgets('con due sole combinazioni «Mescola» ricomincia il giro invece di dire che non ce ne sono', (tester) async {
    final wardrobe = MemoryWardrobe([
      _g('t1', 'top', 'Maglia 1', lastWornAt: '2026-11-01'),
      _g('t2', 'top', 'Maglia 2', lastWornAt: '2026-11-02'),
      _g('b1', 'bottom', 'Pantalone 1', lastWornAt: '2026-11-01'),
      _g('s1', 'shoes', 'Scarpe 1', lastWornAt: '2026-11-01'),
    ]);
    await _pump(
      tester,
      wardrobe,
      fakeServices(settings: MemorySettings({SettingsRepository.weatherSourceKey: 'nessuna'}), looks: MemoryLooks(wardrobe)),
    );
    final first = find.text('Maglia 1').evaluate().isNotEmpty ? 'Maglia 1' : 'Maglia 2';
    final other = first == 'Maglia 1' ? 'Maglia 2' : 'Maglia 1';
    await _mescola(tester);
    expect(find.text(other), findsOneWidget);
    await _mescola(tester);
    expect(find.textContaining('non ci sono altre combinazioni'), findsNothing);
    expect(find.text(first), findsOneWidget);
    await _mescola(tester);
    expect(find.text(other), findsOneWidget);
  });

  testWidgets('«Abbinalo ora» ignora la capsula scelta: il capo è abbinato ai capi di tutto l\'armadio', (tester) async {
    final wardrobe = MemoryWardrobe([
      _g('a', 'top', 'Maglia A', lastWornAt: '2026-12-10'),
      _g('b', 'bottom', 'Jeans B', lastWornAt: '2026-12-10'),
      _g('c', 'shoes', 'Scarpe C', lastWornAt: '2026-12-10'),
      _g('x', 'top', 'Maglia X'),
      _g('y', 'bottom', 'Jeans Y'),
      _g('z', 'shoes', 'Scarpe Z'),
    ]);
    final capsules = MemoryCapsules(wardrobe);
    final capsule = await capsules.createCapsule(name: 'Ufficio', itemIds: const ['a', 'b', 'c']);
    final settings = MemorySettings({
      SettingsRepository.weatherSourceKey: 'nessuna',
      SettingsRepository.stylistCapsuleKey: capsule.id,
    });
    await _pump(
      tester,
      wardrobe,
      fakeServices(settings: settings, looks: MemoryLooks(wardrobe), capsules: capsules),
      requiredItemId: 'x',
    );
    expect(find.text('Maglia X'), findsWidgets);
    expect(find.text('Jeans Y'), findsOneWidget);
    expect(find.text('Scarpe Z'), findsOneWidget);
    expect(find.text('Capsula: Ufficio'), findsNothing);
  });
}
