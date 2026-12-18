import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dressit/ai/ai_channel.dart';
import 'package:dressit/ai/garment_labeler.dart';
import 'package:dressit/models.dart';
import 'package:dressit/photo_color.dart';
import 'package:dressit/stylist/colour_harmony.dart';
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

class _Source implements ImageLabelSource {
  _Source(this.run);
  final Future<List<ImageLabel>> Function() run;
  @override
  Future<List<ImageLabel>> labels(Uint8List jpeg) => run();
}

List<ImageLabel> _l(Map<String, double> m) => [for (final e in m.entries) ImageLabel(e.key, e.value)];

void main() {
  test('la mappa usa solo categorie dell\'app e le etichette elencate dal piano', () {
    const expected = [
      'Jeans', 'Shorts', 'Leggings', 'Tights', 'Dress', 'Gown', 'Sari', 'Jacket', 'Blazer', 'Outerwear', 'Tuxedo',
      'Jersey', 'Polo', 'Shoe', 'Sneakers', 'Hat', 'Cap', 'Beanie', 'Scarf', 'Tie', 'Sunglasses', 'Glasses',
      'Necklace', 'Bracelet', 'Bangle', 'Ring', 'Jewellery', 'Handbag', 'Bag', 'Umbrella',
    ];
    expect(clothingLabels.keys.toSet(), expected.toSet());
    for (final e in clothingLabels.entries) {
      expect(categoryLabels.containsKey(e.value.category), isTrue, reason: e.key);
      expect(e.value.subcategory, e.value.subcategory.toLowerCase(), reason: e.key);
    }
  });

  test('Jeans diventa Sotto e jeans', () {
    final s = suggestFromLabels(_l({'Jeans': 0.91, 'Person': 0.99}));
    expect(s.category, 'bottom');
    expect(s.subcategory, 'jeans');
    expect([for (final l in s.labels) l.text], ['Jeans']);
  });

  test('Outerwear dà la categoria ma nessun tipo', () {
    final s = suggestFromLabels(_l({'Outerwear': 0.8}));
    expect(s.category, 'outerwear');
    expect(s.subcategory, isNull);
    expect(s.toAiAttributes().containsKey('subcategory'), isFalse);
  });

  test('Sneakers e Shoe: vince la più specifica anche con confidenza minore', () {
    final s = suggestFromLabels(_l({'Shoe': 0.97, 'Sneakers': 0.6}));
    expect(s.category, 'shoes');
    expect(s.subcategory, 'sneakers');
  });

  test('solo Person, Selfie, Hand: nessuna categoria e nessuna etichetta tenuta', () {
    final s = suggestFromLabels(_l({'Person': 0.99, 'Selfie': 0.9, 'Hand': 0.8, 'Smile': 0.7}));
    expect(s.category, isNull);
    expect(s.subcategory, isNull);
    expect(s.labels, isEmpty);
    expect(jsonEncode(s.toAiAttributes()), isNot(contains('Person')));
  });

  test('sotto 0,5 si ignora; 0,5 esatto vale', () {
    expect(suggestFromLabels(_l({'Jeans': 0.49})).category, isNull);
    expect(suggestFromLabels(_l({'Jeans': 0.5})).category, 'bottom');
  });

  test('a parità di specificità vince la confidenza più alta, poi l\'ordine alfabetico, in modo deterministico', () {
    // Hat e Glasses hanno la stessa specificità.
    expect(suggestFromLabels(_l({'Hat': 0.9, 'Glasses': 0.8})).subcategory, 'cappello');
    expect(suggestFromLabels(_l({'Hat': 0.8, 'Glasses': 0.9})).subcategory, 'occhiali');
    final b = suggestFromLabels(_l({'Hat': 0.8, 'Glasses': 0.8}));
    final c = suggestFromLabels(_l({'Glasses': 0.8, 'Hat': 0.8}));
    expect(b.subcategory, 'occhiali');
    expect(c.subcategory, 'occhiali');
    expect([for (final l in b.labels) l.text], [for (final l in c.labels) l.text]);
  });

  test('il colore viene dai pixel: rosso, denim, grigio', () {
    int pixel(int r, int g, int b) {
      final rgba = <int>[for (var i = 0; i < 100; i++) ...[r, g, b, 255]];
      return placeholderColorFromRgba(rgba, width: 10, height: 10)!;
    }

    expect(suggestFromLabels(_l({'Jeans': 0.9}), dominantColor: pixel(200, 30, 30)).colour, ColourFamily.rosso);
    expect(suggestFromLabels(_l({'Jeans': 0.9}), dominantColor: pixel(79, 109, 143)).colour, ColourFamily.denim);
    expect(suggestFromLabels(_l({'Jeans': 0.9}), dominantColor: pixel(140, 140, 140)).colour, ColourFamily.grigio);
    expect(suggestFromLabels(_l({'Jeans': 0.9})).colour, isNull);
  });

  test('GarmentLabeler: etichette ottime, errore e foto senza capo riconosciuto', () async {
    final good = GarmentLabeler(_Source(() async => _l({'Dress': 0.8})));
    final s = await good.suggest(Uint8List(1), dominantColor: 0xFFC62828);
    expect(s!.category, 'dress');
    expect(s.colour, ColourFamily.rosso);
    final broken = GarmentLabeler(_Source(() async => throw StateError('no')));
    expect(await broken.suggest(Uint8List(1)), isNull);
    final nothing = GarmentLabeler(_Source(() async => _l({'Person': 0.9})));
    expect(await nothing.suggest(Uint8List(1)), isNull);
  });

  test('GarmentLabeler: una sorgente che non risponde dà null dopo il timeout', () {
    fakeAsync((async) {
      final labeler = GarmentLabeler(_Source(() => Completer<List<ImageLabel>>().future), timeout: const Duration(seconds: 5));
      var done = false;
      GarmentSuggestion? result = suggestFromLabels(const []);
      labeler.suggest(Uint8List(1)).then((v) {
        result = v;
        done = true;
      });
      async.elapse(const Duration(seconds: 4));
      expect(done, isFalse);
      async.elapse(const Duration(seconds: 2));
      expect(done, isTrue);
      expect(result, isNull);
    });
  });

  test('toAiAttributes: chiavi permesse, al massimo 5 etichette, confidenza a 2 decimali, poco testo', () {
    final s = suggestFromLabels(
      _l({
        'Jeans': 0.9123, 'Shorts': 0.8, 'Leggings': 0.7, 'Tights': 0.65, 'Dress': 0.6, 'Gown': 0.55, 'Sari': 0.5,
        'Person': 0.99, 'Selfie': 0.9, 'Hand': 0.9,
      }),
      dominantColor: 0xFF4F6D8F,
    );
    final map = s.toAiAttributes();
    expect(map.keys.toSet().difference({'v', 'source', 'category', 'subcategory', 'colour', 'colour_source', 'labels'}), isEmpty);
    expect(map['v'], 1);
    expect(map['source'], 'mlkit-image-labeling-17.0.9');
    expect(map['colour'], 'denim');
    expect(map['colour_source'], 'pixels');
    expect(suggestFromLabels(_l({'Jeans': 0.9})).toAiAttributes().containsKey('colour_source'), isFalse);
    final labels = map['labels']! as List;
    expect(labels.length, 5);
    expect((labels.first as Map)['confidence'], 0.91);
    for (final l in labels) {
      expect((l as Map).keys.toSet(), {'label', 'confidence'});
    }
    final json = jsonEncode(map);
    expect(json.length, lessThan(4000));
    for (final banned in ['Person', 'Selfie', 'Hand', '/', 'path', 'file']) {
      expect(json, isNot(contains(banned)), reason: banned);
    }
  });
}
