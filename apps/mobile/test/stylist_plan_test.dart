// Lo stylist aperto dalla pianificazione (planDay): meteo del giorno e «Pianifica per …». Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/weather/location.dart';
import 'package:dressit/wear_day.dart';
import 'package:dressit/widgets/style_vote.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String category, String name) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': 1});

class _Setup {
  _Setup() {
    wardrobe = MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'bottom', 'Jeans B'),
      garment('c', 'shoes', 'Scarpe C'),
    ]);
    looks = MemoryLooks(wardrobe);
    plans = MemoryPlans(looks);
    weather = FakeWeather(hotWeather);
    location = FakeLocation(const LocationResult.ok(41.9, 12.5));
  }

  late final MemoryWardrobe wardrobe;
  late final MemoryLooks looks;
  late final MemoryPlans plans;
  late final FakeWeather weather;
  late final FakeLocation location;

  final day = dayAfter(DateTime.now(), 1);

  /// Una pagina sotto che apre lo stylist per [day], come fa la pianificazione.
  Future<void> open(WidgetTester tester, {String source = 'posizione'}) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: fakeServices(
          looks: looks,
          plans: plans,
          weather: weather,
          location: location,
          settings: MemorySettings({SettingsRepository.weatherSourceKey: source}),
        ),
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(
                  builder: (page) => StylistScreen(planDay: day, onAddItems: () => Navigator.of(page).pop()),
                )),
                child: const Text('Apri'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('con planDay si chiede il meteo di quel giorno, senza permesso, e il titolo lo dice', (tester) async {
    final s = _Setup();
    await s.open(tester);

    expect(s.weather.dayCalls, [(41.9, 12.5, s.day)]);
    expect(s.weather.calls, isEmpty);
    expect(s.location.asked, [false]);
    expect(find.text('Proposta per ${shortDayLabel(s.day)}'), findsOneWidget);
    expect(find.text('La proposta per ${shortDayLabel(s.day)}'), findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Stylist'), findsNothing);
  });

  testWidgets('al posto di «Salva come look» e del voto c\'è «Pianifica per …»', (tester) async {
    final s = _Setup();
    await s.open(tester);

    expect(find.text('Pianifica per ${shortDayLabel(s.day)}'), findsOneWidget);
    expect(find.text('Salva come look'), findsNothing);
    expect(find.byType(StyleVoteBar), findsNothing);
  });

  testWidgets('«Pianifica per …» crea il look dello stylist, lo pianifica e chiude la pagina', (tester) async {
    final s = _Setup();
    await s.open(tester);

    await tester.tap(find.text('Pianifica per ${shortDayLabel(s.day)}'));
    await tester.pumpAndSettle();

    expect(find.byType(StylistScreen), findsNothing);
    final look = s.looks.all.single;
    expect(look.source, lookSourceStylist);
    expect([for (final i in look.items) i.itemId], ['a', 'b', 'c']);
    expect(s.plans.stored[s.day]!.lookId, look.id);
    expect(s.plans.stored[s.day]!.confirmed, isFalse);
  });

  testWidgets('pianificazione non riuscita: il look appena creato viene tolto e si può riprovare', (tester) async {
    final s = _Setup();
    await s.open(tester);

    s.plans.failWriting = true;
    await tester.tap(find.text('Pianifica per ${shortDayLabel(s.day)}'));
    await tester.pumpAndSettle();
    expect(find.text('Pianificazione non riuscita. Riprova.'), findsOneWidget);
    expect(s.looks.all, isEmpty);
    expect(s.plans.stored, isEmpty);
    expect(find.byType(StylistScreen), findsOneWidget);

    s.plans.failWriting = false;
    await tester.tap(find.text('Pianifica per ${shortDayLabel(s.day)}'));
    await tester.pumpAndSettle();
    expect(s.looks.all, hasLength(1));
    expect(s.plans.stored.keys, [s.day]);
  });

  testWidgets('senza meteo scelto non si chiede nessun meteo', (tester) async {
    final s = _Setup();
    await s.open(tester, source: 'nessuna');
    expect(s.weather.dayCalls, isEmpty);
    expect(s.weather.calls, isEmpty);
    expect(find.text('Pianifica per ${shortDayLabel(s.day)}'), findsOneWidget);
  });

  testWidgets('previsione del giorno non disponibile: messaggio per quel giorno e la proposta resta', (tester) async {
    final s = _Setup();
    s.weather.summary = null;
    await s.open(tester);

    expect(find.text('Previsione per ${shortDayLabel(s.day)} non disponibile. La proposta non tiene conto del tempo.'),
        findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Pianifica per ${shortDayLabel(s.day)}'), findsOneWidget);
  });
}
