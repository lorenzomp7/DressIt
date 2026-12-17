/// Il giorno di [now] nel formato YYYY-MM-DD, secondo l'ora locale di [now] (anno a 4 cifre, mese e
/// giorno a 2): è il formato dello storico dei capi indossati. Non converte in UTC: «oggi» è quello del telefono.
String localDay(DateTime now) {
  final year = now.year.toString().padLeft(4, '0');
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

/// Il giorno che viene [n] giorni dopo quello di [now] (YYYY-MM-DD). Si conta sul calendario, non con
/// `Duration`: il cambio d'ora darebbe giorni di 23 o 25 ore.
String dayAfter(DateTime now, int n) => localDay(DateTime(now.year, now.month, now.day + n));

/// Quanti giorni si possono pianificare: oggi e i 6 successivi.
const planWindowDays = 7;

/// I giorni pianificabili da [now]: oggi più i 6 successivi, nell'ordine.
List<String> planWindow(DateTime now) => [for (var n = 0; n < planWindowDays; n++) dayAfter(now, n)];

const _weekdays = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];

/// «gio 17/12» per il giorno [day] (YYYY-MM-DD); se non è nel formato giusto lo restituisce com'è.
/// I nomi dei giorni sono scritti qui: niente `intl`.
String shortDayLabel(String day) {
  final match = _dayPattern.firstMatch(day);
  if (match == null) return day;
  final date = DateTime(int.parse(match.group(1)!), int.parse(match.group(2)!), int.parse(match.group(3)!));
  return '${_weekdays[date.weekday - 1]} ${match.group(3)}/${match.group(2)}';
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

/// true se [day] è nel formato YYYY-MM-DD dello storico dei capi indossati.
bool isDayString(String? day) => day != null && _dayPattern.hasMatch(day);

/// true se l'ultimo giorno indossato [lastWornAt] è prima della finestra di [days] giorni che finisce
/// oggi (oggi compreso): cioè è oggi−[days] o prima. false se manca, non è nel formato YYYY-MM-DD o è
/// nel futuro (un giorno futuro conta come usato). Si confrontano giorni di calendario locali.
bool wornBeforeWindow(String? lastWornAt, DateTime now, int days) =>
    isDayString(lastWornAt) && lastWornAt!.compareTo(dayAfter(now, -(days - 1))) < 0;

/// true se [day] è un giorno in cui si può segnare cosa si è indossato: nel formato YYYY-MM-DD e non dopo
/// il giorno di [now] (oggi e i giorni passati sì, il futuro no). Si confrontano giorni di calendario locali.
bool isLoggableWearDay(String day, DateTime now) => isDayString(day) && day.compareTo(localDay(now)) <= 0;

/// «oggi», «ieri» o «gio 10/12» per il giorno [day] (YYYY-MM-DD) rispetto a [now]. «Ieri» è il giorno di
/// calendario prima, non 24 ore prima: il cambio d'ora darebbe giorni di 23 o 25 ore.
String relativeDayLabel(String day, DateTime now) {
  if (day == localDay(now)) return 'oggi';
  if (day == dayAfter(now, -1)) return 'ieri';
  return shortDayLabel(day);
}

/// Il giorno più lontano nel passato in cui si può segnare un capo come indossato: lo stesso giorno di un
/// anno prima di [now] (YYYY-MM-DD). Dal 29 febbraio si va al 28 febbraio dell'anno prima.
String earliestWearDay(DateTime now) {
  final year = now.year - 1;
  final lastOfMonth = DateTime(year, now.month + 1, 0).day;
  return localDay(DateTime(year, now.month, now.day > lastOfMonth ? lastOfMonth : now.day));
}
