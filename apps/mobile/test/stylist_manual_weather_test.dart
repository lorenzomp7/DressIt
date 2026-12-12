// Meteo impostato a mano nello stylist: prevale su quello reale per la singola richiesta, preset salvati,
// riga «Meteo usato» e sensibilità. Dati sintetici.
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/stylist/manual_weather.dart';
import 'package:dressit/today_weather.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';
import 'stylist_screen_test.dart' show garment, pumpStylist;

const _realWeather = {SettingsRepository.weatherSourceKey: 'posizione'};

MemoryWardrobe _wardrobe() => MemoryWardrobe([
      garment('t1', 'top', 'Canotta', warmth: 1),
      garment('t2', 'top', 'Maglietta', warmth: 2),
      garment('b1', 'bottom', 'Shorts', warmth: 1),
      garment('b2', 'bottom', 'Jeans', warmth: 3, lastWornAt: '2026-12-01'),
      garment('s1', 'shoes', 'Scarpe', warmth: 3),
      garment('c1', 'outerwear', 'Piumino', warmth: 4),
    ]);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _fill(WidgetTester tester, String key, String text) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

String _used(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('meteo-usato'))).data!;

Future<void> _pump(
  WidgetTester tester, {
  Map<String, String> settings = _realWeather,
  TodayWeather? today,
}) =>
    pumpStylist(
      tester,
      _wardrobe(),
      fakeServices(
        settings: MemorySettings(settings),
        location: FakeLocation(const LocationResult.ok(45.0, 9.0)),
        weather: FakeWeather(hotWeather),
        todayWeather: today,
      ),
    );

