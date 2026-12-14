import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

import '../ids.dart';
import '../models.dart';
import '../wear_day.dart';
import 'local_database.dart';
import 'local_plans_repository.dart';
import 'settings_repository.dart' show WeatherCity;

/// Un viaggio non valido (giorni, partenza, città, capsula o viaggio che si sovrappone a un altro): niente
/// è stato scritto.
class TripException implements Exception {
  const TripException(this.message);
  final String message;

  @override
  String toString() => 'TripException: $message';
}

/// L'ultimo giorno del viaggio che parte il [startsOn] (YYYY-MM-DD) e dura [days] giorni.
String tripLastDay(String startsOn, int days) {
  final date = DateTime.parse(startsOn);
  return dayAfter(DateTime(date.year, date.month, date.day), days - 1);
}

/// I giorni del viaggio, nell'ordine.
List<String> tripDays(String startsOn, int days) {
  final date = DateTime.parse(startsOn);
  final start = DateTime(date.year, date.month, date.day);
  return [for (var n = 0; n < days; n++) dayAfter(start, n)];
}

/// I viaggi sul telefono (tabelle `trips` e `trip_packed`) con i look dei loro giorni, che stanno tra i
/// piani della settimana (`look_plans`). La lista della valigia si calcola in lettura dai look: nel database
/// restano solo le spunte. Le query rispettano i limiti della SQLite di Android 8 descritti in
/// [LocalDatabase.instance]: niente UPSERT né RETURNING.
class LocalTripsRepository {
  /// [now] e [idGenerator] si sostituiscono solo nei test.
  LocalTripsRepository(this.database, {DateTime Function()? now, String Function()? idGenerator})
      : _now = now ?? DateTime.now,
        _newId = idGenerator ?? newId;

  final LocalDatabase database;
  final DateTime Function() _now;
  final String Function() _newId;

  static const maxDays = 14;

  /// Si parte da oggi fino a oggi+13.
  static const startWindowDays = 14;

  String _timestamp() => _now().toUtc().toIso8601String();

  Future<List<Trip>> listTrips() async {
    final db = await database.instance;
    return db.transaction<List<Trip>>((txn) async {
      final rows = await txn.query('trips', orderBy: 'starts_on, created_at, id');
      final packed = await txn.query('trip_packed', orderBy: 'trip_id, item_id');
      final byTrip = <String, Set<String>>{};
      for (final row in packed) {
        (byTrip[row['trip_id']! as String] ??= {}).add(row['item_id']! as String);
      }
      return [for (final row in rows) _fromRow(row, byTrip[row['id']! as String] ?? const {})];
    });
  }

  Future<Trip?> getTrip(String id) async {
    final db = await database.instance;
    return db.transaction<Trip?>((txn) => _read(txn, id));
  }

