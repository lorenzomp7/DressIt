import 'models.dart';
import 'wear_day.dart';

/// Una voce della lista dei desideri: una categoria di capo che lo stylist ha detto mancare. Si tiene solo la
/// categoria, quante volte è stata suggerita e il giorno della prima e dell'ultima volta (YYYY-MM-DD).
class WishlistEntry {
  const WishlistEntry({
    required this.category,
    required this.timesSuggested,
    required this.firstSuggestedOn,
    required this.lastSuggestedOn,
  });

  final String category;
  final int timesSuggested;
  final String firstSuggestedOn;
  final String lastSuggestedOn;

  @override
  bool operator ==(Object other) =>
      other is WishlistEntry &&
      other.category == category &&
      other.timesSuggested == timesSuggested &&
      other.firstSuggestedOn == firstSuggestedOn &&
      other.lastSuggestedOn == lastSuggestedOn;

  @override
  int get hashCode => Object.hash(category, timesSuggested, firstSuggestedOn, lastSuggestedOn);

  @override
  String toString() => 'WishlistEntry($category, $timesSuggested, $firstSuggestedOn, $lastSuggestedOn)';
}

/// Le categorie che si possono desiderare: le stesse dei capi.
bool isWishlistCategory(String category) => categoryLabels.containsKey(category);

const _titles = <String, String>{
  'top': 'Qualcosa da mettere sopra',
  'bottom': 'Qualcosa da mettere sotto',
  'dress': 'Un abito',
  'outerwear': 'Un capospalla',
  'shoes': 'Un paio di scarpe',
  'accessory': 'Un accessorio',
  'bag': 'Una borsa',
};

/// «Qualcosa da mettere sopra», «Un paio di scarpe»… Per una categoria sconosciuta, «Un capo» e il nome.
String wishlistTitle(String category) => _titles[category] ?? 'Un capo ${categoryLabel(category)}';

const _hints = <String, String>{
  'top': 'magliette, camicie o maglie',
  'bottom': 'pantaloni, gonne o shorts',
  'dress': 'abiti o tute',
  'outerwear': 'giacche, cappotti o giubbotti',
  'shoes': 'sneaker, scarpe o stivali',
  'accessory': 'sciarpe, cinture o cappelli',
  'bag': 'zaini, borse o tracolle',
};

/// Qualche esempio per la categoria, per esempio «magliette, camicie o maglie».
String wishlistHint(String category) => _hints[category] ?? '';

/// «Suggerito 1 volta · ultima volta oggi» o «Suggerito N volte · ultima volta gg/mm/aaaa». Se l'ultimo
/// giorno non è leggibile resta solo il conteggio.
String wishlistLine(WishlistEntry entry, DateTime now) {
  final count = entry.timesSuggested == 1 ? 'Suggerito 1 volta' : 'Suggerito ${entry.timesSuggested} volte';
  final last = lastWornLabel(entry.lastSuggestedOn, now);
  return last == null ? count : '$count · ultima volta $last';
}
