// La pianificazione della settimana: 7 giorni da oggi, scelta di un look salvato, sostituzione con «Annulla».
// Look e piani in memoria, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/looks.dart';
import 'package:dressit/screens/stylist.dart';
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

final _clock = DateTime(2026, 12, 11, 9, 30);

class _Setup {
  _Setup() {
    wardrobe = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);
    looks = MemoryLooks(wardrobe);
    plans = MemoryPlans(looks, now: () => _clock);
  }

  late final MemoryWardrobe wardrobe;
  late final MemoryLooks looks;
  late final MemoryPlans plans;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: fakeServices(looks: looks, plans: plans),
        child: MaterialApp(home: WeekPlanScreen(now: () => _clock)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Tocca «Pianifica» del giorno [index] (0 = oggi) e sceglie «Scegli un look salvato» e poi [title].
  Future<void> chooseSaved(WidgetTester tester, int index, String title) async {
    await tester.tap(find.text('Pianifica').at(index));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scegli un look salvato'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('7 giorni da oggi, nessun giorno passato', (tester) async {
    final s = _Setup();
    await s.pump(tester);

    for (final day in planWindow(_clock)) {
      expect(find.textContaining(shortDayLabel(day)), findsOneWidget, reason: day);
    }
    expect(find.text('Oggi, ven 11/12'), findsOneWidget);
    expect(find.text('Nessun look'), findsNWidgets(7));
    expect(find.text('Pianifica'), findsNWidgets(7));
    expect(find.textContaining('ieri'), findsNothing);
    expect(find.textContaining('gio 10/12'), findsNothing);
    expect(find.textContaining('ven 18/12'), findsNothing);
  });

  testWidgets('«Scegli un look salvato»: un tocco sul look lo salva per quel giorno', (tester) async {
    final s = _Setup();
    final look = await s.looks.createLook(title: 'Look da ufficio', itemIds: ['1', '2']);
    await s.pump(tester);

    await s.chooseSaved(tester, 1, 'Look da ufficio');

    expect(s.plans.stored.keys, ['2026-12-12']);
    expect(s.plans.stored['2026-12-12']!.lookId, look.id);
    expect(find.text('Look da ufficio'), findsOneWidget);
    expect(find.text('Maglione blu, Sneaker'), findsOneWidget);
    expect(find.text('Nessun look'), findsNWidgets(6));
    expect(find.text('Look sostituito'), findsNothing);
  });

  testWidgets('senza look salvati il foglio lo dice', (tester) async {
    final s = _Setup();
    await s.pump(tester);
    await tester.tap(find.text('Pianifica').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scegli un look salvato'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Non hai ancora look salvati'), findsOneWidget);
    expect(s.plans.stored, isEmpty);
  });

  testWidgets('sostituire un look mostra «Look sostituito» e «Annulla» rimette il precedente', (tester) async {
    final s = _Setup();
    final first = await s.looks.createLook(title: 'Primo look', itemIds: ['1']);
    final second = await s.looks.createLook(title: 'Secondo look', itemIds: ['2']);
    await s.plans.planLook('2026-12-12', first.id);
    await s.pump(tester);
    expect(find.text('Primo look'), findsOneWidget);

    await s.chooseSaved(tester, 1, 'Secondo look');
    expect(s.plans.stored['2026-12-12']!.lookId, second.id);
    expect(find.text('Look sostituito'), findsOneWidget);

    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(s.plans.stored['2026-12-12']!.lookId, first.id);
    expect(find.text('Primo look'), findsOneWidget);
    expect(find.text('Secondo look'), findsNothing);
  });

  testWidgets('scegliere lo stesso look non è una sostituzione', (tester) async {
    final s = _Setup();
    final look = await s.looks.createLook(title: 'Primo look', itemIds: ['1']);
    await s.plans.planLook('2026-12-12', look.id);
    await s.pump(tester);
    // Nella lista c'è un solo «Primo look» in più oltre alla riga.
    await tester.tap(find.text('Pianifica').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scegli un look salvato'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Primo look').last);
    await tester.pumpAndSettle();
    expect(find.text('Look sostituito'), findsNothing);
    expect(s.plans.stored['2026-12-12']!.lookId, look.id);
  });

  testWidgets('«Togli» toglie il look e «Annulla» lo rimette', (tester) async {
    final s = _Setup();
    final look = await s.looks.createLook(title: 'Primo look', itemIds: ['1']);
    await s.plans.planLook('2026-12-13', look.id);
    await s.pump(tester);

    await tester.tap(find.text('Togli'));
    await tester.pumpAndSettle();
    expect(s.plans.stored, isEmpty);
    expect(find.text('Nessun look'), findsNWidgets(7));
    expect(find.text('Look tolto dal giorno'), findsOneWidget);

    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(s.plans.stored['2026-12-13']!.lookId, look.id);
    expect(find.text('Primo look'), findsOneWidget);
  });

  testWidgets('un giorno confermato mostra «Indossato» senza pulsanti', (tester) async {
    final s = _Setup();
    final look = await s.looks.createLook(title: 'Primo look', itemIds: ['1']);
    await s.plans.planLook('2026-12-11', look.id);
    await s.plans.confirmPlan('2026-12-11');
    await s.pump(tester);

    expect(find.text('Indossato'), findsOneWidget);
    expect(find.text('Pianifica'), findsNWidgets(6));
    expect(find.text('Togli'), findsNothing);
  });

  testWidgets('scrittura non riuscita: messaggio, niente cambiato', (tester) async {
    final s = _Setup();
    await s.looks.createLook(title: 'Primo look', itemIds: ['1']);
    await s.pump(tester);
    s.plans.failWriting = true;
    await s.chooseSaved(tester, 2, 'Primo look');
    expect(find.text('Pianificazione non riuscita. Riprova.'), findsOneWidget);
    expect(s.plans.stored, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«Chiedi allo stylist»: apre lo stylist, «Pianifica per …» e si torna con il piano salvato',
      (tester) async {
    final s = _Setup();
    s.wardrobe.items
      ..clear()
      ..['a'] = Item.fromJson({...itemJson('a', category: 'top', name: 'Maglia A'), 'warmth': 1})
      ..['b'] = Item.fromJson({...itemJson('b', category: 'bottom', name: 'Jeans B'), 'warmth': 1})
      ..['c'] = Item.fromJson({...itemJson('c', category: 'shoes', name: 'Scarpe C'), 'warmth': 1});
    final weather = FakeWeather(hotWeather);
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      s.wardrobe,
      child: ServicesScope(
        services: fakeServices(
          looks: s.looks,
          plans: s.plans,
          weather: weather,
          location: FakeLocation(const LocationResult.ok(41.9, 12.5)),
          settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
        ),
        child: MaterialApp(home: WeekPlanScreen(now: () => _clock)),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pianifica').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chiedi allo stylist'));
    await tester.pumpAndSettle();
    expect(find.byType(StylistScreen), findsOneWidget);
    expect(weather.dayCalls.single.$3, '2026-12-12');

    await tester.tap(find.text('Pianifica per ${shortDayLabel('2026-12-12')}'));
    await tester.pumpAndSettle();

    expect(find.byType(StylistScreen), findsNothing);
    expect(find.byType(WeekPlanScreen), findsOneWidget);
    expect(s.plans.stored.keys, ['2026-12-12']);
    final look = s.looks.all.single;
    expect(s.plans.stored['2026-12-12']!.lookId, look.id);
    expect(find.text('Maglia A, Jeans B, Scarpe C'), findsOneWidget);
    expect(find.text('Look sostituito'), findsNothing);
  });

  testWidgets('il pulsante calendario della scheda Look apre la settimana', (tester) async {
    final s = _Setup();
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      s.wardrobe,
      child: ServicesScope(
        services: fakeServices(looks: s.looks, plans: s.plans),
        child: const MaterialApp(home: Scaffold(body: LooksScreen())),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Pianifica la settimana'));
    await tester.pumpAndSettle();

    expect(find.byType(WeekPlanScreen), findsOneWidget);
    expect(find.text('Settimana'), findsOneWidget);
    expect(find.text('Pianifica'), findsNWidgets(7));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(WeekPlanScreen), findsNothing);
    expect(find.byType(LooksScreen), findsOneWidget);
  });

  testWidgets('dopo la mezzanotte la finestra riparte dal giorno nuovo', (tester) async {
    final s = _Setup();
    await s.looks.createLook(title: 'Primo look', itemIds: ['1']);
    var clock = _clock;
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      s.wardrobe,
      child: ServicesScope(
        services: fakeServices(looks: s.looks, plans: s.plans),
        child: MaterialApp(home: WeekPlanScreen(now: () => clock)),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Oggi, ven 11/12'), findsOneWidget);

    clock = DateTime(2026, 12, 12, 0, 5);
    await s.chooseSaved(tester, 1, 'Primo look');

    expect(find.text('Oggi, sab 12/12'), findsOneWidget);
    expect(find.textContaining('ven 11/12'), findsNothing);
    expect(find.text('Pianifica'), findsNWidgets(7));
    expect(find.textContaining('18/12'), findsOneWidget);
  });

  testWidgets('lettura non riuscita: errore con «Riprova», poi si legge', (tester) async {
    final s = _Setup();
    s.plans.failReading = true;
    await s.pump(tester);
    expect(find.text('Impossibile leggere la pianificazione.'), findsOneWidget);
    s.plans.failReading = false;
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(find.text('Nessun look'), findsNWidgets(7));
  });

  testWidgets('capo eliminato dopo la pianificazione: «Capo eliminato: …»', (tester) async {
    final s = _Setup();
    final look = await s.looks.createLook(title: 'Primo look', itemIds: ['1', '2']);
    await s.plans.planLook('2026-12-12', look.id);
    s.wardrobe.items.remove('1');
    await s.pump(tester);

    expect(find.text('Capo eliminato: Maglione blu, Sneaker'), findsOneWidget);
  });

  testWidgets('un piano per ieri inserito a mano non compare', (tester) async {
    final s = _Setup();
    final look = await s.looks.createLook(title: 'Look di ieri', itemIds: ['1']);
    s.plans.stored['2026-12-10'] = (lookId: look.id, confirmed: false);
    await s.pump(tester);

    expect(find.text('Look di ieri'), findsNothing);
    expect(find.text('Nessun look'), findsNWidgets(7));
    expect(find.textContaining('gio 10/12'), findsNothing);
  });
}
