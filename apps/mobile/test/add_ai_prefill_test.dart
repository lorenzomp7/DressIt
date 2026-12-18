// «Aggiungi» con la proposta dalla foto (riconoscitore finto): categoria, tipo e calore pronti, colore dai
// pixel, salvataggio di ai_attributes ed edited_fields. Senza proposta il capo parte vuoto come sempre.
import 'dart:async';
import 'dart:typed_data';

import 'package:dressit/ai/ai_channel.dart';
import 'package:dressit/ai/garment_labeler.dart';
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/add.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_flow_test.dart' show PhotoStore, goodQuality, onePhoto, placeholder, typeName;
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

class _Source implements ImageLabelSource {
  _Source(this.run);
  final Future<List<ImageLabel>> Function() run;
  @override
  Future<List<ImageLabel>> labels(Uint8List jpeg) => run();
}

Future<void> _pump(WidgetTester tester, MemoryWardrobe wardrobe, GarmentLabeler? labeler) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final photos = PhotoStore();
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: MaterialApp(
      home: Scaffold(
        body: AddScreen(photos: onePhoto, checkQuality: goodQuality, savePhoto: photos.save, labeler: labeler),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

GarmentLabeler _jeansLabeler() => GarmentLabeler(_Source(() async => const [ImageLabel('Jeans', 0.9), ImageLabel('Person', 0.99)]));

const _hint = 'Categoria e tipo proposti dalla foto: controllali';

String _dropdownValue(WidgetTester tester) =>
    tester.widget<DropdownButtonFormField<String>>(find.byType(DropdownButtonFormField<String>).first).initialValue!;

void main() {
  testWidgets('la proposta riempie Sotto, jeans e il calore; la riga dice di controllare; colore non scritto', (tester) async {
    final wardrobe = MemoryWardrobe();
    await _pump(tester, wardrobe, _jeansLabeler());
    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    expect(find.text(_hint), findsOneWidget);
    expect(_dropdownValue(tester), 'bottom');
    expect(find.text('Sotto'), findsWidgets);
    expect(find.widgetWithText(TextField, 'jeans'), findsOneWidget);
    // Il nome resta vuoto: Salva è disattivato finché non lo scrivi.
    expect(find.text('Il nome non può essere vuoto.'), findsOneWidget);
    // Calore di «jeans» = 3.
    final selected = tester.widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>)).selected;
    expect(selected, {3});
    await typeName(tester, 'Jeans blu');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    final saved = wardrobe.items.values.single;
    expect(saved.category, 'bottom');
    expect(saved.subcategory, 'jeans');
    // Il colore dei pixel non va in colors.
    expect(saved.colors, isEmpty);
    expect(saved.dominantColor, placeholder);
    final ai = wardrobe.aiAttributes[saved.id]!;
    expect(ai['category'], 'bottom');
    expect(ai['subcategory'], 'jeans');
    expect(ai.containsKey('colour'), isTrue);
    expect((ai['labels']! as List).length, 1, reason: 'Person non si salva');
    expect(wardrobe.editedFields[saved.id], isEmpty);
  });

  testWidgets('cambiare la categoria prima di salvare mette «category» tra i campi corretti', (tester) async {
    final wardrobe = MemoryWardrobe();
    await _pump(tester, wardrobe, _jeansLabeler());
    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Altro');
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sopra').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    final saved = wardrobe.items.values.single;
    expect(saved.category, 'top');
    expect(wardrobe.editedFields[saved.id], ['category']);
    expect(wardrobe.aiAttributes[saved.id]!['category'], 'bottom');
  });

  testWidgets('se il riconoscimento fallisce il capo parte vuoto come oggi, senza riga né proposta', (tester) async {
    final wardrobe = MemoryWardrobe();
    await _pump(tester, wardrobe, GarmentLabeler(_Source(() async => throw StateError('no'))));
    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    expect(find.text(_hint), findsNothing);
    expect(_dropdownValue(tester), 'top');
    expect(find.widgetWithText(TextField, 'jeans'), findsNothing);
    await typeName(tester, 'Maglia');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(wardrobe.aiAttributes, isEmpty);
    expect(wardrobe.suggestions, [null]);
  });

  for (final (name, labeler) in <(String, GarmentLabeler?)>[
    ('foto senza capo riconosciuto', GarmentLabeler(_Source(() async => const [ImageLabel('Person', 0.9)]))),
    ('nessun riconoscitore', null),
  ]) {
    testWidgets('$name: capo vuoto come oggi', (tester) async {
      final wardrobe = MemoryWardrobe();
      await _pump(tester, wardrobe, labeler);
      await tester.tap(find.text('Dalla galleria'));
      await tester.pumpAndSettle();
      expect(find.text(_hint), findsNothing);
      expect(_dropdownValue(tester), 'top');
      await typeName(tester, 'Maglia');
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();
      expect(wardrobe.aiAttributes, isEmpty);
    });
  }

  testWidgets('mentre il riconoscimento è in corso si vede «Sto preparando la foto…» e poi la proposta', (tester) async {
    final gate = Completer<List<ImageLabel>>();
    final wardrobe = MemoryWardrobe();
    await _pump(tester, wardrobe, GarmentLabeler(_Source(() => gate.future)));
    await tester.tap(find.text('Dalla galleria'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Sto preparando la foto…'), findsOneWidget);
    gate.complete(const [ImageLabel('Sneakers', 0.8)]);
    await tester.pumpAndSettle();
    expect(find.text(_hint), findsOneWidget);
    expect(_dropdownValue(tester), 'shoes');
  });

  testWidgets('la scheda Aggiungi della home riceve il riconoscitore dei servizi dell\'app', (tester) async {
    final labeler = _jeansLabeler();
    await tester.pumpWidget(DressItApp(wardrobe: MemoryWardrobe(), services: fakeServices(labeler: labeler)));
    await tester.pumpAndSettle();
    expect(tester.widget<AddScreen>(find.byType(AddScreen, skipOffstage: false)).labeler, same(labeler));
  });
}
