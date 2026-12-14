// La schermata «Valigia»: creazione di un viaggio, giorni con meteo e look, lista unica con spunte e barra,
// eliminazione. Armadio e servizi in memoria, orologio fisso a lunedì 14 dicembre 2026. Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/trip.dart';
import 'package:dressit/storage/settings_repository.dart' show SettingsRepository, WeatherCity;
import 'package:dressit/stylist/weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_capsules.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';
import 'memory_trips.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String category, String name) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': 4});

MemoryWardrobe closet() => MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'top', 'Maglia B'),
      garment('c', 'bottom', 'Jeans C'),
      garment('d', 'bottom', 'Jeans D'),
      garment('e', 'shoes', 'Scarpe E'),
    ]);

final clock = DateTime(2026, 12, 14, 9);
DateTime now() => clock;

const firenze = WeatherCity(name: 'Firenze', lat: 43.77, lon: 11.26);

class Harness {
  Harness(this.wardrobe, {WeatherSummary? weather, MemorySettings? settings}) : weather = FakeWeather(weather) {
    looks = MemoryLooks(wardrobe);
    plans = MemoryPlans(looks, now: now);
    capsules = MemoryCapsules(wardrobe);
    trips = MemoryTrips(looks, plans, capsules, now: now);
    services = fakeServices(
        looks: looks, plans: plans, capsules: capsules, trips: trips, weather: this.weather, settings: settings);
  }

  final MemoryWardrobe wardrobe;
  final FakeWeather weather;
  late final MemoryLooks looks;
  late final MemoryPlans plans;
  late final MemoryCapsules capsules;
  late final MemoryTrips trips;
  late final AppServices services;
}

