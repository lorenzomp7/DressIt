// Copertura e composizione dell'outfit, portate da apps/api/src/services/outfitRules.ts
// (coverage, findCombination, composeOutfit e i messaggi). Moduli puri: niente rete né database.
// L'ordinamento è sempre stabile come Array.sort di TypeScript (List.sort di Dart non lo è):
// a parità di chiave resta l'ordine dato, e da questo dipende quale capo viene proposto.
import '../models.dart';
import 'outfit_rules.dart';
import 'weather.dart';

/// Soglie per proporre più di una combinazione: 2 top e 2 bottom, oppure un abito.
const minTops = 2;
const minBottoms = 2;
const minDresses = 1;

/// Tetto ai candidati provati da [findCombination]: oltre, la ricerca si ferma senza bloccare la richiesta.
const maxSearchNodes = 20000;

class Coverage {
  const Coverage({
    required this.ok,
    required this.possible,
    required this.rules,
    required this.eligible,
    required this.counts,
    required this.missing,
    required this.message,
    required this.warnings,
    required this.rescuedIds,
    required this.rulesBlocked,
  });

  /// Abbastanza capi adatti per più proposte (2 top e 2 bottom, oppure un abito).
  final bool ok;

  /// Almeno un outfit è possibile (un top e un bottom, o un abito).
  final bool possible;
  final LayeringRules rules;

  /// Capi adatti a oggi (ripescati compresi).
  final List<Item> eligible;
  final Map<String, int> counts;

  /// Categorie da aggiungere: sotto soglia se l'outfit è possibile, assenti se non lo è; vuoto se [ok].
  final List<String> missing;

  /// Risposta all'utente quando non ci sono abbastanza capi, altrimenti null.
  final String? message;
  final List<String> warnings;
  final List<String> rescuedIds;

  /// Senza le regole «Non abbinare» un outfit ci sarebbe: sono le regole a impedirlo.
  final bool rulesBlocked;
}

class Combination {
  const Combination({required this.items, required this.truncated});

  /// La combinazione trovata, o null.
  final List<Item>? items;

  /// Ricerca fermata al tetto: un null non dimostra che non ci siano combinazioni.
  final bool truncated;
}

/// Ordina in modo stabile: a parità di [compare] resta l'ordine di partenza.
List<T> _stableSorted<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final list = items.toList();
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
  indexed.sort((a, b) {
    final c = compare(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final entry in indexed) entry.$2];
}

/// I capi dal meno usato di recente (mai indossati prima di tutti); a parità resta l'ordine dato.
/// I giorni sono YYYY-MM-DD: il confronto di testo è quello di `localeCompare` di TypeScript.
/// A parità di giorno vengono prima i più amati («Quanto lo ami»); senza valore vale 2, quindi senza
/// valori l'ordine è quello di sempre.
List<Item> byLeastRecent(List<Item> items) => _stableSorted(items, (a, b) {
      final c = (a.lastWornAt ?? '').compareTo(b.lastWornAt ?? '');
      return c != 0 ? c : _loveRank(b).compareTo(_loveRank(a));
    });

int _loveRank(Item i) => i.love ?? 2;

/// Alternative a un capo: prima il calore più vicino al suo, a parità la meno usata di recente.
List<Item> byClosestWarmth(List<Item> items, Item to) {
  int distance(Item i) => (i.warmth - to.warmth).abs();
  return _stableSorted(byLeastRecent(items), (a, b) => distance(a).compareTo(distance(b)));
}

String _temp(LayeringRules rules) => '${rules.temperatureC} °C';

/// «Oggi» o «Per domani 20:00–23:00», all'inizio di una frase per l'utente.
String when(LayeringRules rules) => rules.occasione == null ? 'Oggi' : 'Per ${rules.occasione}';

/// Se i capi della categoria esclusi dal meteo erano troppo pesanti o troppo leggeri
/// ('pesanti' o 'leggeri'; null: nessuno escluso).
String? _excludedDirection(List<Item> wardrobe, String category, LayeringRules rules) {
  final excluded = wardrobe.where((i) => i.category == category && !fitsWeather(i, rules)).toList();
  if (excluded.isEmpty) return null;
  // Un capo con limiti di temperatura è troppo pesante o leggero secondo i suoi gradi, non secondo il calore.
  bool heavy(Item i) =>
      temperatureMismatch(i, rules) != null ? temperatureMismatch(i, rules) == 'pesanti' : i.warmth > rules.warmthMax;
  return excluded.any(heavy) ? 'pesanti' : 'leggeri';
}

