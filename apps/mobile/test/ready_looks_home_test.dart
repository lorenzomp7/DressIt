// «Pronti per oggi» nella scheda Armadio: usa solo il meteo che lo Stylist ha già letto oggi. Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/look.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/today_weather.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

const mild = WeatherSummary(feelsLikeC: 16, minC: 14, maxC: 18, precipitationProbability: 0);

Item garment(String id, String category, String name, {String? lastWornAt, int warmth = 3}) =>
    Item.fromJson({...itemJson(id, category: category, name: name, warmth: warmth), 'lastWornAt': lastWornAt});

class _Setup {
  _Setup([List<Item>? items]) {
    wardrobe = MemoryWardrobe(items ??
        [
          garment('1', 'top', 'Maglia nuova'),
          garment('2', 'bottom', 'Jeans'),
          garment('3', 'top', 'Camicia vecchia', lastWornAt: '2026-12-10'),
          garment('4', 'top', 'Maglia grigia', lastWornAt: '2026-11-01'),
        ]);
    looks = MemoryLooks(wardrobe);
  }

  final clock = DateTime(2026, 12, 11, 9);
  late final MemoryWardrobe wardrobe;
  late final MemoryLooks looks;
  final today = TodayWeather();
  final weather = FakeWeather(mild);
  int stylistOpened = 0;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: fakeServices(looks: looks, weather: weather, todayWeather: today),
        child: MaterialApp(
          home: Scaffold(
            body: WardrobeScreen(onAddFirst: () {}, onOpenStylist: () => stylistOpened++, now: () => clock),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('senza meteo di oggi non c\'è la sezione e la home non chiede il meteo', (tester) async {
    final s = _Setup();
    await s.looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
    await s.pump(tester);

    expect(find.text('Pronti per oggi'), findsNothing);
    expect(find.text('Look uno'), findsNothing);
    expect(s.weather.calls, isEmpty);
    expect(s.weather.dayCalls, isEmpty);
  });

  testWidgets('meteo di oggi: i look in ordine, con gradi e ultimo utilizzo', (tester) async {
    final s = _Setup();
    await s.looks.createLook(title: 'Look ieri', itemIds: const ['3', '2']);
    await s.looks.createLook(title: 'Look nuovo', itemIds: const ['1', '2']);
    await s.looks.createLook(title: 'Look vecchio', itemIds: const ['4', '2']);
    s.today.publish(mild, s.clock);
    await s.pump(tester);

    expect(find.text('Pronti per oggi'), findsOneWidget);
    final nuovo = tester.getTopLeft(find.text('Look nuovo')).dy;
    final vecchio = tester.getTopLeft(find.text('Look vecchio')).dy;
    final ieri = tester.getTopLeft(find.text('Look ieri')).dy;
    expect(nuovo < vecchio && vecchio < ieri, isTrue);
    // Solo la riga del look: le card dei capi in griglia hanno la loro etichetta («utilizzo-griglia»).
    expect(find.byWidgetPredicate((w) => w is Text && w.data == 'Mai indossato' && w.key == null), findsOneWidget);
    expect(find.text('Ultimo utilizzo: ieri'), findsOneWidget);
    expect(find.text('Ultimo utilizzo: 01/11/2026'), findsOneWidget);
    expect(find.textContaining('Va bene da'), findsNWidgets(3));
    expect(find.text('Chiedi allo stylist'), findsNothing);
    expect(s.weather.calls, isEmpty);
  });

  testWidgets('il meteo che arriva dopo fa comparire la sezione', (tester) async {
    final s = _Setup();
    await s.looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
    await s.pump(tester);
    expect(find.text('Pronti per oggi'), findsNothing);

    s.today.publish(mild, s.clock);
    await tester.pumpAndSettle();
    expect(find.text('Look uno'), findsOneWidget);

    s.today.clear();
    await tester.pumpAndSettle();
    expect(find.text('Pronti per oggi'), findsNothing);
  });

  testWidgets('il meteo di ieri non vale', (tester) async {
    final s = _Setup();
    await s.looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
    s.today.publish(mild, DateTime(2026, 12, 10, 20));
    await s.pump(tester);

    expect(find.text('Pronti per oggi'), findsNothing);
    expect(find.text('Look uno'), findsNothing);
  });

  testWidgets('nessun look adatto: messaggio e pulsante verso lo stylist', (tester) async {
    final s = _Setup();
    // Pioggia: il look senza capospalla non va bene.
    await s.looks.createLook(title: 'Senza giacca', itemIds: const ['1', '2']);
    s.today.publish(
        const WeatherSummary(feelsLikeC: 16, minC: 14, maxC: 18, precipitationProbability: 80), s.clock);
    await s.pump(tester);

    expect(find.text('Nessun look salvato va bene per il meteo di oggi'), findsOneWidget);
    final button = find.widgetWithText(OutlinedButton, 'Chiedi allo stylist');
    expect(button, findsOneWidget);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    await tester.tap(button);
    expect(s.stylistOpened, 1);
  });

  testWidgets('zero look salvati: stesso messaggio e pulsante', (tester) async {
    final s = _Setup();
    s.today.publish(mild, s.clock);
    await s.pump(tester);

    expect(find.text('Nessun look salvato va bene per il meteo di oggi'), findsOneWidget);
    expect(find.text('Chiedi allo stylist'), findsOneWidget);
  });

  testWidgets('armadio vuoto: nessuna sezione', (tester) async {
    final s = _Setup(const []);
    s.today.publish(mild, s.clock);
    await s.pump(tester);

    expect(find.text('Pronti per oggi'), findsNothing);
  });

  testWidgets('un tocco sul look lo apre', (tester) async {
    final s = _Setup();
    await s.looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
    s.today.publish(mild, s.clock);
    await s.pump(tester);

    await tester.tap(find.text('Look uno'));
    await tester.pumpAndSettle();
    expect(find.byType(LookScreen), findsOneWidget);
  });

  testWidgets('con l\'app intera: lo Stylist legge il meteo, poi l\'Armadio mostra la sezione', (tester) async {
    final wardrobe = MemoryWardrobe([
      garment('1', 'top', 'Maglia nuova'),
      garment('2', 'bottom', 'Jeans'),
    ]);
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
    final today = TodayWeather();
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(DressItApp(
      wardrobe: wardrobe,
      services: fakeServices(
        settings: MemorySettings(const {SettingsRepository.weatherSourceKey: 'posizione'}),
        location: FakeLocation(const LocationResult.ok(41.9, 12.5)),
        weather: FakeWeather(mild),
        looks: looks,
        todayWeather: today,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Pronti per oggi'), findsNothing);

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Stylist')));
    await tester.pumpAndSettle();
    expect(today.summary, isNotNull);

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Armadio')));
    await tester.pumpAndSettle();
    expect(find.text('Pronti per oggi'), findsOneWidget);
    expect(find.text('Look uno'), findsOneWidget);
  });

  testWidgets('la pagina di un altro giorno (planDay) non pubblica il meteo', (tester) async {
    final wardrobe = MemoryWardrobe([garment('1', 'top', 'Maglia nuova'), garment('2', 'bottom', 'Jeans')]);
    final today = TodayWeather();
    final weather = FakeWeather(mild);
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: fakeServices(
          settings: MemorySettings(const {SettingsRepository.weatherSourceKey: 'posizione'}),
          location: FakeLocation(const LocationResult.ok(41.9, 12.5)),
          weather: weather,
          todayWeather: today,
        ),
        child: MaterialApp(home: StylistScreen(onAddItems: () {}, planDay: '2026-12-14')),
      ),
    ));
    await tester.pumpAndSettle();

    expect(weather.dayCalls, hasLength(1));
    expect(today.summary, isNull);
    expect(today.day, isNull);
  });
}
