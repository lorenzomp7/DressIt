import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/photo_metadata.dart';
import 'package:dressit/photo_quality.dart';
import 'package:dressit/screens/add.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:path/path.dart' as p;

import 'fixtures.dart';
import 'memory_wardrobe.dart';

/// Un PNG valido di 1×1 pixel: nessuna foto vera nei test.
final Uint8List png =
    base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

/// Colore segnaposto restituito dal controllo finto della qualità.
const placeholder = 0xFF336699;

PhotoQualityResult quality({List<String> issues = const []}) => PhotoQualityResult(
      width: 1600,
      height: 1600,
      brightness: 120,
      sharpness: 200,
      issues: issues,
      dominantColor: placeholder,
    );

Future<List<Uint8List>> onePhoto({required bool camera}) async => [png];

Future<PhotoQualityResult> goodQuality(Uint8List bytes) async => quality();

/// Le foto «salvate» in una cartella temporanea. La scrittura è sincrona: nei test con orologio finto
/// le operazioni su file asincrone non finiscono finché non si fa girare il ciclo vero degli eventi.
class PhotoStore {
  PhotoStore() : dir = Directory.systemTemp.createTempSync('foto_flusso_') {
    addTearDown(() => dir.deleteSync(recursive: true));
  }

  final Directory dir;
  final List<String> saved = [];

  Future<String> save(Uint8List bytes, {required String id}) async {
    final file = File(p.join(dir.path, '$id.jpg'))..writeAsBytesSync(bytes);
    saved.add(file.path);
    return file.path;
  }
}

