import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqflite/sqflite.dart';

import '../models.dart';
import 'local_database.dart';

/// Accesso ai capi locali; l'interfaccia non dipende da HTTP e sarà usata dalle schermate offline.
class LocalWardrobeRepository {
  LocalWardrobeRepository(this.database);
  final LocalDatabase database;

  Future<List<Item>> listItems() async {
    final db = await database.instance;
    final rows = await db.query('items', orderBy: 'created_at DESC');
    return rows.map(_fromRow).toList();
  }

  Future<Item?> getItem(String id) async {
    final db = await database.instance;
    final rows = await db.query('items', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  Future<void> saveItem(Item item, {String? imagePath}) async {
    final db = await database.instance;
    await db.insert('items', _toRow(item, imagePath: imagePath), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteItem(String id) async {
    final db = await database.instance;
    await db.delete('items', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> markWorn(String itemId, String day) async {
    final db = await database.instance;
    await db.insert('wear_history', {'item_id': itemId, 'worn_on': day});
    await db.update('items', {'last_worn_at': day, 'updated_at': DateTime.now().toUtc().toIso8601String()},
        where: 'id = ?', whereArgs: [itemId]);
  }

  Future<List<String>> wearDays(String itemId) async {
    final db = await database.instance;
    final rows = await db.query('wear_history', columns: ['worn_on'], where: 'item_id = ?', whereArgs: [itemId], orderBy: 'worn_on DESC');
    return rows.map((row) => row['worn_on']! as String).toList();
  }

  /// La riga SQLite di un capo, senza database: per i test della conversione.
  @visibleForTesting
  static Map<String, Object?> rowForTest(Item item, {String? imagePath}) => _toRow(item, imagePath: imagePath);

  /// Il capo letto da una riga SQLite, senza database: per i test della conversione.
  @visibleForTesting
  static Item itemFromRowForTest(Map<String, Object?> row) => _fromRow(row);

  static Map<String, Object?> _toRow(Item item, {String? imagePath}) => {
        'id': item.id,
        'image_path': imagePath ?? item.imageUrl,
        'name': item.name,
        'category': item.category,
        'subcategory': item.subcategory,
        'colors': jsonEncode(item.colors),
        'pattern': item.pattern,
        'material': item.material,
        'seasons': jsonEncode(item.seasons),
        'formality': item.formality,
        'warmth': item.warmth,
        'tags': jsonEncode(item.tags),
        'description': item.description,
        'last_worn_at': item.lastWornAt,
        'created_at': item.createdAt,
        'dominant_color': item.dominantColor,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  static Item _fromRow(Map<String, Object?> row) => Item(
        id: row['id']! as String,
        imageUrl: row['image_path']! as String,
        name: row['name']! as String,
        category: row['category']! as String,
        subcategory: row['subcategory']! as String,
        colors: _list(row['colors']),
        pattern: row['pattern']! as String,
        material: row['material']! as String,
        seasons: _list(row['seasons']),
        formality: row['formality']! as String,
        warmth: row['warmth']! as int,
        tags: _list(row['tags']),
        description: row['description']! as String,
        lastWornAt: row['last_worn_at'] as String?,
        createdAt: row['created_at']! as String,
        dominantColor: (row['dominant_color'] as num?)?.toInt(),
      );

  static List<String> _list(Object? value) {
    if (value is! String) return const [];
    final decoded = jsonDecode(value);
    return decoded is List ? decoded.map((entry) => '$entry').toList() : const [];
  }
}
