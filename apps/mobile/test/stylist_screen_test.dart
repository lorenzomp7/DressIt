import 'dart:async';
import 'dart:convert';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String category, String name, {int warmth = 3, String? lastWornAt}) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': warmth, 'lastWornAt': lastWornAt});

Future<void> pumpStylist(
  WidgetTester tester,
  MemoryWardrobe wardrobe,
  AppServices services, {
  VoidCallback? onAddItems,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: services,
      child: MaterialApp(home: Scaffold(body: StylistScreen(onAddItems: onAddItems ?? () {}))),
    ),
  ));
  await tester.pumpAndSettle();
  // La scheda è quella mostrata: è questo che fa partire il meteo (nell'app lo fa HomeShell al tocco).
  await tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
  await tester.pumpAndSettle();
}

/// Un meteo che risponde solo quando il test lo decide.
class _SlowWeather extends FakeWeather {
  _SlowWeather(super.summary);
  final gate = Completer<void>();

  @override
  Future<WeatherSummary?> forecast(double lat, double lon) async {
    calls.add((lat, lon));
    await gate.future;
    return summary;
  }
}

const withoutWeather = {SettingsRepository.weatherSourceKey: 'nessuna'};

void main() {
  testWidgets('un capo in lavanderia, prestato o archiviato non viene proposto, anche se è il meno usato', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([
        // Mai indossati: sarebbero i primi scelti, ma non sono disponibili.
        garment('a', 'top', 'Maglia in lavanderia').copyWith(status: itemStatusLavanderia),
        garment('b', 'bottom', 'Jeans prestati').copyWith(status: itemStatusPrestato),
        garment('c', 'shoes', 'Scarpe archiviate').copyWith(status: itemStatusArchiviato),
        garment('d', 'top', 'Maglia buona', lastWornAt: '2026-12-01'),
        garment('e', 'bottom', 'Jeans buoni', lastWornAt: '2026-12-01'),
      ]),
      fakeServices(settings: MemorySettings(withoutWeather)),
    );

    expect(find.text('Maglia buona'), findsOneWidget);
    expect(find.text('Jeans buoni'), findsOneWidget);
    expect(find.text('Maglia in lavanderia'), findsNothing);
    expect(find.text('Jeans prestati'), findsNothing);
    expect(find.text('Scarpe archiviate'), findsNothing);
  });

  testWidgets('nessun capo disponibile: messaggio dedicato, niente «non ne hai» né «Salva come look»; il meteo si chiede comunque',
      (tester) async {
    final weather = FakeWeather(coldWeather);
    await pumpStylist(
      tester,
      MemoryWardrobe([
        garment('a', 'top', 'Maglia A').copyWith(status: itemStatusLavanderia),
        garment('b', 'bottom', 'Jeans B').copyWith(status: itemStatusArchiviato),
      ]),
      fakeServices(
        settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
        location: FakeLocation(const LocationResult.ok(45.4642, 9.19)),
        weather: weather,
      ),
    );

    expect(find.text('Oggi nessun capo è disponibile: cambia lo stato di qualche capo dalla sua scheda.'),
        findsOneWidget);
    expect(find.text('Non ho ancora capi da proporti'), findsNothing);
    expect(find.textContaining('non ne hai'), findsNothing);
    expect(find.text('Salva come look'), findsNothing);
    expect(find.text('Maglia A'), findsNothing);
    expect(find.text('Jeans B'), findsNothing);
    // Comportamento fissato: con dei capi in armadio il meteo si legge comunque (la scheda Meteo resta utile).
    expect(weather.calls, [(45.4642, 9.19)]);
    expect(find.text('7 °C, sereno'), findsOneWidget);
  });

  testWidgets('armadio vuoto: invito ad aggiungere un capo, nessun permesso chiesto', (tester) async {
    final location = FakeLocation(LocationResult.negato);
    var added = 0;
    await pumpStylist(tester, MemoryWardrobe(), fakeServices(location: location), onAddItems: () => added++);

    expect(find.text('Non ho ancora capi da proporti'), findsOneWidget);
    expect(find.text('Usa la mia posizione'), findsNothing);
    await tester.tap(find.text('Aggiungi un capo'));
    expect(added, 1);
    expect(location.asked, isEmpty);
  });

  testWidgets('all\'avvio nessuna richiesta di permesso: prima si sceglie come avere il meteo', (tester) async {
    final location = FakeLocation(LocationResult.negato);
    final weather = FakeWeather(coldWeather);
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(location: location, weather: weather),
    );

    expect(find.text('Usa la mia posizione'), findsOneWidget);
    expect(find.text('Scegli una città'), findsOneWidget);
    expect(location.asked, isEmpty, reason: 'il permesso si chiede solo al tocco');
    expect(weather.calls, isEmpty);
  });

  testWidgets('permesso negato: messaggio chiaro, la scelta non si salva, la proposta resta', (tester) async {
    final settings = MemorySettings();
    final location = FakeLocation(LocationResult.negato);
    final weather = FakeWeather(coldWeather);
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A'), garment('b', 'bottom', 'Jeans B')]),
      fakeServices(settings: settings, location: location, weather: weather),
    );

    await tester.tap(find.text('Usa la mia posizione'));
    await tester.pumpAndSettle();

    expect(location.asked, [true]);
    expect(find.textContaining('Permesso di posizione negato'), findsOneWidget);
    expect(settings.store, isEmpty);
    expect(weather.calls, isEmpty);
    // Senza meteo si propone comunque un outfit.
    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Jeans B'), findsOneWidget);
    expect(find.text('Scegli una città'), findsOneWidget);
  });

  testWidgets('posizione spenta e rifiuto definitivo hanno il loro messaggio', (tester) async {
    final location = FakeLocation(LocationResult.servizioSpento);
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(location: location),
    );
    await tester.tap(find.text('Usa la mia posizione'));
    await tester.pumpAndSettle();
    expect(find.textContaining('La posizione del telefono è spenta'), findsOneWidget);

    location.result = LocationResult.negatoSempre;
    await tester.tap(find.text('Usa la mia posizione'));
    await tester.pumpAndSettle();
    expect(find.textContaining('impostazioni di Android'), findsOneWidget);
  });

  testWidgets('meteo ok: capi adatti al freddo, scelta salvata, coordinate solo per la richiesta', (tester) async {
    final settings = MemorySettings();
    final weather = FakeWeather(coldWeather);
    await pumpStylist(
      tester,
      MemoryWardrobe([
        garment('a', 'top', 'Maglia lana'),
        garment('b', 'bottom', 'Jeans scuri'),
        garment('c', 'shoes', 'Scarponi'),
        garment('d', 'outerwear', 'Cappotto', warmth: 4),
        // Messa di recente: la proposta preferisce la maglia mai messa.
        garment('e', 'top', 'Canotta', warmth: 1, lastWornAt: '2026-12-01'),
      ]),
      fakeServices(settings: settings, location: FakeLocation(const LocationResult.ok(45.4642, 9.19)), weather: weather),
    );

    await tester.tap(find.text('Usa la mia posizione'));
    await tester.pumpAndSettle();

    expect(weather.calls, [(45.4642, 9.19)]);
    expect(find.text('7 °C, sereno'), findsOneWidget);
    expect(find.textContaining('Percepiti 6 °C'), findsOneWidget);
    expect(find.text('Luogo: dalla posizione del telefono'), findsOneWidget);
    // Con il freddo servono capospalla e scarpe: la proposta li ha.
    for (final name in ['Maglia lana', 'Jeans scuri', 'Scarponi', 'Cappotto']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(settings.store, {SettingsRepository.weatherSourceKey: 'posizione'});
    expect(find.text('Cambia'), findsOneWidget);
    expect(find.text('Usa la mia posizione'), findsNothing);
  });

  testWidgets('con la posizione già scelta il meteo si legge all\'avvio senza chiedere il permesso', (tester) async {
    final location = FakeLocation(const LocationResult.ok(41.9, 12.5));
    final weather = FakeWeather(hotWeather);
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A', warmth: 1)]),
      fakeServices(
        settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
        location: location,
        weather: weather,
      ),
    );

    expect(location.asked, [false]);
    expect(weather.calls, [(41.9, 12.5)]);
    expect(find.text('29 °C, sereno'), findsOneWidget);
  });

  testWidgets('con la posizione già scelta ma permesso tolto: si spiega come rimediare', (tester) async {
    final location = FakeLocation(LocationResult.negato);
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}), location: location),
    );
    expect(location.asked, [false]);
    expect(find.textContaining('Non ho il permesso di leggere la posizione'), findsOneWidget);
    expect(find.text('Usa la mia posizione'), findsOneWidget);
  });

  testWidgets('città scelta dall\'elenco: meteo del suo centro, niente permesso, scelta salvata', (tester) async {
    final settings = MemorySettings();
    final location = FakeLocation(LocationResult.negato);
    final weather = FakeWeather(coldWeather);
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: settings, location: location, weather: weather),
    );

    await tester.tap(find.text('Scegli una città'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Cerca una città'), 'rom');
    await tester.pumpAndSettle();
    expect(find.text('Milano'), findsNothing);
    await tester.tap(find.text('Roma'));
    await tester.pumpAndSettle();

    expect(location.asked, isEmpty);
    expect(weather.calls, [(41.9, 12.5)]);
    expect(find.text('Luogo: Roma'), findsOneWidget);
    expect(settings.store[SettingsRepository.weatherSourceKey], 'citta');
    final saved = jsonDecode(settings.store[SettingsRepository.weatherCityKey]!) as Map<String, dynamic>;
    expect(saved, {'name': 'Roma', 'lat': 41.9, 'lon': 12.5});
  });

  testWidgets('meteo non disponibile: avviso, e la proposta senza meteo resta', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A'), garment('b', 'bottom', 'Jeans B')]),
      fakeServices(
        settings: MemorySettings({
          SettingsRepository.weatherSourceKey: 'citta',
          SettingsRepository.weatherCityKey: jsonEncode({'name': 'Torino', 'lat': 45.07, 'lon': 7.69}),
        }),
        weather: FakeWeather(null),
      ),
    );

    expect(find.textContaining('Meteo non disponibile'), findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Jeans B'), findsOneWidget);
    expect(find.text('Usa la mia posizione'), findsOneWidget);
  });

  testWidgets('mancano capi: dice cosa aggiungere e il pulsante apre «Aggiungi»', (tester) async {
    var added = 0;
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: MemorySettings(withoutWeather)),
      onAddItems: () => added++,
    );

    expect(
      find.text('Per proporti un outfit ti mancano capi «Sotto» (pantaloni, gonne o shorts): non ne hai. '
          'Aggiungine uno, oppure un abito.'),
      findsOneWidget,
    );
    expect(find.text('Maglia A'), findsNothing);
    await tester.tap(find.text('Aggiungi un capo'));
    expect(added, 1);
  });

  testWidgets('pochi capi: un solo outfit con il messaggio che invita ad aggiungerne', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A'), garment('b', 'bottom', 'Jeans B')]),
      fakeServices(settings: MemorySettings(withoutWeather)),
    );
    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Jeans B'), findsOneWidget);
    expect(find.textContaining('Con pochi capi nel tuo armadio ti propongo una combinazione'), findsOneWidget);
    expect(find.text('Proposta senza meteo.'), findsOneWidget);
  });

  testWidgets('«Salva come look» crea un look dello stylist con gli stessi capi, una volta sola', (tester) async {
    final wardrobe = MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'bottom', 'Jeans B'),
      garment('c', 'shoes', 'Scarpe C'),
    ]);
    final looks = MemoryLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(settings: MemorySettings(withoutWeather), looks: looks));
    expect(looks.all, isEmpty);

    await tester.tap(find.text('Salva come look'));
    await tester.pumpAndSettle();

    final look = looks.all.single;
    expect(look.source, 'stylist');
    expect(look.title, startsWith('Look dello stylist del '));
    expect([for (final i in look.items) i.itemId], unorderedEquals(['a', 'b', 'c']));
    expect(find.text('Look salvato nella scheda Look.'), findsOneWidget);
    // La stessa proposta non si salva due volte di seguito.
    expect(find.text('Salva come look'), findsNothing);
    expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Look salvato')).onPressed, isNull);
  });

  testWidgets('«Salva come look» che fallisce: messaggio e si può riprovare', (tester) async {
    final wardrobe = MemoryWardrobe([garment('a', 'top', 'Maglia A'), garment('b', 'bottom', 'Jeans B')]);
    final looks = MemoryLooks(wardrobe)..failing = true;
    await pumpStylist(tester, wardrobe, fakeServices(settings: MemorySettings(withoutWeather), looks: looks));

    await tester.tap(find.text('Salva come look'));
    await tester.pumpAndSettle();
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(looks.all, isEmpty);

    looks.failing = false;
    await tester.tap(find.text('Salva come look'));
    await tester.pumpAndSettle();
    expect(looks.all, hasLength(1));
  });

  testWidgets('senza proposta (mancano capi) non c\'è «Salva come look»', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: MemorySettings(withoutWeather)),
    );
    expect(find.text('Salva come look'), findsNothing);
  });

  testWidgets('la proposta usa i capi messi da meno tempo; mai indossato vale più di ogni data', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([
        garment('t1', 'top', 'Maglia recente', lastWornAt: '2026-12-08'),
        garment('t2', 'top', 'Maglia vecchia', lastWornAt: '2026-11-01'),
        garment('t3', 'top', 'Maglia mai messa'),
        garment('b1', 'bottom', 'Jeans recenti', lastWornAt: '2026-12-09'),
        garment('b2', 'bottom', 'Pantaloni vecchi', lastWornAt: '2026-10-01'),
      ]),
      fakeServices(settings: MemorySettings(withoutWeather)),
    );
    expect(find.text('Maglia mai messa'), findsOneWidget);
    expect(find.text('Pantaloni vecchi'), findsOneWidget);
    expect(find.text('Maglia recente'), findsNothing);
    expect(find.text('Maglia vecchia'), findsNothing);
    expect(find.text('Jeans recenti'), findsNothing);
    // Niente «Un'altra proposta» in questa versione.
    expect(find.textContaining('altra proposta'), findsNothing);
  });

  testWidgets('i crediti di Open-Meteo sono sempre visibili con la proposta', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: MemorySettings(withoutWeather)),
    );
    expect(find.text('Dati meteo: Open-Meteo.com (CC BY 4.0)'), findsOneWidget);
  });

  testWidgets('impostazioni che non si leggono: si riparte dalla scelta del meteo', (tester) async {
    await pumpStylist(
      tester,
      MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      fakeServices(settings: MemorySettings()..failing = true),
    );
    expect(find.text('Usa la mia posizione'), findsOneWidget);
  });

  testWidgets('nell\'app, finché non si apre la scheda Stylist né posizione né meteo partono', (tester) async {
    final location = FakeLocation(const LocationResult.ok(41.9, 12.5));
    final weather = FakeWeather(hotWeather);
    await tester.pumpWidget(DressItApp(
      wardrobe: MemoryWardrobe([garment('a', 'top', 'Maglia A')]),
      services: fakeServices(
        settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
        location: location,
        weather: weather,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Maglia A'), findsWidgets);
    expect(location.asked, isEmpty);
    expect(weather.calls, isEmpty);

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Stylist')));
    await tester.pumpAndSettle();
    expect(location.asked, [false]);
    expect(weather.calls, [(41.9, 12.5)]);
  });

  testWidgets('armadio vuoto: nessuna chiamata di rete né di posizione, nemmeno aprendo la scheda', (tester) async {
    final location = FakeLocation(const LocationResult.ok(41.9, 12.5));
    final weather = FakeWeather(hotWeather);
    await pumpStylist(
      tester,
      MemoryWardrobe(),
      fakeServices(
        settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
        location: location,
        weather: weather,
      ),
    );
    expect(find.text('Non ho ancora capi da proporti'), findsOneWidget);
    expect(location.asked, isEmpty);
    expect(weather.calls, isEmpty);
  });

  testWidgets('mentre si cerca il meteo non c\'è la proposta calcolata senza meteo', (tester) async {
    final weather = _SlowWeather(hotWeather);
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      MemoryWardrobe([garment('a', 'top', 'Maglia A'), garment('b', 'bottom', 'Jeans B')]),
      child: ServicesScope(
        services: fakeServices(
          settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
          location: FakeLocation(const LocationResult.ok(41.9, 12.5)),
          weather: weather,
        ),
        child: MaterialApp(home: Scaffold(body: StylistScreen(onAddItems: () {}))),
      ),
    ));
    await tester.pumpAndSettle();
    final loading = tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
    await tester.pump();
    await tester.pump();

    expect(find.text('Sto cercando il meteo…'), findsOneWidget);
    expect(find.text('La proposta di oggi'), findsNothing);
    expect(find.text('Maglia A'), findsNothing);

    weather.gate.complete();
    await loading;
    await tester.pumpAndSettle();
    expect(find.text('Sto cercando il meteo…'), findsNothing);
    expect(find.text('La proposta di oggi'), findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
  });

  testWidgets('«Senza meteo» si ricorda e «Cambia» riapre la scelta', (tester) async {
    final settings = MemorySettings();
    await pumpStylist(tester, MemoryWardrobe([garment('a', 'top', 'Maglia A')]), fakeServices(settings: settings));
    await tester.tap(find.text('Senza meteo'));
    await tester.pumpAndSettle();
    expect(settings.store, {SettingsRepository.weatherSourceKey: 'nessuna'});
    expect(find.text('Proposta senza meteo.'), findsOneWidget);

    await tester.tap(find.text('Cambia'));
    await tester.pumpAndSettle();
    expect(find.text('Usa la mia posizione'), findsOneWidget);
  });
}
