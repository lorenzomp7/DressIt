import 'package:dressit/ai/edited_fields.dart';
import 'package:dressit/models.dart';
import 'package:flutter_test/flutter_test.dart';

Item _item({String category = 'bottom', String subcategory = 'jeans', List<String> colors = const [], int? dominant}) =>
    Item(
      id: 'a',
      imageUrl: '',
      name: 'Prova',
      category: category,
      subcategory: subcategory,
      colors: colors,
      pattern: '',
      material: '',
      seasons: const [],
      formality: 'casual',
      warmth: 3,
      tags: const [],
      description: '',
      lastWornAt: null,
      createdAt: '2026-01-01T00:00:00Z',
      dominantColor: dominant,
    );

void main() {
  const ai = {'v': 1, 'category': 'bottom', 'subcategory': 'jeans', 'colour': 'denim'};

  test('senza proposta nessun campo è corretto', () {
    expect(editedFieldsFor(null, _item()), isEmpty);
    expect(editedFieldsFor(const {}, _item(category: 'top')), isEmpty);
  });

  test('uguale alla proposta: niente; tornare al valore proposto non è una correzione', () {
    expect(editedFieldsFor(ai, _item(colors: ['denim'])), isEmpty);
    expect(editedFieldsFor(ai, _item(subcategory: '  Jeans ', colors: ['Denim'])), isEmpty);
  });

  test('categoria, tipo e colore cambiati, in ordine alfabetico', () {
    expect(editedFieldsFor(ai, _item(category: 'top', subcategory: 'maglione', colors: ['rosso'])),
        ['category', 'colour', 'subcategory']);
    expect(editedFieldsFor(ai, _item(category: 'top', colors: ['denim'])), ['category']);
    expect(editedFieldsFor(ai, _item(subcategory: 'skinny', colors: ['denim'])), ['subcategory']);
  });

  test('il colore senza testo scritto vale quello della foto', () {
    expect(editedFieldsFor(ai, _item(dominant: 0xFF4F6D8F)), isEmpty);
    expect(editedFieldsFor(ai, _item(dominant: 0xFFC62828)), ['colour']);
    expect(editedFieldsFor(ai, _item()), ['colour']);
  });

  test('si confrontano solo i campi proposti', () {
    expect(editedFieldsFor(const {'category': 'bottom'}, _item(subcategory: 'altro', colors: ['rosso'])), isEmpty);
    expect(editedFieldsFor(const {'category': 'bottom'}, _item(category: 'top')), ['category']);
  });
}
