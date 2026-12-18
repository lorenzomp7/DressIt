// QA delle voci 85 e 17: casi limite non coperti dagli altri test (testo con emoji, JSON rovinato nel
// database, colonne già presenti a metà, schermi stretti, TalkBack, prompt di Gemini Nano). Dati sintetici.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dressit/ai/ai_channel.dart';
import 'package:dressit/ai/edited_fields.dart';
import 'package:dressit/ai/garment_labeler.dart';
import 'package:dressit/ai/stylist_writer.dart';
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/add.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/storage/migrations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'add_flow_test.dart' show PhotoStore, goodQuality, onePhoto;
import 'fixtures.dart';
import 'local_database_migration_test.dart' show createV1;
import 'memory_wardrobe.dart';

class _Source implements ImageLabelSource {
  @override
  Future<List<ImageLabel>> labels(Uint8List jpeg) async => const [ImageLabel('Jeans', 0.9)];
}

Item _item(String id, [Map<String, dynamic> extra = const {}]) => Item.fromJson({...itemJson(id), ...extra});

// true finché i difetti segnalati nel report QA non sono corretti: poi va tolto e i test restano.
const _bugs = bool.fromEnvironment('QA_SENZA_SKIP') == false;

void main() {
  setUpAll(sqfliteFfiInit);

  group('normalizeDetail e testo Unicode', () {
    test('emoji e accenti: il limite non spezza mai una coppia surrogata', () {
      for (final max in [20, 21, 60, 200]) {
        final out = normalizeDetail('a${'😀' * 300}', max)!;
        expect(out.length, lessThanOrEqualTo(max));
        // Una coppia spezzata lascerebbe un surrogato alto in fondo: testo non valido (UTF-8 rotto).
        final last = out.codeUnitAt(out.length - 1);
        expect(last >= 0xD800 && last <= 0xDBFF, isFalse, reason: 'max $max: surrogato spezzato');
      }
    }, skip: _bugs ? 'BUG noto: normalizeDetail usa substring su unità UTF-16 e può lasciare mezza emoji (vedi report QA)' : false);

    test('accenti e caratteri combinati dentro il limite restano interi', () {
      expect(normalizeDetail('Più è così', 60), 'Più è così');
      expect(normalizeDetail('\u00A0 \t', 20), isNull, reason: 'solo spazi (anche non-breaking/tab) = vuoto');
    });

    test('limiti esatti: 60/20/500/200 passano, uno in più è tagliato', () {
      expect(normalizeDetail('a' * 60, maxBrandLength), 'a' * 60);
      expect(normalizeDetail('a' * 61, maxBrandLength), 'a' * 60);
      expect(normalizeDetail('a' * 21, maxSizeLength), 'a' * 20);
      expect(normalizeDetail('a' * 501, maxNotesLength), 'a' * 500);
      expect(normalizeDetail('a' * 201, maxCareLength), 'a' * 200);
      expect(normalizeDetail(42, 10), isNull);
      expect(normalizeDetail(null, 10), isNull);
    });
  });

  group('editedFieldsFor', () {
    Item i({String category = 'bottom', String subcategory = 'jeans', List<String> colors = const ['denim'], int? dominant}) =>
        _item('x', {'category': category, 'subcategory': subcategory, 'colors': colors, 'dominantColor': dominant});
    const ai = {'v': 1, 'category': 'bottom', 'subcategory': 'jeans', 'colour': 'denim'};

    test('sottotipo con maiuscole, spazi e a capo ai lati non conta come correzione', () {
      expect(editedFieldsFor(ai, i(subcategory: ' JEANS\n')), isEmpty);
      expect(editedFieldsFor(ai, i(subcategory: 'Jeans slim')), ['subcategory']);
    });

    test('un colore scritto che non è una famiglia nota (o nessun colore) è una correzione', () {
      expect(editedFieldsFor(ai, i(colors: ['azzurrino-boh'])), ['colour']);
      expect(editedFieldsFor(ai, i(colors: [])), ['colour']);
    });

    test('proposta senza colore: il colore non viene mai segnato corretto', () {
      expect(editedFieldsFor(const {'category': 'bottom', 'subcategory': 'jeans'}, i(colors: ['rosso'])), isEmpty);
    });

    test('campi della proposta che non sono testo si ignorano, niente eccezioni', () {
      expect(editedFieldsFor(const {'category': 3, 'subcategory': null, 'colour': []}, i(category: 'top')), isEmpty);
    });
  });

  group('database vero', () {
    late LocalDatabase database;
    late Directory photos;
    late LocalWardrobeRepository wardrobe;

    setUp(() async {
      database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
      photos = await Directory.systemTemp.createTemp('qa_ai_');
      wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    });
    tearDown(() async {
      await database.close();
      await photos.delete(recursive: true);
    });

    Future<Map<String, Object?>> row(String id) async =>
        (await (await database.instance).query('items', where: 'id = ?', whereArgs: [id])).single;

    test('note, marca e cura con emoji e a capo si salvano e si rileggono uguali (entro i limiti)', () async {
      final notes = 'Regalo 🎁 di Zoë\nsecondo rigo ${'é' * 100}';
      await wardrobe.saveItem(_item('a', {'brand': 'Maison 🧵', 'notes': notes, 'care': '30° ✓'}));
      final back = (await wardrobe.getItem('a'))!;
      expect(back.brand, 'Maison 🧵');
      expect(back.notes, notes);
      expect(back.care, '30° ✓');
    });

    test('una nota lunga fatta di emoji si salva nel database senza errori', () async {
      await wardrobe.saveItem(_item('a', {'notes': 'a${'😀' * 400}', 'brand': 'a${'😀' * 100}'}));
      final back = (await wardrobe.getItem('a'))!;
      expect(back.notes!.length, lessThanOrEqualTo(maxNotesLength));
    });

    test('ai_attributes rovinato (non JSON, lista, vuoto) non rompe il salvataggio né le statistiche', () async {
      await wardrobe.saveItem(_item('a'));
      final db = await database.instance;
      for (final bad in ['non json', '[]', '', '{"category": 5}', 'null']) {
        await db.update('items', {'ai_attributes': bad, 'edited_fields': '["category"]'}, where: "id = 'a'");
        await wardrobe.saveItem(_item('a', {'name': 'Rinominato'}));
        expect((await row('a'))['ai_attributes'], bad, reason: 'non si tocca: $bad');
        await wardrobe.aiCorrections();
      }
      await db.update('items', {'ai_attributes': '{"category":"top"}', 'edited_fields': 'rotto'}, where: "id = 'a'");
      final corrections = await wardrobe.aiCorrections();
      expect(corrections.single.proposed, 1);
      expect(corrections.single.corrected, 0);
    });

    test('ai_attributes: solo chiavi ammesse, niente percorsi né etichette vietate, sotto i 4000 caratteri', () async {
      final suggestion = suggestFromLabels(const [
        ImageLabel('Person', 0.99),
        ImageLabel('Selfie', 0.98),
        ImageLabel('Hand', 0.97),
        ImageLabel('Face', 0.96),
        ImageLabel('Jeans', 0.9),
        ImageLabel('Shorts', 0.8),
        ImageLabel('Jacket', 0.7),
        ImageLabel('Shoe', 0.6),
        ImageLabel('Hat', 0.55),
        ImageLabel('Scarf', 0.51),
        ImageLabel('Tie', 0.5),
      ], dominantColor: 0xFF4F6D8F);
      await wardrobe.saveItem(_item('a', {'subcategory': 'jeans', 'colors': ['denim']}), suggestion: suggestion);
      final raw = (await row('a'))['ai_attributes']! as String;
      expect(raw.length, lessThan(4000));
      final json = jsonDecode(raw) as Map<String, dynamic>;
      expect(json.keys.toSet().difference({'v', 'source', 'category', 'subcategory', 'colour', 'labels'}), isEmpty);
      expect((json['labels'] as List).length, 5);
      for (final banned in ['Person', 'Selfie', 'Hand', 'Face', '/', '.jpg', 'file:', 'content:']) {
        expect(raw, isNot(contains(banned)), reason: banned);
      }
      expect(raw, isNot(contains(photos.path)));
    });

    test('Annulla dell\'eliminazione: le sei colonne tornano identiche, anche con campi corretti', () async {
      await wardrobe.saveItem(_item('a', {'category': 'bottom', 'subcategory': 'jeans', 'colors': ['denim'], 'brand': 'B', 'size': 'M', 'notes': 'n', 'care': 'c'}),
          suggestion: suggestFromLabels(const [ImageLabel('Jeans', 0.9)], dominantColor: 0xFF4F6D8F));
      await wardrobe.saveItem(_item('a', {'category': 'bottom', 'subcategory': 'skinny', 'colors': ['rosso'], 'brand': 'B', 'size': 'M', 'notes': 'n', 'care': 'c'}));
      final before = await row('a');
      expect(jsonDecode(before['edited_fields']! as String), ['colour', 'subcategory']);
      final deleted = await wardrobe.removeItem('a');
      expect(deleted, isNotNull);
      expect(await wardrobe.restoreItem(deleted!), isTrue);
      final after = await row('a');
      for (final c in ['brand', 'size', 'notes', 'care', 'ai_attributes', 'edited_fields']) {
        expect(after[c], before[c], reason: c);
      }
    });
  });

  group('migrazione 15 con colonne già presenti', () {
    test('solo alcune delle sei colonne esistono già: le altre si aggiungono, i dati restano', () async {
      final dir = Directory.systemTemp.createTempSync('qa_mig_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = p.join(dir.path, 'd.db');
      final db = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(version: 1, onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'), onCreate: createV1));
      await applyMigrations(db, from: 1, to: 14);
      await db.execute('ALTER TABLE items ADD COLUMN brand TEXT');
      await db.execute("ALTER TABLE items ADD COLUMN edited_fields TEXT NOT NULL DEFAULT '[\"category\"]'");
      await db.insert('items', {
        'id': 'a', 'image_path': 'a.jpg', 'name': 'A', 'category': 'top', 'subcategory': 'x', 'colors': '[]',
        'pattern': '', 'material': '', 'seasons': '[]', 'formality': 'casual', 'warmth': 3, 'tags': '[]',
        'description': '', 'created_at': 't', 'updated_at': 't', 'brand': 'Mia marca',
      });
      await db.execute('PRAGMA user_version = 14');
      await db.close();

      final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
      addTearDown(database.close);
      final opened = await database.instance;
      final names = [for (final c in await opened.rawQuery('PRAGMA table_info(items)')) c['name']];
      expect(names, containsAll(['brand', 'size', 'notes', 'care', 'ai_attributes', 'edited_fields']));
      final r = (await opened.query('items')).single;
      expect(r['brand'], 'Mia marca');
      expect(r['edited_fields'], '["category"]', reason: 'un valore già scritto non si sovrascrive');
    });
  });

  group('prompt di Gemini Nano', () {
    test('con la sola temperatura percepita il prompt non contiene «null»', () {
      final prompt = nanoPrompt(const ProposalTextInput(
        items: [(name: 'Maglia', category: 'Sopra', colour: null)],
        feelsC: 10,
      ));
      expect(prompt, isNot(contains('null')), reason: 'minima/massima mancanti finiscono nel testo');
    }, skip: _bugs ? 'BUG noto: con feelsC ma senza minC/maxC il prompt dice «minima null, massima null» (vedi report QA)' : false);

    test('mai città, coordinate o luogo: il tipo di dato non ha nemmeno il campo', () {
      final fields = [for (final f in ['place', 'city', 'lat', 'lon', 'latitude', 'longitude']) f];
      final source = File('lib/ai/stylist_writer.dart').readAsStringSync();
      final classBody = source.substring(source.indexOf('class ProposalTextInput'), source.indexOf('abstract interface class StylistWriter'));
      for (final f in fields) {
        expect(RegExp('\\b$f\\b', caseSensitive: false).hasMatch(classBody.replaceAll(RegExp(r'///.*'), '')), isFalse, reason: f);
      }
    });

    test('nessuna rete in più: lib/ai non importa dart:io, http né i pacchetti di rete', () {
      for (final f in Directory('lib/ai').listSync().whereType<File>()) {
        final code = f.readAsStringSync();
        for (final banned in ['dart:io', 'package:http', 'HttpClient', 'Socket', 'dio']) {
          expect(code, isNot(contains(banned)), reason: '${f.path} $banned');
        }
      }
    });

    test('pubspec.yaml e pubspec.lock: nessun pacchetto google_mlkit_*, firebase_* o workmanager', () {
      for (final name in ['pubspec.yaml', 'pubspec.lock']) {
        final text = File(name).readAsStringSync();
        for (final banned in ['google_mlkit', 'firebase_', 'workmanager', 'google_generative_ai']) {
          expect(text, isNot(contains(banned)), reason: '$name $banned');
        }
      }
    });
  });

  group('schermate strette, testo grande, TalkBack', () {
    void narrow(WidgetTester tester) {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    Widget scaled(Widget child, double scale) => MediaQuery(
          data: MediaQueryData(size: const Size(320, 640), textScaler: TextScaler.linear(scale)),
          child: child,
        );

    testWidgets('scheda capo, «Dettagli»: 320 px e testo 2x senza overflow, con testi lunghi', (tester) async {
      narrow(tester);
      final w = MemoryWardrobe([
        _item('1', {'name': 'Maglione', 'brand': 'M' * 60, 'size': 'XXL' * 6, 'notes': 'nota ' * 100, 'care': 'cura ' * 40}),
      ]);
      await tester.pumpWidget(WardrobeScope.scope(
        w,
        child: MaterialApp(
          builder: (c, child) => scaled(child!, 2.0),
          home: ItemScreen(itemId: '1', now: () => DateTime(2026, 12, 11, 9, 30)),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(find.byKey(const ValueKey('dettaglio-cura')), find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('dettaglio-cura')), findsOneWidget);
    });

    testWidgets('scheda capo: «Dettagli» è un\'intestazione e ogni campo ha un nome leggibile da TalkBack', (tester) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(WardrobeScope.scope(
        MemoryWardrobe([_item('1')]),
        child: MaterialApp(home: ItemScreen(itemId: '1', now: () => DateTime(2026, 12, 11, 9, 30))),
      ));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.text('Dettagli')).hasFlag(SemanticsFlag.isHeader), isTrue);
      for (final key in ['dettaglio-marca', 'dettaglio-taglia', 'dettaglio-note', 'dettaglio-cura']) {
        final label = tester.getSemantics(find.byKey(ValueKey(key))).label;
        expect(label.trim(), isNotEmpty, reason: '$key senza etichetta per TalkBack');
      }
      handle.dispose();
    });

    testWidgets('«Aggiungi» con proposta: 320 px, testo 2x, riga «proposti dalla foto» annunciata e senza overflow', (tester) async {
      narrow(tester);
      final handle = tester.ensureSemantics();
      final photos = PhotoStore();
      await tester.pumpWidget(WardrobeScope.scope(
        MemoryWardrobe(),
        child: MaterialApp(
          builder: (c, child) => scaled(child!, 2.0),
          home: Scaffold(
            body: AddScreen(photos: onePhoto, checkQuality: goodQuality, savePhoto: photos.save, labeler: GarmentLabeler(_Source())),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dalla galleria'));
      await tester.pumpAndSettle();
      final hint = find.byKey(const ValueKey('proposti-dalla-foto'));
      await tester.dragUntilVisible(hint, find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(hint, findsOneWidget);
      expect(tester.takeException(), isNull);
      // Il testo è nell'albero semantico dentro una regione «live» (TalkBack lo annuncia).
      var node = tester.getSemantics(hint);
      expect(node.label, contains('proposti dalla foto'));
      SemanticsNode? cursor = node;
      var live = false;
      while (cursor != null) {
        // ignore: deprecated_member_use
        if (cursor.hasFlag(SemanticsFlag.isLiveRegion)) live = true;
        cursor = cursor.parent;
      }
      expect(live, isTrue);
      handle.dispose();
    });
  });
}