Future<void> pumpAdd(
  WidgetTester tester,
  MemoryWardrobe wardrobe,
  PhotoStore photos, {
  PhotoSource pickPhotos = onePhoto,
  PhotoQualityCheck checkQuality = goodQuality,
  VoidCallback? onOpenWardrobe,
  PhotoSaver? savePhoto,
}) async {
  // Schermo alto: editor e pulsanti in fondo visibili senza scorrere.
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: MaterialApp(
      home: Scaffold(
        body: AddScreen(
          photos: pickPhotos,
          checkQuality: checkQuality,
          savePhoto: savePhoto ?? photos.save,
          onOpenWardrobe: onOpenWardrobe,
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

bool enabled(WidgetTester tester, String label) => tester
    .widget<ButtonStyleButton>(find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>()))
    .enabled;

/// Il campo «Nome» del passo 2 (il primo campo di testo).
Finder nameField() => find.byType(TextField).first;

Future<void> typeName(WidgetTester tester, String name) async {
  await tester.enterText(nameField(), name);
  await tester.pump();
}

/// Lascia girare il ciclo vero degli eventi: serve alle operazioni asincrone su file.
Future<void> letFilesSettle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('la barra del flusso annuncia il passo corrente', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AddFlowProgress(step: 1))));
    expect(find.bySemanticsLabel('Passo 2 di 3: Controlla i dati'), findsOneWidget);
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);
  });

  /// I segmenti colorati della barra (quelli già raggiunti).
  int coloredSegments(WidgetTester tester) {
    final primary = Theme.of(tester.element(find.byType(AddFlowProgress))).colorScheme.primary;
    return find
        .byWidgetPredicate((w) =>
            w is Container &&
            w.constraints?.maxHeight == 5 &&
            w.decoration is BoxDecoration &&
            (w.decoration! as BoxDecoration).color == primary)
        .evaluate()
        .length;
  }

  testWidgets('la barra: testo, etichetta per TalkBack e segmenti colorati per ogni passo, nel flusso reale',
      (tester) async {
    for (var step = 0; step < 3; step++) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: AddFlowProgress(step: step))));
      const titles = ['Foto', 'Controlla i dati', 'Salva'];
      expect(find.text('Passo ${step + 1} di 3 · ${titles[step]}'), findsOneWidget);
      expect(find.bySemanticsLabel('Passo ${step + 1} di 3: ${titles[step]}'), findsOneWidget);
      expect(coloredSegments(tester), step + 1);
    }

    final wardrobe = MemoryWardrobe();
    await pumpAdd(tester, wardrobe, PhotoStore());
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
    expect(coloredSegments(tester), 1);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);
    expect(find.bySemanticsLabel('Passo 2 di 3: Controlla i dati'), findsOneWidget);
    expect(coloredSegments(tester), 2);
    await typeName(tester, 'Maglia');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 3 di 3 · Salva'), findsOneWidget);
    expect(coloredSegments(tester), 3);
  });

  Finder button(String label) =>
      find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>());

  testWidgets('su 360 px i pulsanti si raggiungono, anche con la tastiera aperta', (tester) async {
    final wardrobe = MemoryWardrobe();
    await pumpAdd(tester, wardrobe, PhotoStore());
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia');
    expect(button('Salva').hitTestable(), findsOneWidget);
    expect(button('Indietro').hitTestable(), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await tester.pumpAndSettle();
    expect(button('Salva').hitTestable(), findsOneWidget);
    expect(tester.getRect(button('Salva')).bottom, lessThanOrEqualTo(340));

    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(wardrobe.items, hasLength(1));

    expect(find.text('Passo 3 di 3 · Salva'), findsOneWidget);
    expect(button('Aggiungi altri capi').hitTestable(), findsOneWidget);
  });

  testWidgets('«Indietro» chiede conferma: «Annulla» resta nel passo 2 con il nome', (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia');

    await tester.tap(find.text('Indietro'));
    await tester.pumpAndSettle();
    expect(find.text('Tornare alle foto?'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Tornare alle foto?'), findsNothing);
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Maglia'), findsOneWidget);
  });

  testWidgets('«Torna alle foto» porta al passo 1 senza scrivere nulla', (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia');

    await tester.tap(find.text('Indietro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Torna alle foto'));
    await tester.pumpAndSettle();

    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
    expect(wardrobe.saveCalls, 0);
    expect(wardrobe.items, isEmpty);
    expect(wardrobe.deleted, isEmpty);
    expect(photos.saved, isEmpty);
    expect(photos.dir.listSync(), isEmpty);
  });

  testWidgets('con due foto salvata la prima, «Indietro» conferma e resta solo la prima nell\'armadio',
      (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos, pickPhotos: ({required bool camera}) async => [png, png]);
    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Giacca');
    await tester.tap(find.text('Salva e continua'));
    await tester.pumpAndSettle();
    expect(find.text('Capo 2 di 2'), findsOneWidget);

    await tester.tap(find.text('Indietro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Torna alle foto'));
    await tester.pumpAndSettle();

    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
    expect(wardrobe.items.values.map((i) => i.name), ['Giacca']);
    expect(photos.saved, hasLength(1));
    expect(wardrobe.deleted, isEmpty);
  });

  testWidgets('«Indietro» è disattivato durante il salvataggio', (tester) async {
    final wardrobe = MemoryWardrobe()..saveGate = Completer<void>();
    await pumpAdd(tester, wardrobe, PhotoStore());
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia lenta');
    expect(enabled(tester, 'Indietro'), isTrue);

    await tester.tap(find.text('Salva'));
    await tester.pump();
    expect(enabled(tester, 'Indietro'), isFalse);
    expect(enabled(tester, 'Scarta capo'), isFalse);

    wardrobe.saveGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Passo 3 di 3 · Salva'), findsOneWidget);
  });

  testWidgets('foto, nome, «Salva»: capo e foto salvati, poi «Fatto»', (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);

    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);
    expect(find.text('Compila i dati del capo.'), findsOneWidget);
    expect(wardrobe.items, isEmpty, reason: 'prima di «Salva» non si scrive nulla');
    expect(photos.saved, isEmpty);

    await typeName(tester, 'Maglione rosso');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();

    final item = wardrobe.items.values.single;
    expect(item.name, 'Maglione rosso');
    expect(item.id, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(item.category, 'top');
    expect(item.formality, 'casual');
    expect(item.warmth, 3);
    expect(item.dominantColor, placeholder);
    final photo = photos.saved.single;
    expect(p.basename(photo), '${item.id}.jpg');
    expect(File(photo).readAsBytesSync(), png);
    expect(wardrobe.savedImagePaths, [photo]);
    expect(item.imageUrl, photo);

    expect(find.text('Passo 3 di 3 · Salva'), findsOneWidget);
    expect(find.text('Fatto!'), findsOneWidget);
    expect(find.text('1 capo aggiunto all\'armadio'), findsOneWidget);
    expect(find.text('Maglione rosso'), findsOneWidget);

    await tester.tap(find.text('Aggiungi altri capi'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
    expect(find.text('Scatta foto'), findsOneWidget);
  });

  /// Il calore mostrato dal controllo «Calore» del passo 2.
  int shownWarmth(WidgetTester tester) => tester.widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>)).selected.single;

  /// Scrive nel campo «Tipo» (il secondo campo di testo, dopo il nome).
  Future<void> typeType(WidgetTester tester, String type) async {
    await tester.enterText(find.byType(TextField).at(1), type);
    await tester.pump();
  }

  /// Sceglie una categoria dal menu (il primo menu del modulo è «Categoria»).
  Future<void> chooseCategory(WidgetTester tester, String label) async {
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('il calore si riempie da solo dal tipo e dalla categoria, e il valore mostrato è quello salvato',
      (tester) async {
    final wardrobe = MemoryWardrobe();
    await pumpAdd(tester, wardrobe, PhotoStore());
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Fantasia e tag si cambiano dalla scheda del capo, nell\'armadio.'), findsOneWidget);

    // «Sopra» senza tipo: 3.
    expect(shownWarmth(tester), 3);

    // Ogni valore ha un'etichetta per TalkBack.
    final segments = tester.widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>)).segments;
    expect([for (final s in segments) s.tooltip], [for (var w = 1; w <= 5; w++) 'Calore $w su 5']);

    await typeType(tester, 'Piumino');
    expect(shownWarmth(tester), 5);

    await typeType(tester, 'canotta');
    expect(shownWarmth(tester), 1);

    // Un tipo sconosciuto: torna il valore della categoria.
    await typeType(tester, 'boh');
    expect(shownWarmth(tester), 3);

    await typeType(tester, 'maglione');
    await typeName(tester, 'Maglione verde');
    expect(shownWarmth(tester), 4);

    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(wardrobe.items.values.single.warmth, 4);
  });

  testWidgets('un capospalla senza tipo parte da 3, un tipo noto lo cambia', (tester) async {
    final wardrobe = MemoryWardrobe();
    await pumpAdd(tester, wardrobe, PhotoStore());
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(shownWarmth(tester), 3);

    await chooseCategory(tester, 'Capispalla');
    expect(shownWarmth(tester), 3);
    await chooseCategory(tester, 'Scarpe');
    expect(shownWarmth(tester), 3);
    await chooseCategory(tester, 'Capispalla');
    await typeType(tester, 'giacca');
    expect(shownWarmth(tester), 4);
    await typeType(tester, '');
    expect(shownWarmth(tester), 3);
    // Un tipo noto vince sulla categoria.
    await typeType(tester, 'cappotto');
    expect(shownWarmth(tester), 5);
  });

  testWidgets('dopo un tocco sul calore il valore non cambia più con categoria e tipo', (tester) async {
    final wardrobe = MemoryWardrobe();
    await pumpAdd(tester, wardrobe, PhotoStore());
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();

    await typeType(tester, 'piumino');
    expect(shownWarmth(tester), 5);

    // Il modulo è più lungo dello schermo: il calore si raggiunge scorrendo, sopra i pulsanti fissi.
    final two = find.descendant(of: find.byType(SegmentedButton<int>), matching: find.text('2'));
    await tester.ensureVisible(two);
    await tester.pumpAndSettle();
    await tester.tap(two);
    await tester.pumpAndSettle();
    expect(shownWarmth(tester), 2);

    await typeType(tester, 'cappotto');
    expect(shownWarmth(tester), 2, reason: 'scelto dall\'utente: non si sovrascrive');
    await chooseCategory(tester, 'Capispalla');
    expect(shownWarmth(tester), 2);

    await typeName(tester, 'Maglia leggera');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(wardrobe.items.values.single.warmth, 2);
  });

  testWidgets('con il nome vuoto «Salva» è disattivato e non scrive nulla', (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'Salva'), isFalse);

    await typeName(tester, '   ');
    expect(find.text('Il nome non può essere vuoto.'), findsOneWidget);
    expect(enabled(tester, 'Salva'), isFalse);
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(wardrobe.saveCalls, 0);
    expect(photos.saved, isEmpty);
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);

    await typeName(tester, 'Maglia');
    expect(enabled(tester, 'Salva'), isTrue);
  });

  testWidgets('«Scarta capo» chiede conferma e non scrive nulla', (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Scarta capo'));
    await tester.pumpAndSettle();
    expect(find.text('Scartare la foto?'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);

    await tester.tap(find.text('Scarta capo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scarta'));
    await tester.pumpAndSettle();

    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
    expect(wardrobe.saveCalls, 0);
    expect(wardrobe.deleted, isEmpty);
    expect(wardrobe.items, isEmpty);
    expect(photos.saved, isEmpty);
    expect(photos.dir.listSync(), isEmpty);
  });

  testWidgets('database che fallisce: la foto appena scritta si cancella, errore, resta il passo 2',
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

    expect(wardrobe.saveCalls, 1);
    expect(photos.saved, hasLength(1));
    expect(File(photos.saved.single).existsSync(), isFalse);
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);
    expect(wardrobe.items, isEmpty);
    expect(find.widgetWithText(TextField, 'Maglia'), findsOneWidget);
    expect(enabled(tester, 'Salva'), isTrue);

    // Riprovando con il database di nuovo a posto il capo si salva con la foto.
    wardrobe.failSave = false;
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(wardrobe.items, hasLength(1));
    expect(File(photos.saved.last).existsSync(), isTrue);
    expect(find.text('Fatto!'), findsOneWidget);
  });

  testWidgets('salvataggio della foto che fallisce: errore e nessun capo', (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(
      tester,
      wardrobe,
      photos,
      savePhoto: (bytes, {required id}) async => throw const FileSystemException('disco pieno'),
    );
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();

    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);
    expect(wardrobe.saveCalls, 0);
  });

  testWidgets('due tocchi su «Salva» con il salvataggio lento fanno un solo salvataggio', (tester) async {
    final wardrobe = MemoryWardrobe()..saveGate = Completer<void>();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia lenta');

    // Il secondo tocco arriva prima che la schermata si ricostruisca con il pulsante disattivato.
    await tester.tap(find.text('Salva'));
    await tester.tap(find.text('Salva'));
    await tester.pump();
    expect(wardrobe.saveCalls, 1);
    expect(photos.saved, hasLength(1));

    wardrobe.saveGate!.complete();
    await tester.pumpAndSettle();
    expect(wardrobe.saveCalls, 1);
    expect(photos.saved, hasLength(1));
    expect(wardrobe.items, hasLength(1));
    expect(find.text('Fatto!'), findsOneWidget);
    expect(find.text('Maglia lenta'), findsOneWidget);
  });

  testWidgets('due foto dalla galleria: si salva la prima, si scarta la seconda', (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos, pickPhotos: ({required bool camera}) async => [png, png]);
    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    expect(find.text('Capo 1 di 2'), findsOneWidget);

    await typeName(tester, 'Giacca');
    await tester.tap(find.text('Salva e continua'));
    await tester.pumpAndSettle();
    expect(find.text('Capo 2 di 2'), findsOneWidget);
    expect(find.text('Salva'), findsOneWidget);
    // Il secondo capo parte da un modulo vuoto, non dai dati del primo.
    expect(find.widgetWithText(TextField, 'Giacca'), findsNothing);
    expect(enabled(tester, 'Salva'), isFalse);

    await tester.tap(find.text('Scarta capo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scarta'));
    await tester.pumpAndSettle();

    expect(wardrobe.items.values.map((i) => i.name), ['Giacca']);
    expect(photos.saved, hasLength(1));
    expect(find.text('Fatto!'), findsOneWidget);
    expect(find.text('1 capo aggiunto all\'armadio'), findsOneWidget);
  });

  testWidgets('foto da migliorare: «Scarta foto» non salva nulla, «Usa comunque» prosegue', (tester) async {
    final wardrobe = MemoryWardrobe();
    final photos = PhotoStore();
    await pumpAdd(tester, wardrobe, photos, checkQuality: (_) async => quality(issues: ['Foto mossa']));
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Foto da migliorare'), findsOneWidget);
    expect(find.text('Foto mossa: rifarla?'), findsOneWidget);

    await tester.tap(find.text('Scarta foto'));
    await tester.pumpAndSettle();
    expect(photos.saved, isEmpty);
    expect(wardrobe.items, isEmpty);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);

    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usa comunque'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);
    expect(wardrobe.items, isEmpty);
  });

  testWidgets('fotocamera non disponibile: avviso e si resta al passo 1', (tester) async {
    await pumpAdd(
      tester,
      MemoryWardrobe(),
      PhotoStore(),
      pickPhotos: ({required bool camera}) async => throw Exception('nessuna fotocamera'),
    );
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Fotocamera non disponibile.'), findsOneWidget);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
  });

  testWidgets('foto non leggibile: avviso e si resta al passo 1', (tester) async {
    await pumpAdd(
      tester,
      MemoryWardrobe(),
      PhotoStore(),
      pickPhotos: ({required bool camera}) async => throw const PhotoFormatException(),
    );
    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    expect(find.text('Foto non leggibile: scegline un\'altra.'), findsOneWidget);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
  });

  testWidgets('controllo qualità che non legge i pixel (FormatException): avviso e nessun capo', (tester) async {
    final wardrobe = MemoryWardrobe();
    await pumpAdd(
      tester,
      wardrobe,
      PhotoStore(),
      checkQuality: (_) async => throw const FormatException('Impossibile leggere i pixel della foto'),
    );
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Foto non leggibile: scegline un\'altra.'), findsOneWidget);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
    expect(wardrobe.items, isEmpty);
  });

  testWidgets('«Rifai» con foto non leggibile: avviso, nessun capo', (tester) async {
    var picks = 0;
    await pumpAdd(
      tester,
      MemoryWardrobe(),
      PhotoStore(),
      pickPhotos: ({required bool camera}) async {
        if (++picks == 2) throw const PhotoFormatException();
        return [png];
      },
      checkQuality: (_) async => quality(issues: ['Foto mossa']),
    );
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rifai'));
    await tester.pumpAndSettle();

    expect(picks, 2);
    expect(find.text('Foto non leggibile: scegline un\'altra.'), findsOneWidget);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
  });

  test('enableAndroidPhotoPicker attiva il selettore di foto di Android', () {
    final previous = ImagePickerPlatform.instance;
    addTearDown(() => ImagePickerPlatform.instance = previous);
    final android = ImagePickerAndroid();
    ImagePickerPlatform.instance = android;
    expect(android.useAndroidPhotoPicker, isFalse);
    enableAndroidPhotoPicker();
    expect(android.useAndroidPhotoPicker, isTrue);
  });

  testWidgets('il colore segnaposto della foto resta sul capo salvato', (tester) async {
    final wardrobe = MemoryWardrobe();
    await pumpAdd(tester, wardrobe, PhotoStore());
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia blu');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();

    expect(wardrobe.items.values.single.dominantColor, placeholder);
    expect(find.text('Fatto!'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(placeholder)), findsOneWidget);
  });

  testWidgets('«Vai all\'armadio» apre l\'armadio e riporta al passo 1', (tester) async {
    var opened = 0;
    await pumpAdd(tester, MemoryWardrobe(), PhotoStore(), onOpenWardrobe: () => opened++);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Maglia');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(find.text('Fatto!'), findsOneWidget);

    await tester.tap(find.text('Vai all\'armadio'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
  });

  testWidgets('«Rifai» chiede un\'altra foto e prosegue con quella', (tester) async {
    var picks = 0;
    var checks = 0;
    await pumpAdd(
      tester,
      MemoryWardrobe(),
      PhotoStore(),
      pickPhotos: ({required bool camera}) async {
        picks++;
        return [png];
      },
      // La prima foto è mossa, la seconda va bene.
      checkQuality: (_) async => ++checks == 1 ? quality(issues: ['Foto mossa']) : quality(),
    );
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Foto da migliorare'), findsOneWidget);

    await tester.tap(find.text('Rifai'));
    await tester.pumpAndSettle();
    expect(picks, 2);
    expect(checks, 2);
    expect(find.text('Foto da migliorare'), findsNothing);
    expect(find.text('Passo 2 di 3 · Controlla i dati'), findsOneWidget);
  });

  Item filler(int n) => Item.fromJson(itemJson('capo$n', name: 'Capo $n'));

  testWidgets('con meno di 10 capi si vedono i consigli per la foto', (tester) async {
    await pumpAdd(tester, MemoryWardrobe([filler(1), filler(2)]), PhotoStore());
    expect(find.text('Consigli per una buona foto'), findsOneWidget);
  });

  testWidgets('con 10 capi i consigli non si vedono più', (tester) async {
    await pumpAdd(tester, MemoryWardrobe([for (var i = 0; i < 10; i++) filler(i)]), PhotoStore());
    expect(find.text('Consigli per una buona foto'), findsNothing);
  });

  testWidgets('il conteggio dei capi sale a ogni salvataggio: al decimo capo i consigli spariscono', (tester) async {
    final wardrobe = MemoryWardrobe([for (var i = 0; i < 9; i++) filler(i)]);
    await pumpAdd(tester, wardrobe, PhotoStore());
    expect(find.text('Consigli per una buona foto'), findsOneWidget);

    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await typeName(tester, 'Decimo');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aggiungi altri capi'));
    await tester.pumpAndSettle();

    expect(wardrobe.items, hasLength(10));
    expect(find.text('Consigli per una buona foto'), findsNothing);
  });
}
