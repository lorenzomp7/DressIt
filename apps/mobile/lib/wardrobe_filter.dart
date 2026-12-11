import 'models.dart';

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
  });

  final String category;
  final Set<String> statuses;
  final Set<String> seasons;
  final int warmthMin;
  final int warmthMax;
  final String query;

  WardrobeFilter copyWith({
    String? category,
    Set<String>? statuses,
    Set<String>? seasons,
    int? warmthMin,
    int? warmthMax,
    String? query,
  }) =>
      WardrobeFilter(
        category: category ?? this.category,
        statuses: statuses ?? this.statuses,
        seasons: seasons ?? this.seasons,
        warmthMin: warmthMin ?? this.warmthMin,
        warmthMax: warmthMax ?? this.warmthMax,
        query: query ?? this.query,
      );

  bool get _warmthActive => warmthMin > 1 || warmthMax < 5;

  /// Quanti filtri del pannello sono attivi (stato, stagione, calore): categoria e ricerca non contano.
  /// In vista Archiviati lo stato è ignorato, quindi non conta.
  int get activeCount =>
      (statuses.isNotEmpty && category != wardrobeFilterArchived ? 1 : 0) +
      (seasons.isNotEmpty ? 1 : 0) +
      (_warmthActive ? 1 : 0);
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
List<Item> filterWardrobe(List<Item> items, WardrobeFilter filter) {
  final archivedOnly = filter.category == wardrobeFilterArchived;
  final query = normalizeSearch(filter.query);
  return [
    for (final item in items)
      if (_matches(item, filter, archivedOnly, query)) item,
  ];
}

bool _matches(Item item, WardrobeFilter f, bool archivedOnly, String query) {
  final archived = item.status == itemStatusArchiviato;
  if (archivedOnly) {
    if (!archived) return false;
  } else {
    if (archived) return false;
    if (f.category != wardrobeFilterAll && item.category != f.category) return false;
    if (f.statuses.isNotEmpty && !f.statuses.contains(item.status)) return false;
  }
  if (f.seasons.isNotEmpty && item.seasons.isNotEmpty && !item.seasons.any(f.seasons.contains)) return false;
  final warmth = item.warmth.clamp(1, 5);
  if (warmth < f.warmthMin || warmth > f.warmthMax) return false;
  if (query.isNotEmpty && !normalizeSearch(item.name).contains(query)) return false;
  return true;
}