String _categoryPhrase(String category, String? direction) {
  final label = 'capi «${categoryLabel(category)}»';
  if (category == 'top') {
    if (direction == 'pesanti') return '$label leggeri (magliette, canotte o camicie leggere)';
    return '$label (magliette, camicie o maglie)';
  }
  if (direction == 'pesanti') return '$label leggeri (shorts, gonne o pantaloni leggeri)';
  if (direction == 'leggeri') return '$label più caldi (pantaloni lunghi o gonne pesanti)';
  return '$label (pantaloni, gonne o shorts)';
}

/// Messaggio quando nessun outfit è possibile: nomina le categorie da aggiungere e, se serve, gli abiti fuori meteo.
String blockingMessage(List<Item> wardrobe, List<String> missing, LayeringRules rules) {
  final directions = [for (final c in missing) _excludedDirection(wardrobe, c, rules)];
  final dressDirection = _excludedDirection(wardrobe, 'dress', rules);
  final byWeather = rules.band != null && (directions.any((d) => d != null) || dressDirection != null);

  final clauses = [
    for (var i = 0; i < missing.length; i++)
      '${_categoryPhrase(missing[i], directions[i])}'
          '${directions[i] != null ? ': quelli che hai non sono adatti' : ': non ne hai'}',
  ];
  final start = byWeather ? 'Per ${_temp(rules)} ti mancano' : 'Per proporti un outfit ti mancano';
  final add = missing.length == 1 ? 'Aggiungine uno' : 'Aggiungine almeno uno per tipo';

  var dress = ', oppure un abito.';
  if (dressDirection != null) {
    final n = wardrobe.where((i) => i.category == 'dress').length;
    final which = n == 1 ? 'il tuo abito è troppo' : 'i tuoi $n abiti sono troppo';
    dress = dressDirection == 'pesanti'
        ? ', oppure un abito più leggero: $which pesant${n == 1 ? 'e' : 'i'} per ${_temp(rules)}.'
        : ', oppure un abito più caldo: $which legger${n == 1 ? 'o' : 'i'} per ${_temp(rules)}.';
  }
  return '$start ${clauses.join(' e ')}. $add$dress';
}

/// Messaggio quando c'è un solo outfit possibile, composto dal codice.
String fewItemsMessage(List<String> missing, LayeringRules rules) {
  final where = missing.length == 1 ? (missing[0] == 'top' ? 'sopra' : 'sotto') : 'sopra o sotto';
  final adatti = rules.band != null ? 'adatti al meteo' : 'nel tuo armadio';
  return 'Con pochi capi $adatti ti propongo una combinazione con i capi che non metti da più tempo: '
      'aggiungi un altro capo $where per avere proposte diverse.';
}

Map<String, int> _countByCategory(List<Item> items) {
  final counts = <String, int>{
    'top': 0,
    'bottom': 0,
    'dress': 0,
    'outerwear': 0,
    'shoes': 0,
    'accessory': 0,
    'bag': 0,
  };
  for (final i in items) {
    counts[i.category] = (counts[i.category] ?? 0) + 1;
  }
  return counts;
}

/// Una coppia di ID di capi da non abbinare.
typedef ForbiddenPair = (String, String);

