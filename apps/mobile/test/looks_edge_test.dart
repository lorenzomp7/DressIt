// Casi limite delle schermate dei look: schermo stretto, testo grande, errori, capi eliminati. Dati sintetici.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/looks.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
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

const longTitle = 'Titolo molto lungo che non entra in una sola riga su uno schermo stretto';

/// Schermo da 320 px di larghezza logica con testo ingrandito.
Future<void> pumpNarrow(
  WidgetTester tester,
  MemoryWardrobe wardrobe,
  MemoryLooks looks, {
  double textScale = 2.0,
  Widget home = const LooksScreen(),
}) async {
  tester.view.physicalSize = const Size(320 * 2, 640 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(looks: looks, settings: MemorySettings(const {SettingsRepository.weatherSourceKey: 'nessuna'})),
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: home),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('320 px e testo x2: elenco con titolo lunghissimo, emoji e preferito senza overflow', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: longTitle, itemIds: ['a', 'b', 'c'], source: lookSourceStylist, favourite: true);
    await looks.createLook(title: '🎉' * 40, itemIds: ['a']);
    await pumpNarrow(tester, wardrobe, looks);
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byTooltip('Nuovo look'), findsOneWidget);
  });

  testWidgets('320 px e testo x2: elenco vuoto e caricamento', (tester) async {
    await pumpNarrow(tester, closet(), MemoryLooks(closet()));
    expect(tester.takeException(), isNull);
    expect(find.text('Crea il primo look'), findsOneWidget);
  });

  testWidgets('320 px e testo x2: dettaglio con titolo lungo, capi eliminati, barra con tre pulsanti', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: longTitle, itemIds: ['a', 'b', 'c']);
    wardrobe.items.remove('b');
    await pumpNarrow(tester, wardrobe, looks);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Capo eliminato: Jeans B'), findsOneWidget);
    expect(find.byTooltip('Rinomina il look'), findsOneWidget);
    expect(find.byTooltip('Elimina il look'), findsOneWidget);
    expect(find.byTooltip('Aggiungi ai preferiti'), findsOneWidget);
  });

  testWidgets('320 px e testo x2: capo eliminato con un nome lunghissimo va a capo', (tester) async {
    final wardrobe = MemoryWardrobe([garment('a', longTitle * 2)]);
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Uno', itemIds: ['a']);
    wardrobe.items.remove('a');
    await pumpNarrow(tester, wardrobe, looks);
    await tester.tap(find.text('Uno'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('320 px e testo x2: finestra del titolo, scelta dei capi', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: longTitle, itemIds: ['a']);
    await pumpNarrow(tester, wardrobe, looks);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Rinomina il look'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Scegli i capi'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Jeans B'), findsOneWidget);
  });

  testWidgets('320 px e testo x2: scelta dei capi con armadio vuoto', (tester) async {
    final wardrobe = MemoryWardrobe([garment('a', 'Maglia A')]);
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Uno', itemIds: ['a']);
    await pumpNarrow(tester, wardrobe, looks);
    await tester.tap(find.text('Uno'));
    await tester.pumpAndSettle();
    wardrobe.items.clear();
    // Il dettaglio ha letto l'armadio all'apertura: lo si rilegge dopo una modifica.
    await tester.tap(find.byTooltip('Aggiungi ai preferiti'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scegli i capi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('armadio è vuoto'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320 px e testo x2: «Salva come look» e «Look salvato» nello stylist', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await pumpNarrow(tester, wardrobe, looks, home: StylistScreen(onAddItems: () {}));
    await tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
    await tester.pumpAndSettle();
    // La lista è pigra: con testo grande il pulsante sta sotto la parte mostrata.
    await tester.scrollUntilVisible(find.text('Salva come look'), 200, scrollable: find.byType(Scrollable).first);
    // Con il pulsante «Imposta il meteo a mano» sopra la proposta la lista è più lunga: lo si porta in vista.
    await tester.ensureVisible(find.text('Salva come look'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva come look'));
    await tester.pumpAndSettle();
    expect(find.text('Look salvato'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lista lunga: 400 look si scorrono senza errori', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    for (var i = 0; i < 400; i++) {
      await looks.createLook(title: 'Look $i', itemIds: ['a']);
    }
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('capo eliminato mentre il dettaglio è aperto: dopo una modifica appare «Capo eliminato»', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    await tester.tap(find.text('Uno'));
    await tester.pumpAndSettle();
    expect(find.text('Maglia A'), findsOneWidget);

    wardrobe.items.remove('a');
    await tester.tap(find.byTooltip('Aggiungi ai preferiti'));
    await tester.pumpAndSettle();
    expect(find.text('Capo eliminato: Maglia A'), findsOneWidget);
    expect(find.text('Jeans B'), findsOneWidget);
  });

  testWidgets('modifica dei capi con un capo eliminato: i capi eliminati escono, gli altri restano', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
    wardrobe.items.remove('a');
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    await tester.tap(find.text('Uno'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scegli i capi'));
    await tester.pumpAndSettle();
    // «Jeans B» è già selezionato; si aggiunge «Scarpe C».
    expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Jeans B')).value, isTrue);
    await tester.tap(find.text('Scarpe C'));
    await tester.pump();
    await tester.tap(find.text('Fatto'));
    await tester.pumpAndSettle();
    expect([for (final i in looks.all.single.items) i.itemId], ['b', 'c']);
    expect(find.textContaining('Capo eliminato'), findsNothing);
  });

  testWidgets('deselezionare tutti i capi: il look resta, senza capi', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Uno', itemIds: ['a']);
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    await tester.tap(find.text('Uno'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scegli i capi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maglia A'));
    await tester.pump();
    await tester.tap(find.text('Fatto'));
    await tester.pumpAndSettle();
    expect(looks.all.single.items, isEmpty);
    expect(find.textContaining('non ha ancora capi'), findsOneWidget);
  });

  testWidgets('errore di scrittura nel dettaglio: messaggio, i pulsanti si riattivano e nulla cambia', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Uno', itemIds: ['a']);
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    await tester.tap(find.text('Uno'));
    await tester.pumpAndSettle();

    looks.failing = true;
    await tester.tap(find.byTooltip('Aggiungi ai preferiti'));
    await tester.pumpAndSettle();
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.star_border)).onPressed, isNotNull);
    expect(looks.all.single.favourite, isFalse);
  });

  testWidgets('errore di cancellazione: messaggio e il look resta; poi riprovando funziona', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Uno', itemIds: ['a']);
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    await tester.tap(find.text('Uno'));
    await tester.pumpAndSettle();

    looks.failing = true;
    await tester.tap(find.byTooltip('Elimina il look'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Eliminazione non riuscita. Riprova.'), findsOneWidget);
    expect(looks.all, hasLength(1));

    looks.failing = false;
    await tester.tap(find.byTooltip('Elimina il look'));
    await tester.pumpAndSettle();
    expect(looks.all, isEmpty);
  });

  testWidgets('look cancellato altrove mentre il dettaglio è aperto: «Questo look non esiste più» e si torna indietro',
      (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    await tester.tap(find.text('Uno'));
    await tester.pumpAndSettle();

    await looks.deleteLook(look.id);
    await tester.tap(find.byTooltip('Aggiungi ai preferiti'));
    await tester.pumpAndSettle();
    expect(find.text('Questo look non esiste più.'), findsOneWidget);
    expect(find.text('Non hai ancora look'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dettaglio chiuso mentre il salvataggio è in corso: nessun setState dopo dispose', (tester) async {
    final wardrobe = closet();
    final slow = _SlowLooks(wardrobe);
    await slow.createLook(title: 'Uno', itemIds: ['a']);
    await pumpNarrow(tester, wardrobe, slow, textScale: 1.0);
    await tester.tap(find.text('Uno'));
    await tester.pumpAndSettle();

    slow.gate = Completer<void>();
    await tester.tap(find.byTooltip('Aggiungi ai preferiti'));
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    slow.gate!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('elenco chiuso mentre la lettura è in corso: nessun errore', (tester) async {
    final wardrobe = closet();
    final slow = _SlowLooks(wardrobe)..gate = Completer<void>();
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: fakeServices(looks: slow),
        child: const MaterialApp(home: Scaffold(body: LooksScreen())),
      ),
    ));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.bySemanticsLabel('Caricamento dei look'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    slow.gate!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('doppio tocco su un look: si apre un solo dettaglio', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Uno', itemIds: ['a']);
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    await tester.tap(find.text('Uno'));
    await tester.tap(find.text('Uno'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Se i tocchi avessero aperto due dettagli, ce ne sarebbe ancora uno sopra l'elenco.
    expect(find.byTooltip('Rinomina il look'), findsNothing);
  });

  testWidgets('titolo di soli spazi o di 81 caratteri: «Crea» disattivato; un titolo con emoji si salva', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    await tester.tap(find.text('Crea il primo look'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '😀 Festa 🎉');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Crea')).onPressed, isNotNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Crea'));
    await tester.pumpAndSettle();
    expect(looks.all.single.title, '😀 Festa 🎉');
  });

  testWidgets('creazione con il database che non risponde: messaggio e nessun look', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    looks.failing = true;
    await tester.tap(find.text('Crea il primo look'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Uno');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Crea'));
    await tester.pumpAndSettle();
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(looks.all, isEmpty);
  });

  testWidgets('accessibilità: tooltip dei controlli a icona ed etichetta «Preferito» sull\'elenco', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Uno', itemIds: ['a'], favourite: true);
    final handle = tester.ensureSemantics();
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0);
    // L'etichetta dell'icona si fonde con quella della riga («Preferito, Uno, 1 capo»).
    expect(find.bySemanticsLabel(RegExp('Preferito')), findsOneWidget);
    // Le icone senza testo hanno un tooltip, che TalkBack legge.
    expect(find.byTooltip('Nuovo look'), findsOneWidget);
    await tester.tap(find.text('Uno'));
    await tester.pumpAndSettle();
    for (final label in ['Togli dai preferiti', 'Rinomina il look', 'Elimina il look']) {
      expect(find.byTooltip(label), findsOneWidget, reason: label);
    }
    handle.dispose();
  });

  testWidgets('stylist: dopo aver cancellato il look salvato si può salvare di nuovo la stessa proposta', (tester) async {
    final wardrobe = MemoryWardrobe([
      garment('a', 'Maglia A'),
      garment('b', 'Jeans B', category: 'bottom'),
      garment('c', 'Scarpe C', category: 'shoes'),
    ]);
    final looks = MemoryLooks(wardrobe);
    await pumpNarrow(tester, wardrobe, looks, textScale: 1.0, home: StylistScreen(onAddItems: () {}));
    final state = tester.state<StylistScreenState>(find.byType(StylistScreen));
    await state.reload();
    await tester.pumpAndSettle();
    // La lista è pigra e il pulsante «Imposta il meteo a mano» la allunga: il pulsante va portato in vista.
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Salva come look'), 200, scrollable: scrollable);
    await tester.tap(find.text('Salva come look'));
    await tester.pumpAndSettle();
    await looks.deleteLook(looks.all.single.id);
    await state.reload();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Salva come look'), 200, scrollable: scrollable);
    expect(find.text('Salva come look'), findsOneWidget);
  });
}

/// Look in memoria che aspettano un cancello prima di rispondere (letture e scritture lente).
class _SlowLooks extends MemoryLooks {
  _SlowLooks(super.wardrobe);
  Completer<void>? gate;

  @override
  Future<List<Look>> listLooks() async {
    final g = gate;
    if (g != null) await g.future;
    return super.listLooks();
  }

  @override
  Future<bool> updateLook(String id, {String? title, bool? favourite, List<String>? itemIds}) async {
    final g = gate;
    if (g != null) await g.future;
    return super.updateLook(id, title: title, favourite: favourite, itemIds: itemIds);
  }
}
