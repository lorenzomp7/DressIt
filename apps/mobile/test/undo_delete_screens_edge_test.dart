// «Annulla» dopo l'eliminazione, casi limite delle schermate: uscire dalla schermata durante l'attesa,
// schermo stretto con testo grande, look sparito mentre è aperto. Armadio e look in memoria, dati sintetici.
import 'package:dressit/models.dart';
import 'package:dressit/screens/looks.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'undo_delete_screens_test.dart' show closet, deleteFromItemScreen, pump;

void main() {
  testWidgets('uscire dalla schermata durante l\'attesa: allo scadere l\'eliminazione diventa definitiva', (tester) async {
    final wardrobe = closet();
    await pump(tester, wardrobe);
    await deleteFromItemScreen(tester, 'Maglione blu');

    // Si apre un'altra schermata sopra l'armadio mentre la SnackBar è ancora in attesa.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Altra schermata'))));
    await tester.pumpAndSettle();
    expect(wardrobe.purged, isEmpty);

    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(wardrobe.purged, ['1']);
    expect(wardrobe.restored, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tutta la schermata chiusa durante l\'attesa: nessun errore e nessun ripristino', (tester) async {
    final wardrobe = closet();
    await pump(tester, wardrobe);
    await deleteFromItemScreen(tester, 'Maglione blu');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    expect(wardrobe.restored, isEmpty);
    expect(wardrobe.items.keys, ['2']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«Annulla» toccato da un\'altra schermata: il capo torna e l\'armadio si aggiorna', (tester) async {
    final wardrobe = closet();
    await pump(tester, wardrobe);
    await deleteFromItemScreen(tester, 'Maglione blu');

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Altra schermata'))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(wardrobe.restored, ['1']);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('capo eliminato e subito riaperto un altro: l\'Annulla del primo non è più attivo', (tester) async {
    final wardrobe = closet();
    await pump(tester, wardrobe);
    await deleteFromItemScreen(tester, 'Maglione blu');
    await tester.tap(find.text('Sneaker'));
    await tester.pumpAndSettle();
    expect(wardrobe.purged, isEmpty);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(wardrobe.purged, ['1']);
  });

  testWidgets('schermo stretto (320 px) e testo grande: nessun overflow con la SnackBar', (tester) async {
    final wardrobe = closet();
    await pump(tester, wardrobe);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await deleteFromItemScreen(tester, 'Maglione blu');

    expect(find.text('Capo eliminato'), findsOneWidget);
    expect(find.text('Annulla'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(wardrobe.restored, ['1']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('look già eliminato mentre è aperto: messaggio, si torna all\'elenco, nessuna SnackBar «Annulla»', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    final look = await looks.createLook(title: 'Da togliere', itemIds: ['1']);
    await pump(tester, wardrobe, looks: looks, home: const LooksScreen());
    await tester.tap(find.text('Da togliere'));
    await tester.pumpAndSettle();
    await looks.deleteLook(look.id);
    await tester.tap(find.byTooltip('Elimina il look'));
    await tester.pumpAndSettle();

    expect(find.text('Look eliminato'), findsNothing);
    expect(find.text('Annulla'), findsNothing);
    expect(find.text('Questo look non esiste più.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('eliminazione di un look mentre c\'è la SnackBar di un capo: la seconda sostituisce la prima', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Da togliere', itemIds: ['2']);
    await pump(tester, wardrobe, looks: looks, home: const LooksScreen());
    // Una SnackBar di un capo già aperta nello stesso messenger.
    ScaffoldMessenger.of(tester.element(find.byType(LooksScreen)))
        .showSnackBar(const SnackBar(content: Text('Capo eliminato'), duration: Duration(seconds: 5)));
    await tester.pump();

    await tester.tap(find.text('Da togliere'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Elimina il look'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Look eliminato'), findsOneWidget);
    expect(find.text('Capo eliminato'), findsNothing);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(looks.all, hasLength(1));
  });

  testWidgets('armadio con capo eliminato: la scheda non resta nell\'elenco dopo la scadenza', (tester) async {
    final wardrobe = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Solo capo'))]);
    await pump(tester, wardrobe, home: const WardrobeScreen(onAddFirst: _noop));
    await deleteFromItemScreen(tester, 'Solo capo');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Solo capo'), findsNothing);
    expect(find.text('Capo eliminato'), findsNothing);
  });
}

void _noop() {}