/// Conta i capi che restano dopo le regole di oggi. Con 2 top e 2 bottom (o un abito) le proposte possono
/// essere diverse; con almeno un top e un bottom il codice compone l'unico outfit possibile; altrimenti
/// la risposta nomina la categoria da aggiungere. Con le coppie vietate serve anche una combinazione che
/// le rispetti: se non c'è, ma senza regole ci sarebbe, la risposta invita a ricontrollare le regole.
Coverage coverage(
  List<Item> wardrobe,
  WeatherSummary? weather, {
  LayeringRules? baseRules,
  List<ForbiddenPair> forbidden = const [],
}) {
  final selected = selectEligible(wardrobe, baseRules ?? layeringRules(weather));
  final eligible = selected.eligible;
  final warnings = selected.warnings;
  final rescuedIds = selected.rescuedIds;
  final rules = selected.rules;
  final counts = _countByCategory(eligible);
  final combo = findCombination(eligible, rules, forbidden: forbidden, rescuedIds: rescuedIds);
  // Ricerca fermata al tetto: si considera possibile.
  final exists = combo.items != null || combo.truncated;

  final enough = counts['dress']! >= minDresses || (counts['top']! >= minTops && counts['bottom']! >= minBottoms);
  final ok = enough && exists;
  Coverage build({required bool possible, required List<String> missing, String? message, bool rulesBlocked = false}) =>
      Coverage(
        ok: ok,
        possible: possible,
        rules: rules,
        eligible: eligible,
        counts: counts,
        missing: missing,
        message: message,
        warnings: warnings,
        rescuedIds: rescuedIds,
        rulesBlocked: rulesBlocked,
      );
  if (ok) return build(possible: true, missing: const []);

  if (!exists &&
      forbidden.isNotEmpty &&
      findCombination(eligible, rules, rescuedIds: rescuedIds).items != null) {
    return build(
      possible: false,
      rulesBlocked: true,
      missing: const [],
      message: '${when(rules)} con il meteo e le tue regole «Non abbinare» non resta nessun outfit possibile: '
          'ricontrolla le regole (troppe regole possono impedire le proposte).',
    );
  }

  if (exists) {
    final missing = [
      for (final c in const ['top', 'bottom'])
        if (counts[c]! < (c == 'top' ? minTops : minBottoms)) c,
    ];
    return build(possible: true, missing: missing, message: fewItemsMessage(missing, rules));
  }
  final missing = [
    for (final c in const ['top', 'bottom'])
      if (counts[c] == 0) c,
  ];
  return build(possible: false, missing: missing, message: blockingMessage(wardrobe, missing, rules));
}

/// Una combinazione senza coppie vietate: base top + bottom (poi un abito da solo), scarpe obbligatorie se
/// ce n'è una adatta non in deroga (con sole scarpe in deroga prima con, poi senza), capospalla idem quando
/// è obbligatorio. Prima si tolgono a ripetizione i candidati senza un compagno compatibile in ognuno degli
/// altri ruoli, poi ricerca a ritroso con potatura e al più [maxNodes] candidati provati. Per ogni ruolo i
/// candidati vanno dal meno usato di recente: senza regole il risultato è il capo meno usato di ogni ruolo.
/// Parametri facoltativi (senza, il comportamento non cambia): [requiredItemId] è un capo che l'outfit deve
/// contenere (di qualunque categoria; deve essere tra [eligible]); [order] sostituisce l'ordine dei candidati
/// di ogni ruolo; [dressFirst] prova prima l'abito; [accept] scarta le combinazioni complete per cui torna
/// false e la ricerca prosegue con le altre (nell'ordine dei ruoli).
Combination findCombination(
  List<Item> eligible,
  LayeringRules rules, {
  List<ForbiddenPair> forbidden = const [],
  List<String> rescuedIds = const [],
  int maxNodes = maxSearchNodes,
  String? requiredItemId,
  List<Item> Function(List<Item> items)? order,
  bool dressFirst = false,
  bool Function(List<Item> combination)? accept,
}) {
  final banned = bannedPartners(forbidden);
  final rescued = rescuedIds.toSet();
  final sorter = order ?? byLeastRecent;
  Item? required;
  if (requiredItemId != null) {
    required = eligible.where((i) => i.id == requiredItemId).firstOrNull;
    // Il capo vincolato deve essere tra quelli adatti: altrimenti non c'è nessuna combinazione che lo contenga.
    if (required == null) return const Combination(items: null, truncated: false);
  }
  List<Item> pool(String category) =>
      required != null && required.category == category ? [required] : sorter(eligible.where((i) => i.category == category).toList());

  /// Ruolo facoltativo, obbligatorio o (con soli capi in deroga) prima con e poi senza. Se il capo vincolato
  /// è di questa categoria il ruolo è sempre obbligatorio e vale solo lui.
  List<List<String>> options(String category, bool mandatory) {
    if (required != null && required.category == category) return [[category]];
    final list = pool(category);
    if (!mandatory || list.isEmpty) return [const []];
    return list.every((i) => rescued.contains(i.id)) ? [[category], const []] : [[category]];
  }

  final budget = _Budget(maxNodes);
  final requiredCategory = required?.category;
  var bases = const [
    ['top', 'bottom'],
    ['dress'],
  ];
  if (requiredCategory == 'top' || requiredCategory == 'bottom') {
    bases = const [
      ['top', 'bottom'],
    ];
  } else if (requiredCategory == 'dress') {
    bases = const [
      ['dress'],
    ];
  } else if (dressFirst) {
    bases = bases.reversed.toList();
  }
  // Accessorio o borsa vincolati: uno slot in più, così anche le coppie vietate con loro sono controllate.
  final extra = requiredCategory == 'accessory' || requiredCategory == 'bag' ? [required!] : const <Item>[];
  for (final base in bases) {
    for (final shoes in options('shoes', true)) {
      for (final coat in options('outerwear', rules.outerwear == 'obbligatorio')) {
        final slots = arcConsistent([
          for (final c in [...base, ...shoes, ...coat]) pool(c),
          if (extra.isNotEmpty) extra,
        ], banned);
        if (slots == null) continue;
        final found = _search(slots, banned, budget, accept: accept);
        if (found != null) return Combination(items: found, truncated: false);
        if (budget.nodes < 0) return const Combination(items: null, truncated: true);
      }
    }
  }
  return const Combination(items: null, truncated: false);
}

