import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

import '../ai/edited_fields.dart';
import '../ai/garment_labeler.dart' show GarmentSuggestion;
import '../ids.dart';
import '../models.dart';
import '../wear_weather.dart';
import 'local_database.dart';
import 'wardrobe_repository.dart';

export 'wardrobe_repository.dart' show AiFieldCorrection, DeletedItem, WardrobeRepository;

class _ItemSnapshot {
  _ItemSnapshot(this.row, this.wearDays, this.lookLinks, this.capsuleIds, this.packedTripIds, this.mismatchRules);
  final Map<String, Object?> row;
  final List<String> wearDays;
  final List<Map<String, Object?>> lookLinks;
  final List<String> capsuleIds;
  final List<String> packedTripIds;
  final List<Map<String, Object?>> mismatchRules;
}

/// Accesso ai capi nel database SQLite del telefono: l'implementazione di [WardrobeRepository], l'interfaccia che usano le schermate (armadio, scheda del capo, aggiunta).
/// Le query rispettano i limiti della SQLite di Android 7 descritti in [LocalDatabase.instance].
class LocalWardrobeRepository implements WardrobeRepository {
  /// [photosDirectory] restituisce la cartella delle foto dei capi: solo i file lì dentro
  /// vengono cancellati con il capo. Di norma è [defaultPhotosDirectory]; i test passano una cartella temporanea.
  /// [now] dà l'ora per `created_at` delle coppie da non abbinare; i test ne passano una fissa.
  LocalWardrobeRepository(this.database, {Future<String> Function()? photosDirectory, DateTime Function()? now})
      : _photosDirectory = photosDirectory ?? defaultPhotosDirectory,
        _now = now ?? DateTime.now;

  final LocalDatabase database;
  final Future<String> Function() _photosDirectory;
  final DateTime Function() _now;

  /// La cartella delle foto dei capi, `<documenti dell'app>/photos`: la usa anche chi salva le foto.
  static Future<String> defaultPhotosDirectory() async {
    final documents = await getApplicationDocumentsDirectory();
    return p.join(documents.path, 'photos');
  }

  /// Il capo con l'ultimo giorno indossato calcolato dallo storico, come ITEM_COLUMNS del server
  /// (apps/api/src/repositories/items.ts): i giorni YYYY-MM-DD in ordine di testo sono in ordine di data.
  /// Anche il numero di giorni indossati (righe dello storico), calcolato in lettura: nessuna colonna da migrare.
  static const _selectItems = 'SELECT i.*, '
      '(SELECT MAX(h.worn_on) FROM wear_history h WHERE h.item_id = i.id) AS last_worn_at, '
      '(SELECT COUNT(*) FROM wear_history h WHERE h.item_id = i.id) AS wear_count '
      'FROM items i';

  static final _dayPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// I capi, i più recenti per primi. [Item.imageUrl] è il percorso assoluto della foto se nel database
  /// c'è solo il nome del file (vedi [saveItem]).
  @override
  Future<List<Item>> listItems() async {
    final db = await database.instance;
    final rows = await db.rawQuery('$_selectItems ORDER BY i.created_at DESC');
    final root = await _photosDirectory();
    return rows.map((row) => _withResolvedPhoto(_fromRow(row), root)).toList();
  }

  @override
  Future<Item?> getItem(String id) async {
    final db = await database.instance;
    final rows = await db.rawQuery('$_selectItems WHERE i.id = ? LIMIT 1', [id]);
    if (rows.isEmpty) return null;
    return _withResolvedPhoto(_fromRow(rows.first), await _photosDirectory());
  }

  /// Nel database `image_path` contiene solo il NOME del file della foto (per esempio `<id>.jpg`): il
  /// percorso assoluto dipende dalla cartella dell'app e può cambiare, quindi si ricostruisce in lettura
  /// con la cartella delle foto. Percorsi assoluti già presenti, URL e URI file: restano com'erano.
  Item _withResolvedPhoto(Item item, String root) => item.copyWith(imageUrl: _resolvedPhoto(item.imageUrl, root));

  static String _resolvedPhoto(String stored, String root) {
    if (stored.isEmpty || p.isAbsolute(stored)) return stored;
    if (Uri.tryParse(stored)?.hasScheme ?? false) return stored;
    return p.join(root, stored);
  }