void main() {
  testWidgets('il meteo a mano prevale su quello reale; «Torna al meteo reale» ripristina; todayWeather resta reale',
      (tester) async {
    final today = TodayWeather();
    await _pump(tester, today: today);

    // Meteo reale caldo: capospalla escluso, shorts adatti.
    expect(find.text('Shorts'), findsOneWidget);
    expect(find.text('Piumino'), findsNothing);
    expect(_used(tester), contains('considero 30 °C'));

    await _tap(tester, find.text('Imposta il meteo a mano'));
    await _fill(tester, 'meteo-min', '2');
    await _fill(tester, 'meteo-max', '8');
    await _tap(tester, find.text('Pioggia'));
    await _tap(tester, find.text('Usa per questa proposta'));

    expect(find.text('Piumino'), findsOneWidget);
    expect(find.text('Shorts'), findsNothing);
    expect(find.text('Jeans'), findsOneWidget);
    expect(_used(tester), contains('impostato a mano'));
    expect(_used(tester), contains('min 2 / max 8 °C'));
    expect(_used(tester), contains('pioggia'));
    // Il meteo pubblicato per la home resta quello reale.
    expect(today.summary, same(hotWeather));

    await _tap(tester, find.text('Torna al meteo reale'));
    expect(find.text('Piumino'), findsNothing);
    expect(find.text('Shorts'), findsOneWidget);
    expect(_used(tester), contains('considero 30 °C'));
    expect(find.text('Torna al meteo reale'), findsNothing);
  });

  testWidgets('il meteo a mano non si salva da solo: nelle impostazioni non compare niente', (tester) async {
    final settings = MemorySettings(_realWeather);
    await pumpStylist(
      tester,
      _wardrobe(),
      fakeServices(
        settings: settings,
        location: FakeLocation(const LocationResult.ok(45.0, 9.0)),
        weather: FakeWeather(hotWeather),
      ),
    );
    final before = Map.of(settings.store);
    await _tap(tester, find.text('Imposta il meteo a mano'));
    await _fill(tester, 'meteo-min', '2');
    await _fill(tester, 'meteo-max', '8');
    await _tap(tester, find.text('Usa per questa proposta'));
    expect(settings.store, before);
  });

  testWidgets('valori non validi: errore e nessun cambio di meteo', (tester) async {
    await _pump(tester);
    await _tap(tester, find.text('Imposta il meteo a mano'));
    await _fill(tester, 'meteo-min', '9');
    await _fill(tester, 'meteo-max', '3');
    await _tap(tester, find.text('Usa per questa proposta'));
    expect(find.text('La minima supera la massima'), findsOneWidget);
    await _fill(tester, 'meteo-min', '-40');
    await _tap(tester, find.text('Usa per questa proposta'));
    expect(find.text('Valore tra -30 e 45'), findsOneWidget);
    await _fill(tester, 'meteo-min', '');
    await _tap(tester, find.text('Usa per questa proposta'));
    expect(find.text('Scrivi la minima e la massima in gradi'), findsOneWidget);
  });

  testWidgets('«Salva come preset» scrive la chiave nelle impostazioni; si può scegliere e ricompila i campi',
      (tester) async {
    final settings = MemorySettings(_realWeather);
    await pumpStylist(
      tester,
      _wardrobe(),
      fakeServices(
        settings: settings,
        location: FakeLocation(const LocationResult.ok(45.0, 9.0)),
        weather: FakeWeather(hotWeather),
      ),
    );
    await _tap(tester, find.text('Imposta il meteo a mano'));
    await _fill(tester, 'meteo-min', '0');
    await _fill(tester, 'meteo-max', '8');
    await _tap(tester, find.text('Pioggia'));
    await _fill(tester, 'meteo-nome', 'Montagna');
    await _tap(tester, find.text('Salva come preset'));

    final saved = decodePresets(settings.store[SettingsRepository.weatherPresetsKey]);
    expect(saved.map((p) => (p.name, p.minC, p.maxC, p.rain)), [('Montagna', 0, 8, true)]);
    // Il salvataggio non attiva il meteo a mano.
    expect(_used(tester), contains('considero 30 °C'));

    // Un preset senza nome non si salva.
    await _fill(tester, 'meteo-nome', '');
    await _tap(tester, find.text('Salva come preset'));
    expect(find.text('Nome da 1 a $maxPresetNameLength caratteri'), findsOneWidget);

    // Svuoto i campi e scelgo il preset: li riempie.
    await _fill(tester, 'meteo-min', '');
    await _fill(tester, 'meteo-max', '');
    await _tap(tester, find.widgetWithText(ChoiceChip, 'Montagna'));
    String text(String key) => tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;
    expect(text('meteo-min'), '0');
    expect(text('meteo-max'), '8');
    await _tap(tester, find.text('Usa per questa proposta'));
    expect(_used(tester), contains('impostato a mano «Montagna»'));
    expect(_used(tester), contains('min 0 / max 8 °C, pioggia'));
  });

  testWidgets('un preset già salvato compare tra i chip', (tester) async {
    await _pump(tester, settings: {
      ..._realWeather,
      SettingsRepository.weatherPresetsKey: encodePresets([const ManualWeather(name: 'Ufficio', minC: 18, maxC: 22)]),
    });
    await _tap(tester, find.text('Imposta il meteo a mano'));
    expect(find.widgetWithText(ChoiceChip, 'Ufficio'), findsOneWidget);
  });

  testWidgets('sensibilità -3: la riga dice quanti gradi considera', (tester) async {
    await _pump(tester, settings: {..._realWeather, SettingsRepository.sensitivityKey: '-3'});
    expect(_used(tester), 'Meteo usato: dalla posizione del telefono, considero 27 °C (sensibilità −3 °C)');
  });

  testWidgets('senza sensibilità la riga non nomina la sensibilità', (tester) async {
    await _pump(tester);
    expect(_used(tester), isNot(contains('sensibilità')));
  });

  testWidgets('la sensibilità vale anche per il meteo a mano', (tester) async {
    await _pump(tester, settings: {..._realWeather, SettingsRepository.sensitivityKey: '-3'});
    await _tap(tester, find.text('Imposta il meteo a mano'));
    await _fill(tester, 'meteo-min', '10');
    await _fill(tester, 'meteo-max', '14');
    await _tap(tester, find.text('Usa per questa proposta'));
    // 12 °C con -3 diventano 9: capospalla obbligatorio.
    expect(_used(tester), contains('considero 9 °C'));
    expect(find.text('Piumino'), findsOneWidget);
  });
}
