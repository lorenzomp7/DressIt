import 'models.dart';
import 'stylist/versatility.dart';
import 'wardrobe_stats.dart';
import 'wear_day.dart';

/// Valore del filtro categoria per «Tutti».
const wardrobeFilterAll = 'all';

/// Valore del filtro categoria per il chip «Archiviati»: non è una categoria.
const wardrobeFilterArchived = 'archiviati';

/// Dopo quanti giorni senza utilizzo la card della griglia dice «Non indossato da 60 giorni».
const wardrobeIdleBadgeDays = 60;

/// Le scelte del filtro «Non indossati da», in giorni.
const wardrobeIdleDaysOptions = [statsRecentDays, wardrobeIdleBadgeDays, statsIdleDays];

/// Filtri dell'armadio: categoria, stato, stagione, calore, colore, stile, «non indossati da» e ricerca per
/// nome. Immutabile.
class WardrobeFilter {
  const WardrobeFilter({
    this.category = wardrobeFilterAll,
    this.statuses = const {},
    this.seasons = const {},
    this.warmthMin = 1,
    this.warmthMax = 5,
    this.query = '',
    this.orphansOnly = false,
    this.colors = const {},
    this.formalities = const {},
    this.idleDays,
  });

  final String category;
  final Set<String> statuses;
  final Set<String> seasons;
  final int warmthMin;
  final int warmthMax;
  final String query;

  /// Solo i capi orfani: al massimo [orphanMaxCombinations] combinazioni (serve la mappa dei conteggi).
  final bool orphansOnly;

  /// Colori scelti, nella forma di [normalizeColorName]: passa il capo che ne ha almeno uno.
  final Set<String> colors;

  /// Formalità scelte (chiavi di `formalityLabels`): passa il capo con una di queste.
  final Set<String> formalities;

  /// Solo i capi mai indossati o non indossati da almeno questi giorni (30, 60 o 90); null = nessun filtro.
  /// Non si imposta con [copyWith] (non potrebbe rimetterlo a null): usa [withIdleDays].
  final int? idleDays;

  WardrobeFilter withIdleDays(int? days) => WardrobeFilter(
        category: category,
        statuses: statuses,
        seasons: seasons,
        warmthMin: warmthMin,
        warmthMax: warmthMax,
        query: query,
        orphansOnly: orphansOnly,
        colors: colors,
        formalities: formalities,
        idleDays: days,
      );

  WardrobeFilter copyWith({
    String? category,
    Set<String>? statuses,
    Set<String>? seasons,
    int? warmthMin,
    int? warmthMax,
    String? query,
    bool? orphansOnly,
    Set<String>? colors,
    Set<String>? formalities,
  }) =>
      WardrobeFilter(
        category: category ?? this.category,
        statuses: statuses ?? this.statuses,
        seasons: seasons ?? this.seasons,
        warmthMin: warmthMin ?? this.warmthMin,
        warmthMax: warmthMax ?? this.warmthMax,
        query: query ?? this.query,
        orphansOnly: orphansOnly ?? this.orphansOnly,
        colors: colors ?? this.colors,
        formalities: formalities ?? this.formalities,
        idleDays: idleDays,
      );

  bool get _warmthActive => warmthMin > 1 || warmthMax < 5;

  /// Quanti filtri del pannello sono attivi (stato, stagione, calore, capi orfani, colore, stile, non
  /// indossati da): categoria e ricerca non contano. In vista Archiviati stato, capi orfani e non indossati
  /// da sono ignorati, quindi non contano.
  int get activeCount =>
      (statuses.isNotEmpty && category != wardrobeFilterArchived ? 1 : 0) +
      (seasons.isNotEmpty ? 1 : 0) +
      (_warmthActive ? 1 : 0) +
      (orphansOnly && category != wardrobeFilterArchived ? 1 : 0) +
      (colors.isNotEmpty ? 1 : 0) +
      (formalities.isNotEmpty ? 1 : 0) +
      (idleDays != null && category != wardrobeFilterArchived ? 1 : 0);
}

/// Ordine della griglia dell'armadio.
enum WardrobeSort { recenti, costoPerUtilizzo, versatili, ultimoUtilizzo }

