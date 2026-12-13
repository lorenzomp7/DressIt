// Quante combinazioni ha ogni capo (versatilità). Modulo puro: niente rete né database, niente AI.
// Una combinazione è quella che lo stylist propone senza meteo (findCombination con layeringRules(null)):
// base sopra + sotto oppure un abito, scarpe obbligatorie se ce ne sono; capospalla facoltativo, accessori e
// borse non entrano. Il conteggio è deterministico e non dipende dall'ordine dell'armadio.
import '../models.dart';
import 'availability.dart';
import 'coverage.dart';
import 'outfit_rules.dart';

/// Un capo con al massimo questo numero di combinazioni è «orfano».
const orphanMaxCombinations = 2;

/// Il risultato di [computeVersatility].
class Versatility {
  Versatility._(this.counts, this._tops, this._bottoms, this._shoes, this._dresses, this._banned);

  /// Per id: in quante combinazioni compare il capo; null se non conta (non disponibile, in pausa,
  /// capospalla, accessorio o borsa).
  final Map<String, int?> counts;

  final List<Item> _tops;
  final List<Item> _bottoms;
  final List<Item> _shoes;
  final List<Item> _dresses;
  final Map<String, Set<String>> _banned;

  bool _ok(Item a, Item b) => !(_banned[a.id]?.contains(b.id) ?? false);

  /// Tutte le combinazioni nell'ordine dello stylist: prima sopra + sotto (+ scarpe), poi gli abiti (+ scarpe);
  /// per ogni ruolo dal capo meno usato di recente.
  Iterable<List<Item>> _combinations() sync* {
    for (final t in _tops) {
      for (final b in _bottoms) {
        if (!_ok(t, b)) continue;
        if (_shoes.isEmpty) {
          yield [t, b];
          continue;
        }
        for (final s in _shoes) {
          if (_ok(t, s) && _ok(b, s)) yield [t, b, s];
        }
      }
    }
    for (final d in _dresses) {
      if (_shoes.isEmpty) {
        yield [d];
        continue;
      }
      for (final s in _shoes) {
        if (_ok(d, s)) yield [d, s];
      }
    }
  }

  /// Fino a [max] combinazioni che contengono il capo [id], nell'ordine dello stylist; di ognuna gli altri capi.
  /// Vuoto se il capo non conta.
  List<List<Item>> bestFor(String id, {int max = 3}) {
    if (counts[id] == null || max <= 0) return const [];
    final out = <List<Item>>[];
    for (final combo in _combinations()) {
      if (!combo.any((i) => i.id == id)) continue;
      out.add([for (final i in combo) if (i.id != id) i]);
      if (out.length >= max) break;
    }
    return out;
  }
}

/// Conta le combinazioni di ogni capo di [items]. [forbidden] sono coppie «Non abbinare»: una combinazione
/// che le contiene non vale.
Versatility computeVersatility(List<Item> items, {List<ForbiddenPair> forbidden = const [], String? today}) {
  final available = availableForStylist(items, today: today);
  final sel = selectEligible(available, layeringRules(null));
  List<Item> pool(String category) => byLeastRecent(sel.eligible.where((i) => i.category == category).toList());
  final tops = pool('top');
  final bottoms = pool('bottom');
  final shoes = pool('shoes');
  final dresses = pool('dress');
  final v = Versatility._(
    {for (final i in items) i.id: null},
    tops,
    bottoms,
    shoes,
    dresses,
    bannedPartners(forbidden),
  );

  final t = tops.length, b = bottoms.length, s = shoes.length, d = dresses.length;
  if (forbidden.isEmpty) {
    for (final i in tops) {
      v.counts[i.id] = s > 0 ? b * s : b;
    }
    for (final i in bottoms) {
      v.counts[i.id] = s > 0 ? t * s : t;
    }
    for (final i in shoes) {
      v.counts[i.id] = t * b + d;
    }
    for (final i in dresses) {
      v.counts[i.id] = s > 0 ? s : 1;
    }
  } else {
    for (final i in [...tops, ...bottoms, ...shoes, ...dresses]) {
      v.counts[i.id] = 0;
    }
    for (final combo in v._combinations()) {
      for (final i in combo) {
        v.counts[i.id] = v.counts[i.id]! + 1;
      }
    }
  }
  return v;
}
