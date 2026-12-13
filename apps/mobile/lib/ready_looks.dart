// «Pronti per oggi»: i look salvati che vanno bene per il meteo di oggi. Modulo puro: niente rete né database.
import 'models.dart';
import 'stylist/availability.dart';
import 'stylist/outfit_rules.dart';
import 'stylist/weather.dart';

/// Quanti look mostra la home al massimo.
const readyLooksMax = 3;

/// L'intervallo di gradi percepiti (inclusi) in cui un look va bene.
class TemperatureRange {
  const TemperatureRange(this.minC, this.maxC);
  final int minC;
  final int maxC;
}

const _lowestC = tempLimitLowC;
const _highestC = tempLimitHighC;

/// Tutti i capi passano `fitsWeather` e, se le regole rendono il capospalla obbligatorio (pioggia, neve o
/// freddo), il look ne ha almeno uno. Non duplica nessuna soglia: usa solo [rules].
bool lookFitsWeather(List<Item> items, LayeringRules rules) {
  if (!items.every((item) => fitsWeather(item, rules))) return false;
  if (rules.outerwear == 'obbligatorio' && !items.any((item) => item.category == 'outerwear')) return false;
  return true;
}

/// Da quale a quale temperatura il look va bene ([lookFitsWeather]), provando i gradi interi da -30 a 45 con
/// le stesse regole dello stylist. [precipitationProbability] e [weatherCode] sono quelli del meteo di oggi,
/// così l'intervallo vale con la stessa pioggia (o senza) di oggi. null se non va bene a nessuna.
TemperatureRange? lookTemperatureRange(
  List<Item> items, {
  int precipitationProbability = 0,
  int weatherCode = 0,
}) {
  int? low;
  int? high;
  for (var t = _lowestC; t <= _highestC; t++) {
    final rules = layeringRules(WeatherSummary(
      feelsLikeC: t,
      minC: t,
      maxC: t,
      precipitationProbability: precipitationProbability,
      weatherCode: weatherCode,
    ));
    if (lookFitsWeather(items, rules)) {
      low ??= t;
      high = t;
    }
  }
  if (low == null || high == null) return null;
  return TemperatureRange(low, high);
}

class ReadyLook {
  const ReadyLook({required this.look, required this.items, required this.range, required this.lastWornAt});
  final Look look;
  final List<Item> items;

  /// Da X a Y °C; null se non si è potuto calcolare o non comprende i gradi di oggi.
  final TemperatureRange? range;

  /// Il giorno (YYYY-MM-DD) più recente in cui è stato indossato uno dei capi; null se mai.
  final String? lastWornAt;
}

String? _lastUse(List<Item> items) {
  String? last;
  for (final item in items) {
    final day = item.lastWornAt;
    if (day != null && (last == null || day.compareTo(last) > 0)) last = day;
  }
  return last;
}

/// I look tra [looks] che vanno bene per [weather], dal meno recente all'ultimo utilizzo (mai indossati per
/// primi, a parità l'ordine di [looks]), al massimo [readyLooksMax]. Restano fuori i look con un capo
/// eliminato o non disponibile per lo stylist (lavanderia, prestato, archiviato, in pausa), con un capo che
/// non va bene per il meteo, o senza capospalla quando le regole lo rendono obbligatorio (pioggia o freddo).
List<ReadyLook> readyLooks({
  required List<Look> looks,
  required List<Item> items,
  required WeatherSummary weather,
  String? today,
}) {
  final rules = layeringRules(weather);
  final conditions = weatherForRules(weather);
  final available = {for (final item in availableForStylist(items, today: today)) item.id: item};
  final found = <({Look look, List<Item> items, String? lastWornAt})>[];
  for (final look in looks) {
    if (look.items.isEmpty || look.items.any((i) => i.itemId == null || !available.containsKey(i.itemId))) continue;
    final lookItems = [for (final i in look.items) available[i.itemId]!];
    if (!lookFitsWeather(lookItems, rules)) continue;
    found.add((look: look, items: lookItems, lastWornAt: _lastUse(lookItems)));
  }
  // Ordinamento stabile: List.sort di Dart non lo è, quindi si decora con la posizione.
  final order = {for (var i = 0; i < found.length; i++) found[i]: i};
  found.sort((a, b) {
    final c = (a.lastWornAt ?? '').compareTo(b.lastWornAt ?? '');
    return c != 0 ? c : order[a]!.compareTo(order[b]!);
  });
  final todayC = rules.temperatureC;
  return [
    for (final f in found.take(readyLooksMax))
      ReadyLook(
        look: f.look,
        items: f.items,
        range: _rangeFor(f.items, conditions, todayC),
        lastWornAt: f.lastWornAt,
      ),
  ];
}

/// L'intervallo con la pioggia e il codice meteo di oggi; null se non comprende i gradi di oggi.
TemperatureRange? _rangeFor(List<Item> items, WeatherForRules? conditions, int? today) {
  final range = lookTemperatureRange(
    items,
    precipitationProbability: conditions?.precipitationProbability ?? 0,
    weatherCode: conditions?.weatherCode ?? 0,
  );
  if (range == null || today == null) return null;
  if (today < range.minC || today > range.maxC) return null;
  return range;
}
