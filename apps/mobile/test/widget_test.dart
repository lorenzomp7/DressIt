import 'package:dressit/app.dart';
import 'package:dressit/app_info.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

MemoryWardrobe twoItems() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);

/// La scheda del capo è una ListView: i widget sotto la foto (45 % dello schermo) si costruiscono solo
/// quando arrivano in vista, quindi prima di cercarli si scorre la lista della scheda. La lista si
/// cerca dalla ListView (l'armadio sotto è fuori scena), non da un suo figlio, che scorrendo sparisce.
Future<void> scrollTo(WidgetTester tester, Finder target) async {
  final scheda = find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
  await tester.scrollUntilVisible(target, 200, scrollable: scheda);
}

void main() {
  testWidgets('l\'app parte sull\'armadio, senza accesso: filtro per categoria e scheda del capo', (tester) async {
    await tester.pumpWidget(DressItApp(wardrobe: twoItems(), services: fakeServices()));
    await tester.pumpAndSettle();

    expect(find.text('Continua come ospite'), findsNothing);
    expect(find.byTooltip('Esci'), findsNothing);
    expect(find.text('Il tuo armadio'), findsOneWidget);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsOneWidget);

    await tester.tap(find.text('Scarpe'));
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsNothing);
    expect(find.text('Sneaker'), findsOneWidget);

    await tester.tap(find.text('Tutti (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Salva modifiche'));
    expect(find.text('Salva modifiche'), findsOneWidget);
    // La sezione «Non abbinare con…» non c'è più: le regole tornano in locale in un passo successivo.
    expect(find.text('Non abbinare con…'), findsNothing);
  });

  testWidgets('le schede Look e Stylist non sono più «In arrivo»: Look ha l\'invito, Stylist meteo e proposta',
      (tester) async {
    await tester.pumpWidget(DressItApp(wardrobe: twoItems(), services: fakeServices()));
    await tester.pumpAndSettle();
    final bar = find.byType(NavigationBar);

    await tester.tap(find.descendant(of: bar, matching: find.text('Look')));
    await tester.pumpAndSettle();
    expect(find.text('In arrivo nella prossima versione dell\'app.'), findsNothing);
    expect(find.text('Non hai ancora look'), findsOneWidget);

    await tester.tap(find.descendant(of: bar, matching: find.text('Stylist')));
    await tester.pumpAndSettle();
    expect(find.text('In arrivo nella prossima versione dell\'app.'), findsNothing);
    expect(find.text('Meteo'), findsOneWidget);
    expect(find.text('Usa la mia posizione'), findsOneWidget);
    expect(find.text('La proposta di oggi'), findsOneWidget);
  });

  testWidgets('l\'icona Informazioni apre la schermata con la versione e si torna all\'armadio', (tester) async {
    await tester.pumpWidget(DressItApp(wardrobe: twoItems(), services: fakeServices()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Informazioni'));
    await tester.pumpAndSettle();
    expect(find.text('Informazioni'), findsOneWidget);
    expect(find.text('Versione $appVersion'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Il tuo armadio'), findsOneWidget);
  });

  testWidgets('armadio vuoto: invito ad aggiungere il primo capo', (tester) async {
    await tester.pumpWidget(DressItApp(wardrobe: MemoryWardrobe(), services: fakeServices()));
    await tester.pumpAndSettle();
    expect(find.text('Il tuo armadio è vuoto'), findsOneWidget);
    expect(find.text('Aggiungi il primo capo'), findsOneWidget);
    expect(find.text('Stai usando DressIt come ospite'), findsNothing);
  });

  testWidgets('se l\'armadio non si legge: messaggio generico', (tester) async {
    await tester.pumpWidget(DressItApp(wardrobe: twoItems()..failList = true, services: fakeServices()));
    await tester.pumpAndSettle();
    expect(find.text('Impossibile leggere l\'armadio.'), findsOneWidget);
  });

  testWidgets('«Salva modifiche» scrive il capo nel repository', (tester) async {
    final wardrobe = twoItems();
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Maglione blu'), 'Maglione rosso');
    await tester.pump();
    await scrollTo(tester, find.text('Salva modifiche'));
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();

    expect(wardrobe.items['1']!.name, 'Maglione rosso');
    expect(wardrobe.saveCalls, 1);
    expect(find.text('Salvato ✓'), findsOneWidget);
  });

  testWidgets('«Salva modifiche» che fallisce mostra l\'errore', (tester) async {
    final wardrobe = twoItems()..failSave = true;
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Salva modifiche'));
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Salvataggio non riuscito. Riprova.'));
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
  });

  testWidgets('«Elimina» toglie il capo e riporta all\'armadio vuoto', (tester) async {
    final wardrobe = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminare il capo?'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Elimina')));
    await tester.pumpAndSettle();

    expect(wardrobe.deleted, ['1']);
    expect(wardrobe.items, isEmpty);
    expect(find.text('Il tuo armadio è vuoto'), findsOneWidget);
  });

  testWidgets('un capo che non c\'è: «Capo non trovato.»', (tester) async {
    await tester.pumpWidget(WardrobeScope.scope(
      MemoryWardrobe(),
      child: const MaterialApp(home: ItemScreen(itemId: 'manca')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Capo non trovato.'), findsOneWidget);
  });
}
