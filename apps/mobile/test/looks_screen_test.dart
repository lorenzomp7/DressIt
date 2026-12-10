// La scheda Look e il dettaglio di un look, con look e armadio in memoria. Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/looks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String name, {String category = 'top'}) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': 3});

MemoryWardrobe closet() => MemoryWardrobe([
      garment('a', 'Maglia A'),
      garment('b', 'Jeans B', category: 'bottom'),
      garment('c', 'Scarpe C', category: 'shoes'),
    ]);

Future<void> pumpLooks(WidgetTester tester, MemoryWardrobe wardrobe, MemoryLooks looks) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(looks: looks),
      child: const MaterialApp(home: Scaffold(body: LooksScreen())),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('nessun look: invito a crearne uno', (tester) async {
    await pumpLooks(tester, closet(), MemoryLooks(closet()));
    expect(find.text('Non hai ancora look'), findsOneWidget);
    expect(find.text('Crea il primo look'), findsOneWidget);
    expect(find.text('In arrivo nella prossima versione dell\'app.'), findsNothing);
  });

  testWidgets('creazione: titolo, poi scelta dei capi nell\'ordine dei tocchi', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await pumpLooks(tester, wardrobe, looks);

    await tester.tap(find.text('Crea il primo look'));
    await tester.pumpAndSettle();
    expect(find.text('Nuovo look'), findsOneWidget);
    // Con il titolo vuoto o di soli spazi «Crea» è disattivato.
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Crea')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Crea')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Serata fuori');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Crea'));
    await tester.pumpAndSettle();

    expect(looks.all.single.title, 'Serata fuori');
    expect(find.text('Serata fuori'), findsOneWidget);
    expect(find.textContaining('non ha ancora capi'), findsOneWidget);

    await tester.tap(find.text('Scegli i capi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jeans B'));
    await tester.pump();
    await tester.tap(find.text('Maglia A'));
    await tester.pump();
    await tester.tap(find.text('Fatto'));
    await tester.pumpAndSettle();

    expect([for (final i in looks.all.single.items) i.itemId], ['b', 'a']);
    expect(find.text('Jeans B'), findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Scarpe C'), findsNothing);

    // Tornando all'elenco il look c'è, con il numero di capi.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Serata fuori'), findsOneWidget);
    expect(find.text('2 capi'), findsOneWidget);
  });

  testWidgets('rinomina dal dettaglio; un titolo non valido non si può confermare', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Vecchio titolo', itemIds: ['a']);
    await pumpLooks(tester, wardrobe, looks);

    await tester.tap(find.text('Vecchio titolo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Rinomina il look'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Vecchio titolo'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Salva')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Titolo nuovo');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
    await tester.pumpAndSettle();

    expect(looks.all.single.title, 'Titolo nuovo');
    expect(find.text('Titolo nuovo'), findsOneWidget);
    expect(find.text('Vecchio titolo'), findsNothing);
  });

  testWidgets('preferito: il pulsante si aggiorna e il look va in cima all\'elenco', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Primo', itemIds: ['a']);
    await looks.createLook(title: 'Secondo', itemIds: ['b']);
    await pumpLooks(tester, wardrobe, looks);

    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(top('Secondo'), lessThan(top('Primo')));

    await tester.tap(find.text('Primo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Aggiungi ai preferiti'));
    await tester.pumpAndSettle();
    expect(looks.all.firstWhere((l) => l.title == 'Primo').favourite, isTrue);
    expect(find.byTooltip('Togli dai preferiti'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(top('Primo'), lessThan(top('Secondo')));

    await tester.tap(find.text('Primo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Togli dai preferiti'));
    await tester.pumpAndSettle();
    expect(looks.all.firstWhere((l) => l.title == 'Primo').favourite, isFalse);
  });

  testWidgets('cancellazione: serve la conferma, i capi restano nell\'armadio', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Da togliere', itemIds: ['a', 'b']);
    await pumpLooks(tester, wardrobe, looks);

    await tester.tap(find.text('Da togliere'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Elimina il look'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminare il look?'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(looks.all, hasLength(1));

    await tester.tap(find.byTooltip('Elimina il look'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Elimina')));
    await tester.pumpAndSettle();

    expect(looks.all, isEmpty);
    expect(wardrobe.items.keys, containsAll(['a', 'b', 'c']));
    expect(find.text('Non hai ancora look'), findsOneWidget);
  });

  testWidgets('un capo eliminato dall\'armadio resta nel look come «Capo eliminato: nome»', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Con un capo in meno', itemIds: ['a', 'b']);
    wardrobe.items.remove('a');
    await pumpLooks(tester, wardrobe, looks);

    await tester.tap(find.text('Con un capo in meno'));
    await tester.pumpAndSettle();

    expect(find.text('Capo eliminato: Maglia A'), findsOneWidget);
    expect(find.text('Jeans B'), findsOneWidget);
    expect(find.textContaining('quelli eliminati escono dal look'), findsOneWidget);
  });

  testWidgets('look che non si leggono: messaggio chiaro', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe)..failing = true;
    await pumpLooks(tester, wardrobe, looks);
    expect(find.text('Impossibile leggere i look.'), findsOneWidget);
  });

  testWidgets('nell\'app la scheda Look è quella dei look, non più «In arrivo»', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Look salvato', itemIds: ['a']);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices(looks: looks)));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Look')));
    await tester.pumpAndSettle();
    expect(find.text('Look salvato'), findsOneWidget);
    expect(find.text('In arrivo nella prossima versione dell\'app.'), findsNothing);
  });
}
