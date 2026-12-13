// La schermata «Lista dei desideri»: ordine, «Togli», «Comprato», errori, sagoma, vuoto. Servizi in memoria.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/screens/wishlist.dart';
import 'package:dressit/widgets/loading_skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_wardrobe.dart';
import 'memory_wishlist.dart';
import 'stylist_fakes.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);

/// Apre la pagina da un pulsante, come la home, e registra cosa restituisce.
Future<void> pump(WidgetTester tester, MemoryWishlist wishlist, {List<Object?>? results}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    MemoryWardrobe(),
    child: ServicesScope(
      services: fakeServices(wishlist: wishlist),
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  final result = await Navigator.of(context)
                      .push<bool>(MaterialPageRoute<bool>(builder: (_) => WishlistScreen(now: () => _clock)));
                  results?.add(result);
                },
                child: const Text('Apri'),
              ),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Apri'));
}

void main() {
  testWidgets('mostra le voci dalla più suggerita, con titolo, esempi e conteggio', (tester) async {
    final wishlist = MemoryWishlist()
      ..seed('bottom', times: 1, last: '2026-12-10')
      ..seed('top', times: 3, last: '2026-12-11')
      ..seed('shoes', times: 1, last: '2026-11-30');
    await pump(tester, wishlist);
    await tester.pumpAndSettle();

    expect(find.text('Lista dei desideri'), findsOneWidget);
    final titles = ['Qualcosa da mettere sopra', 'Qualcosa da mettere sotto', 'Un paio di scarpe'];
    final tops = [for (final t in titles) tester.getTopLeft(find.text(t)).dy];
    expect(tops[0] < tops[1] && tops[1] < tops[2], isTrue);
    expect(find.text('Per esempio: magliette, camicie o maglie'), findsOneWidget);
    expect(find.text('Suggerito 3 volte · ultima volta oggi'), findsOneWidget);
    expect(find.text('Suggerito 1 volta · ultima volta ieri'), findsOneWidget);
    expect(find.text('Suggerito 1 volta · ultima volta 30/11/2026'), findsOneWidget);
    expect(find.text('Togli'), findsNWidgets(3));
    expect(find.text('Comprato'), findsNWidgets(3));
  });

  testWidgets('«Togli» cancella la voce, rilegge e lo dice', (tester) async {
    final wishlist = MemoryWishlist()
      ..seed('top', times: 2)
      ..seed('bottom');
    await pump(tester, wishlist);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Togli').first);
    await tester.pumpAndSettle();

    expect(find.text('Qualcosa da mettere sopra'), findsNothing);
    expect(find.text('Qualcosa da mettere sotto'), findsOneWidget);
    expect(find.text('Tolto dalla lista dei desideri.'), findsOneWidget);
    expect([for (final e in wishlist.all) e.category], ['bottom']);
  });

  testWidgets('«Comprato» cancella la voce e chiude la pagina con true', (tester) async {
    final wishlist = MemoryWishlist()..seed('top', times: 2);
    final results = <Object?>[];
    await pump(tester, wishlist, results: results);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Comprato'));
    await tester.pumpAndSettle();

    expect(results, [true]);
    expect(find.byType(WishlistScreen), findsNothing);
    expect(wishlist.all, isEmpty);
  });

  testWidgets('tornando indietro senza «Comprato» la pagina restituisce null', (tester) async {
    final wishlist = MemoryWishlist()..seed('top');
    final results = <Object?>[];
    await pump(tester, wishlist, results: results);
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(results, [null]);
    expect(wishlist.all.length, 1);
  });

  testWidgets('se «Togli» non riesce: messaggio e la voce resta', (tester) async {
    final wishlist = MemoryWishlist()..seed('top');
    await pump(tester, wishlist);
    await tester.pumpAndSettle();
    wishlist.failWriting = true;

    await tester.tap(find.text('Togli'));
    await tester.pumpAndSettle();

    expect(find.text('Non riuscito. Riprova.'), findsOneWidget);
    expect(find.text('Qualcosa da mettere sopra'), findsOneWidget);
    wishlist.failWriting = false;
    expect(wishlist.all.length, 1);
  });

  testWidgets('se «Comprato» non riesce: messaggio, la pagina resta e la voce anche', (tester) async {
    final wishlist = MemoryWishlist()..seed('top');
    final results = <Object?>[];
    await pump(tester, wishlist, results: results);
    await tester.pumpAndSettle();
    wishlist.failWriting = true;

    await tester.tap(find.text('Comprato'));
    await tester.pumpAndSettle();

    expect(find.text('Non riuscito. Riprova.'), findsOneWidget);
    expect(find.byType(WishlistScreen), findsOneWidget);
    expect(results, isEmpty);
    wishlist.failWriting = false;
    expect(wishlist.all.length, 1);
  });

  testWidgets('se la lettura fallisce: messaggio di errore', (tester) async {
    final wishlist = MemoryWishlist()
      ..seed('top')
      ..failReading = true;
    await pump(tester, wishlist);
    await tester.pumpAndSettle();

    expect(find.text('Impossibile leggere la lista dei desideri.'), findsOneWidget);
    expect(find.text('Qualcosa da mettere sopra'), findsNothing);
  });

  testWidgets('durante la lettura si vede la sagoma, poi le voci', (tester) async {
    final wishlist = MemoryWishlist()..seed('top');
    final gate = wishlist.gate = Completer<void>();
    await pump(tester, wishlist);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(WishlistLoadingSkeleton), findsOneWidget);
    expect(find.text('Qualcosa da mettere sopra'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(WishlistLoadingSkeleton), findsNothing);
    expect(find.text('Qualcosa da mettere sopra'), findsOneWidget);
  });

  testWidgets('senza voci: la frase che spiega da dove arrivano', (tester) async {
    await pump(tester, MemoryWishlist());
    await tester.pumpAndSettle();

    expect(find.text('Quando lo stylist ti dice che manca un capo, lo trovi qui.'), findsOneWidget);
    expect(find.text('Togli'), findsNothing);
  });

  testWidgets('i pulsanti sono alti almeno 48 e non ci sono errori di layout', (tester) async {
    final wishlist = MemoryWishlist()..seed('top', times: 12);
    await pump(tester, wishlist);
    await tester.pumpAndSettle();

    final take = tester.getSize(find.widgetWithText(TextButton, 'Togli'));
    final bought = tester.getSize(find.widgetWithText(FilledButton, 'Comprato'));
    expect(take.height, greaterThanOrEqualTo(48));
    expect(bought.height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  testWidgets('«Togli» e «Comprato» dicono a quale categoria si riferiscono (semantica)', (tester) async {
    final handle = tester.ensureSemantics();
    final wishlist = MemoryWishlist()..seed('top', times: 2)..seed('shoes');
    await pump(tester, wishlist);
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Togli Qualcosa da mettere sopra'), findsOneWidget);
    expect(find.bySemanticsLabel('Comprato Qualcosa da mettere sopra'), findsOneWidget);
    expect(find.bySemanticsLabel('Togli Un paio di scarpe'), findsOneWidget);
    expect(find.bySemanticsLabel('Comprato Un paio di scarpe'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('dopo «Togli» la voce sparisce in locale anche se la rilettura non funzionerebbe', (tester) async {
    final wishlist = MemoryWishlist()..seed('top', times: 2)..seed('bottom');
    await pump(tester, wishlist);
    await tester.pumpAndSettle();
    wishlist.failReading = true;

    await tester.tap(find.widgetWithText(TextButton, 'Togli').first);
    await tester.pumpAndSettle();

    expect(find.text('Qualcosa da mettere sopra'), findsNothing);
    expect(find.text('Qualcosa da mettere sotto'), findsOneWidget);
    expect(find.text('Impossibile leggere la lista dei desideri.'), findsNothing);
    expect(find.text('Tolto dalla lista dei desideri.'), findsOneWidget);
  });
}
