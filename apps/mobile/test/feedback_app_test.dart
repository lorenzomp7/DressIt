// Riscontro (punto 58), correzioni del reviewer: l'app vera usa il FeedbackScope, la lettura all'avvio
// (AppServices.start), l'interruttore bloccato durante il salvataggio, l'effetto tolto se la schermata si chiude.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/feedback.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/settings.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

const _spunta = ValueKey('spunta-ok');

int _vibrations = 0;

void _mockHaptics(WidgetTester tester) {
  _vibrations = 0;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate' && call.arguments == 'HapticFeedbackType.lightImpact') {
      _vibrations++;
    }
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
}

/// Impostazioni in memoria con il salvataggio che finisce solo quando lo decide il test.
class _SlowSettings extends MemorySettings {
  final Completer<void> gate = Completer<void>();
  int sets = 0;

  @override
  Future<void> set(String key, String value) async {
    sets++;
    await gate.future;
    await super.set(key, value);
  }
}

Future<void> _wearTodayAndSave(WidgetTester tester, FeedbackPrefs prefs) async {
  final wardrobe = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
  await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices(feedback: prefs)));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Oggi ho indossato'));
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: find.byType(CheckboxListTile), matching: find.text('Maglione blu')));
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
  await tester.pump();
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DressItApp usa le preferenze di riscontro', () {
    testWidgets('spento: nessuna spunta né vibrazione', (tester) async {
      _mockHaptics(tester);
      await _wearTodayAndSave(tester, FeedbackPrefs(false));
      expect(find.byKey(_spunta), findsNothing);
      expect(_vibrations, 0);
      await tester.pumpAndSettle();
    });

    testWidgets('acceso: spunta e una vibrazione', (tester) async {
      _mockHaptics(tester);
      await _wearTodayAndSave(tester, FeedbackPrefs(true));
      expect(find.byKey(_spunta), findsOneWidget);
      expect(_vibrations, 1);
      await tester.pumpAndSettle();
    });
  });

  group('AppServices.start', () {
    test('legge la scelta salvata: valore 0 spegne il riscontro', () async {
      final services = fakeServices(settings: MemorySettings({SettingsRepository.feedbackKey: '0'}));
      expect(services.feedback.enabled, isTrue);
      await services.start();
      expect(services.feedback.enabled, isFalse);
    });

    test('senza valore salvato resta acceso', () async {
      final services = fakeServices();
      await services.start();
      expect(services.feedback.enabled, isTrue);
    });
  });

  group('impostazioni', () {
    testWidgets('l\'interruttore è bloccato finché il salvataggio non finisce', (tester) async {
      final settings = _SlowSettings();
      final prefs = FeedbackPrefs();
      await tester.pumpWidget(FeedbackScope(
        notifier: prefs,
        child: WardrobeScope.scope(
          MemoryWardrobe(),
          child: ServicesScope(
            services: fakeServices(settings: settings, feedback: prefs),
            child: const MaterialApp(home: SettingsScreen()),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final finder = find.byKey(const ValueKey('animazioni'));
      await tester.tap(finder);
      await tester.pump();
      expect(tester.widget<SwitchListTile>(finder).onChanged, isNull);
      // Un secondo tocco rapido non parte.
      await tester.tap(finder, warnIfMissed: false);
      await tester.pump();
      expect(settings.sets, 1);
      settings.gate.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(finder).onChanged, isNotNull);
      expect(prefs.enabled, isFalse);
      expect(settings.store[SettingsRepository.feedbackKey], '0');
    });
  });

  group('effetto a metà animazione', () {
    testWidgets('se la schermata si chiude, l\'effetto non resta e non ci sono errori', (tester) async {
      _mockHaptics(tester);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(onPressed: () => showSuccessCheck(context), child: const Text('Prova')),
        ),
      ));
      await tester.tap(find.text('Prova'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(_spunta), findsOneWidget);
      // Tutta la schermata sparisce prima della fine dei 650 ms.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(_spunta), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a fine animazione l\'effetto si toglie una volta sola', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(onPressed: () => showSuccessCheck(context), child: const Text('Prova')),
        ),
      ));
      await tester.tap(find.text('Prova'));
      await tester.pump();
      expect(find.byKey(_spunta), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byKey(_spunta), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
