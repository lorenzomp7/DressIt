// QA giro 2: la scelta dalla foto resta visibile (spunta) anche se per il lettore di schermo non è «selezionata».
import 'package:dressit/models.dart';
import 'package:dressit/screens/add/review_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Future<void> _pump(WidgetTester tester, {required int? dominant, required String colours}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final item = Item.fromJson({...itemJson('1', name: 'Maglione'), 'colors': const <String>[]}).copyWith(dominantColor: dominant);
  final controller = TextEditingController(text: colours);
  addTearDown(controller.dispose);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: AddReviewForm(
          draft: item,
          name: TextEditingController(text: 'Maglione'),
          subcategory: TextEditingController(),
          colors: controller,
          material: TextEditingController(),
          enabled: true,
          onChanged: (_) {},
          onWarmthChanged: (_) {},
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Finder _tick(String label) => find.descendant(of: find.byTooltip(label), matching: find.byIcon(Icons.check));

void main() {
  testWidgets('colore solo dalla foto: la spunta si vede sul rosso e su nessun altro', (tester) async {
    await _pump(tester, dominant: 0xFFB83030, colours: '');
    expect(_tick('rosso'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('colore scritto: la spunta si vede sul colore scritto', (tester) async {
    await _pump(tester, dominant: null, colours: 'blu');
    expect(_tick('blu'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
  });
}