  /// Il valore da scrivere in image_path: un file direttamente nella cartella delle foto diventa solo il
  /// suo nome; tutto il resto (fuori cartella, URL, URI file:, nomi già semplici) si salva com'è.
  Future<String> _storedPhoto(String path) async {
    if (!p.isAbsolute(path)) return path;
    final root = p.normalize(await _photosDirectory());
    final normalized = p.normalize(path);
    return p.dirname(normalized) == root ? p.basename(normalized) : path;
  }

  /// Crea il capo o ne aggiorna gli attributi. Un capo già presente conserva created_at e lo storico:
  /// niente INSERT OR REPLACE, che cancellerebbe la riga e con lei (a cascata) i giorni indossati.
  /// La foto ([imagePath], o [Item.imageUrl] se manca) si salva come nome del file se sta nella cartella delle foto.
  @override
  Future<void> saveItem(Item item, {String? imagePath, GarmentSuggestion? suggestion}) async {
    final stored = await _storedPhoto(imagePath ?? item.imageUrl);
    final db = await database.instance;
    final row = _toRow(item, imagePath: stored);
    final changes = Map.of(row)
      ..remove('id')
      ..remove('created_at');
    await db.transaction<void>((txn) async {
      final updated = await txn.update('items', changes, where: 'id = ?', whereArgs: [item.id]);
      if (updated == 0) {
        // La proposta dell'AI si scrive solo qui, alla creazione: un capo già presente non la riceve mai.
        await txn.insert('items', {
          ...row,
          if (suggestion != null) 'ai_attributes': jsonEncode(suggestion.toAiAttributes()),
        });
      }
      // I campi corretti si ricalcolano a ogni salvataggio rispetto alla proposta originale (che non cambia).
      final rows = await txn.query('items', columns: ['ai_attributes'], where: 'id = ?', whereArgs: [item.id], limit: 1);
      final ai = _decodeAi(rows.isEmpty ? null : rows.first['ai_attributes']);
      if (ai != null) {
        await txn.update('items', {'edited_fields': jsonEncode(editedFieldsFor(ai, item))},
            where: 'id = ?', whereArgs: [item.id]);
      }
    });
  }

