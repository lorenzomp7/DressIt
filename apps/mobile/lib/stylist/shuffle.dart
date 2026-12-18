// «Mescola»: altre combinazioni valide della proposta, la migliore per colori tra diversi tentativi casuali.
// Modulo puro: niente rete né database; il generatore casuale si passa da fuori (nei test è fisso).
import 'dart:math';

import '../models.dart';
import 'colour_harmony.dart';
import 'coverage.dart';
import 'outfit_rules.dart';
import 'required_item.dart';

/// Tentativi casuali per ogni tocco.
const shuffleAttempts = 12;

/// Tetto ai candidati provati da ogni tentativo: la risposta resta istantanea anche con armadi grandi.
const shuffleMaxNodes = 2000;

/// La chiave di un outfit (gli id nell'ordine dei ruoli).
String outfitKey(List<Item> outfit) => outfit.map((i) => i.id).join(',');

/// Fino a [attempts] combinazioni valide, trovate con i candidati di ogni ruolo in ordine casuale, senza
/// doppioni e senza le chiavi in [exclude]; con [requiredItemId] solo quelle che contengono il capo.
/// Ordinate per `colourScore` decrescente (senza punteggio vale [unknownColourScore]); a parità resta
/// l'ordine in cui sono state trovate.
List<List<Item>> shuffledOutfits(
  List<Item> eligible,
  LayeringRules rules, {
  required Random random,
  List<ForbiddenPair> forbidden = const [],
  List<String> rescuedIds = const [],
  String? requiredItemId,
  Set<String> exclude = const {},
  int attempts = shuffleAttempts,
}) {
  final found = <String, List<Item>>{};
  for (var t = 0; t < attempts; t++) {
    final combo = findCombination(
      eligible,
      rules,
      forbidden: forbidden,
      rescuedIds: rescuedIds,
      requiredItemId: requiredItemId,
      maxNodes: shuffleMaxNodes,
      order: (items) => List<Item>.of(items)..shuffle(random),
      dressFirst: random.nextBool(),
    );
    final items = combo.items;
    if (items == null) continue;
    if (requiredItemId != null && !containsItem(items, requiredItemId)) continue;
    final key = outfitKey(items);
    if (exclude.contains(key) || found.containsKey(key)) continue;
    found[key] = items;
  }
  if (found.isEmpty) {
    // I tentativi casuali sono caduti tutti su combinazioni già viste (o non ne hanno trovate): ricerca
    // deterministica che scarta le chiavi escluse, così si dice «finite» solo quando non ne restano davvero.
    for (final dressFirst in const [false, true]) {
      final combo = findCombination(
        eligible,
        rules,
        forbidden: forbidden,
        rescuedIds: rescuedIds,
        requiredItemId: requiredItemId,
        maxNodes: shuffleMaxNodes,
        dressFirst: dressFirst,
        accept: (items) => !exclude.contains(outfitKey(items)),
      );
      final items = combo.items;
      if (items == null) continue;
      if (requiredItemId != null && !containsItem(items, requiredItemId)) continue;
      found[outfitKey(items)] = items;
      break;
    }
  }
  final indexed = [for (final (i, outfit) in found.values.indexed) (i, outfit)];
  double score(List<Item> o) => colourScore(o) ?? unknownColourScore;
  indexed.sort((a, b) {
    final c = score(b.$2).compareTo(score(a.$2));
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}
