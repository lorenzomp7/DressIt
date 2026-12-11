// «Annulla» dopo l'eliminazione, per i percorsi che non passano dall'armadio:
// la scheda aperta dal riepilogo di «Aggiungi» e la schermata che sparisce prima della fine dell'eliminazione.
// Armadio in memoria, foto finte di 1×1 pixel, dati sintetici.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/add.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart' show DeletedItem;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_flow_test.dart' show PhotoStore, goodQuality, onePhoto;
import 'fixtures.dart';
import 'memory_wardrobe.dart';

/// Come [MemoryWardrobe], ma removeItem aspetta [gate]: serve a fermare l'eliminazione a metà.
class GatedWardrobe extends MemoryWardrobe {
  GatedWardrobe(super.items);

  Completer<void>? gate;

  @override
  Future<DeletedItem?> removeItem(String id) async {
    await gate?.future;
    return super.removeItem(id);
  }
}

/// Mostra [home] solo finché [visible] è true: sotto resta la rotta, così sopra si può aprire una scheda.
Future<void> pumpToggle(
  WidgetTester tester,
  MemoryWardrobe wardrobe,
  ValueNotifier<bool> visible,
  Widget home,
) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (_, show, __) => show ? home : const SizedBox(),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Passa dal passo 1 al riepilogo con un capo salvato.
Future<void> addOneItem(WidgetTester tester, String name) async {
  await tester.tap(find.text('Scatta foto'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).first, name);
  await tester.pump();
  await tester.tap(find.text('Salva'));
  await tester.pumpAndSettle();
  expect(find.text('Fatto!'), findsOneWidget);
}

Widget addScreen(PhotoStore photos) => AddScreen(
      photos: onePhoto,
      checkQuality: goodQuality,
      savePhoto: photos.save,
    );

void main() {
  group('da «Aggiungi»', () {
    testWidgets('Elimina dalla scheda aperta: «Capo eliminato» con «Annulla»; «Annulla» lo rimette', (tester) async {
      final wardrobe = MemoryWardrobe();
      await pumpToggle(tester, wardrobe, ValueNotifier(true), addScreen(PhotoStore()));
      await addOneItem(tester, 'Maglione rosso');
      final id = wardrobe.items.keys.single;

      await tester.tap(find.text('Maglione rosso'));
      await tester.pumpAndSettle();
      expect(find.byType(ItemScreen), findsOneWidget);
      await tester.tap(find.text('Elimina'));
      await tester.pumpAndSettle();

      expect(find.byType(ItemScreen), findsNothing);
      expect(find.text('Capo eliminato'), findsOneWidget);
      expect(find.text('Annulla'), findsOneWidget);
      expect(wardrobe.items, isEmpty);
      expect(wardrobe.purged, isEmpty);

      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(wardrobe.restored, [id]);
      expect(wardrobe.purged, isEmpty);
      expect(wardrobe.items.keys, [id]);
    });

    testWidgets('allo scadere dei 5 secondi l\'eliminazione è definitiva', (tester) async {
      final wardrobe = MemoryWardrobe();
      await pumpToggle(tester, wardrobe, ValueNotifier(true), addScreen(PhotoStore()));
      await addOneItem(tester, 'Maglione rosso');
      final id = wardrobe.items.keys.single;

      await tester.tap(find.text('Maglione rosso'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elimina'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 4));
      expect(wardrobe.purged, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Capo eliminato'), findsNothing);
      expect(wardrobe.purged, [id]);
      expect(wardrobe.restored, isEmpty);
    });

    testWidgets('schermata «Aggiungi» sparita mentre la scheda è aperta: l\'eliminazione diventa definitiva',
        (tester) async {
      final wardrobe = MemoryWardrobe();
      final visible = ValueNotifier(true);
      await pumpToggle(tester, wardrobe, visible, addScreen(PhotoStore()));
      await addOneItem(tester, 'Maglione rosso');
      final id = wardrobe.items.keys.single;

      await tester.tap(find.text('Maglione rosso'));
      await tester.pumpAndSettle();
      visible.value = false;
      await tester.pumpAndSettle();
      expect(find.byType(AddScreen), findsNothing);

      await tester.tap(find.text('Elimina'));
      await tester.pumpAndSettle();

      expect(wardrobe.items, isEmpty);
      expect(wardrobe.purged, [id]);
      expect(wardrobe.restored, isEmpty);
      expect(find.text('Capo eliminato'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('scheda del capo', () {
    GatedWardrobe closet() => GatedWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);

    Future<void> openItem(WidgetTester tester, GatedWardrobe wardrobe) async {
      await pumpToggle(tester, wardrobe, ValueNotifier(true), const ItemScreen(itemId: '1'));
    }

    Future<void> scrollToSave(WidgetTester tester) async {
      final scrollable = find.descendant(of: find.byType(ItemScreen), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('Salva modifiche'), 200, scrollable: scrollable);
    }

    bool saveEnabled(WidgetTester tester) => tester
        .widget<ButtonStyleButton>(
            find.ancestor(of: find.text('Salva modifiche'), matching: find.bySubtype<ButtonStyleButton>()))
        .enabled;

    testWidgets('«Salva modifiche» è disattivato mentre l\'eliminazione è in corso', (tester) async {
      final wardrobe = closet()..gate = Completer<void>();
      await openItem(tester, wardrobe);
      await scrollToSave(tester);
      expect(saveEnabled(tester), isTrue);

      await tester.tap(find.text('Elimina'));
      await tester.pump();
      expect(saveEnabled(tester), isFalse);
      await tester.tap(find.text('Salva modifiche'), warnIfMissed: false);
      await tester.pump();
      expect(wardrobe.saveCalls, 0);

      wardrobe.gate!.complete();
      await tester.pumpAndSettle();
      expect(wardrobe.deleted, ['1']);
    });

    testWidgets('eliminazione che fallisce: «Salva modifiche» torna attivo', (tester) async {
      final wardrobe = closet()..failRemove = true;
      await openItem(tester, wardrobe);
      await tester.tap(find.text('Elimina'));
      await tester.pumpAndSettle();
      await scrollToSave(tester);
      expect(saveEnabled(tester), isTrue);
    });

    testWidgets('scheda chiusa prima della fine dell\'eliminazione: la foto non resta nel cestino', (tester) async {
      final wardrobe = closet()..gate = Completer<void>();
      final visible = ValueNotifier(true);
      await pumpToggle(tester, wardrobe, visible, const ItemScreen(itemId: '1'));

      await tester.tap(find.text('Elimina'));
      await tester.pump();
      visible.value = false;
      await tester.pumpAndSettle();
      expect(find.byType(ItemScreen), findsNothing);

      wardrobe.gate!.complete();
      await tester.pumpAndSettle();
      expect(wardrobe.deleted, ['1']);
      expect(wardrobe.purged, ['1']);
      expect(wardrobe.restored, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
