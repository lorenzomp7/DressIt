import 'package:dressit/models.dart';
import 'package:dressit/stylist/warmth_defaults.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('i tipi noti hanno il calore della tabella', () {
    const table = {
      1: ['canotta', 'shorts', 'sandali'],
      2: ['t-shirt', 'polo', 'camicia', 'gonna'],
      3: ['felpa', 'jeans', 'pantaloni', 'scarpe'],
      4: ['maglione', 'giacca', 'trench', 'stivaletti'],
      5: ['piumino', 'cappotto', 'parka'],
    };
    for (final entry in table.entries) {
      for (final type in entry.value) {
        expect(suggestedWarmth('top', type), entry.key, reason: type);
      }
    }
  });

  test('il tipo si normalizza come nelle regole: maiuscole, spazi, 40 caratteri', () {
    expect(suggestedWarmth('outerwear', '  PIUMINO '), 5);
    expect(suggestedWarmth('top', 'T-Shirt'), 2);
    expect(suggestedWarmth('top', 'Maglione'), 4);
    // Con la chiave già normalizzata dalle regole il risultato è lo stesso.
    expect(suggestedWarmth('top', subcategoryKey('  Felpa  ')), 3);
  });

  test('senza tipo noto vale 3 per ogni categoria, capispalla compresi', () {
    for (final category in ['top', 'bottom', 'dress', 'shoes', 'accessory', 'bag', 'outerwear']) {
      expect(suggestedWarmth(category, ''), 3, reason: category);
      expect(suggestedWarmth(category, 'qualcosa di strano'), 3, reason: category);
    }
    expect(suggestedWarmth('outerwear', 'mantella'), 3);
    // La categoria «Sopra» con tipo vuoto resta 3: è il valore di partenza di «Aggiungi capi».
    expect(suggestedWarmth('top', ''), 3);
  });

  test('un tipo noto vince sulla categoria', () {
    expect(suggestedWarmth('shoes', 'sandali'), 1);
    expect(suggestedWarmth('shoes', 'stivaletti'), 4);
    expect(suggestedWarmth('bottom', 'gonna'), 2);
  });
}
