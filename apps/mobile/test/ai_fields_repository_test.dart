// Proposta dell'AI, campi corretti e dettagli (marca, taglia, note, cura) sul database SQLite vero. Dati sintetici.
import 'dart:convert';
import 'dart:io';

import 'package:dressit/ai/ai_channel.dart';
import 'package:dressit/ai/garment_labeler.dart';
import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

Item testItem(String id, [Map<String, dynamic> overrides = const {}]) => Item.fromJson({...itemJson(id), ...overrides});

GarmentSuggestion jeansSuggestion() => suggestFromLabels(
      const [ImageLabel('Jeans', 0.9)],
      dominantColor: 0xFF4F6D8F, // famiglia denim
    );

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('ai_campi_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
  });
  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<Map<String, Object?>> row(String id) async =>
      ((await database.instance).query('items', where: 'id = ?', whereArgs: [id])).then((r) => r.single);

  Item jeans(String id, {String category = 'bottom', String subcategory = 'jeans', List<String> colors = const ['denim']}) =>
      testItem(id, {'category': category, 'subcategory': subcategory, 'colors': colors});

  test('alla creazione la proposta si scrive e edited_fields resta vuoto', () async {
    await wardrobe.saveItem(jeans('a'), suggestion: jeansSuggestion());
    final r = await row('a');
    final ai = jsonDecode(r['ai_attributes']! as String) as Map;
    expect(ai['category'], 'bottom');
    expect(ai['subcategory'], 'jeans');
    expect(ai['colour'], 'denim');
    expect(r['edited_fields'], '[]');
  });

  test('correggere la categoria la mette in edited_fields; tornare al valore proposto la toglie', () async {
    await wardrobe.saveItem(jeans('a'), suggestion: jeansSuggestion());
    await wardrobe.saveItem(jeans('a', category: 'top'));
    expect(jsonDecode((await row('a'))['edited_fields']! as String), ['category']);
    await wardrobe.saveItem(jeans('a', category: 'top', subcategory: 'maglione', colors: ['rosso']));
    expect(jsonDecode((await row('a'))['edited_fields']! as String), ['category', 'colour', 'subcategory']);
    await wardrobe.saveItem(jeans('a'));
    expect(jsonDecode((await row('a'))['edited_fields']! as String), isEmpty);
  });

  test('un aggiornamento non sovrascrive ai_attributes; una proposta su un capo esistente non conta', () async {
    await wardrobe.saveItem(jeans('a'), suggestion: jeansSuggestion());
    final original = (await row('a'))['ai_attributes'];
    await wardrobe.saveItem(jeans('a', subcategory: 'skinny'));
    expect((await row('a'))['ai_attributes'], original);
    // Un'altra proposta su un capo già presente viene ignorata.
    await wardrobe.saveItem(jeans('a'), suggestion: suggestFromLabels(const [ImageLabel('Dress', 0.9)]));
    expect((await row('a'))['ai_attributes'], original);
    // Un capo esistente senza proposta non ne riceve una.
    await wardrobe.saveItem(testItem('b'));
    await wardrobe.saveItem(testItem('b'), suggestion: jeansSuggestion());
    expect((await row('b'))['ai_attributes'], isNull);
    expect((await row('b'))['edited_fields'], '[]');
  });

  test('un capo senza proposta ha ai_attributes NULL e edited_fields \'[]\' anche se lo modifichi', () async {
    await wardrobe.saveItem(testItem('a'));
    await wardrobe.saveItem(testItem('a', {'category': 'shoes'}));
    expect((await row('a'))['ai_attributes'], isNull);
    expect((await row('a'))['edited_fields'], '[]');
  });

  test('removeItem + restoreItem conservano le sei colonne', () async {
    await wardrobe.saveItem(
      jeans('a', category: 'top').withDetails(brand: 'Marca', size: 'M', notes: 'Nota', care: 'Cura'),
      suggestion: jeansSuggestion(),
    );
    final before = await row('a');
    expect(before['edited_fields'], '["category"]');
    final deleted = await wardrobe.removeItem('a');
    expect(await wardrobe.restoreItem(deleted!), isTrue);
    final after = await row('a');
    for (final c in ['brand', 'size', 'notes', 'care', 'ai_attributes', 'edited_fields']) {
      expect(after[c], before[c], reason: c);
    }
    expect(after['brand'], 'Marca');
    expect(after, before);
  });

  test('aiCorrections: 4 capi con proposta e 1 corretto, 25% sulla categoria; senza proposta esclusi', () async {
    for (final id in ['a', 'b', 'c', 'd']) {
      await wardrobe.saveItem(jeans(id), suggestion: jeansSuggestion());
    }
    await wardrobe.saveItem(jeans('b', category: 'top'));
    await wardrobe.saveItem(testItem('senza'));
    await wardrobe.saveItem(testItem('senza', {'category': 'shoes'}));
    final byField = {for (final c in await wardrobe.aiCorrections()) c.field: c};
    expect(byField['category']!.proposed, 4);
    expect(byField['category']!.corrected, 1);
    expect(byField['category']!.percent, 25);
    expect(byField['subcategory']!.corrected, 0);
    expect(byField['colour']!.proposed, 4);
  });

  test('aiCorrections: il colore non proposto non si conta, un capo eliminato nemmeno, nessuna proposta = lista vuota', () async {
    expect(await wardrobe.aiCorrections(), isEmpty);
    await wardrobe.saveItem(jeans('a'), suggestion: suggestFromLabels(const [ImageLabel('Jeans', 0.9)]));
    await wardrobe.saveItem(jeans('b'), suggestion: jeansSuggestion());
    var byField = {for (final c in await wardrobe.aiCorrections()) c.field: c};
    expect(byField['colour']!.proposed, 1);
    expect(byField['category']!.proposed, 2);
    final deleted = await wardrobe.removeItem('b');
    await wardrobe.purgeDeleted(deleted!);
    byField = {for (final c in await wardrobe.aiCorrections()) c.field: c};
    expect(byField['category']!.proposed, 1);
    expect(byField.containsKey('colour'), isFalse);
  });

  test('marca, taglia, note e cura si salvano e si rileggono; vuoti tornano null; lunghezze rispettate', () async {
    await wardrobe.saveItem(testItem('a').withDetails(brand: ' Marca ', size: 'XL', notes: 'n' * 600, care: ''));
    final read = (await wardrobe.getItem('a'))!;
    expect(read.brand, 'Marca');
    expect(read.size, 'XL');
    expect(read.notes!.length, maxNotesLength);
    expect(read.care, isNull);
    expect((await row('a'))['care'], isNull);
    await wardrobe.saveItem(read.withDetails());
    final cleared = (await wardrobe.getItem('a'))!;
    expect([cleared.brand, cleared.size, cleared.notes, cleared.care], [null, null, null, null]);
    // Gli altri aggiornamenti non toccano i dettagli.
    await wardrobe.saveItem(read.withDetails(brand: 'B'));
    await wardrobe.saveItem((await wardrobe.getItem('a'))!.withLove(2));
    expect((await wardrobe.getItem('a'))!.brand, 'B');
  });
}
