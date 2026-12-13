// Impostazioni: sensibilità al freddo (slider) e meteo salvati; il pulsante in armadio apre la schermata.
import 'package:dressit/app.dart';
import 'package:dressit/feedback.dart';
import 'package:dressit/screens/settings.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/stylist/manual_weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Future<MemorySettings> _pumpSettings(WidgetTester tester, [Map<String, String> initial = const {}]) async {
  final settings = MemorySettings(initial);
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

Slider _slider(WidgetTester tester) => tester.widget<Slider>(find.byKey(const ValueKey('sensibilita')));

void main() {
  testWidgets('lo slider parte da 0, va da -4 a +4 in 8 passi e le etichette sono leggibili', (tester) async {
    await _pumpSettings(tester);
    final slider = _slider(tester);
    expect([slider.value, slider.min, slider.max, slider.divisions], [0, -4, 4, 8]);
    expect(find.text('Sento freddo'), findsOneWidget);
    expect(find.text('Sento caldo'), findsOneWidget);
    expect(find.text('0 °C · Nessuna correzione'), findsOneWidget);
    expect(find.text('Nessun meteo salvato.'), findsOneWidget);
  });

  testWidgets('legge la sensibilità salvata', (tester) async {
    await _pumpSettings(tester, {SettingsRepository.sensitivityKey: '-3'});
    expect(_slider(tester).value, -3);
    expect(find.text('−3 °C · Sento più freddo: considero 3 °C in meno'), findsOneWidget);
  });

  testWidgets('spostare lo slider salva alla fine del gesto', (tester) async {
    final settings = await _pumpSettings(tester);
    // Un trascinamento verso sinistra di metà della larghezza utile porta verso il minimo.
    await tester.drag(find.byKey(const ValueKey('sensibilita')), const Offset(-1000, 0));
    await tester.pumpAndSettle();
    expect(settings.store[SettingsRepository.sensitivityKey], '-4');
    expect(_slider(tester).value, -4);
    await tester.drag(find.byKey(const ValueKey('sensibilita')), const Offset(1000, 0));
    await tester.pumpAndSettle();
    expect(settings.store[SettingsRepository.sensitivityKey], '4');
  });

  testWidgets('salvataggio che fallisce: avviso, nessuna eccezione', (tester) async {
    final settings = await _pumpSettings(tester);
    settings.failing = true;
    await tester.drag(find.byKey(const ValueKey('sensibilita')), const Offset(-1000, 0));
    await tester.pumpAndSettle();
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Lo slider torna al valore salvato prima.
    expect(_slider(tester).value, 0);
    expect(find.text('0 °C · Nessuna correzione'), findsOneWidget);
  });

  group('animazioni e vibrazione', () {
    Future<(MemorySettings, FeedbackPrefs)> pumpWith(WidgetTester tester, [Map<String, String> initial = const {}]) async {
      final settings = MemorySettings(initial);
      final prefs = FeedbackPrefs();
      await tester.pumpWidget(WardrobeScope.scope(
        MemoryWardrobe(),
        child: ServicesScope(
          services: fakeServices(settings: settings, feedback: prefs),
          child: const MaterialApp(home: SettingsScreen()),
        ),
      ));
      await tester.pumpAndSettle();
      return (settings, prefs);
    }

    SwitchListTile tile(WidgetTester tester) => tester.widget<SwitchListTile>(find.byKey(const ValueKey('animazioni')));

    testWidgets('parte acceso e spiega «Rimuovi animazioni» di Android', (tester) async {
      await pumpWith(tester);
      expect(tile(tester).value, isTrue);
      expect(find.text('Animazioni e vibrazione'), findsOneWidget);
      expect(find.textContaining('Rimuovi animazioni'), findsOneWidget);
    });

    testWidgets('il tocco salva 0 e spegne le preferenze', (tester) async {
      final (settings, prefs) = await pumpWith(tester);
      await tester.tap(find.byKey(const ValueKey('animazioni')));
      await tester.pumpAndSettle();
      expect(tile(tester).value, isFalse);
      expect(settings.store[SettingsRepository.feedbackKey], '0');
      expect(prefs.enabled, isFalse);
      await tester.tap(find.byKey(const ValueKey('animazioni')));
      await tester.pumpAndSettle();
      expect(settings.store[SettingsRepository.feedbackKey], '1');
      expect(prefs.enabled, isTrue);
    });

    testWidgets('il valore salvato 0 parte spento', (tester) async {
      await pumpWith(tester, {SettingsRepository.feedbackKey: '0'});
      expect(tile(tester).value, isFalse);
    });

    testWidgets('salvataggio fallito: torna com\'era e mostra l\'avviso', (tester) async {
      final (settings, prefs) = await pumpWith(tester);
      settings.failing = true;
      await tester.tap(find.byKey(const ValueKey('animazioni')));
      await tester.pumpAndSettle();
      expect(tile(tester).value, isTrue);
      expect(prefs.enabled, isTrue);
      expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('impostazioni non leggibili: messaggio', (tester) async {
    final settings = MemorySettings()..failing = true;
    await tester.pumpWidget(WardrobeScope.scope(
      MemoryWardrobe(),
      child: ServicesScope(
        services: fakeServices(settings: settings),
        child: const MaterialApp(home: SettingsScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Impossibile leggere le impostazioni.'), findsOneWidget);
  });

  testWidgets('i meteo salvati si vedono e si eliminano', (tester) async {
    final settings = await _pumpSettings(tester, {
      SettingsRepository.weatherPresetsKey: encodePresets(const [
        ManualWeather(name: 'Ufficio', minC: 18, maxC: 22),
        ManualWeather(name: 'Montagna', minC: 0, maxC: 8, rain: true),
      ]),
    });
    expect(find.text('Ufficio'), findsOneWidget);
    expect(find.text('min 0 / max 8 °C, pioggia'), findsOneWidget);
    expect(find.text('Elimina'), findsNWidgets(2));

    await tester.tap(find.text('Elimina').first);
    await tester.pumpAndSettle();
    expect(find.text('Ufficio'), findsNothing);
    expect(find.text('Montagna'), findsOneWidget);
    expect(decodePresets(settings.store[SettingsRepository.weatherPresetsKey]).map((p) => p.name), ['Montagna']);

    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    expect(find.text('Nessun meteo salvato.'), findsOneWidget);
    expect(decodePresets(settings.store[SettingsRepository.weatherPresetsKey]), isEmpty);
  });

  testWidgets('il pulsante «Impostazioni» in armadio apre la schermata', (tester) async {
    await tester.pumpWidget(WardrobeScope.scope(
      MemoryWardrobe(),
      child: ServicesScope(
        services: fakeServices(),
        child: MaterialApp(home: Scaffold(body: WardrobeScreen(onAddFirst: () {}))),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Impostazioni'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Sensibilità al freddo'), findsOneWidget);
  });
}
