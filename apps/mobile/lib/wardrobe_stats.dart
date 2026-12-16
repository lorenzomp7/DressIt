import 'models.dart';
import 'wear_day.dart';

/// Finestra di «usati di recente», in giorni (oggi compreso).
const statsRecentDays = 30;

/// Dopo quanti giorni senza utilizzo un capo risulta «non indossato», oggi compreso.
const statsIdleDays = 90;

/// Quanti capi mostrano «Più indossati» e «Meno indossati».
const statsTopN = 5;

/// Una voce di un riepilogo: [count] capi su un totale, [percent] intera (arrotondata al più vicino).
class StatsShare {
  const StatsShare({required this.key, required this.label, required this.count, required this.percent});

  final String key;
  final String label;
  final int count;
  final int percent;
}

/// Il capo più economico e il più caro per costo per utilizzo, in una valuta. Con un solo capo coincidono.
class CostPerWearExtremes {
  const CostPerWearExtremes({required this.currency, required this.best, required this.worst});

  final String currency;
  final Item best;
  final Item worst;
}

/// Statistiche dell'armadio, calcolate una volta dai capi letti dal database. Contano solo i capi non
/// archiviati (in lavanderia o prestati inclusi). Non modifica la lista ricevuta.
class WardrobeStats {
  const WardrobeStats._({
    required this.totalItems,
    required this.mostWorn,
    required this.leastWorn,
    required this.notWornInIdleDays,
    required this.wornInRecentDays,
    required this.byCategory,
    required this.byColor,
    required this.costPerWear,
  });

  factory WardrobeStats.compute(List<Item> items, {required DateTime today, int topN = statsTopN}) {
    final active = [
      for (final item in items)
        if (item.status != itemStatusArchiviato) item,
    ];
    final total = active.length;
    final recentStart = _windowStart(today, statsRecentDays);
    final idleStart = _windowStart(today, statsIdleDays);

    // Indice nella lista ricevuta: ultimo criterio per i pari merito.
    final order = <Item, int>{for (var i = 0; i < active.length; i++) active[i]: i};
    int byRecency(Item a, Item b) => (b.lastWornAt ?? '').compareTo(a.lastWornAt ?? '');
    int byIndex(Item a, Item b) => order[a]!.compareTo(order[b]!);

    final most = [
      for (final item in active)
        if (item.wearCount > 0) item,
    ]..sort((a, b) {
        final c = b.wearCount.compareTo(a.wearCount);
        if (c != 0) return c;
        final r = byRecency(a, b);
        return r != 0 ? r : byIndex(a, b);
      });
    final least = [...active]..sort((a, b) {
        final c = a.wearCount.compareTo(b.wearCount);
        if (c != 0) return c;
        final r = byRecency(a, b);
        return r != 0 ? r : byIndex(a, b);
      });

    bool used(Item i, String start) {
      final last = i.lastWornAt;
      return last != null && last.compareTo(start) >= 0;
    }

    final idle = [
      for (final item in active)
        if (!used(item, idleStart)) item,
    ]..sort((a, b) {
        // Prima i mai indossati, poi dal meno recente.
        final la = a.lastWornAt, lb = b.lastWornAt;
        if (la == null && lb != null) return -1;
        if (la != null && lb == null) return 1;
        final c = (la ?? '').compareTo(lb ?? '');
        return c != 0 ? c : byIndex(a, b);
      });

    final recent = active.where((i) => used(i, recentStart)).length;

    return WardrobeStats._(
      totalItems: total,
      mostWorn: most.take(topN).toList(),
      leastWorn: least.take(topN).toList(),
      notWornInIdleDays: idle,
      wornInRecentDays: recent,
      byCategory: _categories(active, total),
      byColor: _colors(active, total),
      costPerWear: _costPerWear(active),
    );
  }

  /// Capi non archiviati.
  final int totalItems;

  /// Dal più indossato, solo capi indossati almeno una volta; al massimo `topN`.
  final List<Item> mostWorn;

