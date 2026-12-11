import 'models.dart';

/// Legge un prezzo scritto dall'utente ("60", "60,5", "60.50") e lo restituisce in centesimi.
/// Vuoto = null (nessun prezzo). Un solo separatore, al massimo 2 decimali, niente segni né migliaia.
/// Lancia [FormatException] se non è valido o supera [maxPriceCents].
int? parsePriceCents(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final match = RegExp(r'^(\d{1,9})(?:[.,](\d{1,2}))?$').firstMatch(text);
  if (match == null) throw FormatException('Prezzo non valido', input);
  final whole = int.parse(match.group(1)!);
  final decimals = (match.group(2) ?? '').padRight(2, '0');
  final cents = whole * 100 + int.parse(decimals);
  if (cents > maxPriceCents) throw FormatException('Prezzo troppo alto', input);
  return cents;
}

/// «15,00 €» per l'euro, «15,00 USD» per le altre valute.
String formatMoney(int cents, String currency) {
  final euros = cents ~/ 100;
  final rest = (cents % 100).toString().padLeft(2, '0');
  final code = normalizeCurrency(currency);
  return code == defaultCurrency ? '$euros,$rest €' : '$euros,$rest $code';
}

/// «Costo per utilizzo: 15,00 €», o null se il capo non ha prezzo o non è mai stato indossato.
String? costPerWearLabel(Item item) {
  final cents = item.costPerWearCents;
  return cents == null ? null : 'Costo per utilizzo: ${formatMoney(cents, item.currency)}';
}

/// Legge una data d'acquisto «gg/mm/aaaa» (anche «g/m/aaaa») e la restituisce come YYYY-MM-DD.
/// Vuoto = null. Lancia [FormatException] se la data non esiste o è dopo [now].
String? parsePurchaseDate(String input, {required DateTime now}) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final match = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
  if (match == null) throw FormatException('Data non valida', input);
  final day = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final year = int.parse(match.group(3)!);
  final date = DateTime.utc(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    throw FormatException('Data inesistente', input);
  }
  if (date.isAfter(DateTime.utc(now.year, now.month, now.day))) {
    throw FormatException('Data nel futuro', input);
  }
  return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

/// «2026-03-01» diventa «01/03/2026»; null o non valida = stringa vuota.
String formatPurchaseDate(String? day) {
  final match = day == null ? null : RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(day);
  if (match == null) return '';
  return '${match.group(3)}/${match.group(2)}/${match.group(1)}';
}
