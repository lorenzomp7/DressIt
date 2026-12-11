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
    // L'ultimo giorno indossato non si salva: si calcola dallo storico (vedi local_wardrobe_database_test.dart).
    expect(row.containsKey('last_worn_at'), isFalse);
    expect(row.containsKey('wear_count'), isFalse);
    expect(row.containsKey('wearCount'), isFalse);
    final restored = LocalWardrobeRepository.itemFromRowForTest(row);
    expect(restored.id, item.id);
    expect(restored.colors, item.colors);
    expect(restored.seasons, item.seasons);
    expect(restored.tags, item.tags);
    expect(restored.warmth, item.warmth);
  });

  test('la riga locale conserva lo stato; senza stato o con uno sconosciuto è disponibile', () {
    final borrowed = Item.fromJson({
      'id': 's-1',
      'name': 'Giacca',
      'category': 'outerwear',
      'warmth': 3,
      'createdAt': '2026-12-09T10:00:00Z',
      'status': 'prestato',
    });
    final row = LocalWardrobeRepository.rowForTest(borrowed);
    expect(row['status'], 'prestato');
    expect(LocalWardrobeRepository.itemFromRowForTest(row).status, itemStatusPrestato);

    expect(LocalWardrobeRepository.itemFromRowForTest({...row}..remove('status')).status, itemStatusDisponibile);
    expect(LocalWardrobeRepository.itemFromRowForTest({...row, 'status': null}).status, itemStatusDisponibile);
    expect(LocalWardrobeRepository.itemFromRowForTest({...row, 'status': 'perso'}).status, itemStatusDisponibile);
  });

  test('la riga locale conserva il colore segnaposto, anche quando manca', () {
    final colored = Item.fromJson({
      'id': 'local-2',
      'imageUrl': '/photos/local-2.jpg',
      'name': 'Maglione',
      'category': 'top',
      'warmth': 4,
      'createdAt': '2026-12-09T10:00:00Z',
      'dominantColor': 0xFF993333,
    });
    final row = LocalWardrobeRepository.rowForTest(colored, imagePath: '/data/foto/local-2.jpg');
    expect(row['dominant_color'], 0xFF993333);
    expect(row['image_path'], '/data/foto/local-2.jpg');
    final restored = LocalWardrobeRepository.itemFromRowForTest(row);
    expect(restored.dominantColor, 0xFF993333);
    expect(restored.imageUrl, '/data/foto/local-2.jpg');

    final plainRow = LocalWardrobeRepository.rowForTest(Item.fromJson({
      'id': 'local-3',
      'name': 'Gonna',
      'category': 'bottom',
      'warmth': 2,
      'createdAt': '2026-12-09T10:00:00Z',
    }));
    expect(plainRow['dominant_color'], isNull);
    expect(LocalWardrobeRepository.itemFromRowForTest(plainRow).dominantColor, isNull);
  });
}
