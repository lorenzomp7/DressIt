import 'package:sqflite/sqflite.dart' show ConflictAlgorithm, DatabaseExecutor;

import '../ids.dart';
import '../models.dart';
import 'local_database.dart';

/// Un look non valido (titolo, capi ripetuti o inesistenti): niente è stato scritto.
class LookException implements Exception {
  const LookException(this.message);
  final String message;

  @override
  String toString() => 'LookException: $message';
}

/// Un look appena eliminato, per [LocalLooksRepository.restoreLook]: la riga di `looks` e le righe di
/// `look_items` com'erano, più gli id dei voti di stile che il look aveva (alla cancellazione il loro
/// `look_id` diventa NULL; [LocalLooksRepository.restoreLook] li ricollega), più le righe di `look_plans`
/// (i giorni in cui il look era pianificato: con il look spariscono, [LocalLooksRepository.restoreLook] le rimette).
class DeletedLook {
  DeletedLook({required this.row, this.items = const [], this.voteIds = const [], this.plans = const []});
  final Map<String, Object?> row;
  final List<Map<String, Object?>> items;
  final List<String> voteIds;
  final List<Map<String, Object?>> plans;

  String get id => row['id']! as String;
  String get title => row['title']! as String;
}

/// I look salvati sul telefono (tabelle `looks` e `look_items`). Le query rispettano i limiti della
/// SQLite di Android 8 descritti in [LocalDatabase.instance]: niente UPSERT né RETURNING.
class LocalLooksRepository {
  /// [now] e [idGenerator] si sostituiscono solo nei test.
  LocalLooksRepository(this.database, {DateTime Function()? now, String Function()? idGenerator})
      : _now = now ?? DateTime.now,
        _newId = idGenerator ?? newId;

  final LocalDatabase database;
  final DateTime Function() _now;
  final String Function() _newId;

  static const maxTitleLength = 80;

  /// Il titolo senza spazi ai bordi. Si contano i caratteri come fa SQLite (`length`), non le unità UTF-16.
  static String checkedTitle(String title) {
    final trimmed = title.trim();
    final length = trimmed.runes.length;
    if (length < 1 || length > maxTitleLength) {
      throw const LookException('Il titolo deve avere da 1 a $maxTitleLength caratteri.');
    }
    return trimmed;
  }

  static void _checkItemIds(List<String> itemIds) {
    if (itemIds.toSet().length != itemIds.length) {
      throw const LookException('Un capo non può comparire due volte nello stesso look.');
    }
  }

  String _timestamp() => _now().toUtc().toIso8601String();

  /// Il nome di un capo è quello attuale dell'armadio; se il capo è stato cancellato, quello salvato nel look.
  static const _selectItems = 'SELECT li.look_id, li.item_id, COALESCE(i.name, li.item_name) AS name '
      'FROM look_items li LEFT JOIN items i ON i.id = li.item_id';

  /// I look con i preferiti in cima, poi i più recenti.
  Future<List<Look>> listLooks() async {
    final db = await database.instance;
    return db.transaction<List<Look>>((txn) async {
      final looks = await txn.query('looks', orderBy: 'favourite DESC, created_at DESC, id');
      final rows = await txn.rawQuery('$_selectItems ORDER BY li.look_id, li.position');
      final byLook = <String, List<LookItem>>{};
      for (final row in rows) {
        byLook.putIfAbsent(row['look_id']! as String, () => []).add(_itemFromRow(row));
      }
      return [for (final row in looks) _fromRow(row, byLook[row['id']! as String] ?? const [])];
    });
  }

  Future<Look?> getLook(String id) async {
    final db = await database.instance;
    return db.transaction<Look?>((txn) => _read(txn, id));
  }

  Future<Look?> _read(DatabaseExecutor txn, String id) async {
    final looks = await txn.query('looks', where: 'id = ?', whereArgs: [id], limit: 1);
    if (looks.isEmpty) return null;
    final rows = await txn.rawQuery('$_selectItems WHERE li.look_id = ? ORDER BY li.position', [id]);
    return _fromRow(looks.first, [for (final row in rows) _itemFromRow(row)]);
  }

  /// Crea il look con i capi [itemIds] in quest'ordine. Se il titolo non va bene, un capo è ripetuto o non
  /// esiste, lancia [LookException] e non scrive niente.
  Future<Look> createLook({
    required String title,
    List<String> itemIds = const [],
    String source = lookSourceManual,
    bool favourite = false,
  }) async {
    final checked = checkedTitle(title);
    _checkItemIds(itemIds);
    if (source != lookSourceManual && source != lookSourceStylist) {
      throw LookException('Origine del look non valida: $source.');
    }
    final db = await database.instance;
    final id = _newId();
    final now = _timestamp();
    return db.transaction<Look>((txn) async {
      await txn.insert('looks', {
        'id': id,
        'title': checked,
        'source': source,
        'favourite': favourite ? 1 : 0,
        'created_at': now,
        'updated_at': now,
      });
      await _writeItems(txn, id, itemIds);
      return (await _read(txn, id))!;
    });
  }

