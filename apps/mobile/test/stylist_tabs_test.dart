// Passo 7, correzioni: il meteo parte solo aprendo la scheda Stylist e non si rifà inutilmente.
// Cambio scheda avanti e indietro, capo aggiunto, fonte nessuna/città, permesso negato. Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/weather/cities.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String category, String name) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': 3, 'lastWornAt': null});

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
  await tester.pumpAndSettle();
}

Future<void> pumpApp(WidgetTester tester, MemoryWardrobe wardrobe, AppServices services) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: services));
  await tester.pumpAndSettle();
}

void main() {
  const located = LocationResult.ok(41.9, 12.5);
  const posizione = {SettingsRepository.weatherSourceKey: 'posizione'};

  testWidgets('avanti e indietro tra le schede: il meteo fresco non si richiede di nuovo', (tester) async {
    final location = FakeLocation(located);
    final weather = FakeWeather(hotWeather);
    await pumpApp(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: MemorySettings(posizione), location: location, weather: weather),
    );
    // Finché la scheda non è aperta, né permesso né meteo.
    expect(location.asked, isEmpty);
    expect(weather.calls, isEmpty);
    await openTab(tester, 'Stylist');
    await openTab(tester, 'Armadio');
    await openTab(tester, 'Stylist');
    await openTab(tester, 'Aggiungi');
    await openTab(tester, 'Stylist');

    expect(weather.calls, hasLength(1));
    expect(location.asked, [false]);
  });

  testWidgets('capo aggiunto mentre si era altrove: tornando sullo Stylist c\'è, senza nuovo meteo', (tester) async {
    final wardrobe = MemoryWardrobe([garment('a', 'top', 'Maglia A')]);
    final weather = FakeWeather(hotWeather);
    await pumpApp(
      tester,
      wardrobe,
      fakeServices(settings: MemorySettings(posizione), location: FakeLocation(located), weather: weather),
    );
    await openTab(tester, 'Stylist');
    expect(find.text('Jeans B'), findsNothing);

    await openTab(tester, 'Armadio');
    wardrobe.items['b'] = garment('b', 'bottom', 'Jeans B');
    await openTab(tester, 'Stylist');

    expect(find.text('Jeans B'), findsOneWidget);
    expect(weather.calls, hasLength(1));
  });

  testWidgets('armadio vuoto che si riempie: il meteo parte solo alla prima apertura con capi', (tester) async {
    final wardrobe = MemoryWardrobe();
    final weather = FakeWeather(hotWeather);
    await pumpApp(
      tester,
      wardrobe,
      fakeServices(settings: MemorySettings(posizione), location: FakeLocation(located), weather: weather),
    );
    await openTab(tester, 'Stylist');
    expect(weather.calls, isEmpty);

    await openTab(tester, 'Armadio');
    wardrobe.items['a'] = garment('a', 'top', 'Maglia A');
    wardrobe.items['b'] = garment('b', 'bottom', 'Jeans B');
    await openTab(tester, 'Stylist');
    expect(weather.calls, hasLength(1));
    expect(find.text('Jeans B'), findsOneWidget);
  });

  testWidgets('fonte «nessuna»: aprendo la scheda nessuna posizione e nessun meteo', (tester) async {
    final location = FakeLocation(located);
    final weather = FakeWeather(hotWeather);
    await pumpApp(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(
        settings: MemorySettings({SettingsRepository.weatherSourceKey: 'nessuna'}),
        location: location,
        weather: weather,
      ),
    );
    await openTab(tester, 'Stylist');
    await openTab(tester, 'Armadio');
    await openTab(tester, 'Stylist');

    expect(location.asked, isEmpty);
    expect(weather.calls, isEmpty);
    expect(find.text('Proposta senza meteo.'), findsOneWidget);
    expect(find.text('La proposta di oggi'), findsOneWidget);
  });

  testWidgets('fonte «città»: aprendo la scheda il meteo è quello della città, senza posizione', (tester) async {
    final city = searchCities('').first;
    final location = FakeLocation(located);
    final weather = FakeWeather(hotWeather);
    final settings = MemorySettings({SettingsRepository.weatherSourceKey: 'citta'});
    await settings.setWeatherCity(city);
    await pumpApp(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: settings, location: location, weather: weather),
    );
    expect(weather.calls, isEmpty);
    await openTab(tester, 'Stylist');

    expect(weather.calls, [(city.lat, city.lon)]);
    expect(location.asked, isEmpty);
  });

  testWidgets('permesso tolto: ad ogni apertura si riprova senza chiedere il permesso, mai con askPermission', (tester) async {
    final location = FakeLocation(LocationResult.negato);
    final weather = FakeWeather(hotWeather);
    await pumpApp(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: MemorySettings(posizione), location: location, weather: weather),
    );
    await openTab(tester, 'Stylist');
    expect(find.textContaining('Non ho il permesso'), findsOneWidget);
    await openTab(tester, 'Armadio');
    await openTab(tester, 'Stylist');

    expect(location.asked, everyElement(isFalse));
    expect(weather.calls, isEmpty);
    expect(find.text('Usa la mia posizione'), findsOneWidget);
  });

  testWidgets('meteo non disponibile: alla riapertura della scheda si riprova', (tester) async {
    final weather = FakeWeather(null);
    await pumpApp(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: MemorySettings(posizione), location: FakeLocation(located), weather: weather),
    );
    await openTab(tester, 'Stylist');
    expect(find.textContaining('Meteo non disponibile'), findsOneWidget);
    weather.summary = hotWeather;
    await openTab(tester, 'Armadio');
    await openTab(tester, 'Stylist');

    expect(weather.calls, hasLength(2));
    expect(find.textContaining('Meteo non disponibile'), findsNothing);
  });

  testWidgets('look salvato dallo stylist: aprendo «Look» dalla barra il titolo compare subito', (tester) async {
    final wardrobe = MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'bottom', 'Jeans B'),
      garment('c', 'shoes', 'Scarpe C'),
    ]);
    final looks = MemoryLooks(wardrobe);
    await pumpApp(
      tester,
      wardrobe,
      fakeServices(
        settings: MemorySettings({SettingsRepository.weatherSourceKey: 'nessuna'}),
        looks: looks,
      ),
    );
    // La scheda Look è già stata costruita (IndexedStack) e vuota: senza reload resterebbe così.
    expect(looks.all, isEmpty);
    await openTab(tester, 'Stylist');
    await tester.tap(find.text('Salva come look'));
    await tester.pumpAndSettle();
    expect(looks.all, hasLength(1));

    await openTab(tester, 'Look');

    final title = looks.all.single.title;
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('chiudere l\'app mentre si cerca il meteo non dà errori', (tester) async {
    final weather = FakeWeather(hotWeather);
    await pumpApp(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: MemorySettings(posizione), location: FakeLocation(located), weather: weather),
    );
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Stylist')));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
