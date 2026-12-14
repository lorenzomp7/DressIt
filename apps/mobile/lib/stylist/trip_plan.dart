// I look di un viaggio e la lista della valigia. Modulo puro: niente rete né database.
import '../models.dart';
import 'availability.dart';
import 'capsule.dart';
import 'coverage.dart';
import 'outfit_rules.dart';
import 'weather.dart';

/// Il look proposto per un giorno del viaggio. [outfit] è vuoto se per quel giorno non c'è nessuna
/// combinazione possibile. [capsuleUsed] è false se la capsula scelta non valeva quel giorno (fuori dalle sue
/// date) e il look è stato composto da tutto l'armadio.
class TripDayOutfit {
  const TripDayOutfit({required this.day, required this.weather, required this.outfit, required this.capsuleUsed});
  final String day;
  final WeatherSummary? weather;
  final List<Item> outfit;
  final bool capsuleUsed;
}

/// Compone un look per ognuno dei [days] (YYYY-MM-DD, in ordine) con le stesse regole dello stylist: capi
/// disponibili quel giorno, poi (se c'è e vale quel giorno) solo la [capsule], poi le regole del meteo di quel
/// giorno ([weather]; senza meteo valgono le regole senza meteo) e la composizione del capo meno recente.
/// Dopo ogni giorno i capi scelti contano come indossati quel giorno (solo in memoria): così i look dei
/// giorni dopo ruotano invece di essere tutti uguali.
/// I giorni in [alreadyPlanned] hanno già un look: si saltano (non compaiono nel risultato e i loro capi non
/// contano per la rotazione, perché non li sceglie questa funzione).
List<TripDayOutfit> planTripOutfits({
  required List<Item> items,
  required List<String> days,
  required Map<String, WeatherSummary?> weather,
  Capsule? capsule,
  int sensitivityC = 0,
  Set<String> alreadyPlanned = const {},
}) {
  var pool = items;
  final result = <TripDayOutfit>[];
  for (final day in days) {
    if (alreadyPlanned.contains(day)) continue;
    final dayWeather = weather[day];
    var available = availableForStylist(pool, today: day);
    final useCapsule = capsule != null && capsuleApplies(capsule, day);
    if (useCapsule) available = onlyCapsule(available, capsule);
    final cov = coverage(available, dayWeather, baseRules: layeringRules(dayWeather, sensitivityC: sensitivityC));
    final outfit = cov.possible ? composeOutfit(cov.eligible, cov.rules, rescuedIds: cov.rescuedIds) : const <Item>[];
    result.add(TripDayOutfit(day: day, weather: dayWeather, outfit: outfit, capsuleUsed: capsule == null || useCapsule));
    if (outfit.isNotEmpty) {
      final chosen = {for (final item in outfit) item.id};
      pool = [for (final item in pool) chosen.contains(item.id) ? item.withLastWornAt(day) : item];
    }
  }
  return result;
}

/// La lista della valigia: i capi di tutti i look uniti per id (senza doppioni), per categoria (nell'ordine
/// di [categoryLabels]) e poi per nome.
List<Item> packingList(Iterable<Iterable<Item>> outfits) {
  final byId = <String, Item>{};
  for (final outfit in outfits) {
    for (final item in outfit) {
      byId.putIfAbsent(item.id, () => item);
    }
  }
  final order = categoryLabels.keys.toList();
  int rank(Item item) {
    final index = order.indexOf(item.category);
    return index < 0 ? order.length : index;
  }

  return byId.values.toList()
    ..sort((a, b) {
      final byCategory = rank(a).compareTo(rank(b));
      if (byCategory != 0) return byCategory;
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
}
