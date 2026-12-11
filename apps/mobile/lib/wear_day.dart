/// Il giorno di [now] nel formato YYYY-MM-DD, secondo l'ora locale di [now] (anno a 4 cifre, mese e
/// giorno a 2): è il formato dello storico dei capi indossati. Non converte in UTC: «oggi» è quello del telefono.
String localDay(DateTime now) {
  final year = now.year.toString().padLeft(4, '0');
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}
