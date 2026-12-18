// «Abbinalo ora»: l'outfit che contiene un capo scelto. Modulo puro: niente rete né database.
import '../models.dart';
import 'coverage.dart';

class RequiredOutfit {
  const RequiredOutfit({required this.outfit, required this.warnings, required this.message});

  /// L'outfit con il capo dentro; vuoto se non c'è.
  final List<Item> outfit;

  /// Avvisi per l'utente, per esempio il capo fuori meteo proposto lo stesso.
  final List<String> warnings;

  /// La spiegazione quando [outfit] è vuoto.
  final String? message;
}

/// Regola di scarto: true solo se l'outfit contiene il capo.
bool containsItem(List<Item> outfit, String id) => outfit.any((i) => i.id == id);

/// L'outfit con [required] dentro, sui capi e le regole già calcolati da [coverage]. Un capo fuori meteo
/// si aggiunge ai capi adatti con un avviso; se l'outfit non c'è (o non contiene il capo) il risultato è
/// vuoto con la spiegazione.
RequiredOutfit requiredOutfit(Coverage cov, Item required, {List<ForbiddenPair> forbidden = const []}) {
  final warnings = <String>[];
  var eligible = cov.eligible;
  if (!eligible.any((i) => i.id == required.id)) {
    eligible = [...eligible, required];
    warnings.add('«${required.name}» non è proprio adatto al meteo di oggi: te lo abbino lo stesso.');
  }
  final found = findCombination(
    eligible,
    cov.rules,
    forbidden: forbidden,
    rescuedIds: cov.rescuedIds,
    requiredItemId: required.id,
  );
  final outfit = found.items;
  if (outfit == null || !containsItem(outfit, required.id)) {
    return RequiredOutfit(
      outfit: const [],
      warnings: warnings,
      message: 'Con «${required.name}» oggi non trovo un outfit completo tra i capi adatti al meteo.',
    );
  }
  return RequiredOutfit(outfit: outfit, warnings: warnings, message: null);
}
