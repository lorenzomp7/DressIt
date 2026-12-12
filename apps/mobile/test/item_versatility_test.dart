// Scheda del capo: «Si abbina in N look» e gli abbinamenti migliori.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';

const _count = ValueKey('abbinamenti-capo');
const _best = ValueKey('abbinamenti-migliori');

Widget _screen(MemoryWardrobe w, String id) => WardrobeScope.scope(
      w,
      child: MaterialApp(home: ItemScreen(itemId: id)),
    );

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Item _i(String id, String category, String name, {String? status}) =>
    Item.fromJson(itemJson(id, category: category, name: name, status: status));

// 3 sopra, 2 sotto, 4 scarpe, 1 abito (il primo aggiunto è l'ultimo della lista).
MemoryWardrobe _wardrobe({String? topStatus}) => MemoryWardrobe([
      _i('t1', 'top', 'Sopra 1', status: topStatus),
      _i('t2', 'top', 'Sopra 2'),
      _i('t3', 'top', 'Sopra 3'),
      _i('b1', 'bottom', 'Sotto 1'),
      _i('b2', 'bottom', 'Sotto 2'),
      for (var n = 1; n <= 4; n++) _i('s$n', 'shoes', 'Scarpe $n'),
      _i('d1', 'dress', 'Abito 1'),
      _i('a1', 'accessory', 'Cintura'),
    ]);

void main() {
  testWidgets('sopra: «Si abbina in 8 look» e 3 righe di abbinamenti', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(_wardrobe(), 't1'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(_count)).data, 'Si abbina in 8 look');
    final lines = tester.widgetList<Text>(find.descendant(of: find.byKey(_best), matching: find.byType(Text)));
    expect([for (final t in lines) t.data], [
      'con Sotto 2 e Scarpe 4',
      'con Sotto 2 e Scarpe 3',
      'con Sotto 2 e Scarpe 2',
    ]);
  });

  testWidgets('accessibilità: il conteggio è un solo nodo', (tester) async {
    _tall(tester);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_screen(_wardrobe(), 't1'));
    await tester.pumpAndSettle();
    // Un solo nodo per tutta la sezione: il conteggio e poi le righe «con …», lette di seguito.
    expect(tester.getSemantics(find.byKey(_count)).label,
        'Si abbina in 8 look\ncon Sotto 2 e Scarpe 4\ncon Sotto 2 e Scarpe 3\ncon Sotto 2 e Scarpe 2');
    handle.dispose();
  });

  testWidgets('capo in lavanderia: messaggio dedicato, niente righe', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(_wardrobe(topStatus: 'lavanderia'), 't1'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(_count)).data, 'Non disponibile: non conta negli abbinamenti');
    expect(find.byKey(_best), findsNothing);
  });

  testWidgets('accessorio: nessuna sezione', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(_wardrobe(), 'a1'));
    await tester.pumpAndSettle();
    expect(find.byKey(_count), findsNothing);
    expect(find.byKey(_best), findsNothing);
  });

  testWidgets('0 combinazioni: «Si abbina in 0 look»', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(MemoryWardrobe([_i('t1', 'top', 'Sopra 1')]), 't1'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(_count)).data, 'Si abbina in 0 look');
    expect(find.byKey(_best), findsNothing);
  });

  testWidgets('dopo il salvataggio «In lavanderia» il testo si aggiorna', (tester) async {
    _tall(tester);
    final w = _wardrobe();
    await tester.pumpWidget(_screen(w, 't1'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(_count)).data, 'Si abbina in 8 look');
    await tester.tap(find.text('Disponibile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In lavanderia').last);
    await tester.pumpAndSettle();
    // Finché non si salva il conteggio è quello dei dati salvati.
    expect(tester.widget<Text>(find.byKey(_count)).data, 'Si abbina in 8 look');
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['t1']!.status, 'lavanderia');
    expect(tester.widget<Text>(find.byKey(_count)).data, 'Non disponibile: non conta negli abbinamenti');
  });

  testWidgets('lettura della lista fallita: la scheda si apre senza la sezione', (tester) async {
    _tall(tester);
    final w = _wardrobe()..failList = true;
    await tester.pumpWidget(_screen(w, 't1'));
    await tester.pumpAndSettle();
    expect(find.text('Salva modifiche'), findsOneWidget);
    expect(find.byKey(_count), findsNothing);
    expect(find.byKey(_best), findsNothing);
  });
}
