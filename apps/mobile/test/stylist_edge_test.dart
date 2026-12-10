// Casi limite dello stylist (passo 7): città salvata non più in elenco o rovinata, schermo stretto con
// testo grande, schermata chiusa durante la richiesta, errore generico di posizione. Dati sintetici.
import 'dart:async';
import 'dart:convert';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/weather/cities.dart';
import 'package:dressit/weather/location.dart';
import 'package:dressit/weather/open_meteo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String category, String name, {int warmth = 3, String? lastWornAt}) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': warmth, 'lastWornAt': lastWornAt});

Widget host(MemoryWardrobe wardrobe, AppServices services, {double textScale = 1}) => WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: services,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(body: StylistScreen(onAddItems: () {})),
        ),
      ),
    );

/// La scheda diventa visibile (nell'app lo fa HomeShell): da qui parte il meteo.
Future<void> showTab(WidgetTester tester) async {
  await tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
  await tester.pumpAndSettle();
}

/// Un armadio la cui lettura dei capi si ferma finché il test non la libera.
class GatedWardrobe extends MemoryWardrobe {
  GatedWardrobe(super.items);
  Completer<void>? gate;

  @override
  Future<List<Item>> listItems() async {
    final g = gate;
    if (g != null) await g.future;
    return super.listItems();
  }
}

/// Un meteo che risponde solo quando lo decide il test.
class SlowWeather extends WeatherClient {
  final completer = Completer<WeatherSummary?>();
  int calls = 0;

  @override
  Future<WeatherSummary?> forecast(double lat, double lon) {
    calls++;
    return completer.future;
  }
}

