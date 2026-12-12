import 'models.dart';
import 'stylist/versatility.dart';

/// Valore del filtro categoria per «Tutti».
const wardrobeFilterAll = 'all';

/// Valore del filtro categoria per il chip «Archiviati»: non è una categoria.
const wardrobeFilterArchived = 'archiviati';

/// Filtri dell'armadio: categoria, stato, stagione, calore e ricerca per nome. Immutabile.
class WardrobeFilter {
  const WardrobeFilter({
    this.category = wardrobeFilterAll,
    this.statuses = const {},
    this.seasons = const {},
    this.warmthMin = 1,
    this.warmthMax = 5,
    this.query = '',
    this.orphansOnly = false,
  });

  final String category;
  final Set<String> statuses;
  final Set<String> seasons;
  final int warmthMin;
  final int warmthMax;
  final String query;

  /// Solo i capi orfani: al massimo [orphanMaxCombinations] combinazioni (serve la mappa dei conteggi).
  final bool orphansOnly;

  WardrobeFilter copyWith({
    String? category,
    Set<String>? statuses,
    Set<String>? seasons,
    int? warmthMin,
    int? warmthMax,
    String? query,
    bool? orphansOnly,
  }) =>
      WardrobeFilter(
        category: category ?? this.category,
        statuses: statuses ?? this.statuses,
        seasons: seasons ?? this.seasons,
        warmthMin: warmthMin ?? this.warmthMin,
        warmthMax: warmthMax ?? this.warmthMax,
        query: query ?? this.query,
        orphansOnly: orphansOnly ?? this.orphansOnly,
      );

  bool get _warmthActive => warmthMin > 1 || warmthMax < 5;

  /// Quanti filtri del pannello sono attivi (stato, stagione, calore, capi orfani): categoria e ricerca non
  /// contano. In vista Archiviati stato e capi orfani sono ignorati, quindi non contano.
  int get activeCount =>
      (statuses.isNotEmpty && category != wardrobeFilterArchived ? 1 : 0) +
      (seasons.isNotEmpty ? 1 : 0) +
      (_warmthActive ? 1 : 0) +
      (orphansOnly && category != wardrobeFilterArchived ? 1 : 0);
}

/// Ordine della griglia dell'armadio.
enum WardrobeSort { recenti, costoPerUtilizzo, versatili }

/// I capi di [items] nell'ordine [sort], senza modificare la lista. Recenti = ordine ricevuto.
/// Costo per utilizzo: prima i capi con un valore, raggruppati per valuta (EUR per prima, poi le altre in
/// ordine alfabetico), dal costo più alto al più basso; in fondo quelli senza valore. A parità resta
/// l'ordine originale (il sort di Dart non è stabile: si confronta l'indice).
/// Più versatili: dal capo con più combinazioni ([combinations], id -> conteggio) al meno; i capi senza
/// conteggio (null o assenti) in fondo; a parità l'ordine originale.
List<Item> sortWardrobe(List<Item> items, WardrobeSort sort, {Map<String, int?> combinations = const {}}) {
  if (sort == WardrobeSort.recenti) return List.of(items);
  final indexed = [for (var i = 0; i < items.length; i++) (index: i, item: items[i])];
  if (sort == WardrobeSort.versatili) {
    indexed.sort((a, b) {
      final ca = combinations[a.item.id], cb = combinations[b.item.id];
      if (ca == null || cb == null) {
        if (ca != null) return -1;
        if (cb != null) return 1;
        return a.index.compareTo(b.index);
      }
      final byCount = cb.compareTo(ca);
      return byCount != 0 ? byCount : a.index.compareTo(b.index);
    });
    return [for (final e in indexed) e.item];
  }
  int rank(String currency) => currency == defaultCurrency ? 0 : 1;
  indexed.sort((a, b) {
    final ca = a.item.costPerWearCents, cb = b.item.costPerWearCents;
    if (ca == null || cb == null) {
      if (ca != null) return -1;
      if (cb != null) return 1;
      return a.index.compareTo(b.index);
    }
    final ra = rank(a.item.currency), rb = rank(b.item.currency);
    if (ra != rb) return ra.compareTo(rb);
    final byCurrency = a.item.currency.compareTo(b.item.currency);
    if (byCurrency != 0) return byCurrency;
    final byCost = cb.compareTo(ca);
    return byCost != 0 ? byCost : a.index.compareTo(b.index);
  });
  return [for (final e in indexed) e.item];
}

const _accents = <String, String>{
  'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
};

/// Testo per il confronto nella ricerca: senza spazi ai bordi, minuscolo, spazi multipli ridotti a uno,
/// accenti italiani tolti.
String normalizeSearch(String s) {
  final lower = s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final out = StringBuffer();
  for (final r in lower.runes) {
    final c = String.fromCharCode(r);
    out.write(_accents[c] ?? c);
  }
  return out.toString();
}

/// I capi che passano [filter], nello stesso ordine di [items]. Tutte le condizioni valgono insieme.
/// Il filtro «Capi orfani» usa [combinations] (id -> conteggio, da computeVersatility).
List<Item> filterWardrobe(List<Item> items, WardrobeFilter filter, {Map<String, int?> combinations = const {}}) {
  final archivedOnly = filter.category == wardrobeFilterArchived;
  final query = normalizeSearch(filter.query);
  return [
    for (final item in items)
      if (_matches(item, filter, archivedOnly, query, combinations)) item,
  ];
}

bool _matches(Item item, WardrobeFilter f, bool archivedOnly, String query, Map<String, int?> combinations) {
  final archived = item.status == itemStatusArchiviato;
  if (archivedOnly) {
    if (!archived) return false;
  } else {
    if (archived) return false;
    if (f.orphansOnly) {
      final n = combinations[item.id];
      if (n == null || n > orphanMaxCombinations) return false;
    }
    if (f.category != wardrobeFilterAll && item.category != f.category) return false;
    if (f.statuses.isNotEmpty && !f.statuses.contains(item.status)) return false;
  }
  if (f.seasons.isNotEmpty && item.seasons.isNotEmpty && !item.seasons.any(f.seasons.contains)) return false;
  final warmth = item.warmth.clamp(1, 5);
  if (warmth < f.warmthMin || warmth > f.warmthMax) return false;
  if (query.isNotEmpty && !normalizeSearch(item.name).contains(query)) return false;
  return true;
}
