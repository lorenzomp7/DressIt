// Riscontro (punto 58), verifica QA: avvio con database illeggibile e cambio a runtime nell'app vera.
import 'package:dressit/app.dart';
import 'package:dressit/feedback.dart';
import 'package:dressit/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AppServices.start con impostazioni illeggibili: resta acceso e non lancia', () async {
    final services = fakeServices(settings: MemorySettings()..failing = true);
    await services.start();
    expect(services.feedback.enabled, isTrue);
  });

  testWidgets('nell\'app vera, spegnere le preferenze a runtime ferma subito vibrazione e spunta', (tester) async {
    var vibrations = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') vibrations++;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final prefs = FeedbackPrefs(true);
    final wardrobe = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices(feedback: prefs)));
    await tester.pumpAndSettle();
    prefs.set(false);
    await tester.pump();
    await tester.tap(find.byTooltip('Oggi ho indossato'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(CheckboxListTile), matching: find.text('Maglione blu')));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('spunta-ok')), findsNothing);
    expect(vibrations, 0);
    await tester.pumpAndSettle();
  });
}
