// I capi che lo stylist può proporre: solo quelli disponibili. Modulo puro: niente rete né database.
import '../models.dart';

/// Tiene i capi con stato «disponibile», nello stesso ordine; lavanderia, prestati e archiviati restano fuori.
List<Item> availableForStylist(List<Item> items) =>
    [for (final item in items) if (item.status == itemStatusDisponibile) item];
