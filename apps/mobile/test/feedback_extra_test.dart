// Riscontro (punto 58): casi in più oltre a feedback_test e feedback_screens_test.
// Lettura iniziale dell'interruttore, riduci animazioni dentro le schermate vere, interruttore delle
// impostazioni che governa subito le altre schermate, nuovo tentativo dopo un salvataggio fallito.
import 'package:dressit/app.dart';
import 'package:dressit/feedback.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/add.dart';
import 'package:dressit/screens/look.dart';
import 'package:dressit/screens/settings.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_flow_test.dart' show PhotoStore, goodQuality, letFilesSettle, onePhoto, typeName;
import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

const _spunta = ValueKey('spunta-ok');
const _festa = ValueKey('festa-primo-capo');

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

void _reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

MemoryWardrobe _closet() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FeedbackPrefs.load', () {
    test('senza valore salvato resta acceso', () async {
      final prefs = FeedbackPrefs();
      await prefs.load(MemorySettings());
      expect(prefs.enabled, isTrue);
    });

    test('valore salvato 0: si spegne e avvisa gli ascoltatori', () async {
      final prefs = FeedbackPrefs();
      var calls = 0;
      prefs.addListener(() => calls++);
      await prefs.load(MemorySettings({SettingsRepository.feedbackKey: '0'}));
      expect(prefs.enabled, isFalse);
      expect(calls, 1);
    });

    test('valore salvato 1 o sconosciuto: acceso', () async {
      for (final v in ['1', 'x', '']) {
        final prefs = FeedbackPrefs();
        await prefs.load(MemorySettings({SettingsRepository.feedbackKey: v}));
        expect(prefs.enabled, isTrue, reason: 'valore «$v»');
      }
    });

    test('database illeggibile: resta acceso, senza errori', () async {
      final prefs = FeedbackPrefs();
      await prefs.load(MemorySettings()..failing = true);
      expect(prefs.enabled, isTrue);
    });
  });

  group('riduci animazioni nelle schermate vere', () {
    testWidgets('«Oggi ho indossato»: nessuna spunta, i dati si salvano, vibra (la governa l\'interruttore)', (tester) async {
      _reduceMotion(tester);
      _mockHaptics(tester);
      final w = _closet();
      await tester.pumpWidget(FeedbackScope(
        notifier: FeedbackPrefs(),
        child: WardrobeScope.scope(
          w,
          child: MaterialApp(home: WornTodayScreen(now: () => DateTime(2026, 12, 11, 9))),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Maglione blu'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_spunta), findsNothing);
      expect(_vibrations, 1);
      expect(w.wear['1'], {'2026-12-11'});
      await tester.pumpAndSettle();
    });

    testWidgets('preferito: la stella non rimbalza, il preferito si salva', (tester) async {
      _reduceMotion(tester);
      _mockHaptics(tester);
      final wardrobe = _closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Serata', itemIds: ['1']);
      final prefs = FeedbackPrefs();
      await tester.pumpWidget(FeedbackScope(
        notifier: prefs,
        child: WardrobeScope.scope(
          wardrobe,
          child: ServicesScope(
            services: fakeServices(looks: looks, feedback: prefs),
            child: MaterialApp(home: LookScreen(lookId: look.id)),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Aggiungi ai preferiti'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final scale = tester
          .widget<ScaleTransition>(
              find.descendant(of: find.byType(FavouriteStarIcon), matching: find.byType(ScaleTransition)))
          .scale
          .value;
      expect(scale, 1.0);
      expect(looks.all.single.favourite, isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('primo capo: nessuna festa, il capo si salva', (tester) async {
      _reduceMotion(tester);
      _mockHaptics(tester);
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final wardrobe = MemoryWardrobe();
      await tester.pumpWidget(FeedbackScope(
        notifier: FeedbackPrefs(),
        child: WardrobeScope.scope(
          wardrobe,
          child: MaterialApp(
            home: Scaffold(body: AddScreen(photos: onePhoto, checkQuality: goodQuality, savePhoto: PhotoStore().save)),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scatta foto'));
      await tester.pumpAndSettle();
      await typeName(tester, 'Maglia');
      await tester.tap(find.text('Salva'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_festa), findsNothing);
      expect(wardrobe.items, hasLength(1));
      await tester.pumpAndSettle();
    });
  });

  group('l\'interruttore delle impostazioni governa subito le altre schermate', () {
    testWidgets('spento nelle impostazioni: nessuna spunta né vibrazione; riacceso, tornano', (tester) async {
      _mockHaptics(tester);
      final settings = MemorySettings();
      final prefs = FeedbackPrefs();
      await tester.pumpWidget(FeedbackScope(
        notifier: prefs,
        child: WardrobeScope.scope(
          MemoryWardrobe(),
          child: ServicesScope(
            services: fakeServices(settings: settings, feedback: prefs),
            child: MaterialApp(
              home: Column(children: [
                const Expanded(child: SettingsScreen()),
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () {
                      showSuccessCheck(context);
                      lightHaptic(context);
                    },
                    child: const Text('Prova'),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('animazioni')));
      await tester.pumpAndSettle();
      expect(prefs.enabled, isFalse);
      await tester.tap(find.text('Prova'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(_spunta), findsNothing);
      expect(_vibrations, 0);
      // E riacceso torna tutto.
      await tester.tap(find.byKey(const ValueKey('animazioni')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prova'));
      await tester.pump();
      expect(find.byKey(_spunta), findsOneWidget);
      expect(_vibrations, 1);
      await tester.pumpAndSettle();
    });
  });

  group('primo capo: nuovo tentativo', () {
    testWidgets('dopo un salvataggio fallito la festa parte una volta sola, al salvataggio riuscito', (tester) async {
      _mockHaptics(tester);
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final wardrobe = MemoryWardrobe()..failSave = true;
      await tester.pumpWidget(FeedbackScope(
        notifier: FeedbackPrefs(),
        child: WardrobeScope.scope(
          wardrobe,
          child: MaterialApp(
            home: Scaffold(body: AddScreen(photos: onePhoto, checkQuality: goodQuality, savePhoto: PhotoStore().save)),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scatta foto'));
      await tester.pumpAndSettle();
      await typeName(tester, 'Maglia');
      await tester.tap(find.text('Salva'));
      await tester.pump();
      await tester.pump();
      await letFilesSettle(tester);
      expect(find.byKey(_festa), findsNothing);
      expect(_vibrations, 0);
      wardrobe.failSave = false;
      await tester.tap(find.text('Salva'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_festa), findsOneWidget);
      expect(_vibrations, 1);
      expect(wardrobe.items, hasLength(1));
      await tester.pumpAndSettle();
      expect(find.byKey(_festa), findsNothing);
    });
  });
}