/// I capi di [items] nell'ordine [sort], senza modificare la lista. Recenti = ordine ricevuto.
/// Costo per utilizzo: prima i capi con un valore, raggruppati per valuta (EUR per prima, poi le altre in
/// ordine alfabetico), dal costo più alto al più basso; in fondo quelli senza valore. A parità resta
/// l'ordine originale (il sort di Dart non è stabile: si confronta l'indice).
/// Più versatili: dal capo con più combinazioni ([combinations], id -> conteggio) al meno; i capi senza
/// conteggio (null o assenti) in fondo; a parità l'ordine originale.
/// Ultimo utilizzo: prima i mai indossati (nell'ordine ricevuto), poi dal giorno più vecchio al più recente;
/// in fondo i capi con un ultimo giorno non valido; a parità l'ordine originale.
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
  if (sort == WardrobeSort.ultimoUtilizzo) {
    int group(Item i) => i.wearCount <= 0 ? 0 : (isDayString(i.lastWornAt) ? 1 : 2);
    indexed.sort((a, b) {
      final ga = group(a.item), gb = group(b.item);
      if (ga != gb) return ga.compareTo(gb);
      if (ga == 1) {
        final byDay = a.item.lastWornAt!.compareTo(b.item.lastWornAt!);
        if (byDay != 0) return byDay;
      }
      return a.index.compareTo(b.index);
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
/// Il filtro «Non indossati da» ([WardrobeFilter.idleDays]) richiede [now]: senza, lancia ArgumentError.
List<Item> filterWardrobe(List<Item> items, WardrobeFilter filter,
    {Map<String, int?> combinations = const {}, DateTime? now}) {
  if (filter.idleDays != null && now == null) {
    throw ArgumentError.value(now, 'now', 'serve per il filtro «Non indossati da»');
  }
  final archivedOnly = filter.category == wardrobeFilterArchived;
  final query = normalizeSearch(filter.query);
  return [
    for (final item in items)
      if (_matches(item, filter, archivedOnly, query, combinations, now)) item,
  ];
}

bool _matches(
    Item item, WardrobeFilter f, bool archivedOnly, String query, Map<String, int?> combinations, DateTime? now) {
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
    final idle = f.idleDays;
    if (idle != null && item.wearCount > 0 && !wornBeforeWindow(item.lastWornAt, now!, idle)) return false;
  }
  if (f.colors.isNotEmpty && !item.colors.any((c) => f.colors.contains(normalizeColorName(c)))) return false;
  if (f.formalities.isNotEmpty && !f.formalities.contains(item.formality)) return false;
  if (f.seasons.isNotEmpty && item.seasons.isNotEmpty && !item.seasons.any(f.seasons.contains)) return false;
  final warmth = item.warmth.clamp(1, 5);
  if (warmth < f.warmthMin || warmth > f.warmthMax) return false;
  if (query.isNotEmpty && !normalizeSearch(item.name).contains(query)) return false;
  return true;
}

/// I colori proposti dal filtro: quelli dei capi della vista corrente ([archived]: solo gli archiviati,
/// altrimenti solo i non archiviati), nella forma di [normalizeColorName], senza doppioni e in ordine
/// alfabetico, più i colori già [selected] anche se non ci sono più (così si possono togliere).
List<String> wardrobeColorOptions(List<Item> items, {required bool archived, Set<String> selected = const {}}) {
  final names = <String>{...selected};
  for (final item in items) {
    if ((item.status == itemStatusArchiviato) != archived) continue;
    for (final c in item.colors) {
      final name = normalizeColorName(c);
      if (name.isNotEmpty) names.add(name);
    }
  }
  return names.toList()..sort();
}

/// L'etichetta di utilizzo della card: «Mai indossato», «Non indossato da 60 giorni» (letterale anche per
/// chi è fermo da più tempo) o null. Null anche per un capo archiviato o con un ultimo giorno non valido o futuro.
String? wardrobeUsageBadge(Item item, DateTime now) {
  if (item.status == itemStatusArchiviato) return null;
  if (item.wearCount <= 0) return wearCountLabel(0);
  if (wornBeforeWindow(item.lastWornAt, now, wardrobeIdleBadgeDays)) {
    return 'Non indossato da $wardrobeIdleBadgeDays giorni';
  }
  return null;
}
