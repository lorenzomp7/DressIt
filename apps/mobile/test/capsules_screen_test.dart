// La schermata «Capsule»: elenco, creazione, modifica, eliminazione con Annulla. Armadio e capsule in memoria,
// dati sintetici. Il selettore delle date (showDatePicker) va provato su un telefono vero.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/capsules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_capsules.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String category, String name) => Item.fromJson({...itemJson(id, category: category, name: name)});

MemoryWardrobe closet() => MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'bottom', 'Jeans B'),
    ]);

Future<MemoryCapsules> pumpCapsules(WidgetTester tester, MemoryWardrobe wardrobe, {MemoryCapsules? capsules}) async {
  final used = capsules ?? MemoryCapsules(wardrobe);
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(looks: MemoryLooks(wardrobe), capsules: used),
      child: const MaterialApp(home: CapsulesScreen()),
    ),
  ));
  await tester.pumpAndSettle();
  return used;
}

void main() {
  testWidgets('senza capsule c\'è l\'invito a crearne una', (tester) async {
    await pumpCapsules(tester, closet());
    expect(find.text('Non hai ancora capsule'), findsOneWidget);
    expect(find.text('Crea la prima capsula'), findsOneWidget);
  });

  testWidgets('si crea una capsula con nome e capi, e compare nell\'elenco', (tester) async {
    final capsules = await pumpCapsules(tester, closet());
    await tester.tap(find.text('Crea la prima capsula'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('capsula-nome')), '  Ufficio ');
    await tester.tap(find.text('Maglia A'));
    await tester.pumpAndSettle();
    expect(find.text('Capi (1)'), findsOneWidget);
    await tester.tap(find.text('Crea'));
    await tester.pumpAndSettle();

    expect(capsules.stored.values.single.name, 'Ufficio');
    expect(capsules.stored.values.single.itemIds, ['a']);
    expect(find.text('Ufficio'), findsOneWidget);
    expect(find.text('1 capo'), findsOneWidget);
  });

  testWidgets('un nome vuoto non salva e lo dice', (tester) async {
    final capsules = await pumpCapsules(tester, closet());
    await tester.tap(find.text('Crea la prima capsula'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crea'));
    await tester.pumpAndSettle();
    expect(find.text('Il nome deve avere da 1 a 40 caratteri.'), findsOneWidget);
    expect(capsules.stored, isEmpty);
    expect(find.text('Nuova capsula'), findsOneWidget);
  });

  testWidgets('si modifica una capsula: nome e capi; le date si possono togliere', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe);
    final capsule = await capsules.createCapsule(name: 'Mare', startsOn: '2026-07-01', endsOn: '2026-07-31', itemIds: ['a']);
    await pumpCapsules(tester, wardrobe, capsules: capsules);
    expect(find.text('1 capo · dal 01/07/2026 al 31/07/2026'), findsOneWidget);

    await tester.tap(find.text('Mare'));
    await tester.pumpAndSettle();
    expect(find.text('Dal 01/07/2026'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('capsula-nome')), 'Estate');
    await tester.tap(find.text('Jeans B'));
    await tester.tap(find.text('Togli le date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();

    final saved = capsules.stored[capsule.id]!;
    expect(saved.name, 'Estate');
    expect(saved.itemIds.toSet(), {'a', 'b'});
    expect(saved.hasDates, isFalse);
    expect(find.text('2 capi'), findsOneWidget);
  });

  testWidgets('il selettore delle date si apre anche con una data vecchia (2020) o lontana (2040)', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe);
    await capsules.createCapsule(name: 'Vecchia', startsOn: '2020-03-05', endsOn: '2040-01-10', itemIds: ['a']);
    await pumpCapsules(tester, wardrobe, capsules: capsules);
    await tester.tap(find.text('Vecchia'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dal 05/03/2020'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Al 10/01/2040'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Dal 05/03/2020'), findsOneWidget);
  });

  testWidgets('si elimina una capsula e «Annulla» la rimette', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe);
    await capsules.createCapsule(name: 'Mare', itemIds: ['a']);
    await pumpCapsules(tester, wardrobe, capsules: capsules);

    await tester.tap(find.byTooltip('Elimina la capsula Mare'));
    await tester.pumpAndSettle();
    expect(capsules.stored, isEmpty);
    expect(find.text('Capsula eliminata'), findsOneWidget);
    expect(find.text('Non hai ancora capsule'), findsOneWidget);

    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(capsules.stored.values.single.name, 'Mare');
    expect(capsules.stored.values.single.itemIds, ['a']);
    expect(find.text('Mare'), findsOneWidget);
  });

  testWidgets('se le capsule non si leggono lo dice', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe)..failing = true;
    await pumpCapsules(tester, wardrobe, capsules: capsules);
    expect(find.text('Impossibile leggere le capsule.'), findsOneWidget);
  });
}
