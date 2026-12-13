// Dalla scheda Armadio: il pulsante «Lista dei desideri» apre la pagina e «Comprato» porta ad «Aggiungi».
// Armadio e servizi in memoria, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/screens/wishlist.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'memory_wishlist.dart';
import 'stylist_fakes.dart';

Future<void> pump(WidgetTester tester, MemoryWardrobe wardrobe, MemoryWishlist wishlist, VoidCallback onAdd) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(wishlist: wishlist),
      child: MaterialApp(home: Scaffold(body: WardrobeScreen(onAddFirst: onAdd))),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('il pulsante c\'è anche con l\'armadio vuoto e apre la lista', (tester) async {
    final wishlist = MemoryWishlist()..seed('top', times: 2);
    await pump(tester, MemoryWardrobe(), wishlist, () {});

    await tester.tap(find.byTooltip('Lista dei desideri'));
    await tester.pumpAndSettle();

    expect(find.byType(WishlistScreen), findsOneWidget);
    expect(find.text('Qualcosa da mettere sopra'), findsOneWidget);
  });

  testWidgets('tornando indietro senza «Comprato» non si apre «Aggiungi»', (tester) async {
    final wishlist = MemoryWishlist()..seed('top');
    var added = 0;
    await pump(tester, MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]), wishlist, () => added++);

    await tester.tap(find.byTooltip('Lista dei desideri'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(WishlistScreen), findsNothing);
    expect(added, 0);
    expect(wishlist.all.length, 1);
  });

  testWidgets('«Comprato» toglie la voce e apre «Aggiungi» senza precompilare niente', (tester) async {
    final wishlist = MemoryWishlist()..seed('top')..seed('shoes');
    var added = 0;
    await pump(tester, MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]), wishlist, () => added++);

    await tester.tap(find.byTooltip('Lista dei desideri'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Comprato').first);
    await tester.pumpAndSettle();

    expect(find.byType(WishlistScreen), findsNothing);
    expect(added, 1);
    expect(wishlist.all.length, 1);
  });
}
