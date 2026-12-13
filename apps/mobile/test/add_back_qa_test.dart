import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_flow_test.dart' show PhotoStore, enabled, letFilesSettle, nameField, pumpAdd, png, typeName;
import 'memory_wardrobe.dart';

/// QA del Punto 57: casi limite di «Indietro», del pulsante fisso e della barra dei passi.
void main() {
  Finder button(String label) =>
      find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>());

  Future<void> narrow(WidgetTester tester, {double scale = 1}) async {
    tester.view.physicalSize = const Size(960, 1920); // 320 x 640 logici
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpAndSettle();
  }

  testWidgets('dopo «Torna alle foto» un nuovo giro parte pulito: nome vuoto, un capo solo, salvataggio normale',
      (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Vecchio nome');
    await tester.tap(find.text('Indietro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Torna alle foto'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Vecchio nome'), findsNothing);
    expect(tester.widget<TextField>(nameField()).controller!.text, isEmpty);
    expect(enabled(tester, 'Salva'), isFalse);

    await typeName(tester, 'Nuovo');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(wardrobe.items.values.map((i) => i.name), ['Nuovo']);
    expect(photos.saved, hasLength(1));
    expect(find.text('1 capo aggiunto all\'armadio'), findsOneWidget);
  });

  testWidgets('toccare fuori dal dialogo di «Indietro» lo chiude e resta nel passo 2', (tester) async {
    final wardrobe = MemoryWardrobe();
    await pumpAdd(tester, wardrobe, PhotoStore());
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia');
    await tester.tap(find.text('Indietro'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(find.text('Tornare alle foto?'), findsNothing);
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);
    expect(wardrobe.items, isEmpty);
    expect(wardrobe.deleted, isEmpty);
  });

  testWidgets('salvataggio fallito poi «Indietro»: niente nel database, nessuna foto rimasta, errore sparito',
      (tester) async {
    final wardrobe = MemoryWardrobe()..failSave = true;
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia');
    await tester.tap(find.text('Salva'));
    await tester.pump();
    await letFilesSettle(tester);
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);

    await tester.tap(find.text('Indietro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Torna alle foto'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsNothing);
    expect(wardrobe.items, isEmpty);
    expect(photos.dir.listSync(), isEmpty);
  });

  testWidgets('tre foto: scarto la prima, salvo la seconda, «Indietro» alla terza: resta solo la seconda',
      (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos, pickPhotos: ({required bool camera}) async => [png, png, png]);
    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    expect(find.text('Capo 1 di 3'), findsOneWidget);
    await tester.tap(find.text('Scarta capo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scarta'));
    await tester.pumpAndSettle();
    expect(find.text('Capo 2 di 3'), findsOneWidget);
    await typeName(tester, 'Seconda');
    await tester.tap(find.text('Salva e continua'));
    await tester.pumpAndSettle();
    expect(find.text('Capo 3 di 3'), findsOneWidget);

    await tester.tap(find.text('Indietro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Torna alle foto'));
    await tester.pumpAndSettle();
    expect(wardrobe.items.values.map((i) => i.name), ['Seconda']);
    expect(photos.saved, hasLength(1));
    expect(wardrobe.deleted, isEmpty);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
  });

  testWidgets('«Scarta capo» è nel corpo: non c\'è nel pulsante fisso e non scrive nulla', (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Scarta capo'), findsOneWidget);
    expect(find.ancestor(of: find.text('Scarta capo'), matching: find.byType(ListView)), findsOneWidget);
    expect(find.ancestor(of: find.text('Indietro'), matching: find.byType(ListView)), findsNothing);
    expect(find.ancestor(of: find.text('Salva'), matching: find.byType(ListView)), findsNothing);
    expect(wardrobe.saveCalls, 0);
    expect(photos.saved, isEmpty);
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('320 px, testo x$scale, tastiera aperta: Salva e Indietro restano visibili, nessun overflow',
        (tester) async {
      final wardrobe = MemoryWardrobe();
      await pumpAdd(tester, wardrobe, PhotoStore());
      await narrow(tester, scale: scale);
      await tester.tap(find.text('Scatta foto'));
      await tester.pumpAndSettle();
      await typeName(tester, 'Maglia');
      tester.view.viewInsets = const FakeViewPadding(bottom: 900); // 300 px logici
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(button('Salva').hitTestable(), findsOneWidget);
      expect(button('Indietro').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();
      expect(wardrobe.items, hasLength(1));
    });
  }

  testWidgets('320 px con testo al 200%, tastiera chiusa: Salva e Indietro visibili, il nome si raggiunge scorrendo',
      (tester) async {
    final wardrobe = MemoryWardrobe();
    await pumpAdd(tester, wardrobe, PhotoStore());
    await narrow(tester, scale: 2);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(button('Salva').hitTestable(), findsOneWidget);
    expect(button('Indietro').hitTestable(), findsOneWidget);
    for (var i = 0; i < 6 && find.byType(TextField).evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -150));
      await tester.pumpAndSettle();
    }
    await typeName(tester, 'Maglia');
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(wardrobe.items, hasLength(1));
  });

  testWidgets('con due foto a 360 px il pulsante «Salva e continua» resta visibile con la tastiera aperta',
      (tester) async {
    final wardrobe = MemoryWardrobe();
    await pumpAdd(tester, wardrobe, PhotoStore(), pickPhotos: ({required bool camera}) async => [png, png]);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Uno');
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await tester.pumpAndSettle();
    expect(button('Salva e continua').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Salva e continua'));
    await tester.pumpAndSettle();
    expect(find.text('Capo 2 di 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«Indietro» con il salvataggio in corso non fa nulla anche se toccato', (tester) async {
    final wardrobe = MemoryWardrobe()..saveGate = Completer<void>();
    await pumpAdd(tester, wardrobe, PhotoStore());
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia');
    await tester.tap(find.text('Salva'));
    await tester.pump();
    await tester.tap(find.text('Indietro'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('Tornare alle foto?'), findsNothing);
    wardrobe.saveGate!.complete();
    await tester.pumpAndSettle();
    expect(wardrobe.items, hasLength(1));
    expect(find.text('Passo 3 di 3 · Salva'), findsOneWidget);
  });
}
