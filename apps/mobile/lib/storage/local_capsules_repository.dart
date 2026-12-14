import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

import '../ids.dart';
import '../models.dart';
import 'local_database.dart';

/// Una capsula non valida (nome, date o capi): niente è stato scritto.
class CapsuleException implements Exception {
  const CapsuleException(this.message);
  final String message;

  @override
  String toString() => 'CapsuleException: $message';
}

/// Una capsula appena eliminata, per [LocalCapsulesRepository.restoreCapsule]: la riga di `capsules`, i
/// suoi capi e i viaggi che l'avevano scelta (alla cancellazione perdono la capsula).
class DeletedCapsule {
  DeletedCapsule({required this.row, this.itemIds = const [], this.tripIds = const []});
  final Map<String, Object?> row;
  final List<String> itemIds;
  final List<String> tripIds;

  String get id => row['id']! as String;
  String get name => row['name']! as String;
}

/// Le capsule sul telefono (tabelle `capsules` e `capsule_items`). Le query rispettano i limiti della
/// SQLite di Android 8 descritti in [LocalDatabase.instance]: niente UPSERT né RETURNING.
class LocalCapsulesRepository {
  /// [now] e [idGenerator] si sostituiscono solo nei test.
  LocalCapsulesRepository(this.database, {DateTime Function()? now, String Function()? idGenerator})
      : _now = now ?? DateTime.now,
        _newId = idGenerator ?? newId;

  final LocalDatabase database;
  final DateTime Function() _now;
  final String Function() _newId;

  static const maxNameLength = 40;

  /// Il nome senza spazi ai bordi, da 1 a 40 caratteri (si contano come fa SQLite, non le unità UTF-16).
  static String checkedName(String name) {
    final trimmed = name.trim();
    final length = trimmed.runes.length;
    if (length < 1 || length > maxNameLength) {
      throw const CapsuleException('Il nome deve avere da 1 a $maxNameLength caratteri.');
    }
    return trimmed;
  }

  /// Le date (YYYY-MM-DD esistenti, la prima non dopo la seconda se ci sono tutte e due).
  static void checkDates(String? startsOn, String? endsOn) {
    for (final day in [startsOn, endsOn]) {
      if (day != null && normalizePurchaseDate(day) == null) throw const CapsuleException('Data non valida.');
    }
    if (startsOn != null && endsOn != null && startsOn.compareTo(endsOn) > 0) {
      throw const CapsuleException('La data di inizio non può essere dopo quella di fine.');
    }
  }

  String _timestamp() => _now().toUtc().toIso8601String();

  Future<List<Capsule>> listCapsules() async {
    final db = await database.instance;
    return db.transaction<List<Capsule>>((txn) async {
      final rows = await txn.query('capsules', orderBy: 'name COLLATE NOCASE, created_at, id');
      final links = await txn.query('capsule_items', orderBy: 'capsule_id, item_id');
      final byCapsule = <String, List<String>>{};
      for (final link in links) {
        (byCapsule[link['capsule_id']! as String] ??= []).add(link['item_id']! as String);
      }
      return [for (final row in rows) _fromRow(row, byCapsule[row['id']! as String] ?? const [])];
    });
  }

  Future<Capsule?> getCapsule(String id) async {
    final db = await database.instance;
    return db.transaction<Capsule?>((txn) => _read(txn, id));
  }

