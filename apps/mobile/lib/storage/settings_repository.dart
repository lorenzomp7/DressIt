import 'dart:convert';

import '../models.dart';
import '../stylist/manual_weather.dart';
import '../stylist/outfit_rules.dart';
import 'local_database.dart';

/// Da dove viene il meteo: dalla posizione approssimativa del telefono, da una città scelta a mano
/// o da nessuna delle due (le proposte non tengono conto del tempo).
enum WeatherSource {
  posizione,
  citta,
  nessuna;

  /// Il valore scritto nel database (`weather.source`).
  String get stored => name;

  static WeatherSource? parse(String? value) {
    for (final source in values) {
      if (source.name == value) return source;
    }
    return null;
  }
}

/// La città scelta a mano, con le coordinate del suo centro (dall'elenco dell'app): non sono la posizione
/// dell'utente.
class WeatherCity {
  const WeatherCity({required this.name, required this.lat, required this.lon});
  final String name;
  final double lat;
  final double lon;

  Map<String, dynamic> toJson() => {'name': name, 'lat': lat, 'lon': lon};

  /// null se il JSON non ha nome e coordinate valide.
  static WeatherCity? tryParse(String? text) {
    if (text == null) return null;
    try {
      final json = jsonDecode(text);
      if (json is! Map) return null;
      final name = json['name'];
      final lat = json['lat'];
      final lon = json['lon'];
      if (name is! String || name.isEmpty || lat is! num || lon is! num) return null;
      if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) return null;
      return WeatherCity(name: name, lat: lat.toDouble(), lon: lon.toDouble());
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) => other is WeatherCity && other.name == name && other.lat == lat && other.lon == lon;

  @override
  int get hashCode => Object.hash(name, lat, lon);
}

/// Le scelte dell'utente nella tabella `settings` (chiave e valore di testo). Non salva mai la posizione
/// GPS né il meteo: solo la scelta della fonte e, per la città, il suo nome e le coordinate del centro.
/// Niente UPSERT (SQLite 3.18 di Android 8.0): prima UPDATE e, se non c'era la riga, INSERT, in una transazione.
class SettingsRepository {
  SettingsRepository(this.database);

  final LocalDatabase database;

  static const weatherSourceKey = 'weather.source';
  static const weatherCityKey = 'weather.city';
  static const sensitivityKey = 'stylist.sensitivity';
  static const weatherPresetsKey = 'stylist.weatherPresets';
  static const wardrobeReviewLastOnKey = 'wardrobe.reviewLastOn';
  static const feedbackKey = 'ui.feedback';
  static const stylistCapsuleKey = 'stylist.capsule';

  Future<String?> get(String key) async {
    final db = await database.instance;
    final rows = await db.query('settings', columns: ['value'], where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value']! as String;
  }

  Future<void> set(String key, String value) async {
    final db = await database.instance;
    await db.transaction<void>((txn) async {
      final updated = await txn.update('settings', {'value': value}, where: 'key = ?', whereArgs: [key]);
      if (updated == 0) await txn.insert('settings', {'key': key, 'value': value});
    });
  }

  Future<void> remove(String key) async {
    final db = await database.instance;
    await db.delete('settings', where: 'key = ?', whereArgs: [key]);
  }

  /// La fonte scelta; null se l'utente non ha ancora scelto (o il valore salvato non si riconosce).
  Future<WeatherSource?> weatherSource() async => WeatherSource.parse(await get(weatherSourceKey));

  Future<void> setWeatherSource(WeatherSource source) => set(weatherSourceKey, source.stored);

  /// La città scelta; null se non c'è o il valore salvato non è valido.
  Future<WeatherCity?> weatherCity() async => WeatherCity.tryParse(await get(weatherCityKey));

  Future<void> setWeatherCity(WeatherCity city) => set(weatherCityKey, jsonEncode(city.toJson()));

  /// La sensibilità al freddo (-4 sento freddo … +4 sento caldo); 0 se manca o il valore salvato non è valido.
  Future<int> sensitivity() async {
    final value = int.tryParse(await get(sensitivityKey) ?? '');
    if (value == null || value < minSensitivityC || value > maxSensitivityC) return 0;
    return value;
  }

  /// Salva la sensibilità; fuori da -4..4 lancia [ArgumentError].
  Future<void> setSensitivity(int value) {
    if (value < minSensitivityC || value > maxSensitivityC) {
      throw ArgumentError.value(value, 'value', 'tra $minSensitivityC e $maxSensitivityC');
    }
    return set(sensitivityKey, '$value');
  }

  /// I meteo salvati dall'utente (preset); vuoto se non ce ne sono o il valore salvato non è valido.
  Future<List<ManualWeather>> weatherPresets() async => decodePresets(await get(weatherPresetsKey));

  Future<void> setWeatherPresets(List<ManualWeather> presets) =>
      set(weatherPresetsKey, encodePresets(presets));

  /// Il giorno (YYYY-MM-DD) dell'ultimo riordino dell'armadio; null se manca o il valore salvato non è valido.
  Future<String?> wardrobeReviewLastOn() async => normalizePurchaseDate(await get(wardrobeReviewLastOnKey));

  Future<void> setWardrobeReviewLastOn(String day) => set(wardrobeReviewLastOnKey, day);

  /// L'id della capsula a cui lo stylist si limita; null se non c'è (tutto l'armadio). Non controlla che la
  /// capsula esista ancora: lo fa chi la usa (vedi [clearStylistCapsule]).
  Future<String?> stylistCapsuleId() async {
    final value = await get(stylistCapsuleKey);
    return value == null || value.isEmpty ? null : value;
  }

  /// Sceglie la capsula dello stylist; null toglie la scelta (e la chiave).
  Future<void> setStylistCapsuleId(String? id) => id == null ? remove(stylistCapsuleKey) : set(stylistCapsuleKey, id);

  /// Se animazioni e vibrazione leggera sono attive; true se manca o il valore salvato non si riconosce.
  Future<bool> feedbackEnabled() async => (await get(feedbackKey)) != '0';

  Future<void> setFeedbackEnabled(bool enabled) => set(feedbackKey, enabled ? '1' : '0');
}
