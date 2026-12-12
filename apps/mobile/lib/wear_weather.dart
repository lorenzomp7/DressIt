import 'stylist/outfit_rules.dart';
import 'stylist/weather.dart';
import 'wear_day.dart';

/// Il meteo di un giorno in cui si è segnato cosa si è indossato: solo quattro numeri (percepita, minima,
/// massima in °C e se pioveva). Niente luogo, niente coordinate.
class WearWeather {
  const WearWeather({required this.feelsLikeC, required this.minC, required this.maxC, required this.rain});

  final int feelsLikeC;
  final int minC;
  final int maxC;
  final bool rain;

  /// Limiti accettati dal database (CHECK della tabella `wear_weather`).
  static const lowLimitC = -60;
  static const highLimitC = 60;

  static bool _inRange(int value) => value >= lowLimitC && value <= highLimitC;

  /// Il meteo da conservare per [summary]; la pioggia è quella che le regole dello stylist chiamano così
  /// (codice meteo o probabilità). null se un valore è fuori da -60..60 °C: meglio nessun dato che uno sbagliato.
  static WearWeather? fromSummary(WeatherSummary summary) {
    if (!_inRange(summary.feelsLikeC) || !_inRange(summary.minC) || !_inRange(summary.maxC)) return null;
    return WearWeather(
      feelsLikeC: summary.feelsLikeC,
      minC: summary.minC,
      maxC: summary.maxC,
      rain: layeringRules(summary).pioggia,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WearWeather &&
      other.feelsLikeC == feelsLikeC &&
      other.minC == minC &&
      other.maxC == maxC &&
      other.rain == rain;

  @override
  int get hashCode => Object.hash(feelsLikeC, minC, maxC, rain);

  /// «percepiti 8 °C · min 5 / max 11 °C · pioggia».
  String get label => 'percepiti $feelsLikeC °C · min $minC / max $maxC °C · ${rain ? 'pioggia' : 'senza pioggia'}';

  @override
  String toString() => 'WearWeather($label)';
}

/// Un giorno con il suo meteo e gli id dei capi indossati quel giorno.
class WornWeatherDay {
  const WornWeatherDay({required this.day, required this.weather, required this.itemIds});

  /// YYYY-MM-DD.
  final String day;
  final WearWeather weather;
  final List<String> itemIds;
}

/// Quanti gradi di differenza della percepita si accettano per dire che due giorni sono simili.
const similarFeelsLikeToleranceC = 3;

/// Quanti giorni simili al massimo si mostrano.
const maxSimilarWeatherDays = 5;

/// I giorni passati più simili a [reference]: solo prima di [today] (YYYY-MM-DD), con la stessa pioggia, la
/// percepita entro [similarFeelsLikeToleranceC] gradi e almeno un capo. In ordine di distanza crescente e,
/// a parità, dal giorno più recente; al massimo [maxSimilarWeatherDays]. Senza [reference] la lista è vuota.
List<WornWeatherDay> similarWeatherDays({
  required WearWeather? reference,
  required List<WornWeatherDay> days,
  required String today,
}) {
  if (reference == null) return const [];
  final candidates = [
    for (final d in days)
      // I giorni in YYYY-MM-DD si confrontano come testo.
      if (d.day.compareTo(today) < 0 &&
          d.weather.rain == reference.rain &&
          (d.weather.feelsLikeC - reference.feelsLikeC).abs() <= similarFeelsLikeToleranceC &&
          d.itemIds.isNotEmpty)
        d,
  ];
  int distance(WornWeatherDay d) => (d.weather.feelsLikeC - reference.feelsLikeC).abs();
  candidates.sort((a, b) {
    final byDistance = distance(a).compareTo(distance(b));
    return byDistance != 0 ? byDistance : b.day.compareTo(a.day);
  });
  return candidates.take(maxSimilarWeatherDays).toList();
}

/// «gio 03/12 · percepiti 8 °C · min 5 / max 11 °C · pioggia».
String wornWeatherLine(String day, WearWeather weather) => '${shortDayLabel(day)} · ${weather.label}';
