// Stato del capo: casi limite dell'armadio (filtri dopo un cambio di stato, schermo stretto, accessibilità).
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Future<void> scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 200, scrollable: find.byType(Scrollable).last);
}

Future<void> setStatusInItemScreen(WidgetTester tester, String from, String to) async {
  await scrollTo(tester, find.text('STATO'));
  // La riga «Colore principale» allunga la scheda: il menu dello stato va portato in vista.
  await tester.ensureVisible(find.text(from));
  await tester.pumpAndSettle();
  await tester.tap(find.text(from));
  await tester.pumpAndSettle();
  await tester.tap(find.text(to).last);
  await tester.pumpAndSettle();
  await scrollTo(tester, find.text('Salva modifiche'));
  await tester.tap(find.text('Salva modifiche'));
  await tester.pumpAndSettle();
  await tester.pageBack();
  await tester.pumpAndSettle();
}

void main() {
  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('riportando disponibile l\'ultimo archiviato, il chip sparisce e il filtro torna su «Tutti»', (tester) async {
    bigScreen(tester);
    final wardrobe = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson({...itemJson('2', name: 'Felpa vecchia'), 'status': 'archiviato'}),
    ]);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archiviati (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Felpa vecchia'), findsOneWidget);

    await tester.tap(find.text('Felpa vecchia'));
    await tester.pumpAndSettle();
    await setStatusInItemScreen(tester, 'Archiviato', 'Disponibile');

    expect(find.textContaining('Archiviati'), findsNothing);
    expect(find.text('Tutti (2)'), findsOneWidget);
    expect(find.text('Felpa vecchia'), findsOneWidget);
    expect(find.text('Maglione blu'), findsOneWidget);
  });

  testWidgets('archiviando l\'unico capo della categoria filtrata, il filtro torna su «Tutti»', (tester) async {
    bigScreen(tester);
    final wardrobe = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scarpe'));
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsNothing);

    await tester.tap(find.text('Sneaker'));
    await tester.pumpAndSettle();
    await setStatusInItemScreen(tester, 'Disponibile', 'Archiviato');

    expect(find.text('Tutti (1)'), findsOneWidget);
    expect(find.text('Archiviati (1)'), findsOneWidget);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Scarpe'), findsNothing);
  });

  testWidgets('tutti i capi archiviati: «Tutti (0)», chip Archiviati, nessun errore', (tester) async {
    final wardrobe = MemoryWardrobe([
      Item.fromJson({...itemJson('1', name: 'Maglione blu'), 'status': 'archiviato'}),
    ]);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Tutti (0)'), findsOneWidget);
    expect(find.text('Archiviati (1)'), findsOneWidget);
    expect(find.text('Maglione blu'), findsNothing);
  });

  testWidgets('320 px: chip Archiviati e card archiviata senza overflow, anche con testo ingrandito', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final wardrobe = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson({...itemJson('2', category: 'shoes', name: 'Sneaker molto vecchie e logore'), 'status': 'archiviato'}),
    ]);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    // I chip sono in una lista orizzontale: l'ultimo si raggiunge scorrendo.
    await tester.scrollUntilVisible(find.textContaining('Archiviati ('), 100,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.horizontal));
    await tester.ensureVisible(find.textContaining('Archiviati ('));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Archiviati ('));
    await tester.pumpAndSettle();
    expect(find.text('Archiviato'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.textContaining('Sneaker'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemScreen), findsOneWidget);
    await tester.scrollUntilVisible(find.text('STATO'), 200, scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
  });

  testWidgets('accessibilità: lo stato è nel testo letto dalla card', (tester) async {
    final handle = tester.ensureSemantics();
    final wardrobe = MemoryWardrobe([
      Item.fromJson({...itemJson('1', name: 'Giacca nera'), 'status': 'prestato'}),
    ]);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.byKey(const ValueKey('stato-capo')));
    expect(node.label, contains('Prestato'));
    handle.dispose();
  });
}
