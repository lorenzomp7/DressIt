// Il riordino mensile dell'armadio: quali capi proporre («non li metti da 90 giorni») e quando. Modulo puro:
// niente rete né database. I giorni sono YYYY-MM-DD del calendario locale, come lo storico degli utilizzi.
import 'models.dart';
import 'wear_day.dart';

/// Da quanti giorni un capo non si indossa per entrare nel riordino.
const reviewUnwornDays = 90;

/// Ogni quanti giorni (di calendario) la home ripropone il riordino.
const reviewEveryDays = 30;

/// Quante schede al massimo in un riordino.
const reviewMaxCards = 20;

/// Quanti mesi sono proposti per «In magazzino».
const reviewStorageMonths = [1, 3, 6];

/// I capi da riordinare: disponibili (non in lavanderia, prestati o archiviati) e non già in magazzino oggi,
/// con l'ultimo utilizzo almeno [reviewUnwornDays] giorni fa; i mai indossati contano dal giorno in cui sono
/// stati aggiunti (se la data di inserimento non si legge restano fuori). Dal meno recente (mai indossati
/// per primi), a parità l'ordine di [items], al massimo [reviewMaxCards]. I capi messi in pausa per lo
/// stylist sono inclusi.
List<Item> reviewCandidates(List<Item> items, DateTime now) {
  final today = localDay(now);
  final cutoff = dayAfter(now, -reviewUnwornDays);
  final found = <Item>[];
  for (final item in items) {
    if (item.status != itemStatusDisponibile || item.storedOn(today)) continue;
    final last = item.lastWornAt;
    if (last != null) {
      if (last.compareTo(cutoff) > 0) continue;
    } else {
      final created = DateTime.tryParse(item.createdAt);
      if (created == null || localDay(created.toLocal()).compareTo(cutoff) > 0) continue;
    }
    found.add(item);
  }
  // Ordinamento stabile: List.sort di Dart non lo è, quindi si decora con la posizione.
  final indexed = [for (var i = 0; i < found.length; i++) (i, found[i])];
  indexed.sort((a, b) {
    final c = (a.$2.lastWornAt ?? '').compareTo(b.$2.lastWornAt ?? '');
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final entry in indexed.take(reviewMaxCards)) entry.$2];
}

/// true se è ora di riproporre il riordino: mai fatto (o giorno salvato non valido), passati almeno
/// [reviewEveryDays] giorni di calendario dall'ultimo, oppure l'ultimo è nel futuro (orologio spostato).
bool reviewDue(String? lastOn, DateTime now) {
  final match = lastOn == null ? null : RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(lastOn);
  if (lastOn == null || match == null) return true;
  final y = int.parse(match.group(1)!), m = int.parse(match.group(2)!), d = int.parse(match.group(3)!);
  final date = DateTime(y, m, d);
  if (date.year != y || date.month != m || date.day != d) return true;
  final today = localDay(now);
  if (lastOn.compareTo(today) > 0) return true;
  return today.compareTo(localDay(DateTime(y, m, d + reviewEveryDays))) >= 0;
}

/// Il giorno (YYYY-MM-DD) [months] mesi di calendario dopo oggi; se il mese di arrivo è più corto il giorno
/// scende alla sua fine (31 gennaio + 1 mese = 28 o 29 febbraio).
String storageUntil(DateTime now, int months) {
  final index = now.year * 12 + (now.month - 1) + months;
  final year = index ~/ 12;
  final month = index % 12 + 1;
  final lastDay = DateTime(year, month + 1, 0).day;
  return localDay(DateTime(year, month, now.day > lastDay ? lastDay : now.day));
}

/// «gg/mm/aaaa» per il giorno [day] (YYYY-MM-DD); se non è nel formato giusto lo restituisce com'è.
String dayLabel(String day) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(day);
  return m == null ? day : '${m.group(3)}/${m.group(2)}/${m.group(1)}';
}
