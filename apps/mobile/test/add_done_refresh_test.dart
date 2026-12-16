// La riga di «Fatto!» in «Aggiungi» si aggiorna quando si torna dalla scheda del capo: nome, categoria,
// colori, tag e colore segnaposto; se il capo è stato eliminato la riga resta, con «Eliminato dall'armadio».
// Armadio in memoria, foto finte di 1×1 pixel, dati sintetici.
import 'dart:async';

import 'package:dressit/models.dart';
import 'package:dressit/screens/add.dart';
import 'package:dressit/screens/item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_flow_test.dart' show PhotoStore;
import 'memory_wardrobe.dart';
import 'undo_delete_add_test.dart' show addOneItem, addScreen, pumpToggle;

/// Come [MemoryWardrobe], ma getItem lancia quando [failGet] è true (lettura che non riesce).
class FlakyWardrobe extends MemoryWardrobe {
  bool failGet = false;

  @override
  Future<Item?> getItem(String id) async {
    if (failGet) throw StateError('lettura non riuscita');
    return super.getItem(id);
  }
}

/// Come [MemoryWardrobe], ma getItem aspetta [gate] quando è impostato (rilettura lenta).
class GatedGetWardrobe extends MemoryWardrobe {
  Completer<void>? gate;

  @override
  Future<Item?> getItem(String id) async {
    final g = gate;
    if (g != null) await g.future;
    return super.getItem(id);
  }
}

const _green = 0xFF00FF00;

Finder _rowColor(int argb) =>
    find.byWidgetPredicate((w) => w is ColoredBox && w.color == Color(argb), description: 'ColoredBox $argb');

Future<String> _addAndOpen(WidgetTester tester, MemoryWardrobe wardrobe, ValueNotifier<bool> visible) async {
  await pumpToggle(tester, wardrobe, visible, addScreen(PhotoStore()));
  await addOneItem(tester, 'Maglione rosso');
  final id = wardrobe.items.keys.single;
  await tester.tap(find.text('Maglione rosso'));
  await tester.pumpAndSettle();
  expect(find.byType(ItemScreen), findsOneWidget);
  return id;
}

void main() {
  testWidgets('(a) cambia il capo nella scheda e torna indietro: la riga mostra i dati nuovi', (tester) async {
    final wardrobe = MemoryWardrobe();
    final id = await _addAndOpen(tester, wardrobe, ValueNotifier(true));

    wardrobe.items[id] = wardrobe.items[id]!.copyWith(
      name: 'Maglione blu',
      category: 'bottom',
      colors: ['verde'],
      tags: ['lana'],
      dominantColor: _green,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(ItemScreen), findsNothing);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Maglione rosso'), findsNothing);
    expect(find.textContaining('verde'), findsOneWidget);
    expect(find.text('lana'), findsOneWidget);
    expect(_rowColor(_green), findsOneWidget);
    expect(find.text('1 capo aggiunto all\'armadio'), findsOneWidget);
  });

  testWidgets('(b) elimina: la riga resta con «Eliminato dall\'armadio» e non si apre; «Annulla» la rimette',
      (tester) async {
    final wardrobe = MemoryWardrobe();
    final id = await _addAndOpen(tester, wardrobe, ValueNotifier(true));

    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();

    expect(find.text('Capo eliminato'), findsOneWidget);
    expect(find.text('Maglione rosso'), findsOneWidget);
    expect(find.text('Eliminato dall\'armadio'), findsOneWidget);
    expect(find.text('1 capo aggiunto all\'armadio'), findsOneWidget);

    await tester.tap(find.text('Maglione rosso'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemScreen), findsNothing);

    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(wardrobe.restored, [id]);
    expect(find.text('Eliminato dall\'armadio'), findsNothing);
    expect(find.text('Maglione rosso'), findsOneWidget);

    await tester.tap(find.text('Maglione rosso'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemScreen), findsOneWidget);
  });

  testWidgets('(c) «Aggiungi» smontata mentre la scheda è aperta: tornando indietro nessuna eccezione né scrittura',
      (tester) async {
    final wardrobe = MemoryWardrobe();
    final visible = ValueNotifier(true);
    final id = await _addAndOpen(tester, wardrobe, visible);
    visible.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(AddScreen), findsNothing);

    final saves = wardrobe.saveCalls;
    wardrobe.items[id] = wardrobe.items[id]!.copyWith(name: 'Maglione blu');
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(wardrobe.saveCalls, saves);
    expect(wardrobe.purged, isEmpty);
    expect(wardrobe.restored, isEmpty);
  });

  testWidgets('(d) la rilettura fallisce: la riga resta com\'era, nessuna eccezione', (tester) async {
    final wardrobe = FlakyWardrobe();
    final id = await _addAndOpen(tester, wardrobe, ValueNotifier(true));

    wardrobe.items[id] = wardrobe.items[id]!.copyWith(name: 'Maglione blu');
    wardrobe.failGet = true;
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Maglione rosso'), findsOneWidget);
    expect(find.text('Maglione blu'), findsNothing);
    expect(find.text('Eliminato dall\'armadio'), findsNothing);
  });

  testWidgets('(e) 320 px, testo x2, nome lunghissimo, capo eliminato: nessun overflow', (tester) async {
    final wardrobe = MemoryWardrobe();
    await pumpToggle(tester, wardrobe, ValueNotifier(true), addScreen(PhotoStore()));
    final longName = 'Maglione ${'lunghissimo ' * 12}rosso';
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, longName);
    await tester.pump();
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    final id = wardrobe.items.keys.single;
    final savedName = wardrobe.items[id]!.name;

    await tester.tap(find.text(savedName));
    await tester.pumpAndSettle();
    await wardrobe.removeItem(id);
    await tester.pageBack();
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();

    expect(find.text('Eliminato dall\'armadio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('(f) elimina dalla scheda e «Aggiungi» sparisce durante la rilettura: l\'eliminazione è definitiva',
      (tester) async {
    final wardrobe = GatedGetWardrobe();
    final visible = ValueNotifier(true);
    final id = await _addAndOpen(tester, wardrobe, visible);

    wardrobe.gate = Completer<void>();
    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    visible.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(AddScreen), findsNothing);
    expect(wardrobe.purged, isEmpty);

    wardrobe.gate!.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(wardrobe.purged, [id]);
    expect(wardrobe.restored, isEmpty);
  });
}
