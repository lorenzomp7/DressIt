// QA delle correzioni ai punti 18 e 35: riga «Meteo usato» coerente con le regole, impostazioni
// dello stylist lette separatamente, slider delle Impostazioni riportato al valore salvato. Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/settings.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/stylist/manual_weather.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';
import 'stylist_screen_test.dart' show garment, pumpStylist;

const _real = {SettingsRepository.weatherSourceKey: 'posizione'};

/// Percepiti ora 16 ma finestra dell'evento 16..18 (le regole usano 17); senza sensibilità.
const _windowed = WeatherSummary(
  feelsLikeC: 16,
  minC: 10,
  maxC: 20,
  precipitationProbability: 0,
  event: WeatherEvent(
    source: 'attuale',
    label: 'adesso',
    minApparentC: 16,
    maxApparentC: 18,
    precipitationProbability: 0,
    weatherCode: 0,
  ),
);

/// Impostazioni dove solo la lettura di alcune chiavi fallisce.
class _PartlyFailing extends MemorySettings {
  _PartlyFailing(super.initial, this.failingKeys);
  final Set<String> failingKeys;

  @override
  Future<String?> get(String key) async {
    if (failingKeys.contains(key)) throw StateError('chiave non leggibile');
    return store[key];
  }
}

/// Impostazioni dove la scrittura della sensibilità fallisce solo quando [failSensitivity] è true.
class _FlakySensitivity extends MemorySettings {
  bool failSensitivity = false;

  @override
  Future<void> set(String key, String value) async {
    if (failSensitivity && key == SettingsRepository.sensitivityKey) throw StateError('non scrivibile');
    store[key] = value;
  }
}

String _used(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('meteo-usato'))).data!;

