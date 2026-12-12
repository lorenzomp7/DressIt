import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

import '../ids.dart';
import '../recent_proposals.dart';
import '../wear_day.dart';
import '../wear_weather.dart';
import 'local_database.dart';

/// Una proposta non valida (nessun capo o capi ripetuti): niente è stato scritto.
class ProposalException implements Exception {
  const ProposalException(this.message);
  final String message;

  @override
  String toString() => 'ProposalException: $message';
}

/// Le ultime proposte dello stylist sul telefono (tabelle `stylist_proposals` e `stylist_proposal_items`).
/// Le query rispettano i limiti della SQLite di Android 8 descritti in [LocalDatabase.instance]:
/// niente UPSERT né RETURNING.
class LocalProposalsRepository {
  /// [now] e [idGenerator] si sostituiscono solo nei test.
  LocalProposalsRepository(this.database, {DateTime Function()? now, String Function()? idGenerator})
      : _now = now ?? DateTime.now,
        _newId = idGenerator ?? newId;

  final LocalDatabase database;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Quante proposte si tengono: scrivendo la 21esima sparisce la più vecchia.
  static const maxRecentProposals = 20;

  /// Il nome di un capo è quello attuale dell'armadio; se il capo non c'è più, quello salvato nella proposta.
  /// `live_id` è null se il capo non esiste più.
  static const _selectItems =
      'SELECT pi.proposal_id AS proposal_id, i.id AS live_id, COALESCE(i.name, pi.item_name) AS name '
      'FROM stylist_proposal_items pi LEFT JOIN items i ON i.id = pi.item_id';

  /// Registra la proposta con i capi [itemIds] (in quest'ordine) e il meteo usato. Con [weatherKind] nessuno
  /// [weather] non si salva. Lancia [ProposalException] se i capi sono zero o ripetuti. I capi che non
  /// esistono più si saltano; se non ne resta nessuno non scrive. Non scrive se la proposta più recente ha
  /// lo stesso giorno, gli stessi capi nello stesso ordine e lo stesso meteo. Dopo l'inserimento restano le
  /// ultime [maxRecentProposals]. Restituisce la proposta scritta, null se non ha scritto.
  Future<StylistProposal?> recordProposal({
    required List<String> itemIds,
    required ProposalWeatherKind weatherKind,
    WearWeather? weather,
  }) async {
    if (itemIds.isEmpty) throw const ProposalException('Una proposta ha almeno un capo.');
    if (itemIds.toSet().length != itemIds.length) {
      throw const ProposalException('Un capo non può comparire due volte nella stessa proposta.');
    }
    final kept = weatherKind == ProposalWeatherKind.nessuno ? null : weather;
    final db = await database.instance;
    final now = _now();
    final day = localDay(now);
    final createdAt = now.toUtc().toIso8601String();
    final id = _newId();
    return db.transaction<StylistProposal?>((txn) async {
      final names = <(String, String)>[];
      for (final itemId in itemIds) {
        final rows = await txn.query('items', columns: ['name'], where: 'id = ?', whereArgs: [itemId], limit: 1);
        if (rows.isNotEmpty) names.add((itemId, rows.first['name']! as String));
      }
      if (names.isEmpty) return null;
      if (await _sameAsLatest(txn, day, [for (final (itemId, _) in names) itemId], weatherKind, kept)) return null;
      await txn.insert('stylist_proposals', {
        'id': id,
        'proposed_on': day,
        'created_at': createdAt,
        'weather_kind': weatherKind.code,
        'feels_like_c': kept?.feelsLikeC,
        'min_c': kept?.minC,
        'max_c': kept?.maxC,
        'rain': kept == null ? null : (kept.rain ? 1 : 0),
      });
      for (var position = 0; position < names.length; position++) {
        await txn.insert('stylist_proposal_items', {
          'proposal_id': id,
          'position': position,
          'item_id': names[position].$1,
          'item_name': names[position].$2,
        });
      }
      // Restano le N scritte per ultime (rowid più alto = ordine di scrittura; le righe dei capi vanno via con la
      // cascata). created_at è solo informativo, così un orologio portato indietro non cambia l'ordine.
      await txn.rawDelete(
          'DELETE FROM stylist_proposals WHERE rowid NOT IN '
          '(SELECT rowid FROM stylist_proposals ORDER BY rowid DESC LIMIT $maxRecentProposals)');
      return (await _read(txn, id))!;
    });
  }

