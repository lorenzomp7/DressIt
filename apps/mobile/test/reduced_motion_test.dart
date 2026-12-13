// «Riduci animazioni» di Android: cambio pagina, fogli dal basso, dialoghi e riordino senza movimento.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/look.dart';
import 'package:dressit/screens/wardrobe_review.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

void reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

MemoryWardrobe closet() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);

void main() {
  group('cambio pagina', () {
    testWidgets('con le animazioni ridotte «Informazioni» è già al suo posto dopo un fotogramma', (tester) async {
      reduceMotion(tester);
      await tester.pumpWidget(DressItApp(wardrobe: closet(), services: fakeServices()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Informazioni'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final early = tester.getRect(find.byType(Scaffold).last);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(Scaffold).last), early);
      expect(early.topLeft, Offset.zero);
    });

    testWidgets('con le animazioni ridotte la pagina non si muove tra un fotogramma e il successivo', (tester) async {
      reduceMotion(tester);
      await tester.pumpWidget(DressItApp(wardrobe: closet(), services: fakeServices()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Informazioni'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final first = tester.getRect(find.byType(Scaffold).last);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(find.byType(Scaffold).last), first);
    });

    testWidgets('senza riduzione (controllo) il rettangolo della pagina cambia durante il passaggio', (tester) async {
      await tester.pumpWidget(DressItApp(wardrobe: closet(), services: fakeServices()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Informazioni'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final first = tester.getRect(find.byType(Scaffold).last);
      await tester.pump(const Duration(milliseconds: 100));
      final second = tester.getRect(find.byType(Scaffold).last);
      expect(second, isNot(first));
    });
  });

  testWidgets('foglio dal basso «Filtri»: con le animazioni ridotte è già finale al primo fotogramma', (tester) async {
    reduceMotion(tester);
    await tester.pumpWidget(DressItApp(wardrobe: closet(), services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filtri'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final first = tester.getRect(find.byType(BottomSheet));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(BottomSheet)), first);
  });

  testWidgets('riordino: dopo «Tienilo» la scheda dopo c\'è subito, senza scorrimento', (tester) async {
    reduceMotion(tester);
    final items = [Item.fromJson(itemJson('1', name: 'Capo 1')), Item.fromJson(itemJson('2', name: 'Capo 2'))];
    await tester.pumpWidget(WardrobeScope.scope(
      MemoryWardrobe(items),
      child: MaterialApp(home: WardrobeReviewScreen(items: items, now: () => DateTime(2026, 12, 13, 10))),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tienilo'));
    await tester.pump();
    expect(find.text('Capo 2 di 2'), findsOneWidget);
    // La pagina è già alla posizione finale (non a metà scorrimento).
    expect(tester.widget<PageView>(find.byType(PageView)).controller?.page, 1.0);
  });

  Future<void> openRenameDialog(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => askLookTitle(context, heading: 'Rinomina il look', confirmLabel: 'Salva'),
            child: const Text('Apri'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Apri'));
    await tester.pump();
  }

  double dialogOpacity(WidgetTester tester) => tester
      .widget<FadeTransition>(
          find.ancestor(of: find.byType(Dialog), matching: find.byType(FadeTransition)).first)
      .opacity
      .value;

  testWidgets('dialogo «Rinomina il look»: con le animazioni ridotte è già opaco dopo un fotogramma', (tester) async {
    reduceMotion(tester);
    await openRenameDialog(tester);
    expect(dialogOpacity(tester), 1.0);
  });

  testWidgets('dialogo «Rinomina il look» senza riduzione (controllo): dopo 16 ms è ancora in dissolvenza', (tester) async {
    await openRenameDialog(tester);
    await tester.pump(const Duration(milliseconds: 16));
    expect(dialogOpacity(tester), lessThan(1.0));
  });
}