Future<void> pumpTrips(WidgetTester tester, Harness h) async {
  tester.view.physicalSize = const Size(1200, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    h.wardrobe,
    child: ServicesScope(
      services: h.services,
      child: MaterialApp(home: TripScreen(now: now)),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Sceglie Firenze dal selettore e tocca «Prepara».
Future<void> createInFirenze(WidgetTester tester) async {
  await tester.tap(find.text('Prepara la valigia'));
  await tester.pumpAndSettle();
  expect(tester.widget<FilledButton>(find.byKey(const ValueKey('viaggio-prepara'))).onPressed, isNull);
  await tester.tap(find.byKey(const ValueKey('viaggio-citta')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), 'Firenze');
  await tester.pumpAndSettle();
  await tester.tap(find.text('Firenze').last);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('viaggio-prepara')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('senza viaggi c\'è l\'invito a preparare la valigia', (tester) async {
    await pumpTrips(tester, Harness(closet()));
    expect(find.text('Nessun viaggio'), findsOneWidget);
    expect(find.text('Prepara la valigia'), findsOneWidget);
  });

  testWidgets('crea il viaggio: una sola richiesta di meteo, un look per giorno, giorni con il meteo', (tester) async {
    final h = Harness(closet(), weather: coldWeather);
    await pumpTrips(tester, h);
    await createInFirenze(tester);

    expect(h.trips.stored, hasLength(1));
    final trip = h.trips.stored.values.single;
    expect(trip.cityName, 'Firenze');
    expect(trip.startsOn, '2026-12-14');
    expect(trip.days, 3);
    // Una richiesta per tutti i giorni, non una per giorno.
    expect(h.weather.daysCalls.first, ['2026-12-14', '2026-12-15', '2026-12-16']);
    expect(h.weather.dayCalls, isEmpty);
    // Un look per giorno, nei piani.
    expect(h.plans.stored.keys.toSet(), {'2026-12-14', '2026-12-15', '2026-12-16'});

    expect(find.text('Valigia Firenze'), findsOneWidget);
    for (final day in ['2026-12-14', '2026-12-15', '2026-12-16']) {
      expect(find.byKey(ValueKey('giorno-$day')), findsOneWidget);
    }
    expect(find.textContaining('min 3 / max 9 °C'), findsNWidgets(3));
    // Con la rotazione il terzo giorno ha di nuovo gli stessi capi del primo: usa lo stesso look (stesso titolo).
    expect(h.plans.stored['2026-12-14']!.lookId, h.plans.stored['2026-12-16']!.lookId);
    expect(h.plans.stored['2026-12-15']!.lookId, isNot(h.plans.stored['2026-12-14']!.lookId));
    expect(h.looks.all.where((l) => l.title.startsWith('Valigia Firenze')), hasLength(2));
    expect(find.text('Valigia Firenze · lun 14/12'), findsNWidgets(2));
  });

  testWidgets('senza previsione i giorni dicono «Previsione non ancora disponibile» e il look c\'è lo stesso',
      (tester) async {
    final h = Harness(closet());
    await pumpTrips(tester, h);
    await createInFirenze(tester);
    expect(find.text('Previsione non ancora disponibile'), findsNWidgets(3));
    expect(h.plans.stored, hasLength(3));
  });

  testWidgets('con «Senza meteo» non parte nessuna richiesta, né creando né aprendo; i giorni lo dicono',
      (tester) async {
    final h = Harness(closet(),
        weather: coldWeather, settings: MemorySettings({SettingsRepository.weatherSourceKey: 'nessuna'}));
    await pumpTrips(tester, h);
    await createInFirenze(tester);

    expect(h.weather.daysCalls, isEmpty);
    expect(h.weather.dayCalls, isEmpty);
    expect(h.weather.calls, isEmpty);
    expect(h.plans.stored.keys.toSet(), {'2026-12-14', '2026-12-15', '2026-12-16'});
    expect(find.text('Senza meteo (scelta fatta nello stylist)'), findsNWidgets(3));
    expect(find.text('Previsione non ancora disponibile'), findsNothing);
    expect(find.textContaining('min 3 / max 9 °C'), findsNothing);
  });

  testWidgets('la scelta «Posizione» o «Città» non impedisce la richiesta del meteo della valigia', (tester) async {
    final h = Harness(closet(),
        weather: coldWeather, settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}));
    await pumpTrips(tester, h);
    await createInFirenze(tester);
    expect(h.weather.daysCalls, isNotEmpty);
    expect(find.textContaining('min 3 / max 9 °C'), findsNWidgets(3));
  });

  testWidgets('la lista della valigia non ha doppioni, con la barra «N di M in valigia» che segue le spunte',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final h = Harness(closet());
    await pumpTrips(tester, h);
    await createInFirenze(tester);

    // 3 giorni con 2 sopra, 2 sotto e le scarpe: 5 capi in tutto, ognuno una volta.
    expect(find.byType(CheckboxListTile), findsNWidgets(5));
    expect(find.text('0 di 5 in valigia'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('valigia-a')), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const ValueKey('valigia-a')));
    await tester.pumpAndSettle();
    expect(find.text('1 di 5 in valigia'), findsOneWidget);
    expect(find.bySemanticsLabel('1 di 5 in valigia'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, closeTo(0.2, 1e-9));
    final tripId = h.trips.stored.keys.single;
    expect(h.trips.stored[tripId]!.packedItemIds, {'a'});

    await tester.tap(find.byKey(const ValueKey('valigia-a')));
    await tester.pumpAndSettle();
    expect(find.text('0 di 5 in valigia'), findsOneWidget);
    expect(h.trips.stored[tripId]!.packedItemIds, isEmpty);
    semantics.dispose();
  });

  testWidgets('una spunta che non si salva torna com\'era e lo dice', (tester) async {
    final h = Harness(closet());
    await pumpTrips(tester, h);
    await createInFirenze(tester);
    h.trips.failing = true;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('valigia-a')), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const ValueKey('valigia-a')));
    await tester.pumpAndSettle();
    expect(find.text('0 di 5 in valigia'), findsOneWidget);
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
  });

  testWidgets('un piano già esistente non viene sostituito e i suoi capi entrano nella lista', (tester) async {
    final h = Harness(closet());
    final mine = await h.looks.createLook(title: 'Il mio look', itemIds: ['e']);
    await h.plans.planLook('2026-12-14', mine.id);
    await pumpTrips(tester, h);
    await createInFirenze(tester);

    expect(h.plans.stored['2026-12-14']!.lookId, mine.id);
    expect(find.text('Il mio look'), findsOneWidget);
    expect(find.text('Scarpe E'), findsWidgets);
    expect(find.byType(CheckboxListTile), findsNWidgets(5));
  });

  testWidgets('i giorni già pianificati non contano per la rotazione dei nuovi look', (tester) async {
    // Il 14 è già pianificato con Maglia A e Jeans C: se contasse per la rotazione, il 15 non potrebbe
    // riprenderli; invece i giorni nuovi ruotano da zero tra i capi mai indossati.
    final h = Harness(closet());
    final mine = await h.looks.createLook(title: 'Il mio look', itemIds: ['a', 'c']);
    await h.plans.planLook('2026-12-14', mine.id);
    await pumpTrips(tester, h);
    await createInFirenze(tester);

    expect(h.trips.createdOutfits.single.keys, isNot(contains('2026-12-14')));
    expect(h.trips.createdOutfits.single.keys, containsAll(['2026-12-15', '2026-12-16']));
    expect(h.plans.stored['2026-12-14']!.lookId, mine.id);
  });

  testWidgets('un viaggio che si sovrappone a un altro non si crea e dice perché', (tester) async {
    final h = Harness(closet());
    await h.trips.createTrip(city: firenze, startsOn: '2026-12-15', days: 2);
    await pumpTrips(tester, h);
    expect(find.text('Firenze'), findsOneWidget);
    expect(find.textContaining('2 giorni'), findsOneWidget);
    await tester.tap(find.text('Nuovo viaggio'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('viaggio-citta')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Firenze');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Firenze').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('viaggio-prepara')));
    await tester.pumpAndSettle();

    expect(find.text('Hai già un viaggio in questi giorni.'), findsOneWidget);
    expect(h.trips.stored, hasLength(1));
    // Si resta sulla schermata del nuovo viaggio, che si può ritentare.
    expect(find.text('Nuovo viaggio'), findsWidgets);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('viaggio-prepara'))).onPressed, isNotNull);
  });

  testWidgets('«Elimina viaggio» chiede conferma; i look dei giorni restano', (tester) async {
    final h = Harness(closet());
    await pumpTrips(tester, h);
    await createInFirenze(tester);
    final looksBefore = h.looks.all.length;
    expect(looksBefore, greaterThan(0));

    await tester.ensureVisible(find.text('Elimina viaggio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina viaggio'));
    await tester.pumpAndSettle();
    expect(find.text('Elimina il viaggio?'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(h.trips.stored, hasLength(1));

    await tester.ensureVisible(find.text('Elimina viaggio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina viaggio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    expect(h.trips.stored, isEmpty);
    expect(h.looks.all, hasLength(looksBefore));
    expect(h.plans.stored, hasLength(3));
    // Si torna all'elenco, ora vuoto.
    expect(find.text('Nessun viaggio'), findsOneWidget);
  });

  testWidgets('con una capsula che ha date il viaggio lo spiega e usa solo i suoi capi nei giorni in cui vale',
      (tester) async {
    final h = Harness(closet());
    await h.capsules.createCapsule(
        name: 'Mare', startsOn: '2026-12-14', endsOn: '2026-12-14', itemIds: ['a', 'c', 'e']);
    await pumpTrips(tester, h);
    await tester.tap(find.text('Prepara la valigia'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('viaggio-capsula')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mare').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('La capsula vale dal 14/12/2026 al 14/12/2026'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('viaggio-citta')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Firenze');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Firenze').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('viaggio-prepara')));
    await tester.pumpAndSettle();

    final trip = h.trips.stored.values.single;
    expect(trip.capsuleId, isNotNull);
    final first = h.trips.createdOutfits.single['2026-12-14']!;
    expect(first.toSet(), {'a', 'c', 'e'});
    // I giorni dopo non sono limitati: hanno comunque un look.
    expect(h.trips.createdOutfits.single.keys, containsAll(['2026-12-15', '2026-12-16']));
  });
}
