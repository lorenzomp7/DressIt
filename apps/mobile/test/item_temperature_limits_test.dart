// Scheda del capo: temperatura minima e massima facoltative, salvate con «Salva modifiche».
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';

Widget _screen(MemoryWardrobe w) => WardrobeScope.scope(
      w,
      child: MaterialApp(home: ItemScreen(itemId: '1', now: () => DateTime(2026, 12, 11, 9, 30))),
    );

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Item _item({int? min, int? max, int? price}) =>
    Item.fromJson(itemJson('1', name: 'Giacca', category: 'outerwear', minTempC: min, maxTempC: max, priceCents: price));

String _text(WidgetTester tester, String key) => tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.text('Salva modifiche'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('i campi ci sono, sono vuoti di default e c\'è l\'aiuto', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(MemoryWardrobe([_item()])));
    await tester.pumpAndSettle();
    expect(_text(tester, 'temp-min'), '');
    expect(_text(tester, 'temp-max'), '');
    expect(find.text('TEMPERATURA MIN °C'), findsOneWidget);
    expect(find.text('TEMPERATURA MAX °C'), findsOneWidget);
    expect(find.textContaining('lo stylist usa questi gradi al posto del calore'), findsOneWidget);
    expect(find.textContaining('Non valgono per accessori e borse'), findsOneWidget);
  });

  testWidgets('scrivere 8 e 16 e salvare: il capo ha i limiti; salvare senza altro li conserva', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item(price: 5990)]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('temp-min')), '8');
    await tester.enterText(find.byKey(const ValueKey('temp-max')), '16');
    await tester.pump();
    // Non ancora salvato.
    expect(w.items['1']!.minTempC, isNull);
    await _save(tester);
    expect([w.items['1']!.minTempC, w.items['1']!.maxTempC], [8, 16]);
    expect(w.items['1']!.priceCents, 5990);
    expect(_text(tester, 'temp-min'), '8');

    // Un secondo salvataggio senza toccare i campi non li perde (dopo il salvataggio il pulsante dice «Salvato ✓»).
    await tester.tap(find.text('Salvato ✓'));
    await tester.pumpAndSettle();
    expect([w.items['1']!.minTempC, w.items['1']!.maxTempC], [8, 16]);
  });

  testWidgets('limiti già presenti: si vedono nei campi; svuotarli e salvare li azzera', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item(min: -2, max: 12)]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(_text(tester, 'temp-min'), '-2');
    expect(_text(tester, 'temp-max'), '12');
    await tester.enterText(find.byKey(const ValueKey('temp-min')), '');
    await tester.enterText(find.byKey(const ValueKey('temp-max')), '');
    await tester.pump();
    await _save(tester);
    expect([w.items['1']!.minTempC, w.items['1']!.maxTempC], [null, null]);
  });

  testWidgets('se ne scrive uno solo, l\'altro resta vuoto', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item()]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('temp-max')), '22');
    await tester.pump();
    await _save(tester);
    expect([w.items['1']!.minTempC, w.items['1']!.maxTempC], [null, 22]);
  });

  testWidgets('minima oltre la massima: errore e niente salvato', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item(min: 1, max: 2)]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('temp-min')), '20');
    await tester.enterText(find.byKey(const ValueKey('temp-max')), '10');
    await tester.pump();
    await _save(tester);
    expect(find.text('La minima supera la massima'), findsOneWidget);
    expect([w.items['1']!.minTempC, w.items['1']!.maxTempC], [1, 2]);
  });

  testWidgets('testo non numerico o fuori da -30..45: errore e niente salvato', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item()]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('temp-min')), 'abc');
    await tester.enterText(find.byKey(const ValueKey('temp-max')), '50');
    await tester.pump();
    await _save(tester);
    expect(find.text('Valore tra -30 e 45'), findsNWidgets(2));
    expect([w.items['1']!.minTempC, w.items['1']!.maxTempC], [null, null]);

    // Corretti, si salva e gli errori spariscono.
    await tester.enterText(find.byKey(const ValueKey('temp-min')), '−3');
    await tester.enterText(find.byKey(const ValueKey('temp-max')), '10');
    await tester.pump();
    await _save(tester);
    expect(find.text('Valore tra -30 e 45'), findsNothing);
    expect([w.items['1']!.minTempC, w.items['1']!.maxTempC], [-3, 10]);
  });
}
