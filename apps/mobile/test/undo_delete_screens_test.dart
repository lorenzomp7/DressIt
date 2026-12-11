// Eliminare un capo o un look: niente dialogo «Sei sicuro?», ma una SnackBar con «Annulla» per 5 secondi.
// Armadio e look in memoria, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/screens/looks.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

MemoryWardrobe closet() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);

Future<void> pump(
  WidgetTester tester,
  MemoryWardrobe wardrobe, {
  MemoryLooks? looks,
  Widget home = const WardrobeScreen(onAddFirst: _noop),
  bool accessible = false,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(looks: looks),
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(accessibleNavigation: accessible),
          child: child!,
        ),
        home: Scaffold(body: home),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void _noop() {}

/// Il messaggio d'errore sta in fondo alla scheda (ListView pigra): si scorre fino a lì.
Future<void> scrollItemTo(WidgetTester tester, Finder target) async {
  final scheda = find.descendant(of: find.byType(ItemScreen), matching: find.byType(Scrollable)).first;
  await tester.scrollUntilVisible(target, 200, scrollable: scheda);
}

/// Apre la scheda del capo e tocca «Elimina».
Future<void> deleteFromItemScreen(WidgetTester tester, String name) async {
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Elimina'));
  await tester.pumpAndSettle();
}

void main() {
  group('capo', () {
    testWidgets('Elimina: nessun dialogo, torna l\'armadio con «Capo eliminato» e «Annulla»', (tester) async {
      final wardrobe = closet();
      await pump(tester, wardrobe);
      await deleteFromItemScreen(tester, 'Maglione blu');

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Il tuo armadio'), findsOneWidget);
      expect(find.text('Capo eliminato'), findsOneWidget);
      expect(find.text('Annulla'), findsOneWidget);
      expect(find.text('Maglione blu'), findsNothing);
      expect(wardrobe.deleted, ['1']);
      expect(wardrobe.purged, isEmpty);
    });

    testWidgets('«Annulla» rimette il capo nell\'armadio, con lo storico', (tester) async {
      final wardrobe = closet()..wear['1'] = {'2026-12-10'};
      await pump(tester, wardrobe);
      await deleteFromItemScreen(tester, 'Maglione blu');

      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();

      expect(wardrobe.restored, ['1']);
      expect(wardrobe.purged, isEmpty);
      expect(wardrobe.wear['1'], {'2026-12-10'});
      expect(find.text('Maglione blu'), findsOneWidget);
      expect(find.text('Capo eliminato'), findsNothing);
    });

    testWidgets('dopo 5 secondi la SnackBar si chiude e l\'eliminazione è definitiva', (tester) async {
      final wardrobe = closet();
      await pump(tester, wardrobe);
      await deleteFromItemScreen(tester, 'Maglione blu');

      await tester.pump(const Duration(seconds: 4));
      expect(wardrobe.purged, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(find.text('Capo eliminato'), findsNothing);
      expect(wardrobe.purged, ['1']);
      expect(wardrobe.restored, isEmpty);
    });

    testWidgets('due eliminazioni ravvicinate: la prima diventa definitiva, resta un solo «Annulla»', (tester) async {
      final wardrobe = closet();
      await pump(tester, wardrobe);
      await deleteFromItemScreen(tester, 'Maglione blu');
      await deleteFromItemScreen(tester, 'Sneaker');
      await tester.pump(const Duration(seconds: 1));

      expect(wardrobe.purged, ['1']);
      expect(find.text('Capo eliminato'), findsOneWidget);
      expect(find.text('Annulla'), findsOneWidget);

      // L'«Annulla» attivo è quello della seconda: torna solo «Sneaker».
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(wardrobe.restored, ['2']);
      expect(wardrobe.items.keys, ['2']);
      expect(find.text('Sneaker'), findsOneWidget);
      expect(find.text('Maglione blu'), findsNothing);
    });

    testWidgets('ripristino non riuscito: messaggio e il capo resta eliminato', (tester) async {
      final wardrobe = closet()..failRestore = true;
      await pump(tester, wardrobe);
      await deleteFromItemScreen(tester, 'Maglione blu');

      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();

      expect(find.text('Ripristino non riuscito.'), findsOneWidget);
      expect(find.text('Maglione blu'), findsNothing);
      expect(wardrobe.items.keys, ['2']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('doppio tocco su «Elimina»: una sola eliminazione', (tester) async {
      final wardrobe = closet();
      await pump(tester, wardrobe);
      await tester.tap(find.text('Maglione blu'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Elimina'));
      await tester.tap(find.text('Elimina'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(wardrobe.deleted, ['1']);
      expect(find.text('Capo eliminato'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('eliminazione che fallisce: messaggio nella scheda, il pulsante si riattiva', (tester) async {
      final wardrobe = closet()..failRemove = true;
      await pump(tester, wardrobe);
      await tester.tap(find.text('Maglione blu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elimina'));
      await tester.pumpAndSettle();

      await scrollItemTo(tester, find.text('Eliminazione non riuscita. Riprova.'));
      expect(find.text('Eliminazione non riuscita. Riprova.'), findsOneWidget);
      expect(find.text('Capo eliminato'), findsNothing);
      expect(wardrobe.items, hasLength(2));

      wardrobe.failRemove = false;
      await tester.tap(find.text('Elimina'));
      await tester.pumpAndSettle();
      expect(wardrobe.items.keys, ['2']);
    });

    testWidgets('capo già sparito: «Capo non trovato.» e niente SnackBar', (tester) async {
      final wardrobe = closet();
      await pump(tester, wardrobe);
      await tester.tap(find.text('Maglione blu'));
      await tester.pumpAndSettle();
      wardrobe.items.remove('1');
      await tester.tap(find.text('Elimina'));
      await tester.pumpAndSettle();

      await scrollItemTo(tester, find.text('Capo non trovato.'));
      expect(find.text('Capo non trovato.'), findsOneWidget);
      expect(find.text('Capo eliminato'), findsNothing);
    });

    testWidgets('con la navigazione assistita (TalkBack) la SnackBar non si chiude da sola', (tester) async {
      final wardrobe = closet();
      await pump(tester, wardrobe, accessible: true);
      await deleteFromItemScreen(tester, 'Maglione blu');

      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Capo eliminato'), findsOneWidget);
      expect(wardrobe.purged, isEmpty);

      // Resta annullabile.
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(wardrobe.restored, ['1']);
      expect(find.text('Maglione blu'), findsOneWidget);
    });

    testWidgets('senza navigazione assistita la SnackBar ha l\'azione ma non è persistente', (tester) async {
      final wardrobe = closet();
      await pump(tester, wardrobe);
      await deleteFromItemScreen(tester, 'Maglione blu');
      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(bar.persist, isFalse);
      expect(bar.duration, const Duration(seconds: 5));
    });
  });

  group('look', () {
    Future<MemoryLooks> withLook(WidgetTester tester, {bool accessible = false}) async {
      final wardrobe = closet();
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Da togliere', itemIds: ['1', '2']);
      await pump(tester, wardrobe, looks: looks, home: const LooksScreen(), accessible: accessible);
      return looks;
    }

    Future<void> deleteLook(WidgetTester tester) async {
      await tester.tap(find.text('Da togliere'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Elimina il look'));
      await tester.pumpAndSettle();
    }

    testWidgets('Elimina: nessun dialogo, «Look eliminato» con «Annulla»; «Annulla» lo rimette com\'era', (tester) async {
      final looks = await withLook(tester);
      await deleteLook(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Look eliminato'), findsOneWidget);
      expect(looks.all, isEmpty);
      expect(find.text('Non hai ancora look'), findsOneWidget);

      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(looks.all.single.title, 'Da togliere');
      expect([for (final i in looks.all.single.items) i.itemId], ['1', '2']);
      expect(find.text('Da togliere'), findsOneWidget);
      expect(find.text('2 capi'), findsOneWidget);
    });

    testWidgets('dopo 5 secondi la SnackBar si chiude e il look resta eliminato', (tester) async {
      final looks = await withLook(tester);
      await deleteLook(tester);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('Look eliminato'), findsNothing);
      expect(looks.all, isEmpty);
    });

    testWidgets('ripristino non riuscito: messaggio e il look resta eliminato', (tester) async {
      final looks = await withLook(tester);
      looks.failRestore = true;
      await deleteLook(tester);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.text('Ripristino non riuscito.'), findsOneWidget);
      expect(looks.all, isEmpty);
    });

    testWidgets('con la navigazione assistita la SnackBar resta aperta', (tester) async {
      final looks = await withLook(tester, accessible: true);
      await deleteLook(tester);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Look eliminato'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(looks.all, hasLength(1));
    });

    testWidgets('doppio tocco sul cestino: un solo look eliminato, nessun errore', (tester) async {
      final looks = await withLook(tester);
      await tester.tap(find.text('Da togliere'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Elimina il look'));
      await tester.tap(find.byTooltip('Elimina il look'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(looks.all, isEmpty);
      expect(find.text('Look eliminato'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
