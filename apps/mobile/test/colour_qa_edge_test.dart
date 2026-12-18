// QA indipendente: doppioni in withMainColour e aree di tocco dei 20 tondini.
import 'package:dressit/stylist/colour_harmony.dart';
import 'package:dressit/widgets/colour_family_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('withMainColour toglie ogni doppione della stessa etichetta (anche con maiuscole)', () {
    expect(withMainColour(['rosso', 'blu', 'Blu'], ColourFamily.blu), ['blu', 'rosso']);
    expect(withMainColour(['blu', 'blu'], ColourFamily.blu), ['blu']);
  });

  testWidgets('ognuno dei 20 tondini ha un\'area di tocco di almeno 48 x 48 dp', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ColourFamilyPicker(current: null, onSelected: (_) {})),
    ));
    final dots = find.byType(InkResponse);
    expect(dots, findsNWidgets(20));
    for (var i = 0; i < 20; i++) {
      final size = tester.getSize(dots.at(i));
      expect(size.width, greaterThanOrEqualTo(48), reason: 'tondino $i');
      expect(size.height, greaterThanOrEqualTo(48), reason: 'tondino $i');
    }
  });
}
