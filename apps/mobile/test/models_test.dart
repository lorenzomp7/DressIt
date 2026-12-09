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

  test('copyWith conserva il colore e lo imposta; editableJson non lo manda al server', () {
    final item = Item.fromJson(itemJson('1'));
    final colored = item.copyWith(dominantColor: 0xFFCC8844);
    expect(colored.dominantColor, 0xFFCC8844);
    expect(colored.copyWith(name: 'Altro').dominantColor, 0xFFCC8844);
    expect(colored.editableJson().containsKey('dominantColor'), isFalse);
  });
}
