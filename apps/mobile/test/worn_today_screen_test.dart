import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);

MemoryWardrobe wardrobe() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
      Item.fromJson({...itemJson('3', name: 'Felpa vecchia'), 'status': 'archiviato'}),
    ]);

/// La schermata si apre da una pagina sotto, come dall'armadio: «Salva» la chiude (pop) e lo SnackBar resta.
Widget screen(MemoryWardrobe w, {DateTime Function()? now}) => WardrobeScope.scope(
      w,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => WornTodayScreen(now: now ?? () => _clock))),
              child: const Text('Apri'),
            ),
          ),
        ),
      ),
    );

Future<void> open(WidgetTester tester, MemoryWardrobe w, {DateTime Function()? now}) async {
  await tester.pumpWidget(screen(w, now: now));
  await tester.tap(find.text('Apri'));
  await tester.pumpAndSettle();
}

Finder saveButton() => find.widgetWithText(FilledButton, 'Salva');

void main() {
  testWidgets('il pulsante in armadio c\'è solo se ci sono capi non archiviati', (tester) async {
    await tester.pumpWidget(DressItApp(wardrobe: MemoryWardrobe(), services: fakeServices()));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Oggi ho indossato'), findsNothing);

    final onlyArchived = MemoryWardrobe([
      Item.fromJson({...itemJson('3', name: 'Felpa vecchia'), 'status': 'archiviato'}),
    ]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(DressItApp(wardrobe: onlyArchived, services: fakeServices()));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Oggi ho indossato'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe(), services: fakeServices()));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Oggi ho indossato'), findsOneWidget);
  });

  testWidgets('titolo con la data, archiviati assenti, già segnati pre-spuntati, Salva disattivato', (tester) async {
    final w = wardrobe()..wear['2'] = {'2026-12-11', '2026-12-10'};
    w.wear['1'] = {'2026-12-10'};
    // Un capo archiviato segnato oggi non compare e non viene toccato.
    w.wear['3'] = {'2026-12-11'};
    await open(tester, w);

    expect(find.text('Oggi, 11/12'), findsOneWidget);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsOneWidget);
    expect(find.text('Felpa vecchia'), findsNothing);
    expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Maglione blu')).value, isFalse);
    expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Sneaker')).value, isTrue);
    expect(tester.widget<FilledButton>(saveButton()).onPressed, isNull);
  });

  testWidgets('Salva invia solo la differenza con il giorno dell\'orologio e mostra lo SnackBar', (tester) async {
    final w = wardrobe()..wear['2'] = {'2026-12-11'};
    await open(tester, w);

    await tester.tap(find.text('Maglione blu'));
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    expect(tester.widget<FilledButton>(saveButton()).onPressed, isNotNull);
    await tester.tap(saveButton());
    await tester.pumpAndSettle();

    expect(w.setWornOnCalls, hasLength(1));
    expect(w.setWornOnCalls.single.$1, '2026-12-11');
    expect(w.setWornOnCalls.single.$2, {'1'});
    expect(w.setWornOnCalls.single.$3, {'2'});
    expect(w.wear['1'], {'2026-12-11'});
    expect(w.wear['2'], isEmpty);
    expect(find.text('Segnato 1 capo per oggi'), findsOneWidget);
    expect(find.byType(WornTodayScreen), findsNothing);
  });

  testWidgets('con più capi segnati lo SnackBar dice quanti', (tester) async {
    final w = wardrobe();
    await open(tester, w);
    await tester.tap(find.text('Maglione blu'));
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    await tester.tap(saveButton());
    await tester.pumpAndSettle();
    expect(find.text('Segnati 2 capi per oggi'), findsOneWidget);
  });

  testWidgets('spuntare e togliere la spunta riporta Salva disattivato', (tester) async {
    await open(tester, wardrobe());
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    expect(tester.widget<FilledButton>(saveButton()).onPressed, isNotNull);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    expect(tester.widget<FilledButton>(saveButton()).onPressed, isNull);
  });

  testWidgets('il giorno resta quello dell\'apertura anche se l\'orologio avanza', (tester) async {
    var current = DateTime(2026, 12, 11, 23, 59);
    final w = wardrobe();
    await open(tester, w, now: () => current);
    current = DateTime(2026, 12, 12, 0, 1);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    await tester.tap(saveButton());
    await tester.pumpAndSettle();
    expect(w.setWornOnCalls.single.$1, '2026-12-11');
  });

  testWidgets('errore nel salvataggio: messaggio e selezione mantenuta', (tester) async {
    final w = wardrobe();
    await open(tester, w);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    w.failWear = true;
    await tester.tap(saveButton());
    await tester.pumpAndSettle();

    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(find.byType(WornTodayScreen), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Sneaker')).value, isTrue);
    expect(tester.widget<FilledButton>(saveButton()).onPressed, isNotNull);

    w.failWear = false;
    await tester.tap(saveButton());
    await tester.pumpAndSettle();
    expect(w.wear['2'], {'2026-12-11'});
  });

  testWidgets('errore nella lettura: messaggio apposta, Salva disattivato e «Riprova» ricarica', (tester) async {
    final w = wardrobe()..failWear = true;
    await open(tester, w);
    expect(find.text('Non riesco a leggere l\'armadio.'), findsOneWidget);
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsNothing);
    expect(tester.widget<FilledButton>(saveButton()).onPressed, isNull);

    // Riprova ancora con l'errore: il messaggio torna.
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(find.text('Non riesco a leggere l\'armadio.'), findsOneWidget);

    w.failWear = false;
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(find.text('Non riesco a leggere l\'armadio.'), findsNothing);
    expect(find.text('Riprova'), findsNothing);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsOneWidget);
  });

  testWidgets('errore nella lettura dei capi (listItems): stesso messaggio e «Riprova»', (tester) async {
    final w = wardrobe()..failList = true;
    await open(tester, w);
    expect(find.text('Non riesco a leggere l\'armadio.'), findsOneWidget);
    w.failList = false;
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(find.text('Sneaker'), findsOneWidget);
  });

  testWidgets('togliere l\'unica spunta: SnackBar «aggiornate» e storico vuoto', (tester) async {
    final w = wardrobe()..wear['2'] = {'2026-12-11'};
    await open(tester, w);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    await tester.tap(saveButton());
    await tester.pumpAndSettle();
    expect(find.text('Segnature di oggi aggiornate'), findsOneWidget);
    expect(find.textContaining('Segnat'), findsOneWidget);
    expect(w.wear['2'], isEmpty);
    expect(find.byType(WornTodayScreen), findsNothing);
  });

  testWidgets('toglierne una su due non dice «Segnato 1 capo»', (tester) async {
    final w = wardrobe()..wear['1'] = {'2026-12-11'};
    w.wear['2'] = {'2026-12-11'};
    await open(tester, w);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    await tester.tap(saveButton());
    await tester.pumpAndSettle();
    expect(find.text('Segnato 1 capo per oggi'), findsNothing);
    expect(find.text('Segnature di oggi aggiornate'), findsOneWidget);
    expect(w.wear['1'], {'2026-12-11'});
    expect(w.wear['2'], isEmpty);
  });

  testWidgets('aggiungere e togliere insieme: lo SnackBar conta solo i capi aggiunti', (tester) async {
    final w = wardrobe()..wear['2'] = {'2026-12-11'};
    await open(tester, w);
    await tester.tap(find.text('Maglione blu'));
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    await tester.tap(saveButton());
    await tester.pumpAndSettle();
    expect(find.text('Segnato 1 capo per oggi'), findsOneWidget);
  });

  testWidgets('schermo stretto (320 px) con nomi lunghi: nessun overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final w = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Un cappotto di lana con un nome molto molto lungo da non stare in una riga')),
    ]);
    await open(tester, w);
    expect(find.textContaining('Un cappotto'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
