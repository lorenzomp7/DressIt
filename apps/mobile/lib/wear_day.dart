/// Il giorno di [now] nel formato YYYY-MM-DD, secondo l'ora locale di [now] (anno a 4 cifre, mese e
/// giorno a 2): è il formato dello storico dei capi indossati. Non converte in UTC: «oggi» è quello del telefono.
String localDay(DateTime now) {
  final year = now.year.toString().padLeft(4, '0');
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

/// «Mai indossato», «Indossato 1 volta» o «Indossato N volte».
String wearCountLabel(int count) {
  if (count <= 0) return 'Mai indossato';
  if (count == 1) return 'Indossato 1 volta';
  return 'Indossato $count volte';
}

final _dayPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// «oggi», «ieri» o gg/mm/aaaa per l'ultimo giorno indossato [day] (YYYY-MM-DD), rispetto a [now].
/// null se [day] manca o non è nel formato YYYY-MM-DD: in quel caso non si mostra nulla.
String? lastWornLabel(String? day, DateTime now) {
  if (day == null) return null;
  final match = _dayPattern.firstMatch(day);
  if (match == null) return null;
  if (day == localDay(now)) return 'oggi';
  // Si ricostruisce la data dal calendario, non con subtract(Duration(days: 1)): il cambio d'ora darebbe 23 o 25 ore.
  if (day == localDay(DateTime(now.year, now.month, now.day - 1))) return 'ieri';
  return '${match.group(3)}/${match.group(2)}/${match.group(1)}';
}
