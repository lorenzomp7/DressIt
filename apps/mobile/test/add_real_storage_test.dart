// «Aggiungi capi» con lo storage vero: SQLite (ffi, in memoria), savePhoto del passo 5 e una cartella temporanea.
// Controlla che nel database finisca solo il nome del file, che il file non abbia metadati, che gli id non
// collidano e che eliminare un capo cancelli la sua foto e solo quella.
import 'dart:io';
import 'dart:typed_data';

import 'package:dressit/app.dart';
import 'package:dressit/photo_metadata.dart';
import 'package:dressit/screens/add.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/storage/photo_files.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'add_flow_test.dart' show goodQuality, nameField;
import 'memory_wardrobe.dart';

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository repository;
  late Uint8List clean;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = Directory.systemTemp.createTempSync('reale_foto_');
    _dir = photos.path;
    repository = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    clean = cleanPhoto(Uint8List.fromList(img.encodeJpg(img.Image(width: 16, height: 16))));
  });

  tearDown(() async {
    await database.close();
    photos.deleteSync(recursive: true);
  });

  /// Lascia girare il ciclo vero degli eventi (file e SQLite) finché [done] è vero.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(done(), isTrue, reason: 'operazione non terminata');
  }

  Future<void> pumpAdd(WidgetTester tester, {Future<String> Function(Uint8List, {required String id})? savePhoto}) async {
    // Il database si apre fuori dall'orologio finto: l'apertura vera usa un isolate e porte reali.
    await tester.runAsync(() => database.instance);
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      repository,
      child: MaterialApp(
        home: Scaffold(
          body: AddScreen(
            photos: ({required bool camera}) async => [clean],
            checkQuality: goodQuality,
            savePhoto: savePhoto ?? (bytes, {required id}) => savePhotoIn(bytes, id),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<List<Map<String, Object?>>> rows() async =>
      (await database.instance).query('items', columns: ['id', 'image_path'], orderBy: 'created_at');

  testWidgets('salvataggio vero: nel database solo <id>.jpg, il file è pulito, la lettura dà il percorso assoluto',
      (tester) async {
    await pumpAdd(tester);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.enterText(nameField(), 'Camicia');
    await tester.pump();
    await tester.tap(find.text('Salva'));
    await tester.pump();
    await waitFor(tester, () => find.text('Fatto!').evaluate().isNotEmpty);

    final stored = (await tester.runAsync(rows))!;
    expect(stored, hasLength(1));
    final id = stored.single['id']! as String;
    expect(id, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(stored.single['image_path'], '$id.jpg');

    final file = File(p.join(photos.path, '$id.jpg'));
    expect(file.existsSync(), isTrue);
    expect(hasPhotoMetadata(file.readAsBytesSync()), isFalse);
    expect(photos.listSync(), hasLength(1));

    final item = (await tester.runAsync(() => repository.getItem(id)))!;
    expect(item.imageUrl, file.path);
    expect(item.name, 'Camicia');
  });

  testWidgets('due capi di seguito: id diversi, due file, e eliminare il primo lascia la foto del secondo',
      (tester) async {
    for (final name in ['Uno', 'Due']) {
      await pumpAdd(tester);
      await tester.tap(find.text('Scatta foto'));
      await tester.pumpAndSettle();
      await tester.enterText(nameField(), name);
      await tester.pump();
      await tester.tap(find.text('Salva'));
      await tester.pump();
      await waitFor(tester, () => find.text('Fatto!').evaluate().isNotEmpty);
      // Un secondo giro: la schermata si ricostruisce da zero, come riaprendo «Aggiungi».
      await tester.pumpWidget(const SizedBox());
    }
    final stored = (await tester.runAsync(rows))!;
    expect(stored, hasLength(2));
    expect(stored[0]['id'], isNot(stored[1]['id']));
    expect(photos.listSync(), hasLength(2));

    final firstId = stored.first['id']! as String;
    final secondId = stored.last['id']! as String;
    expect(await tester.runAsync(() => repository.deleteItem(firstId)), isTrue);
    expect(File(p.join(photos.path, '$firstId.jpg')).existsSync(), isFalse);
    expect(File(p.join(photos.path, '$secondId.jpg')).existsSync(), isTrue);
  });

  testWidgets('foto con metadati: savePhoto la rifiuta, errore, nessuna riga e nessun file', (tester) async {
    final withExif = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x04, 0x00, 0x00, ...clean.sublist(2)]);
    await tester.runAsync(() => database.instance);
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      repository,
      child: MaterialApp(
        home: Scaffold(
          body: AddScreen(
            photos: ({required bool camera}) async => [withExif],
            checkQuality: goodQuality,
            savePhoto: (bytes, {required id}) => savePhotoIn(bytes, id),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.enterText(nameField(), 'Camicia');
    await tester.pump();
    await tester.tap(find.text('Salva'));
    await tester.pump();
    await waitFor(tester, () => find.text('Salvataggio non riuscito. Riprova.').evaluate().isNotEmpty);

    expect(await tester.runAsync(rows), isEmpty);
    expect(photos.listSync(), isEmpty);
  });

  // Tolto: il test con DROP TABLE (database che fallisce davvero) restava bloccato in testWidgets con sqflite
  // ffi reale. Il rollback della foto è coperto da add_flow_test.dart con MemoryWardrobe.failSave.

  // «Scarta capo» che non scrive nulla è coperto da add_flow_test.dart (stesso controllo, senza database vero:
  // una query sqflite lasciata in sospeso a fine test fa fallire testWidgets per il timer pendente).

  testWidgets('schermo stretto (320 px, testo grande): i pulsanti del passo 2 restano raggiungibili', (tester) async {
    final wardrobe = MemoryWardrobe();
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: MaterialApp(
        home: Scaffold(
          body: AddScreen(
            photos: ({required bool camera}) async => [clean],
            checkQuality: goodQuality,
            savePhoto: (bytes, {required id}) async => '/non/usato/$id.jpg',
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'nessun overflow o errore di layout');
    expect(find.text('Salva'), findsOneWidget);
    expect(find.text('Indietro'), findsOneWidget);
    // «Scarta capo» sta nella pagina, sotto la foto: con il testo grande si raggiunge scorrendo.
    await tester.scrollUntilVisible(find.text('Scarta capo'), 100, scrollable: find.byType(Scrollable).first);
    expect(find.text('Scarta capo').hitTestable(), findsOneWidget);
  });
}

/// La vera savePhoto del passo 5 sulla cartella temporanea della prova.
Future<String> savePhotoIn(Uint8List bytes, String id) => savePhoto(bytes, id: id, photosDirectory: () async => _dir);

String _dir = '';