  static Map<String, Object?>? _decodeAi(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, Object?>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<AiFieldCorrection>> aiCorrections() async {
    final db = await database.instance;
    final rows = await db.query('items',
        columns: ['ai_attributes', 'edited_fields'], where: 'ai_attributes IS NOT NULL');
    const fields = ['category', 'subcategory', 'colour'];
    final proposed = {for (final f in fields) f: 0};
    final corrected = {for (final f in fields) f: 0};
    for (final row in rows) {
      final ai = _decodeAi(row['ai_attributes']);
      if (ai == null) continue;
      List<String> edited;
      try {
        edited = _list(row['edited_fields']);
      } catch (_) {
        edited = const [];
      }
      for (final f in fields) {
        if (ai[f] is! String) continue;
        proposed[f] = proposed[f]! + 1;
        if (edited.contains(f)) corrected[f] = corrected[f]! + 1;
      }
    }
    return [
      for (final f in fields)
        if (proposed[f]! > 0) AiFieldCorrection(field: f, proposed: proposed[f]!, corrected: corrected[f]!),
    ];
  }

  /// Cancella il capo, il suo storico (a cascata) e la sua foto se è nella cartella delle foto.
  /// false se il capo non esiste.
  @override
  Future<bool> deleteItem(String id) async {
    final deleted = await removeItem(id);
    if (deleted == null) return false;
    await purgeDeleted(deleted);
    return true;
  }

  /// Le foto dei capi eliminati in attesa di conferma: `emptyPhotoTrash` non le tocca.
  final Set<String> _pendingTrash = {};

  /// Il cestino delle foto: `<cartella delle foto>/eliminati`.
  static const trashFolderName = 'eliminati';

  /// Toglie il capo dal database (con storico e riferimenti nei look) e sposta la sua foto nel cestino
  /// `photos/eliminati/<nuovo id>.jpg`, così [restoreItem] può rimettere tutto. null se il capo non esiste.
  /// Chi chiama deve poi chiamare [restoreItem] oppure [purgeDeleted]. La foto si sposta solo se
  /// è un file locale dentro la cartella delle foto (stesse regole di [deleteItem]) e solo dopo il commit.
  @override
  Future<DeletedItem?> removeItem(String id) async {
    final db = await database.instance;
    final snapshot = await db.transaction<_ItemSnapshot?>((txn) async {
      final rows = await txn.query('items', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return null;
      final days = await txn.query('wear_history', columns: ['worn_on'], where: 'item_id = ?', whereArgs: [id]);
      final links = await txn.query('look_items',
          columns: ['look_id', 'position', 'item_name'], where: 'item_id = ?', whereArgs: [id]);
      // Capsule e spunte della valigia spariscono con il capo (ON DELETE CASCADE): se ne tiene traccia per l'Annulla.
      final capsules =
          await txn.query('capsule_items', columns: ['capsule_id'], where: 'item_id = ?', whereArgs: [id]);
      final packed = await txn.query('trip_packed', columns: ['trip_id'], where: 'item_id = ?', whereArgs: [id]);
      // Le coppie da non abbinare spariscono con il capo (ON DELETE CASCADE): se ne tiene traccia per l'Annulla.
      final rules =
          await txn.query('mismatch_rules', where: 'item_a = ? OR item_b = ?', whereArgs: [id, id]);
      await txn.delete('items', where: 'id = ?', whereArgs: [id]);
      return _ItemSnapshot(
        Map<String, Object?>.of(rows.first),
        [for (final day in days) day['worn_on']! as String],
        [for (final link in links) Map<String, Object?>.of(link)],
        [for (final c in capsules) c['capsule_id']! as String],
        [for (final t in packed) t['trip_id']! as String],
        [for (final r in rules) Map<String, Object?>.of(r)],
      );
    });
    if (snapshot == null) return null;
    // Il file si tocca solo dopo il commit: se la transazione fallisce, capo e foto restano entrambi.
    final stored = snapshot.row['image_path']! as String;
    String? originalFile;
    String? trashFile;
    try {
      final source = await _localPhotoFile(stored);
      if (source != null) {
        if (await source.exists()) {
          final trash = Directory(p.join(await _photosDirectory(), trashFolderName));
          await trash.create(recursive: true);
          final target = p.join(trash.path, '${newId()}.jpg');
          _pendingTrash.add(target);
          try {
            await source.rename(target);
            originalFile = source.path;
            trashFile = target;
          } catch (_) {
            _pendingTrash.remove(target);
            rethrow;
          }
        }
      }
    } catch (error) {
      // Foto non spostata: il capo è già tolto, la foto resta dov'è (e verrà cancellata da purgeDeleted).
      debugPrint('DressIt: foto del capo non spostata nel cestino ($stored): $error');
    }
    return DeletedItem(
      row: snapshot.row,
      wearDays: snapshot.wearDays,
      lookLinks: snapshot.lookLinks,
      capsuleIds: snapshot.capsuleIds,
      packedTripIds: snapshot.packedTripIds,
      mismatchRules: snapshot.mismatchRules,
      originalPhotoFile: originalFile,
      trashPhotoFile: trashFile,
    );
  }

  /// Rimette il capo eliminato com'era: riga identica (anche created_at, updated_at e stato), foto, giorni
  /// indossati e collegamenti nei look che non sono cambiati nel frattempo. false se esiste già un capo
  /// con quell'id (niente viene scritto). Se la scrittura fallisce rilancia l'errore e la foto torna nel cestino.
  @override
  Future<bool> restoreItem(DeletedItem deleted) async {
    final db = await database.instance;
    final id = deleted.row['id']! as String;
    final existing = await db.query('items', columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    if (existing.isNotEmpty) return false;
    final photoBack = await _moveBack(deleted.trashPhotoFile, deleted.originalPhotoFile);
    try {
      final restored = await db.transaction<bool>((txn) async {
        final again = await txn.query('items', columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
        if (again.isNotEmpty) return false;
        await txn.insert('items', deleted.row);
        for (final day in deleted.wearDays) {
          await txn.rawInsert('INSERT OR IGNORE INTO wear_history (item_id, worn_on) VALUES (?, ?)', [id, day]);
        }
        for (final link in deleted.lookLinks) {
          // Solo se il collegamento è ancora com'era: stessa posizione, ancora senza capo e con lo stesso nome.
          await txn.rawUpdate(
              'UPDATE look_items SET item_id = ? WHERE look_id = ? AND position = ? AND item_id IS NULL AND item_name = ?',
              [id, link['look_id'], link['position'], link['item_name']]);
        }
        // Capsule e spunte tornano solo se la capsula o il viaggio esistono ancora.
        for (final capsuleId in deleted.capsuleIds) {
          await txn.rawInsert(
              'INSERT OR IGNORE INTO capsule_items (capsule_id, item_id) SELECT id, ? FROM capsules WHERE id = ?',
              [id, capsuleId]);
        }
        for (final tripId in deleted.packedTripIds) {
          await txn.rawInsert(
              'INSERT OR IGNORE INTO trip_packed (trip_id, item_id) SELECT id, ? FROM trips WHERE id = ?',
              [id, tripId]);
        }
        // Le coppie da non abbinare tornano solo se anche l'altro capo esiste ancora.
        for (final rule in deleted.mismatchRules) {
          await txn.rawInsert(
              'INSERT OR IGNORE INTO mismatch_rules '
              '(id, kind, item_a, item_b, category_a, subcategory_a, category_b, subcategory_b, created_at) '
              'SELECT ?, ?, ?, ?, ?, ?, ?, ?, ? WHERE (SELECT count(*) FROM items WHERE id IN (?, ?)) = 2',
              [
                rule['id'],
                rule['kind'],
                rule['item_a'],
                rule['item_b'],
                rule['category_a'],
                rule['subcategory_a'],
                rule['category_b'],
                rule['subcategory_b'],
                rule['created_at'],
                rule['item_a'],
                rule['item_b'],
              ]);
        }
        return true;
      });
      if (!restored) {
        if (photoBack) await _moveBack(deleted.originalPhotoFile, deleted.trashPhotoFile);
        return false;
      }
      _forget(deleted);
      return true;
    } catch (_) {
      if (photoBack) await _moveBack(deleted.originalPhotoFile, deleted.trashPhotoFile);
      rethrow;
    }
  }

  /// Conferma l'eliminazione: cancella la foto nel cestino (o, se non era stata spostata, quella originale
  /// con le regole di [deleteItem]). Non lancia mai.
  @override
  Future<void> purgeDeleted(DeletedItem deleted) async {
    final trash = deleted.trashPhotoFile;
    try {
      if (trash != null) {
        final file = File(trash);
        if (await file.exists()) await file.delete();
      } else {
        await _deletePhoto(deleted.row['image_path']! as String);
      }
    } catch (error) {
      debugPrint('DressIt: foto eliminata non cancellata ($trash): $error');
    } finally {
      _forget(deleted);
    }
  }

  void _forget(DeletedItem deleted) {
    final trash = deleted.trashPhotoFile;
    if (trash != null) _pendingTrash.remove(trash);
  }

  /// Sposta [from] in [to]; true se lo spostamento è avvenuto. Non lancia mai.
  Future<bool> _moveBack(String? from, String? to) async {
    if (from == null || to == null) return false;
    try {
      final file = File(from);
      if (!await file.exists()) return false;
      await file.rename(to);
      return true;
    } catch (error) {
      debugPrint('DressIt: foto non spostata ($from): $error');
      return false;
    }
  }

  /// Svuota il cestino delle foto (all'avvio dell'app): solo i file direttamente in `photos/eliminati`,
  /// tranne quelli di eliminazioni ancora in attesa. Non lancia mai.
  @override
  Future<void> emptyPhotoTrash() async {
    try {
      final directory = Directory(p.join(await _photosDirectory(), trashFolderName));
      if (!await directory.exists()) return;
      await for (final entity in directory.list(recursive: false, followLinks: false)) {
        try {
          if (entity is File && !_pendingTrash.contains(entity.path)) await entity.delete();
        } catch (_) {
          // Un file già sparito o bloccato non ferma la pulizia degli altri.
        }
      }
    } catch (_) {
      // Cartella non leggibile o plugin non disponibile: niente da pulire.
    }
  }

  /// Segna il capo come indossato nel giorno [day] (YYYY-MM-DD). false se il capo non esiste
  /// o se quel giorno era già segnato. Non cambia updated_at del capo: lo storico non è un suo attributo.
  @override
  Future<bool> markWorn(String itemId, String day) async {
    _checkDay(day);
    final db = await database.instance;
    return db.transaction<bool>((txn) async {
      final item = await txn.query('items', columns: ['id'], where: 'id = ?', whereArgs: [itemId], limit: 1);
      if (item.isEmpty) return false;
      final existing = await txn.query('wear_history',
          columns: ['worn_on'], where: 'item_id = ? AND worn_on = ?', whereArgs: [itemId, day], limit: 1);
      if (existing.isNotEmpty) return false;
      await txn.insert('wear_history', {'item_id': itemId, 'worn_on': day});
      return true;
    });
  }

  /// Toglie il giorno [day] (YYYY-MM-DD) dallo storico del capo. true se c'era.
  @override
  Future<bool> unmarkWorn(String itemId, String day) async {
    _checkDay(day);
    final db = await database.instance;
    return db.transaction<bool>((txn) async {
      final removed =
          await txn.delete('wear_history', where: 'item_id = ? AND worn_on = ?', whereArgs: [itemId, day]);
      if (removed > 0) await _dropWeatherIfDayEmpty(txn, day);
      return removed > 0;
    });
  }

  /// Toglie il meteo del giorno [day] se nessun capo risulta più indossato quel giorno.
  static Future<void> _dropWeatherIfDayEmpty(DatabaseExecutor txn, String day) => txn.rawDelete(
      'DELETE FROM wear_weather WHERE worn_on = ? AND NOT EXISTS (SELECT 1 FROM wear_history WHERE worn_on = ?)',
      [day, day]);

  /// Gli id dei capi segnati come indossati nel giorno [day] (YYYY-MM-DD).
  /// Può includere id di capi archiviati: chi mostra l'elenco (la schermata «Oggi ho indossato») li filtra.
  @override
  Future<Set<String>> wornOn(String day) async {
    _checkDay(day);
    final db = await database.instance;
    final rows = await db.query('wear_history', columns: ['item_id'], where: 'worn_on = ?', whereArgs: [day]);
    return rows.map((row) => row['item_id']! as String).toSet();
  }

  /// Segna ([add]) e toglie ([remove]) il giorno [day] (YYYY-MM-DD) a più capi in una sola transazione:
  /// o si scrive tutto o niente. Gli id inesistenti si ignorano, i giorni già segnati non si duplicano.
  /// Restituisce quante righe sono state davvero aggiunte e tolte. Non cambia updated_at né lo stato dei capi.
  /// Niente UPSERT (la SQLite di Android 7 è la 3.18): INSERT OR IGNORE da una SELECT sugli id esistenti.
  ///
  /// [weather] è il meteo di quel giorno: si scrive solo se almeno un capo è stato davvero aggiunto e solo se
  /// il giorno non ha già un meteo (il primo vince; niente UPSERT). Se dopo le rimozioni il giorno non ha più
  /// capi, anche il suo meteo viene tolto.
  @override
  Future<({int added, int removed})> setWornOn(String day,
      {required Set<String> add, required Set<String> remove, WearWeather? weather}) async {
    _checkDay(day);
    final db = await database.instance;
    return db.transaction<({int added, int removed})>((txn) async {
      var added = 0;
      var removed = 0;
      for (final id in add) {
        added += await txn.rawUpdate(
            'INSERT OR IGNORE INTO wear_history (item_id, worn_on) SELECT id, ? FROM items WHERE id = ?', [day, id]);
      }
      for (final id in remove) {
        removed += await txn.delete('wear_history', where: 'item_id = ? AND worn_on = ?', whereArgs: [id, day]);
      }
      if (weather != null && added > 0) {
        await txn.rawInsert(
            'INSERT OR IGNORE INTO wear_weather (worn_on, feels_like_c, min_c, max_c, rain) VALUES (?, ?, ?, ?, ?)',
            [day, weather.feelsLikeC, weather.minC, weather.maxC, weather.rain ? 1 : 0]);
      }
      if (removed > 0) await _dropWeatherIfDayEmpty(txn, day);
      return (added: added, removed: removed);
    });
  }

  /// I giorni indossati dal capo, dal più recente, ciascuno con il meteo di quel giorno se è stato salvato
  /// (gli utilizzi registrati prima non lo hanno).
  @override
  Future<List<({String day, WearWeather? weather})>> wearWeatherFor(String itemId) async {
    final db = await database.instance;
    final rows = await db.rawQuery(
        'SELECT h.worn_on AS worn_on, w.feels_like_c AS feels_like_c, w.min_c AS min_c, w.max_c AS max_c, '
        'w.rain AS rain FROM wear_history h LEFT JOIN wear_weather w ON w.worn_on = h.worn_on '
        'WHERE h.item_id = ? ORDER BY h.worn_on DESC',
        [itemId]);
    return [
      for (final row in rows) (day: row['worn_on']! as String, weather: _weatherFromRow(row)),
    ];
  }

  /// I giorni con un meteo salvato e i capi indossati quel giorno, dal più recente.
  @override
  Future<List<WornWeatherDay>> weatherDays() async {
    final db = await database.instance;
    final rows = await db.rawQuery(
        'SELECT w.worn_on AS worn_on, w.feels_like_c AS feels_like_c, w.min_c AS min_c, w.max_c AS max_c, '
        'w.rain AS rain, h.item_id AS item_id FROM wear_weather w JOIN wear_history h ON h.worn_on = w.worn_on '
        'ORDER BY w.worn_on DESC, h.item_id');
    final weathers = <String, WearWeather>{};
    final ids = <String, List<String>>{};
    for (final row in rows) {
      final day = row['worn_on']! as String;
      final weather = _weatherFromRow(row);
      if (weather == null) continue;
      weathers[day] = weather;
      (ids[day] ??= []).add(row['item_id']! as String);
    }
    return [
      for (final entry in weathers.entries) WornWeatherDay(day: entry.key, weather: entry.value, itemIds: ids[entry.key]!),
    ];
  }

  static WearWeather? _weatherFromRow(Map<String, Object?> row) {
    final feels = row['feels_like_c'];
    final min = row['min_c'];
    final max = row['max_c'];
    final rain = row['rain'];
    if (feels is! num || min is! num || max is! num || rain is! num) return null;
    return WearWeather(feelsLikeC: feels.toInt(), minC: min.toInt(), maxC: max.toInt(), rain: rain != 0);
  }

  /// Toglie i meteo dei giorni senza più nessun capo indossato (per esempio dopo un capo eliminato per
  /// sempre). All'avvio dell'app. Non lancia mai.
  @override
  Future<void> purgeOrphanWearWeather() async {
    try {
      final db = await database.instance;
      await db.rawDelete('DELETE FROM wear_weather WHERE NOT EXISTS '
          '(SELECT 1 FROM wear_history h WHERE h.worn_on = wear_weather.worn_on)');
    } catch (error) {
      debugPrint('DressIt: meteo dei giorni senza capi non ripulito: $error');
    }
  }

  @override
  Future<List<String>> wearDays(String itemId) async {
    final db = await database.instance;
    final rows = await db.query('wear_history', columns: ['worn_on'], where: 'item_id = ?', whereArgs: [itemId], orderBy: 'worn_on DESC');
    return rows.map((row) => row['worn_on']! as String).toList();
  }

  // Coppie da non abbinare (tabella mismatch_rules, schema 14).

  static const _ruleColumns = 'r.id AS id, r.kind AS kind, r.item_a AS item_a, r.item_b AS item_b, '
      'r.category_a AS category_a, r.subcategory_a AS subcategory_a, '
      'r.category_b AS category_b, r.subcategory_b AS subcategory_b, r.created_at AS created_at, '
      'a.name AS name_a, a.category AS item_category_a, a.image_path AS image_a, '
      'b.name AS name_b, b.category AS item_category_b, b.image_path AS image_b';

  static const _ruleFrom = 'FROM mismatch_rules r LEFT JOIN items a ON a.id = r.item_a '
      'LEFT JOIN items b ON b.id = r.item_b';

  @override
  Future<({MismatchRule rule, bool created})?> saveItemMismatch(String itemA, String itemB) async {
    if (itemA == itemB) throw ArgumentError.value(itemB, 'itemB', 'una coppia ha due capi diversi');
    final db = await database.instance;
    final root = await _photosDirectory();
    final createdAt = _now().toUtc().toIso8601String();
    return db.transaction<({MismatchRule rule, bool created})?>((txn) async {
      // L'ordine dei lati lo decide SQLite (stesso confronto del vincolo CHECK della tabella).
      final first = (await txn.rawQuery('SELECT ? < ? AS lt', [itemA, itemB])).single['lt'] == 1;
      final low = first ? itemA : itemB;
      final high = first ? itemB : itemA;
      final inserted = await txn.rawInsert(
          "INSERT OR IGNORE INTO mismatch_rules (id, kind, item_a, item_b, created_at) "
          "SELECT ?, 'capo', ?, ?, ? WHERE (SELECT count(*) FROM items WHERE id IN (?, ?)) = 2",
          [newId(), low, high, createdAt, low, high]);
      final rows = await txn.rawQuery(
          "SELECT $_ruleColumns $_ruleFrom WHERE r.kind = 'capo' AND r.item_a = ? AND r.item_b = ?", [low, high]);
      if (rows.isEmpty) return null;
      return (rule: _ruleFromRow(rows.first, root), created: inserted > 0);
    });
  }

  @override
  Future<({MismatchRule rule, bool created})> saveCategoryMismatch(CategoryRef a, CategoryRef b) async {
    for (final side in [a, b]) {
      if (!categoryLabels.containsKey(side.category)) {
        throw ArgumentError.value(side.category, 'category', 'categoria sconosciuta');
      }
    }
    final subA = subcategoryKey(a.subcategory);
    final subB = subcategoryKey(b.subcategory);
    if (a.category == b.category && subA == subB) {
      throw ArgumentError('una coppia ha due tipi di capo diversi');
    }
    final db = await database.instance;
    final root = await _photosDirectory();
    final createdAt = _now().toUtc().toIso8601String();
    return db.transaction<({MismatchRule rule, bool created})>((txn) async {
      final first = (await txn.rawQuery('SELECT ? < ? AS lt', ['${a.category}:$subA', '${b.category}:$subB']))
              .single['lt'] ==
          1;
      final (lowCat, lowSub, highCat, highSub) =
          first ? (a.category, subA, b.category, subB) : (b.category, subB, a.category, subA);
      final inserted = await txn.rawInsert(
          'INSERT OR IGNORE INTO mismatch_rules '
          '(id, kind, category_a, subcategory_a, category_b, subcategory_b, created_at) '
          "VALUES (?, 'categoria', ?, ?, ?, ?, ?)",
          [newId(), lowCat, lowSub, highCat, highSub, createdAt]);
      final rows = await txn.rawQuery(
          "SELECT $_ruleColumns $_ruleFrom WHERE r.kind = 'categoria' AND r.category_a = ? AND r.subcategory_a = ? "
          'AND r.category_b = ? AND r.subcategory_b = ?',
          [lowCat, lowSub, highCat, highSub]);
      return (rule: _ruleFromRow(rows.single, root), created: inserted > 0);
    });
  }

  @override
  Future<List<MismatchRule>> listMismatchRules() async {
    final db = await database.instance;
    final rows = await db.rawQuery('SELECT $_ruleColumns $_ruleFrom ORDER BY r.created_at DESC, r.id');
    final root = await _photosDirectory();
    return [for (final row in rows) _ruleFromRow(row, root)];
  }

  @override
  Future<bool> deleteMismatchRule(String id) async {
    final db = await database.instance;
    return await db.delete('mismatch_rules', where: 'id = ?', whereArgs: [id]) > 0;
  }

  static MismatchRule _ruleFromRow(Map<String, Object?> row, String root) {
    if (row['kind'] == 'capo') {
      RuleItem side(String suffix) => RuleItem(
            id: row['item_$suffix']! as String,
            name: row['name_$suffix'] as String? ?? '',
            category: row['item_category_$suffix'] as String? ?? '',
            imageUrl: _resolvedPhoto(row['image_$suffix'] as String? ?? '', root),
          );
      return MismatchRule(id: row['id']! as String, kind: 'capo', items: [side('a'), side('b')]);
    }
    return MismatchRule(
      id: row['id']! as String,
      kind: 'categoria',
      categories: [
        CategoryRef(row['category_a']! as String, row['subcategory_a']! as String),
        CategoryRef(row['category_b']! as String, row['subcategory_b']! as String),
      ],
    );
  }

  /// Un giorno valido è YYYY-MM-DD ed esiste nel calendario: DateTime.utc accetterebbe 2026-02-30
  /// spostandolo al 2 marzo, quindi anno, mese e giorno devono tornare uguali. Si usa UTC e non l'ora
  /// locale, dove in alcuni fusi la mezzanotte del cambio d'ora non esiste. Il controllo avviene prima
  /// di aprire il database.
  static void _checkDay(String day) {
    final match = _dayPattern.firstMatch(day);
    if (match != null) {
      final year = int.parse(match.group(1)!);
      final month = int.parse(match.group(2)!);
      final dayOfMonth = int.parse(match.group(3)!);
      final date = DateTime.utc(year, month, dayOfMonth);
      if (date.year == year && date.month == month && date.day == dayOfMonth) return;
    }
    throw ArgumentError.value(day, 'day', 'deve essere un giorno esistente nel formato YYYY-MM-DD');
  }

  /// Cancella la foto del capo solo se è un file locale dentro la cartella delle foto: un nome di file
  /// (come lo salva [saveItem]) si cerca lì; URL remoti o percorsi fuori cartella (anche con `..`) restano
  /// dove sono. Un file mancante o un errore (anche di path_provider) non fanno fallire la cancellazione
  /// del capo, già avvenuta: si annotano e basta.
  /// Per questo si cattura tutto, non solo Exception: uri.toFilePath() lancia UnsupportedError o
  /// ArgumentError (sono Error) per esempio con `file:///photos/a%2Fb.jpg`.
  Future<void> _deletePhoto(String stored) async {
    try {
      final file = await _localPhotoFile(stored);
      if (file != null && await file.exists()) await file.delete();
    } catch (error) {
      debugPrint('DressIt: foto del capo non cancellata ($stored): $error');
    }
  }

  /// Il file della foto [stored] se è un file locale dentro la cartella delle foto, altrimenti null
  /// (URL, percorsi fuori cartella anche con `..`, URI non file:///). Lancia solo per errori imprevisti.
  Future<File?> _localPhotoFile(String stored) async {
    final root = await _photosDirectory();
    final imagePath = _resolvedPhoto(stored, root);
    final String localPath;
    if (p.isAbsolute(imagePath)) {
      localPath = imagePath;
    } else {
      final uri = Uri.tryParse(imagePath);
      // Solo URI file:///…: toFilePath() non accetta host, query o frammento.
      if (uri == null || !uri.isScheme('file') || uri.host.isNotEmpty || uri.hasQuery || uri.hasFragment) {
        return null;
      }
      localPath = uri.toFilePath();
    }
    if (!p.isAbsolute(localPath)) return null;
    if (!p.isWithin(p.normalize(root), p.normalize(localPath))) return null;
    return File(p.normalize(localPath));
  }

  /// La riga SQLite di un capo, senza database: per i test della conversione.
  @visibleForTesting
  static Map<String, Object?> rowForTest(Item item, {String? imagePath}) => _toRow(item, imagePath: imagePath);

  /// Il capo letto da una riga SQLite, senza database: per i test della conversione.
  @visibleForTesting
  static Item itemFromRowForTest(Map<String, Object?> row) => _fromRow(row);

  /// Item.lastWornAt e Item.wearCount non si scrivono: items non ha le colonne, si calcolano dallo storico.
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
        'created_at': item.createdAt,
        'dominant_color': item.dominantColor,
        'status': normalizeItemStatus(item.status),
        'price_cents': item.priceCents,
        'currency': normalizeCurrency(item.currency),
        'purchased_on': item.purchasedOn,
        'stylist_paused': item.pausedForStylist ? 1 : 0,
        'min_temp_c': item.minTempC,
        'max_temp_c': item.maxTempC,
        'love': normalizeLove(item.love),
        'stored_until': normalizeStoredUntil(item.storedUntil),
        'brand': normalizeDetail(item.brand, maxBrandLength),
        'size': normalizeDetail(item.size, maxSizeLength),
        'notes': normalizeDetail(item.notes, maxNotesLength),
        'care': normalizeDetail(item.care, maxCareLength),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  static Item _fromRow(Map<String, Object?> row) {
    final (minTempC, maxTempC) = normalizeTempLimits(row['min_temp_c'], row['max_temp_c']);
    return _itemFromRow(row, minTempC, maxTempC);
  }

  static Item _itemFromRow(Map<String, Object?> row, int? minTempC, int? maxTempC) => Item(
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
        // Dalla sottoquery di _selectItems: null se il capo non è mai stato indossato.
        lastWornAt: row['last_worn_at'] as String?,
        wearCount: (row['wear_count'] as num?)?.toInt() ?? 0,
        createdAt: row['created_at']! as String,
        dominantColor: (row['dominant_color'] as num?)?.toInt(),
        status: normalizeItemStatus(row['status']),
        priceCents: normalizePriceCents(row['price_cents']),
        currency: normalizeCurrency(row['currency']),
        purchasedOn: normalizePurchaseDate(row['purchased_on']),
        pausedForStylist: row['stylist_paused'] == 1,
        minTempC: minTempC,
        maxTempC: maxTempC,
        love: normalizeLove(row['love']),
        storedUntil: normalizeStoredUntil(row['stored_until']),
        brand: normalizeDetail(row['brand'], maxBrandLength),
        size: normalizeDetail(row['size'], maxSizeLength),
        notes: normalizeDetail(row['notes'], maxNotesLength),
        care: normalizeDetail(row['care'], maxCareLength),
      );

  static List<String> _list(Object? value) {
    if (value is! String) return const [];
    final decoded = jsonDecode(value);
    return decoded is List ? decoded.map((entry) => '$entry').toList() : const [];
  }
}
