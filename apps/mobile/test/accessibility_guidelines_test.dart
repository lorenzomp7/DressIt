// Le guideline di accessibilità di flutter_test (aree toccabili, etichette, contrasto del testo) sulle
// schermate principali, in tema chiaro e scuro. Dati sintetici, foto con indirizzo vuoto.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/proposal.dart';
import 'package:dressit/screens/wardrobe_review.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';
import 'memory_proposals.dart';
import 'memory_wardrobe.dart';
import 'memory_wishlist.dart';
import 'stylist_fakes.dart';

Future<void> checkGuidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

MemoryWardrobe closet() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);

Future<void> pumpApp(WidgetTester tester, Brightness brightness,
    {MemoryWardrobe? wardrobe,
    MemoryLooks? looks,
    MemoryWishlist? wishlist,
    MemoryPlans? plans,
    MemoryProposals? proposals}) async {
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(DressItApp(
    wardrobe: wardrobe ?? closet(),
    services: fakeServices(looks: looks, wishlist: wishlist, plans: plans, proposals: proposals),
  ));
  await tester.pumpAndSettle();
}

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
  await tester.pumpAndSettle();
}

void main() {
  for (final brightness in Brightness.values) {
    group('tema ${brightness.name}', () {
      testWidgets('armadio con 2 capi', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, brightness);
        await checkGuidelines(tester);
        handle.dispose();
      });

      testWidgets('scheda del capo', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, brightness);
        await tester.tap(find.text('Maglione blu'));
        await tester.pumpAndSettle();
        await checkGuidelines(tester);
        handle.dispose();
      });

      testWidgets('Look con un look', (tester) async {
        final handle = tester.ensureSemantics();
        final wardrobe = closet();
        final looks = MemoryLooks(wardrobe);
        await looks.createLook(title: 'Serata', itemIds: ['1', '2']);
        await pumpApp(tester, brightness, wardrobe: wardrobe, looks: looks);
        await openTab(tester, 'Look');
        expect(find.text('Serata'), findsOneWidget);
        await checkGuidelines(tester);
        handle.dispose();
      });

      testWidgets('Stylist', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, brightness);
        await openTab(tester, 'Stylist');
        await checkGuidelines(tester);
        handle.dispose();
      });

      testWidgets('Lista dei desideri', (tester) async {
        final handle = tester.ensureSemantics();
        final wishlist = MemoryWishlist()
          ..seed('top', times: 3, last: '2026-12-11')
          ..seed('shoes', times: 1, last: '2026-11-30');
        await pumpApp(tester, brightness, wishlist: wishlist);
        await tester.tap(find.byTooltip('Lista dei desideri'));
        await tester.pumpAndSettle();
        expect(find.text('Qualcosa da mettere sopra'), findsOneWidget);
        await checkGuidelines(tester);
        handle.dispose();
      });

      testWidgets('Aggiungi (primo passo)', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, brightness);
        await openTab(tester, 'Aggiungi');
        await checkGuidelines(tester);
        handle.dispose();
      });

      testWidgets('piano della settimana', (tester) async {
        final handle = tester.ensureSemantics();
        final wardrobe = closet();
        final looks = MemoryLooks(wardrobe);
        await looks.createLook(title: 'Serata', itemIds: ['1', '2']);
        final plans = MemoryPlans(looks);
        await pumpApp(tester, brightness, wardrobe: wardrobe, looks: looks, plans: plans);
        await openTab(tester, 'Look');
        await tester.tap(find.byTooltip('Pianifica la settimana'));
        await tester.pumpAndSettle();
        expect(find.text('Pianifica'), findsWidgets);
        await checkGuidelines(tester);
        handle.dispose();
      });

      testWidgets('dettaglio di una proposta', (tester) async {
        final handle = tester.ensureSemantics();
        final wardrobe = closet();
        final proposals = MemoryProposals(wardrobe)..seed(itemIds: ['1', '2']);
        await pumpApp(tester, brightness, wardrobe: wardrobe, proposals: proposals);
        await openTab(tester, 'Look');
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        expect(find.byType(ProposalScreen), findsOneWidget);
        await checkGuidelines(tester);
        handle.dispose();
      });

      testWidgets('una scheda del riordino', (tester) async {
        final handle = tester.ensureSemantics();
        final wardrobe = MemoryWardrobe([
          Item.fromJson(itemJson('1', name: 'Capo 1', lastWornAt: '2000-01-10')),
          Item.fromJson(itemJson('2', name: 'Capo 2', lastWornAt: '2000-01-10')),
        ]);
        await pumpApp(tester, brightness, wardrobe: wardrobe);
        await tester.tap(find.widgetWithText(FilledButton, 'Inizia'));
        await tester.pumpAndSettle();
        expect(find.byType(WardrobeReviewScreen), findsOneWidget);
        await checkGuidelines(tester);
        handle.dispose();
      });
    });
  }
}