void main() {
  void setSize(WidgetTester tester, Size size, [double ratio = 1]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
  }

  testWidgets('città salvata che non è più nell\'elenco: si usano le coordinate salvate', (tester) async {
    expect(italianCities.where((c) => c.name == 'Città Scomparsa'), isEmpty);
    setSize(tester, const Size(1200, 3000), 3);
    final weather = FakeWeather(coldWeather);
    await tester.pumpWidget(host(
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(
        settings: MemorySettings({
          SettingsRepository.weatherSourceKey: 'citta',
          SettingsRepository.weatherCityKey: jsonEncode({'name': 'Città Scomparsa', 'lat': 10.5, 'lon': 20.25}),
        }),
        weather: weather,
      ),
    ));
    await tester.pumpAndSettle();
    await showTab(tester);
    expect(weather.calls, [(10.5, 20.25)]);
    expect(find.text('Luogo: Città Scomparsa'), findsOneWidget);
  });

  for (final bad in [
    'non è json',
    '{"name":"X","lat":91,"lon":10}',
    '{"name":"X","lat":10,"lon":-181}',
    '{"name":"X","lat":1e999,"lon":10}',
    '{"name":"X","lat":null,"lon":10}',
  ]) {
    testWidgets('città salvata rovinata ($bad): nessuna richiesta, si torna alla scelta', (tester) async {
      setSize(tester, const Size(1200, 3000), 3);
      final weather = FakeWeather(coldWeather);
      await tester.pumpWidget(host(
        MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
        fakeServices(
          settings: MemorySettings({
            SettingsRepository.weatherSourceKey: 'citta',
            SettingsRepository.weatherCityKey: bad,
          }),
          weather: weather,
        ),
      ));
      await tester.pumpAndSettle();
      await showTab(tester);
      expect(weather.calls, isEmpty);
      expect(find.text('Scegli una città'), findsOneWidget);
      expect(find.text('Usa la mia posizione'), findsOneWidget);
    });
  }

  testWidgets('fonte salvata sconosciuta: si riparte dalla scelta, senza chiedere permessi', (tester) async {
    setSize(tester, const Size(1200, 3000), 3);
    final location = FakeLocation(LocationResult.negato);
    await tester.pumpWidget(host(
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: MemorySettings({SettingsRepository.weatherSourceKey: 'gps'}), location: location),
    ));
    await tester.pumpAndSettle();
    await showTab(tester);
    expect(location.asked, isEmpty);
    expect(find.text('Usa la mia posizione'), findsOneWidget);
  });

  testWidgets('errore generico di posizione: messaggio dedicato e la scelta non si salva', (tester) async {
    setSize(tester, const Size(1200, 3000), 3);
    final settings = MemorySettings();
    await tester.pumpWidget(host(
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: settings, location: FakeLocation(LocationResult.errore)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usa la mia posizione'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Non sono riuscito a leggere la posizione'), findsOneWidget);
    expect(settings.store, isEmpty);
  });

  testWidgets('schermata chiusa mentre il meteo è in corso: nessun errore quando la risposta arriva', (tester) async {
    setSize(tester, const Size(1200, 3000), 3);
    final weather = SlowWeather();
    await tester.pumpWidget(host(
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(
        settings: MemorySettings({
          SettingsRepository.weatherSourceKey: 'citta',
          SettingsRepository.weatherCityKey: jsonEncode({'name': 'Torino', 'lat': 45.07, 'lon': 7.69}),
        }),
        weather: weather,
      ),
    ));
    await tester.pumpAndSettle();
    unawaited(tester.state<StylistScreenState>(find.byType(StylistScreen)).reload());
    await tester.pump();
    await tester.pump();
    expect(weather.calls, 1);
    expect(find.text('Sto cercando il meteo…'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    weather.completer.complete(coldWeather);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('prima apertura con lettura dei capi lenta: la proposta non compare prima del meteo', (tester) async {
    setSize(tester, const Size(1200, 3000), 3);
    final wardrobe = GatedWardrobe([garment('a', 'top', 'Maglia A'), garment('b', 'bottom', 'Jeans B')]);
    final weather = FakeWeather(coldWeather);
    await tester.pumpWidget(host(
      wardrobe,
      fakeServices(
        settings: MemorySettings({
          SettingsRepository.weatherSourceKey: 'citta',
          SettingsRepository.weatherCityKey: jsonEncode({'name': 'Torino', 'lat': 45.07, 'lon': 7.69}),
        }),
        weather: weather,
      ),
    ));
    await tester.pumpAndSettle();

    // La scheda viene aperta mentre la lettura dei capi è lenta: già in questi fotogrammi c'è il
    // caricamento del meteo, e la proposta (senza meteo) non si vede.
    wardrobe.gate = Completer<void>();
    final loading = tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
    await tester.pump();
    await tester.pump();
    expect(weather.calls, isEmpty);
    expect(find.text('La proposta di oggi'), findsNothing);
    expect(find.text('Sto cercando il meteo…'), findsOneWidget);

    wardrobe.gate!.complete();
    await loading;
    await tester.pumpAndSettle();
    expect(weather.calls, [(45.07, 7.69)]);
    expect(find.text('La proposta di oggi'), findsOneWidget);
    expect(find.textContaining('Percepiti'), findsOneWidget);
  });

  testWidgets('durante la richiesta non ci sono pulsanti di scelta (niente doppi tocchi)', (tester) async {
    setSize(tester, const Size(1200, 3000), 3);
    final weather = SlowWeather();
    await tester.pumpWidget(host(
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(
        settings: MemorySettings({
          SettingsRepository.weatherSourceKey: 'citta',
          SettingsRepository.weatherCityKey: jsonEncode({'name': 'Torino', 'lat': 45.07, 'lon': 7.69}),
        }),
        weather: weather,
      ),
    ));
    await tester.pumpAndSettle();
    unawaited(tester.state<StylistScreenState>(find.byType(StylistScreen)).reload());
    await tester.pump();
    await tester.pump();
    expect(find.text('Usa la mia posizione'), findsNothing);
    expect(find.text('Scegli una città'), findsNothing);
    expect(find.text('Cambia'), findsNothing);
    weather.completer.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Scegli una città'), findsOneWidget);
  });

  for (final (label, scale) in [('testo normale', 1.0), ('testo molto grande', 2.0)]) {
    testWidgets('schermo stretto 320 px, $label: nessun overflow con meteo, avvisi e proposta', (tester) async {
      setSize(tester, const Size(320, 640));
      await tester.pumpWidget(host(
        MemoryWardrobe([
          garment('t1', 'top', 'Maglia con un nome davvero molto molto lungo da far andare a capo', warmth: 3),
          garment('b1', 'bottom', 'Jeans', warmth: 3),
          garment('s1', 'shoes', 'Scarpe molto pesanti per il caldo', warmth: 5),
          garment('c1', 'outerwear', 'Giacca leggera', warmth: 1),
        ]),
        fakeServices(
          settings: MemorySettings({
            SettingsRepository.weatherSourceKey: 'citta',
            SettingsRepository.weatherCityKey: jsonEncode({'name': "Reggio nell'Emilia", 'lat': 44.7, 'lon': 10.63}),
          }),
          weather: FakeWeather(coldWeather),
        ),
        textScale: scale,
      ));
      await tester.pumpAndSettle();
      // La scheda diventa visibile: il meteo arriva e la card è nel caso peggiore (più testo).
      await showTab(tester);
      expect(find.textContaining('Percepiti'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // La lista è lunga: si scorre fino ai crediti, poi si controlla di nuovo che non ci siano overflow.
      await tester.scrollUntilVisible(find.text('Dati meteo: Open-Meteo.com (CC BY 4.0)'), 200);
      await tester.ensureVisible(find.text('Dati meteo: Open-Meteo.com (CC BY 4.0)'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Dati meteo: Open-Meteo.com (CC BY 4.0)'), findsOneWidget);
    });
  }

  testWidgets('schermo stretto: scelta del meteo e elenco città senza overflow', (tester) async {
    setSize(tester, const Size(320, 480));
    await tester.pumpWidget(host(
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(),
      textScale: 2,
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Scegli una città'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scegli una città'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Cerca una città'), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text('Nessuna città trovata nell\'elenco.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