  Future<Trip?> _read(DatabaseExecutor txn, String id) async {
    final rows = await txn.query('trips', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final packed =
        await txn.query('trip_packed', columns: ['item_id'], where: 'trip_id = ?', whereArgs: [id]);
    return _fromRow(rows.first, {for (final row in packed) row['item_id']! as String});
  }

  /// Crea il viaggio e, in UN'unica transazione, i look dei suoi giorni: o si scrive tutto o niente.
  /// [outfits] dice per ogni giorno gli id dei capi del look (un giorno senza capi non ha look). Per ogni
  /// giorno SENZA un piano si crea un look (origine «stylist», titolo «Valigia Firenze · gio 17/12») e lo si
  /// pianifica; un piano che c'è già non si sostituisce mai. Giorni con gli stessi capi usano lo stesso look.
  /// Lancia [TripException] per giorni fuori da 1-14, partenza fuori da oggi..oggi+13, giorni in comune con un
  /// altro viaggio, capsula o capo che non esistono.
  Future<Trip> createTrip({
    required WeatherCity city,
    required String startsOn,
    required int days,
    String? capsuleId,
    Map<String, List<String>> outfits = const {},
  }) async {
    if (days < 1 || days > maxDays) throw const TripException('Un viaggio dura da 1 a $maxDays giorni.');
    if (normalizePurchaseDate(startsOn) == null) throw const TripException('Giorno di partenza non valido.');
    final today = _now();
    if (startsOn.compareTo(localDay(today)) < 0 || startsOn.compareTo(dayAfter(today, startWindowDays - 1)) > 0) {
      throw const TripException('Si parte da oggi fino a ${startWindowDays - 1} giorni da oggi.');
    }
    final name = city.name.trim();
    if (name.isEmpty || !city.lat.isFinite || !city.lon.isFinite || city.lat.abs() > 90 || city.lon.abs() > 180) {
      throw const TripException('Città non valida.');
    }
    final tripDayList = tripDays(startsOn, days);
    final last = tripDayList.last;
    final db = await database.instance;
    final id = _newId();
    final stamp = _timestamp();
    return db.transaction<Trip>((txn) async {
      final others = await txn.query('trips', columns: ['starts_on', 'days']);
      for (final other in others) {
        final otherStart = other['starts_on']! as String;
        final otherLast = tripLastDay(otherStart, (other['days']! as num).toInt());
        if (startsOn.compareTo(otherLast) <= 0 && otherStart.compareTo(last) <= 0) {
          throw const TripException('Hai già un viaggio in questi giorni.');
        }
      }
      if (capsuleId != null) {
        final capsule = await txn.query('capsules', columns: ['id'], where: 'id = ?', whereArgs: [capsuleId], limit: 1);
        if (capsule.isEmpty) throw const TripException('La capsula scelta non c\'è più.');
      }
      await txn.insert('trips', {
        'id': id,
        'city_name': name,
        'lat': _round2(city.lat),
        'lon': _round2(city.lon),
        'starts_on': startsOn,
        'days': days,
        'capsule_id': capsuleId,
        'created_at': stamp,
      });
      final lookBySet = <String, String>{};
      for (final day in tripDayList) {
        final ids = outfits[day];
        if (ids == null || ids.isEmpty) continue;
        final planned = await txn.query('look_plans', columns: ['planned_on'], where: 'planned_on = ?', whereArgs: [day], limit: 1);
        if (planned.isNotEmpty) continue;
        final key = (ids.toSet().toList()..sort()).join(',');
        var lookId = lookBySet[key];
        if (lookId == null) {
          lookId = _newId();
          await _insertLook(txn, lookId, 'Valigia $name · ${shortDayLabel(day)}', ids, stamp);
          lookBySet[key] = lookId;
        }
        await txn.insert('look_plans', {
          'planned_on': day,
          'look_id': lookId,
          'confirmed_at': null,
          'created_at': stamp,
          'updated_at': stamp,
        });
      }
      return (await _read(txn, id))!;
    });
  }

  static double _round2(double value) => (value * 100).round() / 100;

  static Future<void> _insertLook(
      DatabaseExecutor txn, String lookId, String title, List<String> itemIds, String stamp) async {
    var checked = title.trim();
    if (checked.runes.length > 80) checked = String.fromCharCodes(checked.runes.take(80)).trim();
    await txn.insert('looks', {
      'id': lookId,
      'title': checked,
      'source': lookSourceStylist,
      'favourite': 0,
      'created_at': stamp,
      'updated_at': stamp,
    });
    var position = 0;
    for (final itemId in itemIds.toSet()) {
      final rows = await txn.query('items', columns: ['name'], where: 'id = ?', whereArgs: [itemId], limit: 1);
      if (rows.isEmpty) throw const TripException('Uno dei capi scelti non c\'è più nell\'armadio.');
      await txn.insert('look_items', {
        'look_id': lookId,
        'position': position++,
        'item_id': itemId,
        'item_name': rows.first['name']! as String,
      });
    }
  }

  /// I look pianificati nei giorni del viaggio, da `starts_on` a `starts_on+days-1`, in ordine di giorno
  /// (i giorni senza piano non ci sono).
  Future<List<LookPlan>> tripPlans(Trip trip) =>
      LocalPlansRepository(database, now: _now).plansBetween(trip.startsOn, tripLastDay(trip.startsOn, trip.days));

  /// Spunta ([packed] true) o toglie la spunta del capo nella valigia del viaggio. true se qualcosa è cambiato;
  /// false se il viaggio o il capo non esistono o la spunta era già così.
  Future<bool> setPacked(String tripId, String itemId, bool packed) async {
    final db = await database.instance;
    return db.transaction<bool>((txn) async {
      if (packed) {
        final added = await txn.rawInsert(
            'INSERT OR IGNORE INTO trip_packed (trip_id, item_id) '
            'SELECT t.id, i.id FROM trips t, items i WHERE t.id = ? AND i.id = ?',
            [tripId, itemId]);
        return added > 0;
      }
      final removed =
          await txn.delete('trip_packed', where: 'trip_id = ? AND item_id = ?', whereArgs: [tripId, itemId]);
      return removed > 0;
    });
  }

  /// Cancella il viaggio e le sue spunte. I look e i piani dei giorni restano: si tolgono dalla scheda Look.
  /// false se il viaggio non esiste.
  Future<bool> deleteTrip(String id) async {
    final db = await database.instance;
    final removed = await db.delete('trips', where: 'id = ?', whereArgs: [id]);
    return removed > 0;
  }

  static Trip _fromRow(Map<String, Object?> row, Set<String> packed) => Trip(
        id: row['id']! as String,
        cityName: row['city_name']! as String,
        lat: (row['lat']! as num).toDouble(),
        lon: (row['lon']! as num).toDouble(),
        startsOn: row['starts_on']! as String,
        days: (row['days']! as num).toInt(),
        capsuleId: row['capsule_id'] as String?,
        packedItemIds: packed,
        createdAt: row['created_at']! as String,
      );
}
