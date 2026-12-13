// Scheda del capo: «Quanto lo ami» (—, 1, 2, 3) e la riga «In magazzino fino al» con «Rimetti nell'armadio».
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

Finder _segment(String label) =>
    find.descendant(of: find.byKey(const ValueKey('quanto-lo-ami')), matching: find.text(label));

Item _item({int? love, String? storedUntil}) =>
    Item.fromJson(itemJson('1', name: 'Maglione blu', love: love, storedUntil: storedUntil));

void main() {
  testWidgets('«Quanto lo ami» c\'è, senza valore per un capo nuovo, e si salva con «Salva modifiche»', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item()]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(find.text('QUANTO LO AMI'), findsOneWidget);
    expect(tester.widget<SegmentedButton<int>>(find.byKey(const ValueKey('quanto-lo-ami'))).selected, {0});

    await tester.tap(_segment('3'));
    await tester.pump();
    expect(w.items['1']!.love, isNull);
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.love, 3);
    expect(tester.widget<SegmentedButton<int>>(find.byKey(const ValueKey('quanto-lo-ami'))).selected, {3});
  });

  testWidgets('toccare di nuovo il valore o «—» toglie il valore', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item(love: 2)]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(tester.widget<SegmentedButton<int>>(find.byKey(const ValueKey('quanto-lo-ami'))).selected, {2});

    await tester.tap(_segment('2'));
    await tester.pump();
    expect(tester.widget<SegmentedButton<int>>(find.byKey(const ValueKey('quanto-lo-ami'))).selected, {0});
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.love, isNull);

    await tester.tap(_segment('1'));
    await tester.pump();
    await tester.tap(_segment('—'));
    await tester.pump();
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.love, isNull);
  });

  testWidgets('salvare altro conserva «Quanto lo ami» e il magazzino', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item(love: 3, storedUntil: '2026-12-20')]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.love, 3);
    expect(w.items['1']!.storedUntil, '2026-12-20');
  });

  testWidgets('in magazzino: la riga e «Rimetti nell\'armadio» compaiono; il pulsante toglie il magazzino',
      (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item(storedUntil: '2026-12-20')]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(find.text('In magazzino fino al 20/12/2026'), findsOneWidget);

    await tester.tap(find.text('Rimetti nell\'armadio'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.storedUntil, isNull);
    expect(find.text('In magazzino fino al 20/12/2026'), findsNothing);
    expect(find.text('Rimetti nell\'armadio'), findsNothing);
  });

  testWidgets('se il salvataggio fallisce la riga resta e compare l\'errore', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item(storedUntil: '2026-12-20')]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    w.failSave = true;
    await tester.tap(find.text('Rimetti nell\'armadio'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.storedUntil, '2026-12-20');
    expect(find.text('In magazzino fino al 20/12/2026'), findsOneWidget);
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
  });

  testWidgets('con la data già passata (o senza) la riga non compare', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(MemoryWardrobe([_item(storedUntil: '2026-12-10')])));
    await tester.pumpAndSettle();
    expect(find.textContaining('In magazzino fino al'), findsNothing);
    expect(find.text('Rimetti nell\'armadio'), findsNothing);
  });

  testWidgets('l\'ultimo giorno (oggi) il capo è ancora in magazzino', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(MemoryWardrobe([_item(storedUntil: '2026-12-11')])));
    await tester.pumpAndSettle();
    expect(find.text('In magazzino fino al 11/12/2026'), findsOneWidget);
  });
}