  /// true se la proposta più recente è uguale a quella che si sta per scrivere.
  Future<bool> _sameAsLatest(DatabaseExecutor txn, String day, List<String> itemIds,
      ProposalWeatherKind kind, WearWeather? weather) async {
    final latest = await txn.query('stylist_proposals', orderBy: 'rowid DESC', limit: 1);
    if (latest.isEmpty) return false;
    final row = latest.first;
    if (row['proposed_on'] != day || row['weather_kind'] != kind.code) return false;
    if (_weatherFromRow(row) != weather) return false;
    final rows = await txn.query('stylist_proposal_items',
        columns: ['item_id'], where: 'proposal_id = ?', whereArgs: [row['id']], orderBy: 'position');
    final saved = [for (final r in rows) r['item_id']! as String];
    if (saved.length != itemIds.length) return false;
    for (var i = 0; i < saved.length; i++) {
      if (saved[i] != itemIds[i]) return false;
    }
    return true;
  }

  /// Le ultime proposte, dalla più recente (al massimo [maxRecentProposals]).
  Future<List<StylistProposal>> listRecent() async {
    final db = await database.instance;
    return db.transaction<List<StylistProposal>>((txn) async {
      final proposals = await txn.query('stylist_proposals',
          orderBy: 'rowid DESC', limit: maxRecentProposals);
      final rows = await txn.rawQuery('$_selectItems ORDER BY pi.proposal_id, pi.position');
      final byProposal = <String, List<ProposalItem>>{};
      for (final row in rows) {
        byProposal.putIfAbsent(row['proposal_id']! as String, () => []).add(_itemFromRow(row));
      }
      return [for (final row in proposals) _fromRow(row, byProposal[row['id']! as String] ?? const [])];
    });
  }

  /// Una proposta per id; null se non esiste (per esempio è uscita dalle ultime 20).
  Future<StylistProposal?> getProposal(String id) async {
    final db = await database.instance;
    return db.transaction<StylistProposal?>((txn) => _read(txn, id));
  }

  Future<StylistProposal?> _read(DatabaseExecutor txn, String id) async {
    final proposals = await txn.query('stylist_proposals', where: 'id = ?', whereArgs: [id], limit: 1);
    if (proposals.isEmpty) return null;
    final rows = await txn.rawQuery('$_selectItems WHERE pi.proposal_id = ? ORDER BY pi.position', [id]);
    return _fromRow(proposals.first, [for (final row in rows) _itemFromRow(row)]);
  }

  static WearWeather? _weatherFromRow(Map<String, Object?> row) {
    final feels = row['feels_like_c'];
    final min = row['min_c'];
    final max = row['max_c'];
    final rain = row['rain'];
    if (feels is! int || min is! int || max is! int || rain is! int) return null;
    return WearWeather(feelsLikeC: feels, minC: min, maxC: max, rain: rain == 1);
  }

  static ProposalItem _itemFromRow(Map<String, Object?> row) =>
      ProposalItem(itemId: row['live_id'] as String?, name: row['name']! as String);

  static StylistProposal _fromRow(Map<String, Object?> row, List<ProposalItem> items) => StylistProposal(
        id: row['id']! as String,
        proposedOn: row['proposed_on']! as String,
        createdAt: row['created_at']! as String,
        weatherKind: ProposalWeatherKind.fromCode(row['weather_kind']) ?? ProposalWeatherKind.nessuno,
        weather: _weatherFromRow(row),
        items: items,
      );
}
