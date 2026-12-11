// Punto 21, casi limite delle schermate: doppio tocco su «Confermo», giorno passato dalla UI, piano confermato
// nel frattempo, stylist per un giorno passato o con una città. Dati sintetici, tutto in memoria.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/screens/week_plan.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/weather/location.dart';
import 'package:dressit/wear_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

/// Un armadio la cui lettura aspetta [gate] (se c'è): simula un database lento.
class _SlowWardrobe extends MemoryWardrobe {
  _SlowWardrobe(super.items);
  Completer<void>? gate;

  @override
  Future<List<Item>> listItems() async {
    final pending = gate;
    if (pending != null) await pending.future;
    return super.listItems();
  }
}

class _Setup {
  _Setup() {
    wardrobe = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);
    looks = MemoryLooks(wardrobe);
    plans = MemoryPlans(looks, now: () => clock);
  }

  DateTime clock = DateTime(2026, 12, 11, 9);
  late final MemoryWardrobe wardrobe;
  late final MemoryLooks looks;
  late final MemoryPlans plans;

  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpWeek(WidgetTester tester) async {
    bigScreen(tester);
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: fakeServices(looks: looks, plans: plans),
        child: MaterialApp(home: WeekPlanScreen(now: () => clock)),
      ),
    ));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('doppio tocco rapido su «Confermo»: una sola scrittura nello storico e una sola conferma', (tester) async {
    final s = _Setup();
    final slow = _SlowWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);
    final looks = MemoryLooks(slow);
    final plans = MemoryPlans(looks, now: () => s.clock);
    final look = await looks.createLook(title: 'Look QA', itemIds: ['1', '2']);
    await plans.planLook('2026-12-11', look.id);
    s.bigScreen(tester);
    await tester.pumpWidget(WardrobeScope.scope(
      slow,
      child: ServicesScope(
        services: fakeServices(looks: looks, plans: plans),
        child: MaterialApp(home: Scaffold(body: WardrobeScreen(onAddFirst: () {}, now: () => s.clock))),
      ),
    ));
    await tester.pumpAndSettle();

    // La lettura dell'armadio è lenta (come il database vero): il secondo tocco arriva mentre il primo lavora.
    slow.gate = Completer<void>();
    await tester.tap(find.text('Confermo'));
    await tester.pump();
    await tester.tap(find.text('Confermo'), warnIfMissed: false);
    await tester.pump();
    slow.gate!.complete();
    slow.gate = null;
    await tester.pumpAndSettle();

    expect(slow.setWornOnCalls, hasLength(1));
    expect(plans.confirmCalls, 1);
    expect(slow.wear['1'], {'2026-12-11'});
    expect(find.text('Look di oggi confermato'), findsOneWidget);
  });

  testWidgets('schermata lasciata aperta oltre la mezzanotte: «Pianifica» sul giorno ormai passato è rifiutato',
      (tester) async {
    final s = _Setup();
    await s.looks.createLook(title: 'Look QA', itemIds: ['1']);
    await s.pumpWeek(tester);
    expect(find.text('Oggi, ven 11/12'), findsOneWidget);

    // Nessuna rilettura: la riga di ieri è ancora a video, ma il repository non la accetta.
    s.clock = DateTime(2026, 12, 12, 0, 5);
    await tester.tap(find.text('Pianifica').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scegli un look salvato'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Look QA'));
    await tester.pumpAndSettle();

    expect(find.text('Non si pianificano i giorni passati.'), findsOneWidget);
    expect(s.plans.stored, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('giorno confermato altrove nel frattempo: «Pianifica» mostra il motivo e non cambia il piano',
      (tester) async {
    final s = _Setup();
    final first = await s.looks.createLook(title: 'Primo look', itemIds: ['1']);
    await s.looks.createLook(title: 'Secondo look', itemIds: ['2']);
    await s.plans.planLook('2026-12-11', first.id);
    await s.pumpWeek(tester);

    s.plans.stored['2026-12-11'] = (lookId: first.id, confirmed: true);
    await tester.tap(find.text('Pianifica').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scegli un look salvato'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Secondo look'));
    await tester.pumpAndSettle();

    expect(find.text('Il look di quel giorno è già stato confermato.'), findsOneWidget);
    expect(s.plans.stored['2026-12-11']!.lookId, first.id);
    expect(find.text('Look sostituito'), findsNothing);
  });

  testWidgets('look cancellato dopo la pianificazione: il giorno torna «Nessun look» senza errori', (tester) async {
    final s = _Setup();
    final look = await s.looks.createLook(title: 'Look QA', itemIds: ['1']);
    await s.plans.planLook('2026-12-12', look.id);
    await s.looks.deleteLook(look.id);
    await s.pumpWeek(tester);

    expect(find.text('Look QA'), findsNothing);
    expect(find.text('Nessun look'), findsNWidgets(7));
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 1.3, 1.6]) {
   testWidgets('320 px di larghezza, testo x$scale, titolo lungo e «Togli»: nessun overflow', (tester) async {
    final s = _Setup();
    final look = await s.looks.createLook(
        title: 'Un look dal titolo molto lungo per vedere se la riga della settimana va a capo', itemIds: ['1', '2']);
    await s.plans.planLook('2026-12-12', look.id);
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(WardrobeScope.scope(
      s.wardrobe,
      child: ServicesScope(
        services: fakeServices(looks: s.looks, plans: s.plans),
        child: MaterialApp(home: WeekPlanScreen(now: () => s.clock)),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Togli'), findsOneWidget);
    expect(tester.takeException(), isNull);
   });
  }

  testWidgets('320 px, testo x1.6, giorno senza piano: solo «Pianifica», nessun overflow', (tester) async {
    final s = _Setup();
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(WardrobeScope.scope(
      s.wardrobe,
      child: ServicesScope(
        services: fakeServices(looks: s.looks, plans: s.plans),
        child: MaterialApp(home: WeekPlanScreen(now: () => s.clock)),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('stylist aperto per un giorno', () {
    Item g(String id, String category, String name) =>
        Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': 1});

    Future<_Setup> open(WidgetTester tester, String day, FakeWeather weather, MemorySettings settings,
        {FakeLocation? location}) async {
      final s = _Setup();
      s.wardrobe.items
        ..clear()
        ..['a'] = g('a', 'top', 'Maglia A')
        ..['b'] = g('b', 'bottom', 'Jeans B')
        ..['c'] = g('c', 'shoes', 'Scarpe C');
      s.bigScreen(tester);
      await tester.pumpWidget(WardrobeScope.scope(
        s.wardrobe,
        child: ServicesScope(
          services: fakeServices(
              looks: s.looks,
              plans: s.plans,
              weather: weather,
              location: location ?? FakeLocation(const LocationResult.ok(41.9, 12.5)),
              settings: settings),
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
      return s;
    }

    testWidgets('giorno passato: «Pianifica per …» è rifiutato, il look creato viene tolto', (tester) async {
      // Orologio del repository: l'11 dicembre; la pagina viene aperta per il 10 (come dopo una mezzanotte).
      final s = await open(tester, '2026-12-10', FakeWeather(hotWeather),
          MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}));
      s.clock = DateTime(2026, 12, 11, 9);
      await tester.tap(find.text('Pianifica per ${shortDayLabel('2026-12-10')}'));
      await tester.pumpAndSettle();

      expect(find.text('Non si pianificano i giorni passati.'), findsOneWidget);
      expect(s.looks.all, isEmpty);
      expect(s.plans.stored, isEmpty);
      expect(find.byType(StylistScreen), findsOneWidget);
    });

    testWidgets('con una città scelta: si chiede la previsione del giorno alle coordinate della città, non il meteo di adesso',
        (tester) async {
      final weather = FakeWeather(hotWeather);
      final location = FakeLocation(const LocationResult.ok(1, 1));
      await open(
        tester,
        '2026-12-13',
        weather,
        MemorySettings({
          SettingsRepository.weatherSourceKey: 'citta',
          SettingsRepository.weatherCityKey: '{"name":"Torino","lat":45.07,"lon":7.69}',
        }),
        location: location,
      );

      expect(weather.dayCalls, [(45.07, 7.69, '2026-12-13')]);
      expect(weather.calls, isEmpty);
      expect(location.asked, isEmpty);
    });

    testWidgets('previsione mancante: nessun «°C di adesso» al posto di quella del giorno', (tester) async {
      final weather = FakeWeather(null);
      await open(tester, '2026-12-13', weather,
          MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}));

      expect(find.textContaining('°C,'), findsNothing);
      expect(find.textContaining('non disponibile'), findsOneWidget);
      expect(weather.calls, isEmpty);
    });
  });
}
