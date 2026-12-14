// Le capsule nello stylist. Modulo puro: niente rete né database.
import '../models.dart';

/// true se la capsula vale nel giorno [day] (YYYY-MM-DD): senza date vale sempre; con una sola data
/// l'altro estremo è libero; le date sono incluse.
bool capsuleApplies(Capsule capsule, String day) {
  final start = capsule.startsOn;
  final end = capsule.endsOn;
  if (start != null && day.compareTo(start) < 0) return false;
  if (end != null && day.compareTo(end) > 0) return false;
  return true;
}

/// Tiene solo i capi della capsula, nello stesso ordine. Un capo che non è nella capsula non rientra mai.
List<Item> onlyCapsule(List<Item> items, Capsule capsule) {
  final ids = capsule.itemIds.toSet();
  return [
    for (final item in items)
      if (ids.contains(item.id)) item,
  ];
}

/// «dal 01/12/2026 al 31/12/2026», «dal …» o «fino al …» per le date della capsula; vuoto senza date.
String capsuleDatesText(Capsule capsule) {
  String format(String day) => '${day.substring(8, 10)}/${day.substring(5, 7)}/${day.substring(0, 4)}';
  final start = capsule.startsOn;
  final end = capsule.endsOn;
  if (start != null && end != null) return 'dal ${format(start)} al ${format(end)}';
  if (start != null) return 'dal ${format(start)}';
  if (end != null) return 'fino al ${format(end)}';
  return '';
}
