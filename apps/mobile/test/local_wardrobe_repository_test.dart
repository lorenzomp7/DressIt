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

  test('la riga locale conserva prezzo, valuta e data; senza colonne o con valori nulli: null, EUR, null', () {
    final item = Item.fromJson({
      'id': 'p-1',
      'name': 'Cappotto',
      'category': 'outerwear',
      'warmth': 5,
      'createdAt': '2026-12-09T10:00:00Z',
      'priceCents': 12990,
      'currency': 'GBP',
      'purchasedOn': '2026-02-28',
    });
    final row = LocalWardrobeRepository.rowForTest(item);
    expect([row['price_cents'], row['currency'], row['purchased_on']], [12990, 'GBP', '2026-02-28']);
    final restored = LocalWardrobeRepository.itemFromRowForTest(row);
    expect([restored.priceCents, restored.currency, restored.purchasedOn], [12990, 'GBP', '2026-02-28']);

    for (final bare in [
      {...row}..remove('price_cents')..remove('currency')..remove('purchased_on'),
      {...row, 'price_cents': null, 'currency': null, 'purchased_on': null},
    ]) {
      final plain = LocalWardrobeRepository.itemFromRowForTest(bare);
      expect([plain.priceCents, plain.currency, plain.purchasedOn], [null, 'EUR', null]);
    }
  });

  test('la riga locale conserva «Non propormelo per ora»; senza colonna o nulla: false', () {
    final paused = Item.fromJson({
      'id': 'z-1',
      'name': 'Sciarpa',
      'category': 'accessory',
      'warmth': 3,
      'createdAt': '2026-12-09T10:00:00Z',
      'pausedForStylist': true,
    });
    final row = LocalWardrobeRepository.rowForTest(paused);
    expect(row['stylist_paused'], 1);
    expect(LocalWardrobeRepository.itemFromRowForTest(row).pausedForStylist, isTrue);
    expect(LocalWardrobeRepository.rowForTest(paused.copyWith(pausedForStylist: false))['stylist_paused'], 0);
    expect(LocalWardrobeRepository.itemFromRowForTest({...row}..remove('stylist_paused')).pausedForStylist, isFalse);
    expect(LocalWardrobeRepository.itemFromRowForTest({...row, 'stylist_paused': null}).pausedForStylist, isFalse);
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
