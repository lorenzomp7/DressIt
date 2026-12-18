// Scheda del capo: sezione «Dettagli» (marca, taglia, note, cura) salvata con «Salva modifiche».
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
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Item _item([Map<String, dynamic> extra = const {}]) => Item.fromJson({...itemJson('1', name: 'Maglione blu'), ...extra});

TextField _field(WidgetTester tester, String key) => tester.widget<TextField>(find.byKey(ValueKey(key)));

void main() {
  testWidgets('la sezione «Dettagli» c\'è, vuota per un capo vecchio', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(MemoryWardrobe([_item()])));
    await tester.pumpAndSettle();
    expect(find.text('Dettagli'), findsOneWidget);
    for (final label in ['MARCA', 'TAGLIA', 'NOTE', 'CURA DEL CAPO']) {
      expect(find.text(label), findsOneWidget);
    }
    for (final key in ['dettaglio-marca', 'dettaglio-taglia', 'dettaglio-note', 'dettaglio-cura']) {
      expect(_field(tester, key).controller!.text, '');
    }
  });

  testWidgets('scrivere i dettagli e salvare: si salvano normalizzati e si rileggono', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item()]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('dettaglio-marca')), '  Marca di prova ');
    await tester.enterText(find.byKey(const ValueKey('dettaglio-taglia')), 'M');
    await tester.enterText(find.byKey(const ValueKey('dettaglio-note')), 'Regalo di compleanno');
    await tester.enterText(find.byKey(const ValueKey('dettaglio-cura')), 'Lavare a 30 gradi');
    await tester.pump();
    expect(w.items['1']!.brand, isNull, reason: 'conta «Salva modifiche»');
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    final saved = w.items['1']!;
    expect([saved.brand, saved.size, saved.notes, saved.care],
        ['Marca di prova', 'M', 'Regalo di compleanno', 'Lavare a 30 gradi']);
    expect(_field(tester, 'dettaglio-marca').controller!.text, 'Marca di prova');
    expect(find.text('Salvato ✓'), findsOneWidget);
  });

  testWidgets('i dettagli già salvati si vedono; svuotarli e salvare li azzera; le lunghezze sono limitate', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item({'brand': 'Zara', 'size': 'S', 'notes': 'Una nota', 'care': 'A mano'})]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(_field(tester, 'dettaglio-marca').controller!.text, 'Zara');
    expect(_field(tester, 'dettaglio-cura').controller!.text, 'A mano');
    await tester.enterText(find.byKey(const ValueKey('dettaglio-note')), 'n' * 700);
    await tester.pump();
    expect(_field(tester, 'dettaglio-note').controller!.text.length, maxNotesLength);
    await tester.enterText(find.byKey(const ValueKey('dettaglio-marca')), '');
    await tester.enterText(find.byKey(const ValueKey('dettaglio-taglia')), '   ');
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    final saved = w.items['1']!;
    expect(saved.brand, isNull);
    expect(saved.size, isNull);
    expect(saved.notes!.length, maxNotesLength);
    expect(saved.care, 'A mano');
  });

  testWidgets('salvare senza toccare i dettagli non li perde', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([_item({'brand': 'Zara'})]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.brand, 'Zara');
    expect(w.items['1']!.pausedForStylist, isTrue);
  });
}
