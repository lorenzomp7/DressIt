// Lo Stylist conta nella lista dei desideri le categorie che dice mancare, una volta per ogni suggerimento
// diverso. Armadio e servizi in memoria, dati sintetici.
import 'package:dressit/screens/stylist.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_looks.dart';
import 'memory_proposals.dart';
import 'memory_wardrobe.dart';
import 'memory_wishlist.dart';
import 'stylist_fakes.dart';
import 'stylist_records_proposal_test.dart' show closet, garment, noWeather, pump;

void main() {
  Map<String, int> counts(MemoryWishlist w) => {for (final e in w.all) e.category: e.timesSuggested};

  testWidgets('mancano sopra e sotto: due voci con conteggio 1, registrate una volta', (tester) async {
    final wardrobe = MemoryWardrobe([garment('c', 'shoes', 'Scarpe C')]);
    final wishlist = MemoryWishlist();
    await pump(tester, wardrobe,
        fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), wishlist: wishlist));

    expect(find.textContaining('ti mancano'), findsOneWidget);
    expect(counts(wishlist), {'top': 1, 'bottom': 1});
    expect(wishlist.recordCalls, 1);
  });

  testWidgets('rileggere l\'armadio con lo stesso meteo non aumenta il conteggio', (tester) async {
    final wardrobe = MemoryWardrobe([garment('c', 'shoes', 'Scarpe C')]);
    final wishlist = MemoryWishlist();
    await pump(tester, wardrobe,
        fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), wishlist: wishlist));
    final state = tester.state<StylistScreenState>(find.byType(StylistScreen));

    await state.reload();
    await tester.pumpAndSettle();
    await state.reload();
    await tester.pumpAndSettle();

    expect(wishlist.recordCalls, 1);
    expect(counts(wishlist), {'top': 1, 'bottom': 1});
  });

  testWidgets('con il meteo a mano che cambia la mancanza conta di nuovo', (tester) async {
    final wardrobe = MemoryWardrobe([garment('c', 'shoes', 'Scarpe C')]);
    final wishlist = MemoryWishlist();
    await pump(tester, wardrobe,
        fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), wishlist: wishlist));

    await tester.tap(find.text('Imposta il meteo a mano'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('meteo-min')), '24');
    await tester.enterText(find.byKey(const ValueKey('meteo-max')), '30');
    await tester.tap(find.text('Usa per questa proposta'));
    await tester.pumpAndSettle();

    expect(counts(wishlist), {'top': 2, 'bottom': 2});
  });

  testWidgets('un armadio senza capi sotto: solo «bottom»', (tester) async {
    final wardrobe = MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'top', 'Maglia B'),
      garment('c', 'shoes', 'Scarpe C'),
    ]);
    final wishlist = MemoryWishlist();
    await pump(tester, wardrobe,
        fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), wishlist: wishlist));

    expect(counts(wishlist), {'bottom': 1});
  });

  testWidgets('un armadio sufficiente non registra niente', (tester) async {
    final wardrobe = MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'top', 'Maglia B'),
      garment('c', 'bottom', 'Jeans C'),
      garment('d', 'bottom', 'Jeans D'),
      garment('e', 'shoes', 'Scarpe E'),
    ]);
    final wishlist = MemoryWishlist();
    await pump(tester, wardrobe,
        fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), wishlist: wishlist));

    expect(find.text('Salva come look'), findsOneWidget);
    expect(wishlist.recordCalls, 0);
    expect(wishlist.all, isEmpty);
  });

  testWidgets('la pagina di un giorno pianificato non registra niente', (tester) async {
    final wardrobe = MemoryWardrobe([garment('c', 'shoes', 'Scarpe C')]);
    final wishlist = MemoryWishlist();
    await pump(
      tester,
      wardrobe,
      fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), wishlist: wishlist),
      planDay: '2026-12-14',
    );

    expect(find.textContaining('ti mancano'), findsOneWidget);
    expect(wishlist.recordCalls, 0);
    expect(wishlist.all, isEmpty);
  });

  testWidgets('se la scrittura fallisce la proposta si vede lo stesso, senza errori', (tester) async {
    final wardrobe = closet();
    final wishlist = MemoryWishlist()..failWriting = true;
    final proposals = MemoryProposals(wardrobe);
    await pump(
        tester,
        wardrobe,
        fakeServices(
            settings: MemorySettings(noWeather),
            looks: MemoryLooks(wardrobe),
            proposals: proposals,
            wishlist: wishlist));

    expect(tester.takeException(), isNull);
    expect(find.text('Salva come look'), findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
    expect(wishlist.recordCalls, 1);
    expect(wishlist.all, isEmpty);
    expect(proposals.all.length, 1);
  });
}