  /// Cambia titolo, preferito e/o capi (in ordine) in un'unica transazione: o cambia tutto o niente.
  /// Cambiare i capi riscrive l'elenco: i capi già cancellati dall'armadio, che non si possono più
  /// scegliere, ne escono. false se il look non esiste.
  Future<bool> updateLook(String id, {String? title, bool? favourite, List<String>? itemIds}) async {
    final checked = title == null ? null : checkedTitle(title);
    if (itemIds != null) _checkItemIds(itemIds);
    final db = await database.instance;
    return db.transaction<bool>((txn) async {
      final changes = <String, Object?>{
        if (checked != null) 'title': checked,
        if (favourite != null) 'favourite': favourite ? 1 : 0,
        'updated_at': _timestamp(),
      };
      final updated = await txn.update('looks', changes, where: 'id = ?', whereArgs: [id]);
      if (updated == 0) return false;
      if (itemIds != null) {
        await txn.delete('look_items', where: 'look_id = ?', whereArgs: [id]);
        await _writeItems(txn, id, itemIds);
      }
      return true;
    });
  }

  /// Cancella il look; i capi restano nell'armadio. false se il look non esiste.
  Future<bool> deleteLook(String id) async {
    final db = await database.instance;
    final removed = await db.delete('looks', where: 'id = ?', whereArgs: [id]);
    return removed > 0;
  }

  /// Toglie il look (e i suoi capi) dal database tenendone una copia per [restoreLook]. null se non esiste.
  Future<DeletedLook?> removeLook(String id) async {
    final db = await database.instance;
    return db.transaction<DeletedLook?>((txn) async {
      final rows = await txn.query('looks', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return null;
      final items = await txn.query('look_items', where: 'look_id = ?', whereArgs: [id], orderBy: 'position');
      final votes = await txn.query('style_votes', columns: ['id'], where: 'look_id = ?', whereArgs: [id]);
      final plans = await txn.query('look_plans', where: 'look_id = ?', whereArgs: [id], orderBy: 'planned_on');
      await txn.delete('looks', where: 'id = ?', whereArgs: [id]);
      return DeletedLook(
        row: Map<String, Object?>.of(rows.first),
        items: [for (final item in items) Map<String, Object?>.of(item)],
        voteIds: [for (final vote in votes) vote['id']! as String],
        plans: [for (final plan in plans) Map<String, Object?>.of(plan)],
      );
    });
  }

  /// Rimette il look com'era (anche created_at, updated_at, preferito e ordine dei capi). Un capo che nel
  /// frattempo è stato eliminato dall'armadio torna con item_id NULL, ma con il nome salvato.
  /// false se esiste già un look con quell'id (niente viene scritto).
  Future<bool> restoreLook(DeletedLook deleted) async {
    final db = await database.instance;
    final id = deleted.row['id']! as String;
    return db.transaction<bool>((txn) async {
      final existing = await txn.query('looks', columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
      if (existing.isNotEmpty) return false;
      await txn.insert('looks', deleted.row);
      for (final item in deleted.items) {
        final itemId = item['item_id'] as String?;
        var stillThere = false;
        if (itemId != null) {
          final rows = await txn.query('items', columns: ['id'], where: 'id = ?', whereArgs: [itemId], limit: 1);
          stillThere = rows.isNotEmpty;
        }
        await txn.insert('look_items', {...item, 'item_id': stillThere ? itemId : null});
      }
      // I voti del look tornano al look (solo se sono ancora senza look).
      for (final voteId in deleted.voteIds) {
        await txn.rawUpdate('UPDATE style_votes SET look_id = ? WHERE id = ? AND look_id IS NULL', [id, voteId]);
      }
      // I giorni pianificati tornano, ma senza sostituire un piano fatto nel frattempo per quel giorno
      // (la chiave è il giorno: INSERT OR IGNORE lascia il piano nuovo).
      for (final plan in deleted.plans) {
        await txn.insert('look_plans', plan, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      return true;
    });
  }

  /// Scrive i capi del look (il nome serve se il capo verrà cancellato). Lancia se un capo non esiste:
  /// dentro una transazione, quindi il look non resta a metà.
  static Future<void> _writeItems(DatabaseExecutor txn, String lookId, List<String> itemIds) async {
    for (var position = 0; position < itemIds.length; position++) {
      final rows = await txn.query('items', columns: ['name'], where: 'id = ?', whereArgs: [itemIds[position]], limit: 1);
      if (rows.isEmpty) throw const LookException('Uno dei capi scelti non c\'è più nell\'armadio.');
      await txn.insert('look_items', {
        'look_id': lookId,
        'position': position,
        'item_id': itemIds[position],
        'item_name': rows.first['name']! as String,
      });
    }
  }

  static LookItem _itemFromRow(Map<String, Object?> row) =>
      LookItem(itemId: row['item_id'] as String?, name: row['name']! as String);

  static Look _fromRow(Map<String, Object?> row, List<LookItem> items) => Look(
        id: row['id']! as String,
        title: row['title']! as String,
        source: row['source']! as String,
        favourite: row['favourite'] == 1,
        createdAt: row['created_at']! as String,
        updatedAt: row['updated_at']! as String,
        items: items,
      );
}
