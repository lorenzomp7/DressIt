// Servizi finti dello stylist per i test: impostazioni in memoria, posizione e meteo decisi dal test.
import 'package:dressit/ai/garment_labeler.dart';
import 'package:dressit/ai/stylist_writer.dart';
import 'package:dressit/app.dart';
import 'package:dressit/feedback.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/today_weather.dart';
import 'package:dressit/weather/location.dart';
import 'package:dressit/weather/open_meteo.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi;

import 'memory_capsules.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';
import 'memory_proposals.dart';
import 'memory_style_votes.dart';
import 'memory_trips.dart';
import 'memory_wardrobe.dart';
import 'memory_wishlist.dart';

/// Le impostazioni in una mappa: il database non si apre mai (`LocalDatabase` si apre solo alla prima lettura).
class MemorySettings extends SettingsRepository {
  MemorySettings([Map<String, String> initial = const {}])
      : super(LocalDatabase(factory: databaseFactoryFfi, databasePath: 'non-si-apre-mai.db')) {
    store.addAll(initial);
  }

  final Map<String, String> store = {};

  /// true: ogni lettura e scrittura lancia un errore (database che non risponde).
  bool failing = false;

  @override
  Future<String?> get(String key) async {
    if (failing) throw StateError('impostazioni non leggibili');
    return store[key];
  }

  @override
  Future<void> set(String key, String value) async {
    if (failing) throw StateError('impostazioni non scrivibili');
    store[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    store.remove(key);
  }
}

/// Una posizione decisa dal test; registra se è stato chiesto il permesso.
class FakeLocation implements LocationSource {
  FakeLocation(this.result);
  LocationResult result;

  /// Il valore di `askPermission` di ogni chiamata.
  final List<bool> asked = [];

  @override
  Future<LocationResult> locate({required bool askPermission}) async {
    asked.add(askPermission);
    return result;
  }
}

/// Un meteo deciso dal test (null: non disponibile); registra le coordinate chieste.
class FakeWeather extends WeatherClient {
  FakeWeather(this.summary);
  WeatherSummary? summary;
  final List<(double, double)> calls = [];

  /// I giorni chiesti con forecastForDay, con le coordinate.
  final List<(double, double, String)> dayCalls = [];

  @override
  Future<WeatherSummary?> forecast(double lat, double lon) async {
    calls.add((lat, lon));
    return summary;
  }

  @override
  Future<WeatherSummary?> forecastForDay(double lat, double lon, String day) async {
    dayCalls.add((lat, lon, day));
    return summary;
  }

  /// Le richieste di forecastForDays: i giorni chiesti (una chiamata = una richiesta).
  final List<List<String>> daysCalls = [];

  /// Se impostato, il meteo di ogni giorno (un giorno che manca vale null); senza, [summary] per tutti.
  Map<String, WeatherSummary?>? perDay;

  @override
  Future<Map<String, WeatherSummary?>> forecastForDays(double lat, double lon, List<String> days) async {
    daysCalls.add([...days]);
    final byDay = perDay;
    return {for (final day in days) day: byDay == null ? summary : byDay[day]};
  }
}

/// Un meteo freddo: 6 °C percepiti, minima 3 °C. Il capospalla è obbligatorio e il calore minimo è 2.
const coldWeather = WeatherSummary(
  temperatureC: 7,
  description: 'sereno',
  feelsLikeC: 6,
  minC: 3,
  maxC: 9,
  precipitationProbability: 10,
);

/// Un meteo caldo: 30 °C percepiti. Calore massimo 3, capospalla escluso.
const hotWeather = WeatherSummary(
  temperatureC: 29,
  description: 'sereno',
  feelsLikeC: 30,
  minC: 25,
  maxC: 31,
  precipitationProbability: 0,
);

/// [looks] è il repository dei look in memoria: chi ne ha bisogno lo crea con lo stesso armadio dell'app
/// ([MemoryLooks]); se manca ne basta uno con un armadio vuoto.
AppServices fakeServices({
  GarmentLabeler? labeler,
  StylistWriter? stylistWriter,
  MemorySettings? settings,
  LocationSource? location,
  WeatherClient? weather,
  MemoryLooks? looks,
  MemoryStyleVotes? votes,
  MemoryPlans? plans,
  MemoryProposals? proposals,
  MemoryWishlist? wishlist,
  MemoryCapsules? capsules,
  MemoryTrips? trips,
  TodayWeather? todayWeather,
  FeedbackPrefs? feedback,
}) {
  final usedLooks = looks ?? MemoryLooks(MemoryWardrobe());
  final usedPlans = plans ?? MemoryPlans(usedLooks);
  final usedCapsules = capsules ?? MemoryCapsules(usedLooks.wardrobe);
  return AppServices(
    settings: settings ?? MemorySettings(),
    weather: weather ?? FakeWeather(null),
    location: location ?? FakeLocation(LocationResult.negato),
    looks: usedLooks,
    votes: votes ?? MemoryStyleVotes(),
    plans: usedPlans,
    proposals: proposals ?? MemoryProposals(usedLooks.wardrobe),
    wishlist: wishlist ?? MemoryWishlist(),
    capsules: usedCapsules,
    trips: trips ?? MemoryTrips(usedLooks, usedPlans, usedCapsules),
    todayWeather: todayWeather ?? TodayWeather(),
    feedback: feedback ?? FeedbackPrefs(),
    labeler: labeler,
    stylistWriter: stylistWriter ?? const RuleStylist(),
  );
}
