// La descrizione della foto di un capo per TalkBack, costruita solo dai suoi dati. Dati sintetici.
import 'package:dressit/item_description.dart';
import 'package:dressit/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item item({
  String name = '',
  String subcategory = '',
  String category = 'top',
  List<String> colors = const [],
  String pattern = '',
  String material = '',
}) =>
    Item.fromJson({
      ...itemJson('1', category: category),
      'name': name,
      'subcategory': subcategory,
      'colors': colors,
      'pattern': pattern,
      'material': material,
    });

void main() {
  test('caso completo: nome davanti, poi tipo, colori, materiale e fantasia', () {
    expect(itemPhotoDescription(Item.fromJson(itemJson('1', name: 'Maglione blu'))),
        'Maglione blu: maglione blu e bianco di lana, tinta unita');
  });

  test('non usa i tag né la descrizione libera', () {
    final text = itemPhotoDescription(Item.fromJson(itemJson('1', name: 'Maglione blu')));
    expect(text, isNot(contains('morbido')));
    expect(text, isNot(contains('Un maglione')));
  });

  test('senza Tipo la testa è il nome, senza ripeterlo', () {
    expect(itemPhotoDescription(item(name: 'Maglione', colors: ['blu', 'bianco'], material: 'lana', pattern: 'tinta unita')),
        'Maglione blu e bianco di lana, tinta unita');
  });

  test('senza dati la testa è il sostantivo della categoria', () {
    expect(itemPhotoDescription(item(category: 'top')), 'Capo da sopra');
    expect(itemPhotoDescription(item(category: 'bottom')), 'Capo da sotto');
    expect(itemPhotoDescription(item(category: 'dress')), 'Abito');
    expect(itemPhotoDescription(item(category: 'outerwear')), 'Capospalla');
    expect(itemPhotoDescription(item(category: 'shoes')), 'Scarpe');
    expect(itemPhotoDescription(item(category: 'accessory')), 'Accessorio');
    expect(itemPhotoDescription(item(category: 'bag')), 'Borsa');
    expect(itemPhotoDescription(item(category: 'qualcosa')), 'Capo');
  });

  test('colori: uno, due, tre e al massimo tre', () {
    String d(List<String> colors) => itemPhotoDescription(item(subcategory: 'maglione', colors: colors));
    expect(d(['blu']), 'Maglione blu');
    expect(d(['blu', 'bianco']), 'Maglione blu e bianco');
    expect(d(['blu', 'bianco', 'rosso']), 'Maglione blu, bianco e rosso');
    expect(d(['blu', 'bianco', 'rosso', 'verde']), 'Maglione blu, bianco e rosso');
  });

  test('maiuscole e spazi: colori minuscoli, spazi ridotti, prima lettera maiuscola', () {
    expect(itemPhotoDescription(item(subcategory: '  maglione   a   coste ', colors: [' BLU '], material: 'LANA')),
        'Maglione a coste blu di lana');
  });

  test('un campo molto lungo è tagliato a 40 caratteri', () {
    final text = itemPhotoDescription(item(subcategory: 'maglione', material: 'a' * 200));
    expect(text, 'Maglione di ${'a' * 40}');
  });

  test('il nome uguale al Tipo con maiuscole diverse non si ripete', () {
    expect(itemPhotoDescription(item(name: 'MAGLIONE', subcategory: 'maglione', colors: ['blu'])), 'Maglione blu');
  });
}
