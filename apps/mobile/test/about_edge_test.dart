import 'package:dressit/app.dart';
import 'package:dressit/app_info.dart';
import 'package:dressit/screens/about.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

void main() {
  testWidgets('schermo stretto e testo grande: nessun overflow e tutte le voci raggiungibili', (tester) async {
    tester.view.physicalSize = const Size(240, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(240, 400), textScaler: TextScaler.linear(2.0)),
        child: const AboutScreen(),
      ),
    ));
    expect(tester.takeException(), isNull);

    for (var i = 0; i < 60 && find.text(contactEmail).evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(4, 300), const Offset(0, -150));
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    expect(find.text(contactEmail), findsOneWidget);
    expect(find.text('Copia'), findsWidgets);
  });

  testWidgets('tema scuro: si costruisce senza errori', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, colorSchemeSeed: Colors.indigo),
      home: const AboutScreen(),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('Versione $appVersion'), findsOneWidget);
  });

  testWidgets('armadio vuoto: l\'icona Informazioni c\'è e apre la schermata', (tester) async {
    await tester.pumpWidget(DressItApp(wardrobe: MemoryWardrobe(), services: fakeServices()));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Informazioni'), findsOneWidget);

    await tester.tap(find.byTooltip('Informazioni'));
    await tester.pumpAndSettle();
    expect(find.byType(AboutScreen), findsOneWidget);
    expect(find.text('Versione $appVersion'), findsOneWidget);
  });

  testWidgets('tema scuro: i valori usano il colore onSurface del tema', (tester) async {
    final theme = ThemeData(brightness: Brightness.dark, colorSchemeSeed: Colors.indigo);
    await tester.pumpWidget(MaterialApp(theme: theme, home: const AboutScreen()));
    final value = tester.widget<SelectableText>(find.widgetWithText(SelectableText, contactEmail));
    expect(value.style?.color, theme.colorScheme.onSurface);
  });

  testWidgets('il pulsante Indietro di sistema chiude la schermata', (tester) async {
    await tester.pumpWidget(DressItApp(wardrobe: MemoryWardrobe(), services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Informazioni'));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AboutScreen), findsNothing);
    expect(find.text('Il tuo armadio'), findsOneWidget);
  });
}
