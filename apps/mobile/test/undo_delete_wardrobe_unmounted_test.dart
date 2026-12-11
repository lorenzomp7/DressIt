// Armadio sparito mentre la scheda del capo è aperta: «Elimina» non ha più chi mostri «Annulla»,
// quindi l'eliminazione diventa definitiva (ramo non montato di WardrobeScreen._open).
// Armadio in memoria, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

void _noop() {}

void main() {
  testWidgets('armadio tolto dall\'albero con la scheda aperta: Elimina rende definitivo, nessuna SnackBar',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final wardrobe = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    final visible = ValueNotifier(true);
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: fakeServices(),
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (_, show, __) => show ? const WardrobeScreen(onAddFirst: _noop) : const SizedBox(),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemScreen), findsOneWidget);

    visible.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(WardrobeScreen), findsNothing);

    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();

    expect(find.byType(ItemScreen), findsNothing);
    expect(find.text('Capo eliminato'), findsNothing);
    expect(wardrobe.items, isEmpty);
    expect(wardrobe.purged, ['1']);
    expect(wardrobe.restored, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
