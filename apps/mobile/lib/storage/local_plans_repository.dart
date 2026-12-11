import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

import '../models.dart';
import '../wear_day.dart';
import 'local_database.dart';

/// Un piano non valido (giorno inesistente o fuori dalla settimana, look inesistente, giorno già
/// confermato): niente è stato scritto.
class PlanException implements Exception {
  const PlanException(this.message);
  final String message;

  @override
  String toString() => 'PlanException: $message';
}

/// Il look pianificato per un giorno. [confirmedAt] è pieno quando l'utente ha confermato di averlo
/// indossato (i capi sono allora nello storico `wear_history`).
class LookPlan {
  const LookPlan({required this.day, required this.look, this.confirmedAt});

  /// YYYY-MM-DD.
  final String day;
  final Look look;
  final String? confirmedAt;

  bool get confirmed => confirmedAt != null;
}

/// I look pianificati per i giorni della settimana (tabella `look_plans`): un look al giorno, da oggi a
/// oggi+6. Gli utilizzi restano solo in `wear_history`: un piano non confermato non è un utilizzo.
/// Le query rispettano i limiti della SQLite di Android 8 descritti in [LocalDatabase.instance].
class LocalPlansRepository {
  /// [now] si sostituisce solo nei test.
  LocalPlansRepository(this.database, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final LocalDatabase database;
  final DateTime Function() _now;

  String _timestamp() => _now().toUtc().toIso8601String();

  static final _dayPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Un giorno esistente nel calendario, YYYY-MM-DD (2026-02-30 non vale).
  static void _checkDay(String day) {
    final match = _dayPattern.firstMatch(day);
    if (match != null) {
      final year = int.parse(match.group(1)!);
      final month = int.parse(match.group(2)!);
      final dayOfMonth = int.parse(match.group(3)!);
      final date = DateTime.utc(year, month, dayOfMonth);
      if (date.year == year && date.month == month && date.day == dayOfMonth) return;
    }
    throw const PlanException('Giorno non valido.');
  }

  static const _selectItems = 'SELECT li.look_id, li.item_id, COALESCE(i.name, li.item_name) AS name '
      'FROM look_items li LEFT JOIN items i ON i.id = li.item_id';

  Future<Look?> _readLook(DatabaseExecutor txn, String id) async {
    final looks = await txn.query('looks', where: 'id = ?', whereArgs: [id], limit: 1);
    if (looks.isEmpty) return null;
    final rows = await txn.rawQuery('$_selectItems WHERE li.look_id = ? ORDER BY li.position', [id]);
    final row = looks.first;
    return Look(
      id: row['id']! as String,
      title: row['title']! as String,
      source: row['source']! as String,
      favourite: row['favourite'] == 1,
      createdAt: row['created_at']! as String,
      updatedAt: row['updated_at']! as String,
      items: [for (final r in rows) LookItem(itemId: r['item_id'] as String?, name: r['name']! as String)],
    );
  }

  Future<LookPlan?> _readPlan(DatabaseExecutor txn, String day) async {
    final rows = await txn.query('look_plans', where: 'planned_on = ?', whereArgs: [day], limit: 1);
    if (rows.isEmpty) return null;
    final look = await _readLook(txn, rows.first['look_id']! as String);
    if (look == null) return null;
    return LookPlan(day: day, look: look, confirmedAt: rows.first['confirmed_at'] as String?);
  }

  /// Pianifica il look [lookId] per [day]. Lancia [PlanException] se il giorno non esiste, è prima di oggi
  /// o dopo oggi+6, se il look non esiste o se il piano di quel giorno è già confermato: non scrive niente.
  /// Se c'era già un piano lo sostituisce e lo restituisce (per l'«Annulla»); altrimenti null.
  /// Niente UPSERT: si legge, si cancella e si inserisce, nella stessa transazione.
  Future<LookPlan?> planLook(String day, String lookId) async {
    _checkDay(day);
    final today = _now();
    if (day.compareTo(localDay(today)) < 0) throw const PlanException('Non si pianificano i giorni passati.');
    if (day.compareTo(dayAfter(today, planWindowDays - 1)) > 0) {
      throw const PlanException('Si pianifica solo da oggi a 6 giorni da oggi.');
    }
    final db = await database.instance;
    return db.transaction<LookPlan?>((txn) async {
      if (await _readLook(txn, lookId) == null) throw const PlanException('Il look non esiste più.');
      final replaced = await _readPlan(txn, day);
      if (replaced != null && replaced.confirmed) {
        throw const PlanException('Il look di quel giorno è già stato confermato.');
      }
      final stamp = _timestamp();
      await txn.delete('look_plans', where: 'planned_on = ?', whereArgs: [day]);
      await txn.insert('look_plans', {
        'planned_on': day,
        'look_id': lookId,
        'confirmed_at': null,
        'created_at': stamp,
        'updated_at': stamp,
      });
      return replaced;
    });
  }

  /// I piani dei giorni da [from] a [to] compresi (YYYY-MM-DD), in ordine di giorno.
  Future<List<LookPlan>> plansBetween(String from, String to) async {
    _checkDay(from);
    _checkDay(to);
    final db = await database.instance;
    return db.transaction<List<LookPlan>>((txn) async {
      final rows = await txn.query('look_plans',
          columns: ['planned_on'],
          where: 'planned_on >= ? AND planned_on <= ?',
          whereArgs: [from, to],
          orderBy: 'planned_on');
      final plans = <LookPlan>[];
      for (final row in rows) {
        final plan = await _readPlan(txn, row['planned_on']! as String);
        if (plan != null) plans.add(plan);
      }
      return plans;
    });
  }

  /// Il piano di [day], con il look e i suoi capi; null se non c'è.
  Future<LookPlan?> planFor(String day) async {
    _checkDay(day);
    final db = await database.instance;
    return db.transaction<LookPlan?>((txn) => _readPlan(txn, day));
  }

  /// Toglie il piano di [day] e lo restituisce (per l'«Annulla»); null se non c'era. Un piano già
  /// confermato non si toglie: lancia [PlanException].
  Future<LookPlan?> removePlan(String day) async {
    _checkDay(day);
    final db = await database.instance;
    return db.transaction<LookPlan?>((txn) async {
      final plan = await _readPlan(txn, day);
      if (plan == null) return null;
      if (plan.confirmed) throw const PlanException('Il look di quel giorno è già stato confermato.');
      await txn.delete('look_plans', where: 'planned_on = ?', whereArgs: [day]);
      return plan;
    });
  }

  /// Segna il piano di [day] come confermato. true se l'ha confermato adesso; false se era già confermato
  /// (o non c'è un piano). Lancia [PlanException] per un giorno futuro. Non scrive nello storico dei capi:
  /// lo fa chi chiama, prima, con `setWornOn`.
  Future<bool> confirmPlan(String day) async {
    _checkDay(day);
    if (day.compareTo(localDay(_now())) > 0) throw const PlanException('Un giorno futuro non si può confermare.');
    final db = await database.instance;
    final stamp = _timestamp();
    final changed = await db.rawUpdate(
        'UPDATE look_plans SET confirmed_at = ?, updated_at = ? WHERE planned_on = ? AND confirmed_at IS NULL',
        [stamp, stamp, day]);
    return changed > 0;
  }
}
