// Mentre lo stylist aspetta il meteo: sagoma della proposta e frasi che avanzano col tempo.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/weather/location.dart';
import 'package:dressit/widgets/stylist_thinking.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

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

  @override
  Future<WeatherSummary?> forecastForDay(double lat, double lon, String day) async {
    dayCalls.add((lat, lon, day));
    await gate.future;
    return summary;
  }
}

Item _garment(String id, String category, String name) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': 3});

const _label = 'Caricamento proposta';

Future<({Future<void> loading})> _start(
  WidgetTester tester,
  _SlowWeather weather, {
  bool reduceMotion = false,
  String? planDay,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    MemoryWardrobe([_garment('a', 'top', 'Maglia A'), _garment('b', 'bottom', 'Jeans B')]),
    child: ServicesScope(
      services: fakeServices(
        settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
        location: FakeLocation(const LocationResult.ok(41.9, 12.5)),
        weather: weather,
      ),
      child: MaterialApp(
        builder: reduceMotion
            ? (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(disableAnimations: true),
                  child: child!,
                )
            : null,
        home: planDay == null
            ? Scaffold(body: StylistScreen(onAddItems: () {}))
            : StylistScreen(onAddItems: () {}, planDay: planDay),
      ),
    ),
  ));
  // Come pagina a sé il meteo parte da solo: la sagoma pulsa e pumpAndSettle non finirebbe.
  if (planDay != null) return (loading: Future<void>.value());
  await tester.pumpAndSettle();
  final loading = tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
  await tester.pump();
  await tester.pump();
  return (loading: loading);
}

void _noPhrases() {
  expect(find.text('Guardo il meteo…'), findsNothing);
  expect(find.text('Scelgo i capi…'), findsNothing);
  expect(find.text('Controllo gli abbinamenti…'), findsNothing);
}

void main() {
  testWidgets('le frasi compaiono una alla volta e si fermano all\'ultima', (tester) async {
    final weather = _SlowWeather(hotWeather);
    final loading = (await _start(tester, weather)).loading;

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.bySemanticsLabel(_label), findsOneWidget);
    expect(find.text('Sto cercando il meteo…'), findsOneWidget);
    expect(find.text('La proposta di oggi'), findsNothing);
    _noPhrases();

    await tester.pump(stylistThinkingDelay);
    expect(find.text('Guardo il meteo…'), findsOneWidget);
    await tester.pump(stylistThinkingStep);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Scelgo i capi…'), findsOneWidget);
    expect(find.text('Guardo il meteo…'), findsNothing);
    await tester.pump(stylistThinkingStep);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Controllo gli abbinamenti…'), findsOneWidget);

    // Dopo l'ultima frase non cambia più niente.
    await tester.pump(stylistThinkingStep * 3);
    expect(find.text('Controllo gli abbinamenti…'), findsOneWidget);

    weather.gate.complete();
    await loading;
    await tester.pumpAndSettle();
    _noPhrases();
    expect(find.bySemanticsLabel(_label), findsNothing);
    expect(find.text('Sto cercando il meteo…'), findsNothing);
    expect(find.text('La proposta di oggi'), findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('le frasi non sono esposte ai lettori di schermo', (tester) async {
    final handle = tester.ensureSemantics();
    final weather = _SlowWeather(hotWeather);
    final loading = (await _start(tester, weather)).loading;
    await tester.pump(stylistThinkingDelay);

    expect(find.text('Guardo il meteo…'), findsOneWidget);
    expect(find.bySemanticsLabel('Guardo il meteo…'), findsNothing);
    expect(find.bySemanticsLabel(_label), findsOneWidget);

    weather.gate.complete();
    await loading;
    await tester.pumpAndSettle();
    handle.dispose();
  });

  testWidgets('meteo veloce (prima di 400 ms): nessuna frase', (tester) async {
    final weather = _SlowWeather(hotWeather);
    final loading = (await _start(tester, weather)).loading;
    await tester.pump(const Duration(milliseconds: 200));
    _noPhrases();

    weather.gate.complete();
    await loading;
    await tester.pumpAndSettle();
    _noPhrases();
    expect(find.text('La proposta di oggi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('schermata chiusa durante l\'attesa: nessun timer rimasto', (tester) async {
    final weather = _SlowWeather(hotWeather);
    final loading = (await _start(tester, weather)).loading;
    await tester.pump(stylistThinkingDelay);
    expect(find.text('Guardo il meteo…'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    // A fine test Flutter controlla che non ci siano timer pendenti.
    weather.gate.complete();
    await loading;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('con «riduci animazioni» le frasi cambiano senza dissolvenza e tutto si ferma', (tester) async {
    final weather = _SlowWeather(hotWeather);
    final loading = (await _start(tester, weather, reduceMotion: true)).loading;
    expect(find.byType(AnimatedSwitcher), findsNothing);

    await tester.pump(stylistThinkingDelay);
    expect(find.text('Guardo il meteo…'), findsOneWidget);
    await tester.pump(stylistThinkingStep);
    expect(find.text('Scelgo i capi…'), findsOneWidget);
    expect(find.text('Guardo il meteo…'), findsNothing);
    await tester.pump(stylistThinkingStep);
    expect(find.text('Controllo gli abbinamenti…'), findsOneWidget);
    expect(find.byType(AnimatedSwitcher), findsNothing);

    // Frasi finite e sagoma ferma: non c'è più niente da animare, anche con il meteo ancora in attesa.
    await tester.pumpAndSettle();

    weather.gate.complete();
    await loading;
    await tester.pumpAndSettle();
    expect(find.text('La proposta di oggi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la pagina di un giorno pianificato mostra la stessa sagoma', (tester) async {
    final weather = _SlowWeather(hotWeather);
    await _start(tester, weather, planDay: '2026-12-12');
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }

    expect(find.bySemanticsLabel(_label), findsOneWidget);
    expect(find.text('Sto cercando il meteo…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pump(stylistThinkingDelay);
    expect(find.text('Guardo il meteo…'), findsOneWidget);

    weather.gate.complete();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(_label), findsNothing);
    _noPhrases();
    expect(tester.takeException(), isNull);
  });
}
