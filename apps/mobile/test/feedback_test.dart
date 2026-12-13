// Riscontro animato e vibrazione leggera: spunta, festa del primo capo, stella dei preferiti.
import 'package:dressit/feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Conta le vibrazioni leggere chieste alla piattaforma.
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

/// Due pulsanti: la spunta con la vibrazione e la festa del primo capo. [prefs] null: nessuno scope.
Widget _app(FeedbackPrefs? prefs) {
  final app = MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Column(children: [
          TextButton(
            onPressed: () {
              showSuccessCheck(context);
              lightHaptic(context);
            },
            child: const Text('Spunta'),
          ),
          TextButton(
            onPressed: () {
              showFirstItemParty(context);
              lightHaptic(context);
            },
            child: const Text('Festa'),
          ),
        ]),
      ),
    ),
  );
  return prefs == null ? app : FeedbackScope(notifier: prefs, child: app);
}

const _spunta = ValueKey('spunta-ok');
const _festa = ValueKey('festa-primo-capo');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('spunta di conferma', () {
    testWidgets('acceso: compare, anima, vibra una volta e sparisce alla fine', (tester) async {
      _mockHaptics(tester);
      await tester.pumpWidget(_app(FeedbackPrefs()));
      expect(find.byKey(_spunta), findsNothing);
      await tester.tap(find.text('Spunta'));
      await tester.pump();
      expect(find.byKey(_spunta), findsOneWidget);
      expect(_vibrations, 1);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(_spunta), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(_spunta), findsNothing);
    });

    testWidgets('spento: nessun effetto, nessun fotogramma in più, nessuna vibrazione', (tester) async {
      _mockHaptics(tester);
      await tester.pumpWidget(_app(FeedbackPrefs(false)));
      await tester.tap(find.text('Spunta'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(_spunta), findsNothing);
      expect(_vibrations, 0);
    });

    testWidgets('riduci animazioni: niente effetto, ma la vibrazione resta (la governa l\'interruttore)', (tester) async {
      _reduceMotion(tester);
      _mockHaptics(tester);
      await tester.pumpWidget(_app(FeedbackPrefs()));
      await tester.tap(find.text('Spunta'));
      await tester.pump();
      expect(find.byKey(_spunta), findsNothing);
      expect(_vibrations, 1);
    });

    testWidgets('senza scope vale acceso', (tester) async {
      _mockHaptics(tester);
      await tester.pumpWidget(_app(null));
      await tester.tap(find.text('Spunta'));
      await tester.pump();
      expect(find.byKey(_spunta), findsOneWidget);
      expect(_vibrations, 1);
      await tester.pumpAndSettle();
      expect(find.byKey(_spunta), findsNothing);
    });

    testWidgets('lo spegnimento a schermata aperta vale subito', (tester) async {
      _mockHaptics(tester);
      final prefs = FeedbackPrefs();
      await tester.pumpWidget(_app(prefs));
      prefs.set(false);
      await tester.pump();
      await tester.tap(find.text('Spunta'));
      await tester.pump();
      expect(find.byKey(_spunta), findsNothing);
      expect(_vibrations, 0);
    });

    testWidgets('l\'effetto non cattura i tocchi e non ha semantica', (tester) async {
      _mockHaptics(tester);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_app(FeedbackPrefs()));
      await tester.tap(find.text('Spunta'));
      await tester.pump();
      expect(find.descendant(of: find.byKey(_spunta), matching: find.byType(IgnorePointer)), findsWidgets);
      expect(find.descendant(of: find.byKey(_spunta), matching: find.byType(ExcludeSemantics)), findsWidgets);
      await tester.pumpAndSettle();
      handle.dispose();
    });
  });

  group('festa del primo capo', () {
    testWidgets('acceso: compare, vibra e sparisce', (tester) async {
      _mockHaptics(tester);
      await tester.pumpWidget(_app(FeedbackPrefs()));
      await tester.tap(find.text('Festa'));
      await tester.pump();
      expect(find.byKey(_festa), findsOneWidget);
      expect(_vibrations, 1);
      await tester.pumpAndSettle();
      expect(find.byKey(_festa), findsNothing);
    });

    testWidgets('spento: niente', (tester) async {
      _mockHaptics(tester);
      await tester.pumpWidget(_app(FeedbackPrefs(false)));
      await tester.tap(find.text('Festa'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(_festa), findsNothing);
      expect(_vibrations, 0);
    });

    testWidgets('riduci animazioni: niente effetto', (tester) async {
      _reduceMotion(tester);
      _mockHaptics(tester);
      await tester.pumpWidget(_app(FeedbackPrefs()));
      await tester.tap(find.text('Festa'));
      await tester.pump();
      expect(find.byKey(_festa), findsNothing);
    });
  });

  group('FeedbackPrefs', () {
    test('parte acceso e avvisa solo se il valore cambia', () {
      final prefs = FeedbackPrefs();
      var calls = 0;
      prefs.addListener(() => calls++);
      expect(prefs.enabled, isTrue);
      prefs.set(true);
      expect(calls, 0);
      prefs.set(false);
      expect(prefs.enabled, isFalse);
      expect(calls, 1);
    });
  });

  group('stella dei preferiti', () {
    double scale(WidgetTester tester) => tester
        .widget<ScaleTransition>(
            find.descendant(of: find.byType(FavouriteStarIcon), matching: find.byType(ScaleTransition)))
        .scale
        .value;

    Widget star(ValueNotifier<bool> on, FeedbackPrefs? prefs) {
      final app = MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: on,
            builder: (_, value, __) => FavouriteStarIcon(on: value),
          ),
        ),
      );
      return prefs == null ? app : FeedbackScope(notifier: prefs, child: app);
    }

    testWidgets('non si muove al primo disegno, rimbalza quando diventa preferito, non quando smette', (tester) async {
      final on = ValueNotifier(true);
      await tester.pumpWidget(star(on, FeedbackPrefs()));
      expect(find.byIcon(Icons.star), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 150));
      expect(scale(tester), 1.0);

      on.value = false;
      await tester.pump();
      expect(find.byIcon(Icons.star_border), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 150));
      expect(scale(tester), 1.0);

      on.value = true;
      await tester.pump();
      expect(find.byIcon(Icons.star), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 150));
      expect(scale(tester), greaterThan(1.0));
      await tester.pumpAndSettle();
      expect(scale(tester), 1.0);
    });

    testWidgets('con l\'interruttore spento resta ferma', (tester) async {
      final on = ValueNotifier(false);
      await tester.pumpWidget(star(on, FeedbackPrefs(false)));
      on.value = true;
      await tester.pump();
      expect(find.byIcon(Icons.star), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 150));
      expect(scale(tester), 1.0);
    });

    testWidgets('con le animazioni ridotte resta ferma', (tester) async {
      _reduceMotion(tester);
      final on = ValueNotifier(false);
      await tester.pumpWidget(star(on, FeedbackPrefs()));
      on.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(scale(tester), 1.0);
    });

    testWidgets('senza scope vale acceso', (tester) async {
      final on = ValueNotifier(false);
      await tester.pumpWidget(star(on, null));
      on.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(scale(tester), greaterThan(1.0));
      await tester.pumpAndSettle();
    });
  });
}
