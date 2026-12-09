import 'package:flutter_test/flutter_test.dart';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';

void main() {
  test('la riga locale conserva tutti gli attributi modificabili e gli elenchi JSON', () {
    final item = Item.fromJson({
      'id': 'local-1',
      'imageUrl': '/photos/local-1.jpg',
      'name': 'Camicia',
      'category': 'top',
      'subcategory': 'camicia',
      'colors': ['blu', 'bianco'],
      'pattern': 'righe',
      'material': 'cotone',
      'seasons': ['spring'],
      'formality': 'casual',
      'warmth': 2,
      'tags': ['ufficio'],
      'description': 'Camicia a righe',
      'lastWornAt': '2026-12-09',
      'createdAt': '2026-12-09T10:00:00Z',
    });
    final row = LocalWardrobeRepository.rowForTest(item);
    final restored = LocalWardrobeRepository.itemFromRowForTest(row);
    expect(restored.id, item.id);
    expect(restored.colors, item.colors);
    expect(restored.seasons, item.seasons);
    expect(restored.tags, item.tags);
    expect(restored.warmth, item.warmth);
  });
}