  /// Dal meno indossato (i mai indossati per primi); al massimo `topN`.
  final List<Item> leastWorn;

  /// Capi mai indossati o non indossati dal giorno che apre la finestra di [statsIdleDays]: mai indossati
  /// per primi, poi dal meno recente.
  final List<Item> notWornInIdleDays;

  /// Capi indossati negli ultimi [statsRecentDays] giorni (oggi compreso; un giorno futuro conta).
  final int wornInRecentDays;

  /// null se non ci sono capi.
  int? get percentWornInRecentDays => totalItems == 0 ? null : _percent(wornInRecentDays, totalItems);

  final List<StatsShare> byCategory;

  /// Un capo con più colori conta in ognuno: la somma delle percentuali può superare 100.
  final List<StatsShare> byColor;

  /// Una voce per valuta: l'euro per primo, poi in ordine alfabetico.
  final List<CostPerWearExtremes> costPerWear;
}

/// Il primo giorno (YYYY-MM-DD) di una finestra di [days] giorni che finisce oggi. Si ricostruisce dal
/// calendario, senza Duration: il cambio d'ora non sposta il giorno.
String _windowStart(DateTime today, int days) => localDay(DateTime(today.year, today.month, today.day - (days - 1)));

int _percent(int count, int total) => (count * 200 + total) ~/ (2 * total);

List<StatsShare> _categories(List<Item> active, int total) {
  final counts = <String, int>{};
  for (final item in active) {
    counts[item.category] = (counts[item.category] ?? 0) + 1;
  }
  final known = categoryLabels.keys.where(counts.containsKey);
  final unknown = counts.keys.where((k) => !categoryLabels.containsKey(k)).toList()..sort();
  return [
    for (final key in [...known, ...unknown])
      StatsShare(key: key, label: categoryLabel(key), count: counts[key]!, percent: _percent(counts[key]!, total)),
  ];
}

/// Il nome di un colore per confrontarlo: senza spazi ai bordi, minuscolo, spazi multipli ridotti a uno.
String normalizeColorName(String raw) => raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

const _noColorLabel = 'Senza colore';

List<StatsShare> _colors(List<Item> active, int total) {
  final counts = <String, int>{};
  var noColor = 0;
  for (final item in active) {
    final names = {
      for (final c in item.colors)
        if (c.trim().isNotEmpty) normalizeColorName(c),
    };
    if (names.isEmpty) {
      noColor++;
    } else {
      for (final name in names) {
        counts[name] = (counts[name] ?? 0) + 1;
      }
    }
  }
  final shares = [
    for (final e in counts.entries)
      StatsShare(key: e.key, label: e.key, count: e.value, percent: _percent(e.value, total)),
    if (noColor > 0)
      StatsShare(key: _noColorLabel, label: _noColorLabel, count: noColor, percent: _percent(noColor, total)),
  ];
  shares.sort((a, b) {
    final c = b.count.compareTo(a.count);
    return c != 0 ? c : a.label.compareTo(b.label);
  });
  return shares;
}

List<CostPerWearExtremes> _costPerWear(List<Item> active) {
  final byCurrency = <String, List<Item>>{};
  for (final item in active) {
    if (item.costPerWearCents == null) continue;
    byCurrency.putIfAbsent(item.currency, () => []).add(item);
  }
  final currencies = byCurrency.keys.toList()
    ..sort((a, b) {
      if (a == b) return 0;
      if (a == defaultCurrency) return -1;
      if (b == defaultCurrency) return 1;
      return a.compareTo(b);
    });
  return [
    for (final currency in currencies)
      () {
        final list = byCurrency[currency]!;
        var best = list.first, worst = list.first;
        for (final item in list.skip(1)) {
          if (item.costPerWearCents! < best.costPerWearCents!) best = item;
          if (item.costPerWearCents! > worst.costPerWearCents!) worst = item;
        }
        return CostPerWearExtremes(currency: currency, best: best, worst: worst);
      }(),
  ];
}