/// L'outfit composto dal codice: per ogni ruolo il capo usato meno di recente che rispetta le regole
/// «Non abbinare». Vuoto se nessuna combinazione le rispetta o se la ricerca si è fermata al tetto.
List<Item> composeOutfit(
  List<Item> eligible,
  LayeringRules rules, {
  List<ForbiddenPair> forbidden = const [],
  List<String> rescuedIds = const [],
}) =>
    findCombination(eligible, rules, forbidden: forbidden, rescuedIds: rescuedIds).items ?? const [];

class _Budget {
  _Budget(this.nodes);
  int nodes;
}

/// Per ogni capo, i capi con cui non va abbinato.
Map<String, Set<String>> bannedPartners(List<ForbiddenPair> forbidden) {
  final map = <String, Set<String>>{};
  void add(String a, String b) => (map[a] ??= <String>{}).add(b);
  for (final (a, b) in forbidden) {
    add(a, b);
    add(b, a);
  }
  return map;
}

/// Toglie a ripetizione i candidati vietati con tutti i capi di un altro ruolo; null se un ruolo resta vuoto.
List<List<Item>>? arcConsistent(List<List<Item>> slots, Map<String, Set<String>> banned) {
  var current = slots;
  for (var changed = true; changed;) {
    if (current.any((s) => s.isEmpty)) return null;
    changed = false;
    final previous = current;
    current = [
      for (var i = 0; i < previous.length; i++)
        () {
          final slot = previous[i];
          final kept = slot.where((x) {
            final partners = banned[x.id];
            if (partners == null) return true;
            for (var j = 0; j < previous.length; j++) {
              if (j != i && !previous[j].any((y) => !partners.contains(y.id))) return false;
            }
            return true;
          }).toList();
          if (kept.length != slot.length) changed = true;
          return kept;
        }(),
    ];
  }
  return current.any((s) => s.isEmpty) ? null : current;
}

/// Un capo per ruolo, nell'ordine dei ruoli, senza coppie vietate; null anche quando finiscono i nodi.
List<Item>? _search(
  List<List<Item>> slots,
  Map<String, Set<String>> banned,
  _Budget budget, {
  bool Function(List<Item> combination)? accept,
  List<Item> prefix = const [],
}) {
  if (slots.isEmpty) return accept == null || accept(prefix) ? const [] : null;
  final first = slots.first;
  final rest = slots.sublist(1);
  for (final candidate in first) {
    if (--budget.nodes < 0) return null;
    final partners = banned[candidate.id];
    final pruned = partners == null
        ? rest
        : [for (final s in rest) s.where((i) => !partners.contains(i.id)).toList()];
    if (pruned.any((s) => s.isEmpty)) continue;
    final tail = _search(pruned, banned, budget, accept: accept, prefix: [...prefix, candidate]);
    if (tail != null) return [candidate, ...tail];
    if (budget.nodes < 0) return null;
  }
  return null;
}
