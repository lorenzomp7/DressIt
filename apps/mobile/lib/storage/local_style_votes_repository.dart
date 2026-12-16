import 'dart:convert';

import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

import '../ids.dart';
import '../models.dart';
import '../wear_day.dart';
import '../weekly_dislikes.dart';
import 'local_database.dart';

/// Un voto non valido (troppi motivi, ripetuti, motivi con «Mi piace», niente capi): niente è stato scritto.
class StyleVoteException implements Exception {
  const StyleVoteException(this.message);
  final String message;

  @override
  String toString() => 'StyleVoteException: $message';
}

/// I voti di stile sul telefono (tabelle `style_votes` e `style_vote_reasons`). Un voto riguarda una proposta
/// dello stylist o un look; non cambia lo storico dei capi indossati. Le query rispettano i limiti della
/// SQLite di Android 8 descritti in [LocalDatabase.instance]: niente UPSERT né RETURNING.
class LocalStyleVotesRepository {
  /// [now] e [idGenerator] si sostituiscono solo nei test.
  LocalStyleVotesRepository(this.database, {DateTime Function()? now, String Function()? idGenerator})
      : _now = now ?? DateTime.now,
        _newId = idGenerator ?? newId;

  final LocalDatabase database;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Controlla voto e motivi prima di scrivere: al massimo [StyleVote.maxReasons], senza ripetizioni,
  /// e nessun motivo se il voto è positivo.
  static void _check({required bool liked, required List<StyleReason> reasons}) {
    if (reasons.toSet().length != reasons.length) {
      throw const StyleVoteException('Un motivo non può comparire due volte.');
    }
    if (reasons.length > StyleVote.maxReasons) {
      throw const StyleVoteException('Al massimo ${StyleVote.maxReasons} motivi.');
    }
    if (liked && reasons.isNotEmpty) {
      throw const StyleVoteException('I motivi si scelgono solo quando il look non piace.');
    }
  }

  static String _day(DateTime when) =>
      '${when.year.toString().padLeft(4, '0')}-${when.month.toString().padLeft(2, '0')}-${when.day.toString().padLeft(2, '0')}';

  /// Registra un voto per i capi [itemIds] (e per il look [lookId], se è un look salvato). Lancia
  /// [StyleVoteException] se non è valido o se il look non esiste.
  Future<StyleVote> recordVote({
    String? lookId,
    required List<String> itemIds,
    required bool liked,
    List<StyleReason> reasons = const [],
  }) async {
    _check(liked: liked, reasons: reasons);
    if (itemIds.isEmpty) throw const StyleVoteException('Serve almeno un capo da votare.');
    if (itemIds.toSet().length != itemIds.length) {
      throw const StyleVoteException('Un capo non può comparire due volte.');
    }
    final db = await database.instance;
    final id = _newId();
    final moment = _now();
    return db.transaction<StyleVote>((txn) async {
      if (lookId != null) {
        final looks = await txn.query('looks', columns: ['id'], where: 'id = ?', whereArgs: [lookId], limit: 1);
        if (looks.isEmpty) throw const StyleVoteException('Questo look non esiste più.');
      }
      await txn.insert('style_votes', {
        'id': id,
        'look_id': lookId,
        'item_ids': jsonEncode(itemIds),
        'liked': liked ? 1 : 0,
        'voted_on': _day(moment),
        'created_at': moment.toUtc().toIso8601String(),
      });
      await _writeReasons(txn, id, reasons);
      return (await _read(txn, id))!;
    });
  }

  /// Cambia il voto e i suoi motivi (che sostituiscono i precedenti). false se il voto non esiste.
  Future<bool> updateVote(String id, {required bool liked, List<StyleReason> reasons = const []}) async {
    _check(liked: liked, reasons: reasons);
    final db = await database.instance;
    return db.transaction<bool>((txn) async {
      final updated = await txn.update('style_votes', {'liked': liked ? 1 : 0}, where: 'id = ?', whereArgs: [id]);
      if (updated == 0) return false;
      await txn.delete('style_vote_reasons', where: 'vote_id = ?', whereArgs: [id]);
      await _writeReasons(txn, id, reasons);
      return true;
    });
  }

  Future<StyleVote?> getVote(String id) async {
    final db = await database.instance;
    return db.transaction<StyleVote?>((txn) => _read(txn, id));
  }

  /// L'ultimo voto dato al look [lookId], null se non ne ha.
  Future<StyleVote?> latestVoteForLook(String lookId) async {
    final db = await database.instance;
    return db.transaction<StyleVote?>((txn) async {
      final rows = await txn.query('style_votes',
          columns: ['id'], where: 'look_id = ?', whereArgs: [lookId], orderBy: 'created_at DESC, rowid DESC', limit: 1);
      if (rows.isEmpty) return null;
      return _read(txn, rows.first['id']! as String);
    });
  }

  /// Quante combinazioni di capi hanno un voto negativo negli ultimi 7 giorni (oggi e i 6 prima): la regola
  /// è in [weeklyDislikes]. Solo lettura.
  Future<int> weeklyDislikeCount() async {
    final db = await database.instance;
    final now = _now();
    final rows = await db.query('style_votes',
        columns: ['item_ids', 'liked', 'voted_on'],
        where: 'voted_on >= ? AND voted_on <= ?',
        whereArgs: [dayAfter(now, -6), localDay(now)],
        orderBy: 'created_at ASC, rowid ASC');
    return weeklyDislikes([
      for (final row in rows)
        (
          itemIds: _decodeIds(row['item_ids']! as String),
          liked: row['liked'] == 1,
          votedOn: row['voted_on']! as String,
        ),
    ], now);
  }

  /// I capi di un voto da `item_ids`. Un JSON valido che non è una lista dà una lista vuota (il voto si
  /// ignora nel conteggio); un JSON non valido lancia [FormatException].
  static List<String> _decodeIds(String json) {
    final decoded = jsonDecode(json);
    return decoded is List ? [for (final entry in decoded) '$entry'] : const [];
  }

  static Future<void> _writeReasons(DatabaseExecutor txn, String voteId, List<StyleReason> reasons) async {
    for (final reason in reasons) {
      await txn.insert('style_vote_reasons', {'vote_id': voteId, 'reason': reason.code});
    }
  }

  static Future<StyleVote?> _read(DatabaseExecutor txn, String id) async {
    final rows = await txn.query('style_votes', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final reasonRows = await txn.query('style_vote_reasons', where: 'vote_id = ?', whereArgs: [id]);
    final row = rows.first;
    return StyleVote(
      id: id,
      lookId: row['look_id'] as String?,
      itemIds: _decodeIds(row['item_ids']! as String),
      liked: row['liked'] == 1,
      reasons: {
        for (final r in reasonRows)
          if (StyleReason.fromCode(r['reason']) != null) StyleReason.fromCode(r['reason'])!,
      },
      votedOn: row['voted_on']! as String,
      createdAt: row['created_at']! as String,
    );
  }
}
