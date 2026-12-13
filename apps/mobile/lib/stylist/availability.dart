// I capi che lo stylist può proporre: solo quelli disponibili. Modulo puro: niente rete né database.
import '../models.dart';
import '../wear_day.dart';

/// Tiene i capi con stato «disponibile», non in pausa («Non propormelo per ora») e non in magazzino,
/// nello stesso ordine; lavanderia, prestati, archiviati, messi in pausa e in magazzino restano fuori.
/// [today] (YYYY-MM-DD) è il giorno per cui si propone; se manca è oggi. Un capo in magazzino fino al
/// giorno X resta fuori fino a X incluso e rientra da solo il giorno dopo.
List<Item> availableForStylist(List<Item> items, {String? today}) {
  final day = today ?? localDay(DateTime.now());
  return [
    for (final item in items)
      if (item.status == itemStatusDisponibile && !item.pausedForStylist && !item.storedOn(day)) item,
  ];
}
