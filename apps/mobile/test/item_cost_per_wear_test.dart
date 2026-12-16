// Scheda del capo: prezzo, valuta, data d'acquisto e riga «Costo per utilizzo».
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);
const _cost = ValueKey('costo-per-utilizzo');

Widget _screen(MemoryWardrobe w) => WardrobeScope.scope(
      w,
      child: MaterialApp(home: ItemScreen(itemId: '1', now: () => _clock)),
    );

MemoryWardrobe _wardrobe({int? price}) =>
    MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu', priceCents: price))]);

Map<String, Set<String>> _days(int n) => {
      '1': {for (var i = 1; i <= n; i++) '2026-12-0$i'},
    };

Finder _field(String hint) => find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == hint);

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('6000 centesimi e 4 giorni: la riga mostra 15,00 €', (tester) async {
    _tall(tester);
    final w = _wardrobe(price: 6000)..wear.addAll(_days(4));
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(_cost)).data, 'Costo per utilizzo: 15,00 €');
  });

  testWidgets('0 giorni o senza prezzo: niente riga', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(_wardrobe(price: 6000)));
    await tester.pumpAndSettle();
    expect(find.byKey(_cost), findsNothing);
    await tester.pumpWidget(const SizedBox());

    final w = _wardrobe()..wear.addAll(_days(3));
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(find.byKey(_cost), findsNothing);
    expect(find.textContaining('Costo per utilizzo'), findsNothing);
  });

  testWidgets('scrivere 60 e salvare: priceCents 6000, valuta EUR', (tester) async {
    _tall(tester);
    final w = _wardrobe();
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.enterText(_field('es. 59,90'), '60');
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.saveCalls, 1);
    expect(w.items['1']!.priceCents, 6000);
    expect(w.items['1']!.currency, 'EUR');
    expect(tester.widget<TextField>(_field('es. 59,90')).controller!.text, '60');
  });

  testWidgets('prezzo con virgola e data valida si salvano', (tester) async {
    _tall(tester);
    final w = _wardrobe();
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.enterText(_field('es. 59,90'), '59,9');
    await tester.enterText(_field('gg/mm/aaaa'), '1/3/2025');
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.priceCents, 5990);
    expect(w.items['1']!.purchasedOn, '2025-03-01');
    expect(tester.widget<TextField>(_field('gg/mm/aaaa')).controller!.text, '01/03/2025');
  });

  testWidgets('prezzo «abc»: errore e nessun salvataggio', (tester) async {
    _tall(tester);
    final w = _wardrobe();
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.enterText(_field('es. 59,90'), 'abc');
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(find.text('Prezzo non valido'), findsOneWidget);
    expect(w.saveCalls, 0);
  });

  testWidgets('data nel futuro (31/12/2099): rifiutata', (tester) async {
    _tall(tester);
    final w = _wardrobe();
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.enterText(_field('gg/mm/aaaa'), '31/12/2099');
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(find.text('Data non valida'), findsOneWidget);
    expect(w.saveCalls, 0);
  });

  testWidgets('svuotare il prezzo lo cancella', (tester) async {
    _tall(tester);
    final w = _wardrobe(price: 6000);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_field('es. 59,90')).controller!.text, '60');
    await tester.enterText(_field('es. 59,90'), '');
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.saveCalls, 1);
    expect(w.items['1']!.priceCents, isNull);
  });

  testWidgets('salvare senza toccare il prezzo lo conserva; la valuta scelta si salva', (tester) async {
    _tall(tester);
    final w = _wardrobe(price: 5990);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_field('es. 59,90')).controller!.text, '59,90');
    await tester.tap(find.text('EUR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.priceCents, 5990);
    expect(w.items['1']!.currency, 'USD');
  });

  testWidgets('320 px con testo 1,5x: nessun overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final w = _wardrobe(price: 6000)..wear.addAll(_days(4));
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    // La riga «Date in cui l'hai indossato» spinge il costo più in basso: la lista lo costruisce solo scorrendo.
    await tester.scrollUntilVisible(find.byKey(_cost), 200, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(_cost), findsOneWidget);
    await tester.scrollUntilVisible(_field('gg/mm/aaaa'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('accessibilità: la riga è un solo nodo con il testo intero', (tester) async {
    _tall(tester);
    final handle = tester.ensureSemantics();
    final w = _wardrobe(price: 6000)..wear.addAll(_days(4));
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(find.byKey(_cost)).label, 'Costo per utilizzo: 15,00 €');
    handle.dispose();
  });
}
