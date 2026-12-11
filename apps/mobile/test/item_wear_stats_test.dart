// Scheda del capo: utilizzi e ultimo utilizzo, dallo storico dei giorni indossati.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);
const _usage = ValueKey('utilizzi-capo');

Widget _screen(MemoryWardrobe w) => WardrobeScope.scope(
      w,
      child: MaterialApp(home: ItemScreen(itemId: '1', now: () => _clock)),
    );

MemoryWardrobe _wardrobe() => MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);

void main() {
  testWidgets('due giorni indossati: «Indossato 2 volte · ultima volta ieri»', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10', '2026-12-01'};
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(find.text('Indossato 2 volte · ultima volta ieri'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(_usage)).data, 'Indossato 2 volte · ultima volta ieri');
  });

  testWidgets('una data vecchia si mostra gg/mm/aaaa', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-11-03'};
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(find.text('Indossato 1 volta · ultima volta 03/11/2026'), findsOneWidget);
  });

  testWidgets('nessun giorno: «Mai indossato»', (tester) async {
    await tester.pumpWidget(_screen(_wardrobe()));
    await tester.pumpAndSettle();
    expect(find.text('Mai indossato'), findsOneWidget);
    expect(find.textContaining('ultima volta'), findsNothing);
  });

  testWidgets('dopo «Salva modifiche» la riga resta corretta', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-11', '2026-12-05', '2026-12-01'};
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(find.text('Indossato 3 volte · ultima volta oggi'), findsOneWidget);

    // Lo schermo alto mostra tutta la scheda: niente scorrimento.
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.saveCalls, 1);
    expect(find.text('Salvato ✓'), findsOneWidget);
    expect(find.text('Indossato 3 volte · ultima volta oggi'), findsOneWidget);
  });

  testWidgets('dall\'armadio: «Oggi ho indossato» poi la scheda dice «Indossato 1 volta · ultima volta oggi»',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final w = _wardrobe();
    await tester.pumpWidget(DressItApp(wardrobe: w, services: fakeServices()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Oggi ho indossato'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Maglione blu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemScreen), findsOneWidget);
    expect(find.text('Indossato 1 volta · ultima volta oggi'), findsOneWidget);
  });

  testWidgets('320 px con testo 1,5x: la riga va a capo senza overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final w = _wardrobe()..wear['1'] = {'2026-01-05', '2026-02-05', '2026-03-05'};
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Indossato 3 volte · ultima volta 05/03/2026'), findsOneWidget);
    expect(tester.getSize(find.byKey(_usage)).height, greaterThan(20));
  });

  testWidgets('accessibilità: un solo nodo con il testo intero', (tester) async {
    final handle = tester.ensureSemantics();
    final w = _wardrobe()..wear['1'] = {'2026-12-10', '2026-12-01'};
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.byKey(_usage));
    expect(node.label, 'Indossato 2 volte · ultima volta ieri');
    handle.dispose();
  });
}