void main() {
  group('usedWeatherText: coerenza con fitsWeather', () {
    test('il N detto è la temperatura che decide i limiti dei capi (con sensibilità -2: 15 °C)', () {
      final rules = layeringRules(_windowed, sensitivityC: -2);
      final text = usedWeatherText(weather: _windowed, rules: rules, sensitivityC: -2);
      expect(text, 'Meteo usato: considero 15 °C (sensibilità −2 °C)');
      Item limited({int? min, int? max}) => Item.fromJson(
          itemJson('1', category: 'top', name: 'Maglia', minTempC: min, maxTempC: max));
      // Esattamente al limite: adatto; un grado fuori: non adatto. Il 15 detto è il valore di confronto.
      expect(fitsWeather(limited(max: 15), rules), isTrue);
      expect(fitsWeather(limited(max: 14), rules), isFalse);
      expect(fitsWeather(limited(min: 15), rules), isTrue);
      expect(fitsWeather(limited(min: 16), rules), isFalse);
    });

    test('sensibilità -4 e +4 con meteo reale', () {
      for (final s in [-4, 4]) {
        final rules = layeringRules(_windowed, sensitivityC: s);
        expect(rules.temperatureC, 17 + s);
        final sign = s < 0 ? '−4' : '+4';
        expect(usedWeatherText(weather: _windowed, place: 'Roma', rules: rules, sensitivityC: s),
            'Meteo usato: Roma, considero ${17 + s} °C (sensibilità $sign °C)');
      }
    });

    test('rules null: ricade sui percepiti e non nomina la sensibilità', () {
      expect(usedWeatherText(weather: _windowed, sensitivityC: -3), 'Meteo usato: considero 16 °C');
      expect(usedWeatherText(weather: _windowed, place: 'Roma'), 'Meteo usato: Roma, considero 16 °C');
    });

    test('meteo senza event: le regole usano i percepiti, il testo combacia', () {
      for (final w in [coldWeather, hotWeather]) {
        final rules = layeringRules(w);
        expect(usedWeatherText(weather: w, rules: rules), 'Meteo usato: considero ${rules.temperatureC} °C');
        final shifted = layeringRules(w, sensitivityC: -4);
        expect(shifted.temperatureC, rules.temperatureC! - 4);
        expect(usedWeatherText(weather: w, rules: shifted, sensitivityC: -4),
            'Meteo usato: considero ${rules.temperatureC! - 4} °C (sensibilità −4 °C)');
      }
    });

    test('meteo a mano: min/max e suffisso, con rules null niente suffisso né "considero"', () {
      const manual = ManualWeather(minC: -5, maxC: 3);
      final rules = layeringRules(manual.toSummary(), sensitivityC: 4);
      // Media di -5 e 3 = -1, più 4 di sensibilità.
      expect(rules.temperatureC, 3);
      final text = usedWeatherText(manual: manual, rules: rules, sensitivityC: 4);
      expect(text, contains('min -5 / max 3 °C'));
      expect(text, contains('(+4 °C) considero ${rules.temperatureC} °C'));
      final bare = usedWeatherText(manual: manual, sensitivityC: 4);
      expect(bare, 'Meteo usato: impostato a mano, min -5 / max 3 °C');
    });

    test('nome del luogo vuoto: resta «, » iniziale (comportamento da segnalare se non voluto)', () {
      final rules = layeringRules(_windowed);
      final text = usedWeatherText(weather: _windowed, place: '', rules: rules);
      // Documenta lo stato attuale: con place == '' il testo comincia con «, considero».
      expect(text, 'Meteo usato: , considero 17 °C');
    });

    test('nome del meteo a mano fatto di soli spazi: come senza nome', () {
      expect(usedWeatherText(manual: const ManualWeather(name: '   ', minC: 1, maxC: 2)),
          'Meteo usato: impostato a mano, min 1 / max 2 °C');
    });
  });

  group('schermata Stylist', () {
    testWidgets('preset che falliscono a leggersi non azzerano la sensibilità', (tester) async {
      await pumpStylist(
        tester,
        MemoryWardrobe([
          garment('t1', 'top', 'Maglietta', warmth: 2),
          garment('b1', 'bottom', 'Jeans', warmth: 3),
          garment('s1', 'shoes', 'Scarpe', warmth: 3),
        ]),
        fakeServices(
          settings: _PartlyFailing(
            {..._real, SettingsRepository.sensitivityKey: '-3'},
            {SettingsRepository.weatherPresetsKey},
          ),
          location: FakeLocation(const LocationResult.ok(45.0, 9.0)),
          weather: FakeWeather(hotWeather),
        ),
      );
      expect(_used(tester), 'Meteo usato: dalla posizione del telefono, considero 27 °C (sensibilità −3 °C)');
      // Nessun preset, ma il pannello si apre senza errori.
      await tester.ensureVisible(find.text('Imposta il meteo a mano'));
      await tester.tap(find.text('Imposta il meteo a mano'));
      await tester.pumpAndSettle();
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Minima percepita °C'), findsOneWidget);
      expect(find.text('Massima percepita °C'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sensibilità che fallisce a leggersi non toglie i preset', (tester) async {
      await pumpStylist(
        tester,
        MemoryWardrobe([
          garment('t1', 'top', 'Maglietta', warmth: 2),
          garment('b1', 'bottom', 'Jeans', warmth: 3),
          garment('s1', 'shoes', 'Scarpe', warmth: 3),
        ]),
        fakeServices(
          settings: _PartlyFailing(
            {
              ..._real,
              SettingsRepository.weatherPresetsKey:
                  encodePresets(const [ManualWeather(name: 'Ufficio', minC: 18, maxC: 22)]),
            },
            {SettingsRepository.sensitivityKey},
          ),
          location: FakeLocation(const LocationResult.ok(45.0, 9.0)),
          weather: FakeWeather(hotWeather),
        ),
      );
      expect(_used(tester), 'Meteo usato: dalla posizione del telefono, considero 30 °C');
      await tester.ensureVisible(find.text('Imposta il meteo a mano'));
      await tester.tap(find.text('Imposta il meteo a mano'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'Ufficio'), findsOneWidget);
    });

    testWidgets('320 px con testo 1,5x, sensibilità -4 e preset dal nome lungo: la riga non va in overflow',
        (tester) async {
      tester.view.physicalSize = const Size(960, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      const longName = 'Escursione in alta quota ok';
      final settings = MemorySettings({
        ..._real,
        SettingsRepository.sensitivityKey: '-4',
        SettingsRepository.weatherPresetsKey:
            encodePresets(const [ManualWeather(name: longName, minC: -10, maxC: 5, rain: true)]),
      });
      await tester.pumpWidget(WardrobeScope.scope(
        MemoryWardrobe([
          garment('t1', 'top', 'Maglietta', warmth: 2),
          garment('b1', 'bottom', 'Jeans', warmth: 3),
          garment('s1', 'shoes', 'Scarpe', warmth: 3),
          garment('c1', 'outerwear', 'Piumino', warmth: 4),
        ]),
        child: ServicesScope(
          services: fakeServices(
            settings: settings,
            location: FakeLocation(const LocationResult.ok(45.0, 9.0)),
            weather: FakeWeather(hotWeather),
          ),
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: Scaffold(body: StylistScreen(onAddItems: () {})),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
      await tester.pumpAndSettle();

      // Meteo reale con sensibilità -4: 30 -> 26 °C.
      expect(_used(tester), contains('considero 26 °C (sensibilità −4 °C)'));
      await tester.ensureVisible(find.text('Imposta il meteo a mano'));
      await tester.tap(find.text('Imposta il meteo a mano'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, longName));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Usa per questa proposta'));
      await tester.tap(find.text('Usa per questa proposta'));
      await tester.pumpAndSettle();
      expect(_used(tester), contains('impostato a mano «$longName», min -10 / max 5 °C, pioggia'));
      expect(_used(tester), contains('(−4 °C) considero'));
      expect(tester.takeException(), isNull);
      final box = tester.getRect(find.byKey(const ValueKey('meteo-usato')));
      expect(box.right, lessThanOrEqualTo(320));
    });
  });

  group('Impostazioni: slider e salvataggio', () {
    Future<_FlakySensitivity> pump(WidgetTester tester) async {
      final settings = _FlakySensitivity();
      await tester.pumpWidget(WardrobeScope.scope(
        MemoryWardrobe(),
        child: ServicesScope(
          services: fakeServices(settings: settings),
          child: const MaterialApp(home: SettingsScreen()),
        ),
      ));
      await tester.pumpAndSettle();
      return settings;
    }

    double value(WidgetTester tester) => tester.widget<Slider>(find.byKey(const ValueKey('sensibilita'))).value;

    testWidgets('primo salvataggio riuscito, secondo fallito: torna al valore del primo, non a 0', (tester) async {
      final settings = await pump(tester);
      await tester.drag(find.byKey(const ValueKey('sensibilita')), const Offset(-1000, 0));
      await tester.pumpAndSettle();
      expect(settings.store[SettingsRepository.sensitivityKey], '-4');
      expect(value(tester), -4);

      settings.failSensitivity = true;
      await tester.drag(find.byKey(const ValueKey('sensibilita')), const Offset(1000, 0));
      await tester.pumpAndSettle();
      expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
      expect(value(tester), -4);
      expect(settings.store[SettingsRepository.sensitivityKey], '-4');
      expect(find.textContaining('−4 °C · Sento più freddo'), findsOneWidget);
    });

    testWidgets('fallito e poi riuscito: il nuovo valore resta e diventa il valore salvato', (tester) async {
      final settings = await pump(tester);
      settings.failSensitivity = true;
      await tester.drag(find.byKey(const ValueKey('sensibilita')), const Offset(1000, 0));
      await tester.pumpAndSettle();
      expect(value(tester), 0);

      settings.failSensitivity = false;
      await tester.drag(find.byKey(const ValueKey('sensibilita')), const Offset(1000, 0));
      await tester.pumpAndSettle();
      expect(value(tester), 4);
      expect(settings.store[SettingsRepository.sensitivityKey], '4');

      // Un nuovo fallimento ora riporta a 4, non a 0.
      settings.failSensitivity = true;
      await tester.drag(find.byKey(const ValueKey('sensibilita')), const Offset(-1000, 0));
      await tester.pumpAndSettle();
      expect(value(tester), 4);
    });
  });
}
