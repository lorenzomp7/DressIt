// Contrasto dei colori del tema, chiaro e scuro: almeno 4,5:1 per il testo (WCAG AA).
import 'package:dressit/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Future<ThemeData> themeFor(WidgetTester tester, Brightness brightness) async {
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await tester.pumpWidget(DressItApp(wardrobe: MemoryWardrobe(), services: fakeServices()));
  await tester.pumpAndSettle();
  return Theme.of(tester.element(find.byType(Scaffold).first));
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('tema ${brightness.name}: il testo ha contrasto almeno 4,5:1', (tester) async {
      final theme = await themeFor(tester, brightness);
      expect(theme.brightness, brightness);
      final s = theme.colorScheme;
      final page = theme.scaffoldBackgroundColor;
      void check(String what, Color fg, Color bg) =>
          expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: '$what: ${contrast(fg, bg).toStringAsFixed(2)}:1');

      check('onSurface su surface', s.onSurface, s.surface);
      check('onSurface su sfondo pagina', s.onSurface, page);
      check('onSurface su surfaceContainerHighest', s.onSurface, s.surfaceContainerHighest);
      check('onSurfaceVariant su surface', s.onSurfaceVariant, s.surface);
      check('onSurfaceVariant su sfondo pagina', s.onSurfaceVariant, page);
      check('onSurfaceVariant su surfaceContainerHighest', s.onSurfaceVariant, s.surfaceContainerHighest);
      check('primary su surface', s.primary, s.surface);
      check('primary su sfondo pagina', s.primary, page);
      check('error su surface', s.error, s.surface);
      check('error su sfondo pagina', s.error, page);
      check('onPrimary su primary', s.onPrimary, s.primary);
      check('onSecondary su secondary', s.onSecondary, s.secondary);
      check('onError su error', s.onError, s.error);
    });
  }
}
