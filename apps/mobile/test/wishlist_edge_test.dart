// Lista dei desideri: casi limite della schermata (schermo stretto, testo grande, tema scuro, schermata chiusa
// durante una lettura o una scrittura, voce già tolta, doppio tocco). Servizi in memoria, dati sintetici.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/screens/wishlist.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_wardrobe.dart';
import 'memory_wishlist.dart';
import 'stylist_fakes.dart';

/// Come [MemoryWishlist] ma `remove` aspetta [removeGate] e conta le chiamate.
class _SlowRemove extends MemoryWishlist {
  Completer<void>? removeGate;
  int removeCalls = 0;

  @override
  Future<bool> remove(String category) async {
    removeCalls++;
    await removeGate?.future;
    return super.remove(category);
  }
}

Future<void> _open(
  WidgetTester tester,
  MemoryWishlist wishlist, {
  ThemeData? theme,
  Size size = const Size(1200, 3000),
  double ratio = 3,
  double textScale = 1,
  List<Object?>? results,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    MemoryWardrobe(),
    child: ServicesScope(
      services: fakeServices(wishlist: wishlist),
      child: MaterialApp(
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  final r = await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(builder: (_) => WishlistScreen(now: () => DateTime(2026, 12, 13, 9))));
                  results?.add(r);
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
  await tester.pump();
}

void main() {
  testWidgets('schermo stretto (320 px), testo al 200% e tema scuro: niente overflow, pulsanti raggiungibili',
      (tester) async {
    final wishlist = MemoryWishlist()
      ..seed('top', times: 123, last: '2026-11-30')
      ..seed('accessory', times: 2)
      ..seed('outerwear');
    await _open(tester, wishlist,
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        size: const Size(320, 640),
        ratio: 1,
        textScale: 2);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Qualcosa da mettere sopra'), findsOneWidget);
    expect(find.text('Suggerito 123 volte · ultima volta 30/11/2026'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Un capospalla'), 200, scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
    final bought = find.widgetWithText(FilledButton, 'Comprato').last;
    await tester.ensureVisible(bought);
    expect(tester.getSize(bought).height, greaterThanOrEqualTo(48));
    expect(tester.getRect(bought).right, lessThanOrEqualTo(320));
  });

  testWidgets('con la sagoma di caricamento e il testo grande non ci sono errori', (tester) async {
    final wishlist = MemoryWishlist()..seed('top');
    wishlist.gate = Completer<void>();
    await _open(tester, wishlist, size: const Size(320, 640), ratio: 1, textScale: 2);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    wishlist.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Qualcosa da mettere sopra'), findsOneWidget);
  });

  testWidgets('si torna indietro mentre la lista si sta leggendo: nessun errore al termine', (tester) async {
    final wishlist = MemoryWishlist()..seed('top');
    final gate = wishlist.gate = Completer<void>();
    await _open(tester, wishlist);
    await tester.pump();

    await tester.pageBack();
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(WishlistScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la lettura fallisce dopo che la pagina è stata chiusa: nessun errore', (tester) async {
    final wishlist = MemoryWishlist()
      ..seed('top')
      ..failReading = true;
    final gate = wishlist.gate = Completer<void>();
    await _open(tester, wishlist);
    await tester.pump();

    await tester.pageBack();
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('«Togli» in corso e pagina chiusa: la scrittura finisce senza errori', (tester) async {
    final wishlist = _SlowRemove()..seed('top');
    final gate = wishlist.removeGate = Completer<void>();
    await _open(tester, wishlist);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Togli'));
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(wishlist.all, isEmpty);
  });

  testWidgets('«Comprato» in corso e pagina chiusa col tasto indietro: nessun errore e nessun risultato true',
      (tester) async {
    final wishlist = _SlowRemove()..seed('top');
    final gate = wishlist.removeGate = Completer<void>();
    final results = <Object?>[];
    await _open(tester, wishlist, results: results);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Comprato'));
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(results.contains(true), isFalse);
  });

  testWidgets('doppio tocco su «Togli»: una sola cancellazione e i pulsanti si bloccano durante l\'attesa',
      (tester) async {
    final wishlist = _SlowRemove()
      ..seed('top')
      ..seed('bottom');
    final gate = wishlist.removeGate = Completer<void>();
    await _open(tester, wishlist);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Togli').first);
    await tester.pump();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Togli').last).onPressed, isNull);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Comprato').first).onPressed, isNull);
    await tester.tap(find.widgetWithText(TextButton, 'Togli').first, warnIfMissed: false);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(wishlist.removeCalls, 1);
    expect(wishlist.all.length, 1);
  });

  testWidgets('voce già tolta altrove: «Togli» non dà errore e la lista si aggiorna', (tester) async {
    final wishlist = MemoryWishlist()
      ..seed('top')
      ..seed('bottom');
    await _open(tester, wishlist);
    await tester.pumpAndSettle();

    // A parità l'ordine è per categoria: «Sotto» sta prima di «Sopra», quindi «Togli» di «Sopra» è l'ultimo.
    await wishlist.remove('top');
    await tester.tap(find.widgetWithText(TextButton, 'Togli').last);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Non riuscito. Riprova.'), findsNothing);
    expect(find.text('Qualcosa da mettere sopra'), findsNothing);
    expect(find.text('Qualcosa da mettere sotto'), findsOneWidget);
  });

  testWidgets('ultima voce tolta: compare la frase del vuoto', (tester) async {
    final wishlist = MemoryWishlist()..seed('top');
    await _open(tester, wishlist);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Togli'));
    await tester.pumpAndSettle();

    expect(find.text('Quando lo stylist ti dice che manca un capo, lo trovi qui.'), findsOneWidget);
  });

  testWidgets('categoria sconosciuta già nel database: la scheda si mostra senza errori', (tester) async {
    final wishlist = MemoryWishlist()..seed('cappelli');
    await _open(tester, wishlist);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Un capo cappelli'), findsOneWidget);
  });
}
