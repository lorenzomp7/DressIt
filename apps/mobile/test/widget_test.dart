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

  testWidgets('«Oggi ho indossato» dall\'armadio: spunta, Salva, si torna all\'armadio', (tester) async {
    final wardrobe = twoItems();
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Oggi ho indossato'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(CheckboxListTile), matching: find.text('Sneaker')));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
    await tester.pumpAndSettle();

    expect(wardrobe.setWornOnCalls, hasLength(1));
    expect(wardrobe.setWornOnCalls.single.$2, {'2'});
    expect(find.text('Segnato 1 capo per oggi'), findsOneWidget);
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
    // Nessun dialogo di conferma: il capo è già tolto e c'è la SnackBar «Annulla».
    expect(find.byType(AlertDialog), findsNothing);

    expect(wardrobe.deleted, ['1']);
    expect(wardrobe.items, isEmpty);
    expect(find.text('Il tuo armadio è vuoto'), findsOneWidget);
    expect(find.text('Capo eliminato'), findsOneWidget);
    expect(find.text('Annulla'), findsOneWidget);
    // Passati i 5 secondi l'eliminazione diventa definitiva.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Capo eliminato'), findsNothing);
    expect(wardrobe.purged, ['1']);
  });

  testWidgets('la scheda del capo cambia lo stato e «Salva modifiche» lo scrive nel repository', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final wardrobe = twoItems();
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();

    await scrollTo(tester, find.text('STATO'));
    expect(find.text('Disponibile'), findsOneWidget);
    // La riga «Colore principale» allunga la scheda: il menu dello stato va portato in vista.
    await tester.ensureVisible(find.text('Disponibile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disponibile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In lavanderia').last);
    await tester.pumpAndSettle();
    // Finché non si salva, il repository non cambia.
    expect(wardrobe.items['1']!.status, itemStatusDisponibile);

    await scrollTo(tester, find.text('Salva modifiche'));
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();

    expect(wardrobe.items['1']!.status, itemStatusLavanderia);
    expect(wardrobe.items['1']!.name, 'Maglione blu');
    expect(find.text('Salvato ✓'), findsOneWidget);

    // Tornando all'armadio la card porta l'etichetta.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('In lavanderia'), findsOneWidget);
  });

  testWidgets('armadio: etichetta su lavanderia e prestato, nessuna su disponibile; non sono filtrati', (tester) async {
    final wardrobe = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson({...itemJson('2', name: 'Giacca nera'), 'status': 'lavanderia'}),
      Item.fromJson({...itemJson('3', name: 'Gonna rossa'), 'status': 'prestato'}),
    ]);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();

    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Giacca nera'), findsOneWidget);
    expect(find.text('Gonna rossa'), findsOneWidget);
    expect(find.text('In lavanderia'), findsOneWidget);
    expect(find.text('Prestato'), findsOneWidget);
    expect(find.text('Disponibile'), findsNothing);
    expect(find.byKey(const ValueKey('stato-capo')), findsNWidgets(2));
    expect(find.text('Tutti (3)'), findsOneWidget);
    expect(find.textContaining('Archiviati'), findsNothing);
  });

  testWidgets('armadio: gli archiviati sono nascosti da «Tutti» e si vedono col chip «Archiviati (n)»', (tester) async {
    final wardrobe = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson({...itemJson('2', category: 'shoes', name: 'Sneaker vecchie'), 'status': 'archiviato'}),
      Item.fromJson({...itemJson('3', name: 'Felpa vecchia'), 'status': 'archiviato'}),
    ]);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();

    expect(find.text('Tutti (1)'), findsOneWidget);
    expect(find.text('Archiviati (2)'), findsOneWidget);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker vecchie'), findsNothing);
    expect(find.text('Felpa vecchia'), findsNothing);
    // Le categorie dei soli archiviati non compaiono tra i filtri.
    expect(find.text('Scarpe'), findsNothing);

    await tester.tap(find.text('Archiviati (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsNothing);
    expect(find.text('Sneaker vecchie'), findsOneWidget);
    expect(find.text('Felpa vecchia'), findsOneWidget);
    expect(find.text('Archiviato'), findsNWidgets(2));

    await tester.tap(find.text('Tutti (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker vecchie'), findsNothing);
  });

  testWidgets('un capo archiviato dalla scheda sparisce da «Tutti» e il chip compare', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final wardrobe = twoItems();
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Archiviati'), findsNothing);

    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('STATO'));
    await tester.ensureVisible(find.text('Disponibile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disponibile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archiviato').last);
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Salva modifiche'));
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Maglione blu'), findsNothing);
    expect(find.text('Tutti (1)'), findsOneWidget);
    expect(find.text('Archiviati (1)'), findsOneWidget);
  });

  testWidgets('schermo stretto (320 px): card con stato e scheda con il menu Stato senza overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final wardrobe = MemoryWardrobe([
      Item.fromJson({
        ...itemJson('1', name: 'Un cappotto di lana con un nome molto molto lungo'),
        'status': 'lavanderia',
      }),
    ]);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices()));
    await tester.pumpAndSettle();
    expect(find.text('In lavanderia'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.textContaining('Un cappotto'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('STATO'));
    expect(find.text('In lavanderia'), findsOneWidget);
    expect(tester.takeException(), isNull);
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
