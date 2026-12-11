// Scheda del capo: interruttore «Non propormelo per ora», salvato con «Salva modifiche».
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
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Item _item({bool paused = false, int? price}) =>
    Item.fromJson({...itemJson('1', name: 'Maglione blu', priceCents: price), 'pausedForStylist': paused});

void main() {
  testWidgets('l\'interruttore c\'è, con il suo sottotitolo, ed è spento per un capo nuovo', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(MemoryWardrobe([_item()])));
    await tester.pumpAndSettle();
    expect(find.text('Non propormelo per ora'), findsOneWidget);
    expect(find.text('Lo stylist non lo propone finché non lo togli'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);
  });

  testWidgets('accendere l\'interruttore e salvare: il capo risulta in pausa; spegnerlo e salvare: torna proponibile',
      (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item()]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SwitchListTile));
    await tester.pump();
    // Non è ancora salvato: conta «Salva modifiche».
    expect(w.items['1']!.pausedForStylist, isFalse);
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.pausedForStylist, isTrue);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
    // Lo stato del capo non cambia.
    expect(w.items['1']!.status, itemStatusDisponibile);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pump();
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.pausedForStylist, isFalse);
  });

  testWidgets('salvare senza toccarlo non perde l\'interruttore né il prezzo (regressione withPurchase)', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item(paused: true, price: 5990)]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);

    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.pausedForStylist, isTrue);
    expect(w.items['1']!.priceCents, 5990);
  });

  testWidgets('cambiare solo lo stato non spegne l\'interruttore', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item(paused: true)]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Disponibile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In lavanderia').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.status, itemStatusLavanderia);
    expect(w.items['1']!.pausedForStylist, isTrue);
  });
}
