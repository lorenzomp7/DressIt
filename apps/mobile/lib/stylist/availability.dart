// I capi che lo stylist può proporre: solo quelli disponibili. Modulo puro: niente rete né database.
import '../models.dart';

/// Tiene i capi con stato «disponibile» e non in pausa («Non propormelo per ora»), nello stesso ordine;
/// lavanderia, prestati, archiviati e messi in pausa restano fuori.
List<Item> availableForStylist(List<Item> items) =>
    [for (final item in items) if (item.status == itemStatusDisponibile && !item.pausedForStylist) item];