  Future<Capsule?> _read(DatabaseExecutor txn, String id) async {
    final rows = await txn.query('capsules', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final links =
        await txn.query('capsule_items', columns: ['item_id'], where: 'capsule_id = ?', whereArgs: [id], orderBy: 'item_id');
    return _fromRow(rows.first, [for (final link in links) link['item_id']! as String]);
  }

  /// Crea la capsula. Nome, date o capi non validi (un capo che non esiste): lancia [CapsuleException]
  /// e non scrive niente. I capi ripetuti si contano una volta.
  Future<Capsule> createCapsule({
    required String name,
    String? startsOn,
    String? endsOn,
    List<String> itemIds = const [],
  }) async {
    final checked = checkedName(name);
    checkDates(startsOn, endsOn);
    final db = await database.instance;
    final id = _newId();
    final now = _timestamp();
    return db.transaction<Capsule>((txn) async {
      await txn.insert('capsules', {
        'id': id,
        'name': checked,
        'starts_on': startsOn,
        'ends_on': endsOn,
        'created_at': now,
        'updated_at': now,
      });
      await _writeItems(txn, id, itemIds);
      return (await _read(txn, id))!;
    });
  }

  /// Cambia nome, date e/o capi in un'unica transazione: o cambia tutto o niente. [dates] sostituisce
  /// entrambe le date (anche con null per toglierle). false se la capsula non esiste.
  Future<bool> updateCapsule(
    String id, {
    String? name,
    ({String? startsOn, String? endsOn})? dates,
    List<String>? itemIds,
  }) async {
    final checked = name == null ? null : checkedName(name);
    if (dates != null) checkDates(dates.startsOn, dates.endsOn);
    final db = await database.instance;
    return db.transaction<bool>((txn) async {
      final changes = <String, Object?>{
        'name': ?checked,
        if (dates != null) ...{'starts_on': dates.startsOn, 'ends_on': dates.endsOn},
        'updated_at': _timestamp(),
      };
      final updated = await txn.update('capsules', changes, where: 'id = ?', whereArgs: [id]);
      if (updated == 0) return false;
      if (itemIds != null) {
        await txn.delete('capsule_items', where: 'capsule_id = ?', whereArgs: [id]);
        await _writeItems(txn, id, itemIds);
      }
      return true;
    });
  }

  /// Toglie la capsula (con i suoi capi) tenendone una copia per [restoreCapsule]. I viaggi che l'avevano
  /// scelta restano, senza capsula. null se non esiste.
  Future<DeletedCapsule?> removeCapsule(String id) async {
    final db = await database.instance;
    return db.transaction<DeletedCapsule?>((txn) async {
      final rows = await txn.query('capsules', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return null;
      final links = await txn.query('capsule_items', columns: ['item_id'], where: 'capsule_id = ?', whereArgs: [id]);
      final trips = await txn.query('trips', columns: ['id'], where: 'capsule_id = ?', whereArgs: [id]);
      await txn.delete('capsules', where: 'id = ?', whereArgs: [id]);
      return DeletedCapsule(
        row: Map<String, Object?>.of(rows.first),
        itemIds: [for (final link in links) link['item_id']! as String],
        tripIds: [for (final trip in trips) trip['id']! as String],
      );
    });
  }

  /// Rimette la capsula com'era. I capi eliminati nel frattempo non tornano; i viaggi tornano alla capsula
  /// solo se sono ancora senza. false se esiste già una capsula con quell'id.
  /// Attenzione: «Annulla» non ripristina la scelta della capsula dello stylist (salvata nelle impostazioni, non
  /// qui): se la capsula eliminata era quella scelta, dopo «Annulla» va scelta di nuovo.
  Future<bool> restoreCapsule(DeletedCapsule deleted) async {
    final db = await database.instance;
    final id = deleted.id;
    return db.transaction<bool>((txn) async {
      final existing = await txn.query('capsules', columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
      if (existing.isNotEmpty) return false;
      await txn.insert('capsules', deleted.row);
      for (final itemId in deleted.itemIds) {
        await txn.rawInsert(
            'INSERT OR IGNORE INTO capsule_items (capsule_id, item_id) SELECT ?, id FROM items WHERE id = ?',
            [id, itemId]);
      }
      for (final tripId in deleted.tripIds) {
        await txn.rawUpdate('UPDATE trips SET capsule_id = ? WHERE id = ? AND capsule_id IS NULL', [id, tripId]);
      }
      return true;
    });
  }

  /// Scrive i capi della capsula. Lancia se un capo non esiste: dentro una transazione, quindi la capsula
  /// non resta a metà.
  static Future<void> _writeItems(DatabaseExecutor txn, String capsuleId, List<String> itemIds) async {
    for (final itemId in itemIds.toSet()) {
      final rows = await txn.query('items', columns: ['id'], where: 'id = ?', whereArgs: [itemId], limit: 1);
      if (rows.isEmpty) throw const CapsuleException('Uno dei capi scelti non c\'è più nell\'armadio.');
      await txn.insert('capsule_items', {'capsule_id': capsuleId, 'item_id': itemId});
    }
  }

  static Capsule _fromRow(Map<String, Object?> row, List<String> itemIds) => Capsule(
        id: row['id']! as String,
        name: row['name']! as String,
        startsOn: row['starts_on'] as String?,
        endsOn: row['ends_on'] as String?,
        itemIds: itemIds,
        createdAt: row['created_at']! as String,
      );
}
