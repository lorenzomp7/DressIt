import 'package:dressit/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test('Item.fromJson legge dominantColor come ARGB', () {
    final item = Item.fromJson({...itemJson('1'), 'dominantColor': 0xFF336699});
    expect(item.dominantColor, 0xFF336699);
  });

  test('Item.fromJson tollera dominantColor assente, nullo o non valido', () {
    expect(Item.fromJson(itemJson('1')).dominantColor, isNull);
    expect(Item.fromJson({...itemJson('1'), 'dominantColor': null}).dominantColor, isNull);
    expect(Item.fromJson({...itemJson('1'), 'dominantColor': '#336699'}).dominantColor, isNull);
    expect(Item.fromJson({...itemJson('1'), 'dominantColor': 1.5}).dominantColor, isNull);
  });

  test('Item.fromJson: stato assente, nullo o sconosciuto = disponibile; i valori validi si leggono', () {
    expect(Item.fromJson(itemJson('1')).status, itemStatusDisponibile);
    expect(Item.fromJson({...itemJson('1'), 'status': null}).status, itemStatusDisponibile);
    expect(Item.fromJson({...itemJson('1'), 'status': 'perso'}).status, itemStatusDisponibile);
    expect(Item.fromJson({...itemJson('1'), 'status': 3}).status, itemStatusDisponibile);
    for (final s in [itemStatusDisponibile, itemStatusLavanderia, itemStatusPrestato, itemStatusArchiviato]) {
      expect(Item.fromJson({...itemJson('1'), 'status': s}).status, s);
    }
    expect(itemStatusLabels.keys, ['disponibile', 'lavanderia', 'prestato', 'archiviato']);
    expect(itemStatusLabels.values, ['Disponibile', 'In lavanderia', 'Prestato', 'Archiviato']);
  });

  test('copyWith: lo stato si cambia e si conserva; uno sconosciuto non entra; editableJson non lo manda', () {
    final item = Item.fromJson({...itemJson('1'), 'status': 'prestato'});
    expect(item.copyWith(name: 'Altro').status, itemStatusPrestato);
    expect(item.copyWith(status: itemStatusLavanderia).status, itemStatusLavanderia);
    expect(item.copyWith(status: 'perso').status, itemStatusDisponibile);
    expect(item.editableJson().containsKey('status'), isFalse);
  });

  test('Item.fromJson legge wearCount; assente, nullo, negativo o non numerico = 0', () {
    expect(Item.fromJson(itemJson('1')).wearCount, 0);
    expect(Item.fromJson({...itemJson('1'), 'wearCount': 4}).wearCount, 4);
    expect(Item.fromJson({...itemJson('1'), 'wearCount': null}).wearCount, 0);
    expect(Item.fromJson({...itemJson('1'), 'wearCount': '4'}).wearCount, 0);
    expect(Item.fromJson({...itemJson('1'), 'wearCount': -2}).wearCount, 0);
  });

  test('copyWith conserva wearCount e lastWornAt; editableJson non li manda', () {
    final item = Item.fromJson({...itemJson('1'), 'wearCount': 3, 'lastWornAt': '2026-12-01'});
    final copy = item.copyWith(name: 'Altro', status: itemStatusPrestato);
    expect(copy.wearCount, 3);
    expect(copy.lastWornAt, '2026-12-01');
    expect(item.editableJson().containsKey('wearCount'), isFalse);
  });

  test('copyWith conserva il colore e lo imposta; editableJson non lo manda al server', () {
    final item = Item.fromJson(itemJson('1'));
    final colored = item.copyWith(dominantColor: 0xFFCC8844);
    expect(colored.dominantColor, 0xFFCC8844);
    expect(colored.copyWith(name: 'Altro').dominantColor, 0xFFCC8844);
    expect(colored.editableJson().containsKey('dominantColor'), isFalse);
  });
}
