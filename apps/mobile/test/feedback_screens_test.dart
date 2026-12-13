// Il riscontro (spunta, festa, vibrazione) nelle quattro azioni: «Oggi ho indossato», «Confermo»,
// preferito di un look e primo capo aggiunto. Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/feedback.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/add.dart';
import 'package:dressit/screens/look.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:dressit/wear_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_flow_test.dart' show PhotoStore, goodQuality, letFilesSettle, onePhoto, typeName;
import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';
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

void _bigScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// La scala attuale della stella dei preferiti (1 = ferma).
double _starScale(WidgetTester tester) => tester
    .widget<ScaleTransition>(find.descendant(of: find.byType(FavouriteStarIcon), matching: find.byType(ScaleTransition)))
    .scale
    .value;

MemoryWardrobe _closet() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Oggi ho indossato', () {
    Future<void> pumpWorn(WidgetTester tester, MemoryWardrobe w, FeedbackPrefs prefs) async {
      await tester.pumpWidget(FeedbackScope(
        notifier: prefs,
        child: WardrobeScope.scope(
          w,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => WornTodayScreen(now: () => DateTime(2026, 12, 11, 9)))),
                  child: const Text('Apri'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Apri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Maglione blu'));
      await tester.pump();
    }

    testWidgets('acceso: dopo il salvataggio spunta e vibrazione', (tester) async {
      _mockHaptics(tester);
      final w = _closet();
      await pumpWorn(tester, w, FeedbackPrefs());
      await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
      await tester.pump();
      expect(find.byKey(_spunta), findsOneWidget);
      expect(_vibrations, 1);
      expect(w.wear['1'], {'2026-12-11'});
      await tester.pumpAndSettle();
      expect(find.byKey(_spunta), findsNothing);
    });

    testWidgets('spento: i dati si salvano, nessun effetto né vibrazione', (tester) async {
      _mockHaptics(tester);
      final w = _closet();
      await pumpWorn(tester, w, FeedbackPrefs(false));
      await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
      await tester.pumpAndSettle();
      expect(find.byKey(_spunta), findsNothing);
      expect(_vibrations, 0);
      expect(w.wear['1'], {'2026-12-11'});
    });

    testWidgets('salvataggio fallito: né spunta né vibrazione', (tester) async {
      _mockHaptics(tester);
      final w = _closet();
      await pumpWorn(tester, w, FeedbackPrefs());
      w.failWear = true;
      await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
      await tester.pumpAndSettle();
      expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
      expect(find.byKey(_spunta), findsNothing);
      expect(_vibrations, 0);
    });
  });

  group('Confermo il look di oggi', () {
    final clock = DateTime(2026, 12, 11, 9);

    Future<MemoryWardrobe> pumpPlan(WidgetTester tester, FeedbackPrefs prefs, {bool failConfirm = false}) async {
      _bigScreen(tester);
      final wardrobe = _closet();
      final looks = MemoryLooks(wardrobe);
      final plans = MemoryPlans(looks, now: () => clock)..failConfirm = failConfirm;
      final look = await looks.createLook(title: 'Look da ufficio', itemIds: ['1', '2']);
      await plans.planLook(localDay(clock), look.id);
      await tester.pumpWidget(FeedbackScope(
        notifier: prefs,
        child: WardrobeScope.scope(
          wardrobe,
          child: ServicesScope(
            services: fakeServices(looks: looks, plans: plans, feedback: prefs),
            child: MaterialApp(home: Scaffold(body: WardrobeScreen(onAddFirst: () {}, now: () => clock))),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return wardrobe;
    }

    testWidgets('acceso: spunta e vibrazione', (tester) async {
      _mockHaptics(tester);
      final w = await pumpPlan(tester, FeedbackPrefs());
      await tester.tap(find.text('Confermo'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_spunta), findsOneWidget);
      expect(_vibrations, 1);
      await tester.pumpAndSettle();
      expect(find.byKey(_spunta), findsNothing);
      expect(w.wear['1'], {localDay(clock)});
    });

    testWidgets('spento: dati salvati, nessun effetto né vibrazione', (tester) async {
      _mockHaptics(tester);
      final w = await pumpPlan(tester, FeedbackPrefs(false));
      await tester.tap(find.text('Confermo'));
      await tester.pumpAndSettle();
      expect(find.byKey(_spunta), findsNothing);
      expect(_vibrations, 0);
      expect(w.wear['1'], {localDay(clock)});
      expect(find.text('Look di oggi confermato'), findsOneWidget);
    });

    testWidgets('conferma fallita: né spunta né vibrazione', (tester) async {
      _mockHaptics(tester);
      await pumpPlan(tester, FeedbackPrefs(), failConfirm: true);
      await tester.tap(find.text('Confermo'));
      await tester.pumpAndSettle();
      expect(find.text('Conferma non riuscita. Riprova.'), findsOneWidget);
      expect(find.byKey(_spunta), findsNothing);
      expect(_vibrations, 0);
    });
  });

  group('Look preferito', () {
    Future<MemoryLooks> pumpLook(WidgetTester tester, FeedbackPrefs prefs, {bool favourite = false}) async {
      final wardrobe = _closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Serata', itemIds: ['1']);
      if (favourite) await looks.updateLook(look.id, favourite: true);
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
      return looks;
    }

    testWidgets('acceso: aggiungere ai preferiti vibra e la stella rimbalza', (tester) async {
      _mockHaptics(tester);
      final looks = await pumpLook(tester, FeedbackPrefs());
      await tester.tap(find.byTooltip('Aggiungi ai preferiti'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(_vibrations, 1);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_starScale(tester), greaterThan(1.0));
      await tester.pumpAndSettle();
      expect(looks.all.single.favourite, isTrue);
    });

    testWidgets('togliere dai preferiti non vibra e non anima', (tester) async {
      _mockHaptics(tester);
      final looks = await pumpLook(tester, FeedbackPrefs(), favourite: true);
      await tester.tap(find.byTooltip('Togli dai preferiti'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(_vibrations, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_starScale(tester), 1.0);
      expect(looks.all.single.favourite, isFalse);
    });

    testWidgets('spento: preferito salvato, nessuna vibrazione né animazione', (tester) async {
      _mockHaptics(tester);
      final looks = await pumpLook(tester, FeedbackPrefs(false));
      await tester.tap(find.byTooltip('Aggiungi ai preferiti'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(_vibrations, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_starScale(tester), 1.0);
      expect(looks.all.single.favourite, isTrue);
    });
  });

  group('Primo capo aggiunto', () {
    Future<void> pumpAddScreen(WidgetTester tester, MemoryWardrobe wardrobe, PhotoStore photos, FeedbackPrefs prefs) async {
      _bigScreen(tester);
      await tester.pumpWidget(FeedbackScope(
        notifier: prefs,
        child: WardrobeScope.scope(
          wardrobe,
          child: MaterialApp(
            home: Scaffold(
              body: AddScreen(photos: onePhoto, checkQuality: goodQuality, savePhoto: photos.save),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> saveOne(WidgetTester tester) async {
      await tester.tap(find.text('Scatta foto'));
      await tester.pumpAndSettle();
      await typeName(tester, 'Maglia');
      await tester.tap(find.text('Salva'));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('armadio vuoto, acceso: festa e vibrazione', (tester) async {
      _mockHaptics(tester);
      final wardrobe = MemoryWardrobe();
      await pumpAddScreen(tester, wardrobe, PhotoStore(), FeedbackPrefs());
      await saveOne(tester);
      expect(find.byKey(_festa), findsOneWidget);
      expect(_vibrations, 1);
      expect(wardrobe.items, hasLength(1));
      await tester.pumpAndSettle();
      expect(find.byKey(_festa), findsNothing);
    });

    testWidgets('armadio vuoto, spento: capo salvato, nessun effetto né vibrazione', (tester) async {
      _mockHaptics(tester);
      final wardrobe = MemoryWardrobe();
      await pumpAddScreen(tester, wardrobe, PhotoStore(), FeedbackPrefs(false));
      await saveOne(tester);
      expect(find.byKey(_festa), findsNothing);
      expect(_vibrations, 0);
      expect(wardrobe.items, hasLength(1));
    });

    testWidgets('armadio con già un capo: nessuna festa', (tester) async {
      _mockHaptics(tester);
      final wardrobe = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
      await pumpAddScreen(tester, wardrobe, PhotoStore(), FeedbackPrefs());
      await saveOne(tester);
      expect(find.byKey(_festa), findsNothing);
      expect(_vibrations, 0);
      expect(wardrobe.items, hasLength(2));
    });

    testWidgets('salvataggio fallito: nessuna festa né vibrazione', (tester) async {
      _mockHaptics(tester);
      final wardrobe = MemoryWardrobe()..failSave = true;
      await pumpAddScreen(tester, wardrobe, PhotoStore(), FeedbackPrefs());
      await saveOne(tester);
      await letFilesSettle(tester);
      expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
      expect(find.byKey(_festa), findsNothing);
      expect(_vibrations, 0);
    });
  });
}
