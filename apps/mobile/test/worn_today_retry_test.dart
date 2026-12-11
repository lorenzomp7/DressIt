// Regressioni delle correzioni a «Oggi ho indossato»: indietro dopo un errore di salvataggio,
// «Riprova» che azzera lo stato, indice della lista con l'intestazione, nessun messaggio se non cambia nulla.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);

Widget _app(MemoryWardrobe w) => WardrobeScope.scope(
      w,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => WornTodayScreen(now: () => _clock))),
              child: const Text('Apri'),
            ),
          ),
        ),
      ),
    );

Future<void> _open(WidgetTester tester, MemoryWardrobe w) async {
  await tester.pumpWidget(_app(w));
  await tester.tap(find.text('Apri'));
  await tester.pumpAndSettle();
}

Finder _save() => find.widgetWithText(FilledButton, 'Salva');

MemoryWardrobe _two() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);

void main() {
  testWidgets('dopo un errore di salvataggio il tasto indietro torna possibile', (tester) async {
    final w = _two();
    await _open(tester, w);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    w.failWear = true;
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(WornTodayScreen), findsNothing);
    expect(find.text('Apri'), findsOneWidget);
    expect(w.wear['2'], isNull);
  });

  testWidgets('dopo un errore di salvataggio le spunte tornano modificabili e l\'errore sparisce al nuovo Salva',
      (tester) async {
    final w = _two();
    await _open(tester, w);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    w.failWear = true;
    await tester.tap(_save());
    await tester.pumpAndSettle();

    // Si può ancora cambiare idea.
    await tester.tap(find.text('Maglione blu'));
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Maglione blu')).value, isTrue);

    w.failWear = false;
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(w.wear['1'], {'2026-12-11'});
    expect(w.wear['2'], {'2026-12-11'});
    expect(find.text('Segnati 2 capi per oggi'), findsOneWidget);
  });

  testWidgets('errore di lettura: indietro funziona e non resta nessuno spinner', (tester) async {
    final w = _two()..failList = true;
    await _open(tester, w);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(WornTodayScreen), findsNothing);
  });

  testWidgets('«Riprova» mostra subito lo spinner (errore azzerato) e poi la lista', (tester) async {
    final w = _two()..failList = true;
    await _open(tester, w);
    expect(find.text('Riprova'), findsOneWidget);
    w.failList = false;
    await tester.tap(find.text('Riprova'));
    await tester.pump();
    expect(find.text('Non riesco a leggere l\'armadio.'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Spunta i capi che hai indossato oggi.'), findsOneWidget);
  });

  testWidgets('dopo Riprova le spunte già segnate sono pre-spuntate e Salva scrive solo la differenza', (tester) async {
    final w = _two()
      ..failWear = true
      ..wear['2'] = {'2026-12-11'};
    await _open(tester, w);
    w.failWear = false;
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Sneaker')).value, isTrue);
    expect(tester.widget<FilledButton>(_save()).onPressed, isNull);

    await tester.tap(find.text('Maglione blu'));
    await tester.pump();
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(w.setWornOnCalls.single.$2, {'1'});
    expect(w.setWornOnCalls.single.$3, isEmpty);
  });

  testWidgets('indice con l\'intestazione: ogni riga tocca il capo giusto (primo, ultimo, in mezzo)', (tester) async {
    final w = MemoryWardrobe([
      for (var i = 1; i <= 5; i++) Item.fromJson(itemJson('$i', name: 'Capo $i')),
    ]);
    await _open(tester, w);
    expect(find.byType(CheckboxListTile), findsNWidgets(5));
    await tester.tap(find.text('Capo 1'));
    await tester.tap(find.text('Capo 3'));
    await tester.tap(find.text('Capo 5'));
    await tester.pump();
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(w.setWornOnCalls.single.$2, {'1', '3', '5'});
  });

  testWidgets('capi tutti archiviati: solo l\'intestazione, Salva disattivato, nessun crash', (tester) async {
    final w = MemoryWardrobe([
      Item.fromJson({...itemJson('1', name: 'Felpa'), 'status': 'archiviato'}),
    ]);
    await _open(tester, w);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('Spunta i capi che hai indossato oggi.'), findsOneWidget);
    expect(tester.widget<FilledButton>(_save()).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('se il capo spuntato è stato eliminato (0 aggiunti, 0 tolti) nessun SnackBar e la schermata si chiude',
      (tester) async {
    final w = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    await _open(tester, w);
    await tester.tap(find.text('Maglione blu'));
    await tester.pump();
    await w.deleteItem('1');
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(find.byType(WornTodayScreen), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('capo già segnato e rimosso da un altro punto prima di Salva: nessun SnackBar fuorviante', (tester) async {
    final w = _two()..wear['2'] = {'2026-12-11'};
    await _open(tester, w);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    w.wear['2']!.clear();
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });
}
