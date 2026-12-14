import 'dart:async';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_plans_repository.dart';
import 'package:dressit/storage/local_trips_repository.dart';
import 'package:dressit/storage/settings_repository.dart' show WeatherCity;
import 'package:dressit/wear_day.dart';

import 'memory_capsules.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';

/// I viaggi in memoria al posto di quelli SQLite, per i test delle schermate. Crea i look e i piani nei
/// repository in memoria passati, con le stesse regole di quello vero (giorni, partenza, sovrapposizioni,
/// niente piani sostituiti, stesso insieme di capi = stesso look).
class MemoryTrips implements LocalTripsRepository {
  MemoryTrips(this.looks, this.plans, this.capsules, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final MemoryLooks looks;
  final MemoryPlans plans;
  final MemoryCapsules capsules;
  final DateTime Function() _now;

  final Map<String, Trip> stored = {};
  int _counter = 0;

  /// true: ogni operazione lancia un errore.
  bool failing = false;

  /// Se impostato, createTrip aspetta che si completi (salvataggio lento).
  Completer<void>? createGate;

  /// Gli argomenti di ogni createTrip riuscito.
  final List<Map<String, List<String>>> createdOutfits = [];

  @override
  LocalDatabase get database => throw UnimplementedError('MemoryTrips non ha un database');

  @override
  Future<List<Trip>> listTrips() async {
    if (failing) throw StateError('lettura non riuscita');
    return stored.values.toList()..sort((a, b) => a.startsOn.compareTo(b.startsOn));
  }

  @override
  Future<Trip?> getTrip(String id) async {
    if (failing) throw StateError('lettura non riuscita');
    return stored[id];
  }

  @override
  Future<Trip> createTrip({
    required WeatherCity city,
    required String startsOn,
    required int days,
    String? capsuleId,
    Map<String, List<String>> outfits = const {},
  }) async {
    await createGate?.future;
    if (failing) throw StateError('salvataggio non riuscito');
    if (days < 1 || days > LocalTripsRepository.maxDays) throw const TripException('Giorni non validi.');
    final today = _now();
    if (startsOn.compareTo(localDay(today)) < 0 ||
        startsOn.compareTo(dayAfter(today, LocalTripsRepository.startWindowDays - 1)) > 0) {
      throw const TripException('Partenza non valida.');
    }
    final last = tripLastDay(startsOn, days);
    for (final other in stored.values) {
      if (startsOn.compareTo(tripLastDay(other.startsOn, other.days)) <= 0 && other.startsOn.compareTo(last) <= 0) {
        throw const TripException('Hai già un viaggio in questi giorni.');
      }
    }
    if (capsuleId != null && !capsules.stored.containsKey(capsuleId)) {
      throw const TripException('La capsula scelta non c\'è più.');
    }
    final lookBySet = <String, String>{};
    for (final day in tripDays(startsOn, days)) {
      final ids = outfits[day];
      if (ids == null || ids.isEmpty || plans.stored.containsKey(day)) continue;
      final key = (ids.toSet().toList()..sort()).join(',');
      var lookId = lookBySet[key];
      if (lookId == null) {
        final look = await looks.createLook(
            title: 'Valigia ${city.name} · ${shortDayLabel(day)}', itemIds: ids, source: lookSourceStylist);
        lookId = look.id;
        lookBySet[key] = lookId;
      }
      plans.stored[day] = (lookId: lookId, confirmed: false);
    }
    _counter++;
    final trip = Trip(
      id: 'viaggio-$_counter',
      cityName: city.name,
      lat: city.lat,
      lon: city.lon,
      startsOn: startsOn,
      days: days,
      capsuleId: capsuleId,
      createdAt: '$_counter',
    );
    stored[trip.id] = trip;
    createdOutfits.add({for (final e in outfits.entries) e.key: [...e.value]});
    return trip;
  }

  @override
  Future<List<LookPlan>> tripPlans(Trip trip) =>
      plans.plansBetween(trip.startsOn, tripLastDay(trip.startsOn, trip.days));

  @override
  Future<bool> setPacked(String tripId, String itemId, bool packed) async {
    if (failing) throw StateError('salvataggio non riuscito');
    final trip = stored[tripId];
    if (trip == null) return false;
    final next = {...trip.packedItemIds};
    final changed = packed ? next.add(itemId) : next.remove(itemId);
    if (!changed) return false;
    stored[tripId] = Trip(
      id: trip.id,
      cityName: trip.cityName,
      lat: trip.lat,
      lon: trip.lon,
      startsOn: trip.startsOn,
      days: trip.days,
      capsuleId: trip.capsuleId,
      packedItemIds: next,
      createdAt: trip.createdAt,
    );
    return true;
  }

  @override
  Future<bool> deleteTrip(String id) async {
    if (failing) throw StateError('eliminazione non riuscita');
    return stored.remove(id) != null;
  }
}
