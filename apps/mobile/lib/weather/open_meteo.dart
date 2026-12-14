// Meteo da Open-Meteo (https://open-meteo.com, dati CC BY 4.0), senza chiave e senza account.
// Porta di fetchForecast e summarizeForecast di apps/api/src/services/weather.ts, solo per il caso
// «adesso» (nessuna ora dell'occasione scelta dall'utente).
//
// Limite noto: le ore locali si calcolano con `utc_offset_seconds` fisso della risposta, non con il
// fuso IANA come fa la versione TypeScript (Intl). Nelle 12 ore di una previsione che attraversano un
// cambio d'ora legale la differenza può essere di un'ora.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../stylist/weather.dart';
import '../wear_day.dart';

const _host = 'api.open-meteo.com';

/// Le coordinate si mandano con 2 decimali (circa 1 km): basta per il meteo e dice poco su dove sei.
String _coordinate(double value) {
  final text = value.toStringAsFixed(2);
  return text == '-0.00' ? '0.00' : text;
}

/// L'indirizzo della richiesta: gli stessi parametri di fetchForecast dell'API (valori attuali, giorno e
/// ore dei prossimi [days] giorni, 3 se non indicato; istanti in secondi UTC), con le coordinate
/// arrotondate a 2 decimali.
/// Lancia [ArgumentError] se le coordinate non sono finite o sono fuori range (|lat| > 90, |lon| > 180)
/// o se [days] non è tra 1 e 16.
Uri forecastUri(double lat, double lon, {int days = 3}) {
  if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) {
    throw ArgumentError('Coordinate non valide: $lat, $lon');
  }
  if (days < 1 || days > 16) throw ArgumentError('Giorni di previsione non validi: $days');
  return Uri.https(_host, '/v1/forecast', {
    'latitude': _coordinate(lat),
    'longitude': _coordinate(lon),
    'current': 'temperature_2m,apparent_temperature,weather_code,wind_speed_10m',
    'daily': 'temperature_2m_max,temperature_2m_min,precipitation_probability_max',
    'hourly': 'temperature_2m,apparent_temperature,precipitation_probability,weather_code,wind_speed_10m',
    'timezone': 'auto',
    'timeformat': 'unixtime',
    'forecast_days': '$days',
  });
}

const _wmoCodes = <int, String>{
  0: 'sereno',
  1: 'prevalentemente sereno',
  2: 'parzialmente nuvoloso',
  3: 'coperto',
  45: 'nebbia',
  48: 'nebbia con brina',
  51: 'pioviggine leggera',
  53: 'pioviggine',
  55: 'pioviggine intensa',
  61: 'pioggia leggera',
  63: 'pioggia',
  65: 'pioggia forte',
  71: 'neve leggera',
  73: 'neve',
  75: 'neve forte',
  80: 'rovesci leggeri',
  81: 'rovesci',
  82: 'rovesci violenti',
  95: 'temporale',
  96: 'temporale con grandine',
  99: 'temporale forte con grandine',
};

const _months = [
  'gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno',
  'luglio', 'agosto', 'settembre', 'ottobre', 'novembre', 'dicembre',
];

const _hourMs = 3600000;
const _dayMs = 86400000;

/// Lunghezza della finestra «adesso» e fin dove si assume il rientro (come l'API).
const _windowHours = 3;
const _swingHours = 12;

/// Math.round di JavaScript: le metà vanno verso +∞ (-1,5 → -1), come nell'oracolo TypeScript.
int _round(num value) => (value + 0.5).floor();

num? _num(Object? v) => v is num && v.isFinite ? v : null;
num? _firstNum(Object? v) => v is List && v.isNotEmpty ? _num(v.first) : null;
Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};

/// "YYYY-MM-DDTHH:MM" di un istante, nell'ora locale del luogo (fuso fisso in secondi).
String _localKey(int ms, int offsetSec) =>
    DateTime.fromMillisecondsSinceEpoch(ms + offsetSec * 1000, isUtc: true).toIso8601String().substring(0, 16);

String _localHour(int ms, int offsetSec) => '${_localKey(ms, offsetSec).substring(0, 13)}:00';

int _parseLocalDay(String key) =>
    DateTime.utc(int.parse(key.substring(0, 4)), int.parse(key.substring(5, 7)), int.parse(key.substring(8, 10)))
        .millisecondsSinceEpoch;

String _formatLocalHour(int ms) =>
    '${DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String().substring(0, 13)}:00';

String _hourOf(String key) => '${key.substring(11, 13)}:00';

/// «oggi», «domani», «dopodomani» o «5 dicembre», contando dal giorno locale di adesso.
String _dayLabel(String key, String nowLocal) {
  final days = ((_parseLocalDay(key) - _parseLocalDay(nowLocal)) / _dayMs).round();
  if (days == 0) return 'oggi';
  if (days == 1) return 'domani';
  if (days == 2) return 'dopodomani';
  return '${int.parse(key.substring(8, 10))} ${_months[int.parse(key.substring(5, 7)) - 1]}';
}

num _maxOf(List<num> values, num fallback) => values.isEmpty ? fallback : values.reduce((a, b) => a > b ? a : b);
num _minOf(List<num> values) => values.reduce((a, b) => a < b ? a : b);

/// Risposta di Open-Meteo (con `timeformat=unixtime`) → riepilogo per «adesso»; null se manca anche il
/// meteo attuale. Ogni campo si controlla prima dell'uso: uno malformato si ignora invece di perdere
/// tutto il meteo. Se la previsione oraria non è utilizzabile il riepilogo resta quello di adesso, con
/// [WeatherSummary.note] che lo dice.
WeatherSummary? summarizeForecast(Map<String, dynamic> data) {
  final current = _map(data['current']);
  final temperature = _num(current['temperature_2m']);
  final apparent = _num(current['apparent_temperature']);
  if (temperature == null || apparent == null) return null;
  final currentCode = _num(current['weather_code']);
  final currentWind = _num(current['wind_speed_10m']) ?? 0;
  final daily = _map(data['daily']);
  final hourly = _map(data['hourly']);

  WeatherSummary build({WeatherEvent? event, WeatherSwing? swing, String? note}) => WeatherSummary(
        temperatureC: _round(temperature),
        description: (currentCode != null ? _wmoCodes[currentCode.toInt()] : null) ?? 'variabile',
        feelsLikeC: _round(apparent),
        minC: _round(_firstNum(daily['temperature_2m_min']) ?? temperature),
        maxC: _round(_firstNum(daily['temperature_2m_max']) ?? temperature),
        precipitationProbability: _round(_firstNum(daily['precipitation_probability_max']) ?? 0),
        windKmh: _round(currentWind),
        weatherCode: currentCode?.toInt() ?? 0,
        event: event,
        swing: swing,
        note: note,
      );

  final offsetSec = (_num(data['utc_offset_seconds']) ?? 0).toInt();
  final nowSec = _num(current['time']);
  final times = hourly['time'];
  if (times is! List || times.isEmpty || nowSec == null) return build();
  final nowMs = (nowSec * 1000).round();
  final nowLocal = _localKey(nowMs, offsetSec);

  WeatherSummary unavailable() => build(
      note: 'Previsione oraria non disponibile per ${_dayLabel(_localHour(nowMs, offsetSec), nowLocal)} '
          '${_hourOf(_localHour(nowMs, offsetSec))}: uso il meteo attuale.');

  final epochs = <int>[];
  for (final t in times) {
    final sec = _num(t);
    if (sec == null) return unavailable();
    epochs.add((sec * 1000).round());
  }
  final n = epochs.length;
  // Un campo del tipo sbagliato si ignora; una serie più corta delle ore è una risposta rotta.
  List<num?>? series(Object? v) => v is List ? [for (final e in v) _num(e)] : null;
  final temps = series(hourly['temperature_2m']);
  final apparents = series(hourly['apparent_temperature']);
  final precips = series(hourly['precipitation_probability']);
  final codes = series(hourly['weather_code']);
  final winds = series(hourly['wind_speed_10m']);
  if ([temps, apparents, precips, codes, winds].any((s) => s != null && s.length < n)) return unavailable();

  // L'ora che contiene adesso (l'ultima che comincia prima di adesso).
  var first = -1;
  for (var i = n - 1; i >= 0; i--) {
    if (epochs[i] <= nowMs && nowMs < epochs[i] + _hourMs) {
      first = i;
      break;
    }
  }
  if (first < 0) return unavailable();

  final last = (first + _windowHours < n ? first + _windowHours : n) - 1;
  List<num> pick(List<num?>? s, int to) =>
      [for (final v in (s ?? const <num?>[]).skip(first).take(to + 1 - first)) ?v];
  final windowTemps = pick(temps, last);
  final windowApparent = pick(apparents, last);
  if (windowTemps.isEmpty || windowApparent.isEmpty) return unavailable();

  final code = _maxOf(pick(codes, last), currentCode ?? 0);
  final startKey = _localHour(epochs[first], offsetSec);
  final endKey = _localHour(epochs[last] + _hourMs, offsetSec);
  final event = WeatherEvent(
    source: 'adesso',
    label: '${_dayLabel(startKey, nowLocal)} ${_hourOf(startKey)}–${_hourOf(endKey)}',
    minApparentC: _round(_minOf(windowApparent)),
    maxApparentC: _round(_maxOf(windowApparent, 0)),
    precipitationProbability: _round(_maxOf(pick(precips, last), 0)),
    weatherCode: code.toInt(),
  );

  // Da quando si esce al rientro: fino a 12 ore, non oltre le 02:00 del giorno dopo, almeno la finestra.
  final latest = _formatLocalHour(_parseLocalDay(startKey) + 2 * _hourMs + 24 * _hourMs);
  var swingLast = last;
  while (swingLast + 1 < n &&
      epochs[swingLast + 1] <= epochs[first] + _swingHours * _hourMs &&
      _localHour(epochs[swingLast + 1], offsetSec).compareTo(latest) <= 0) {
    swingLast++;
  }
  final swingApparent = pick(apparents, swingLast);
  final swing = WeatherSwing(
    minApparentC: _round(_minOf(swingApparent)),
    maxApparentC: _round(_maxOf(swingApparent, 0)),
    precipitationProbability: _round(_maxOf(pick(precips, swingLast), 0)),
    weatherCode: _maxOf(pick(codes, swingLast), code).toInt(),
  );
  return build(event: event, swing: swing);
}

/// Risposta di Open-Meteo → riepilogo per il giorno [day] (YYYY-MM-DD, ora locale del luogo), per
/// pianificare un look: è il caso `at` (sorgente «selettore») della versione 1.x, con l'ora scelta fissa
/// alle 08:00 del giorno. La finestra è di 3 ore dalle 08:00 (o dalla prima ora disponibile dopo), il
/// rientro fino a 12 ore dopo l'uscita; minima, massima e pioggia sono quelle dell'elemento `daily` di quel
/// giorno. Non si ripiega mai sul meteo attuale: se il giorno, le ore o l'istante «adesso» (che serve
/// all'etichetta «domani», «dopodomani») mancano o sono rotti, il risultato è null.
/// Per «oggi» si usa [summarizeForecast].
WeatherSummary? summarizeForecastForDay(Map<String, dynamic> data, String day) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) return null;
  final offsetSec = (_num(data['utc_offset_seconds']) ?? 0).toInt();
  final nowSec = _num(_map(data['current'])['time']);
  if (nowSec == null) return null;
  final nowLocal = _localKey((nowSec * 1000).round(), offsetSec);

  // L'elemento `daily` di quel giorno.
  final daily = _map(data['daily']);
  final dailyTimes = daily['time'];
  if (dailyTimes is! List) return null;
  var dayIndex = -1;
  for (var i = 0; i < dailyTimes.length; i++) {
    final sec = _num(dailyTimes[i]);
    if (sec != null && _localKey((sec * 1000).round(), offsetSec).substring(0, 10) == day) {
      dayIndex = i;
      break;
    }
  }
  if (dayIndex < 0) return null;
  num? dailyAt(String key) {
    final v = daily[key];
    return v is List && dayIndex < v.length ? _num(v[dayIndex]) : null;
  }

  final minDay = dailyAt('temperature_2m_min');
  final maxDay = dailyAt('temperature_2m_max');
  if (minDay == null || maxDay == null) return null;
  final precipDay = dailyAt('precipitation_probability_max') ?? 0;

  final hourly = _map(data['hourly']);
  final times = hourly['time'];
  if (times is! List || times.isEmpty) return null;
  final epochs = <int>[];
  for (final t in times) {
    final sec = _num(t);
    if (sec == null) return null;
    epochs.add((sec * 1000).round());
  }
  final n = epochs.length;
  List<num?>? series(Object? v) => v is List ? [for (final e in v) _num(e)] : null;
  final temps = series(hourly['temperature_2m']);
  final apparents = series(hourly['apparent_temperature']);
  final precips = series(hourly['precipitation_probability']);
  final codes = series(hourly['weather_code']);
  final winds = series(hourly['wind_speed_10m']);
  if ([temps, apparents, precips, codes, winds].any((s) => s != null && s.length < n)) return null;

  // Dalle 08:00 locali del giorno: la prima ora che comincia a quell'ora o dopo (come l'ora scelta della 1.x).
  final targetKey = '${day}T08:00';
  var first = -1;
  for (var i = 0; i < n; i++) {
    if (_localHour(epochs[i], offsetSec).compareTo(targetKey) >= 0) {
      first = i;
      break;
    }
  }
  if (first < 0) return null;
  // L'ora trovata deve essere ancora di quel giorno.
  if (_localKey(epochs[first], offsetSec).substring(0, 10) != day) return null;

  final last = (first + _windowHours < n ? first + _windowHours : n) - 1;
  List<num> pick(List<num?>? s, int to) =>
      [for (final v in (s ?? const <num?>[]).skip(first).take(to + 1 - first)) ?v];
  final windowTemps = pick(temps, last);
  final windowApparent = pick(apparents, last);
  if (windowTemps.isEmpty || windowApparent.isEmpty) return null;

  final code = _maxOf(pick(codes, last), 0);
  final startKey = _localHour(epochs[first], offsetSec);
  final endKey = _localHour(epochs[last] + _hourMs, offsetSec);
  final event = WeatherEvent(
    source: 'selettore',
    label: '${_dayLabel(startKey, nowLocal)} ${_hourOf(startKey)}–${_hourOf(endKey)}',
    minApparentC: _round(_minOf(windowApparent)),
    maxApparentC: _round(_maxOf(windowApparent, 0)),
    precipitationProbability: _round(_maxOf(pick(precips, last), 0)),
    weatherCode: code.toInt(),
  );

  // Da quando si esce al rientro: fino a 12 ore, non oltre le 02:00 del giorno dopo, almeno la finestra.
  final latest = _formatLocalHour(_parseLocalDay(startKey) + 2 * _hourMs + 24 * _hourMs);
  var swingLast = last;
  while (swingLast + 1 < n &&
      epochs[swingLast + 1] <= epochs[first] + _swingHours * _hourMs &&
      _localHour(epochs[swingLast + 1], offsetSec).compareTo(latest) <= 0) {
    swingLast++;
  }
  final swingApparent = pick(apparents, swingLast);
  final swing = WeatherSwing(
    minApparentC: _round(_minOf(swingApparent)),
    maxApparentC: _round(_maxOf(swingApparent, 0)),
    precipitationProbability: _round(_maxOf(pick(precips, swingLast), 0)),
    weatherCode: _maxOf(pick(codes, swingLast), code).toInt(),
  );
  return WeatherSummary(
    // Per un giorno futuro non c'è una temperatura «di adesso»: si mostrano min e max del giorno.
    temperatureC: null,
    description: _wmoCodes[code.toInt()] ?? 'variabile',
    feelsLikeC: _round(windowApparent.first),
    minC: _round(minDay),
    maxC: _round(maxDay),
    precipitationProbability: _round(precipDay),
    windKmh: _round(_maxOf(pick(winds, last), 0)),
    weatherCode: code.toInt(),
    event: event,
    swing: swing,
  );
}

/// La risposta HTTP grezza: stato e corpo.
class HttpReply {
  const HttpReply(this.status, this.body);
  final int status;
  final String body;
}

/// Fa la richiesta GET entro [timeout]; lancia se non riesce. Nei test si sostituisce.
typedef HttpFetch = Future<HttpReply> Function(Uri uri, Duration timeout);

/// GET con [HttpClient] di dart:io: un solo limite di tempo per tutta la richiesta (connessione, risposta e
/// lettura del corpo), poi la connessione si chiude di forza. Lancia se non riesce o se il tempo scade.
Future<HttpReply> defaultHttpGet(Uri uri, Duration timeout) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    // Un solo limite per tutta la richiesta (connessione, risposta e lettura del corpo).
    return await (() async {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close();
      return HttpReply(response.statusCode, await response.transform(utf8.decoder).join());
    })()
        .timeout(timeout);
  } finally {
    client.close(force: true);
  }
}

/// Chiede il meteo a Open-Meteo. Il meteo è un di più: ogni errore (rete, stato HTTP, tempo scaduto,
/// risposta non valida) dà null e non blocca mai le proposte. Non salva né registra nulla.
class WeatherClient {
  WeatherClient({HttpFetch? fetch, this.timeout = const Duration(seconds: 5), DateTime Function()? now})
      : _fetch = fetch ?? defaultHttpGet,
        _now = now ?? DateTime.now;

  final HttpFetch _fetch;
  final Duration timeout;
  final DateTime Function() _now;

  /// Il meteo previsto per il giorno [day] (YYYY-MM-DD, da oggi a 6 giorni dopo). Per oggi è
  /// [forecast]; per gli altri giorni si chiedono 7 giorni e si legge quello. null se non disponibile
  /// (anche per un giorno fuori dalla risposta): mai il meteo di adesso al posto di quello del giorno.
  Future<WeatherSummary?> forecastForDay(double lat, double lon, String day) async {
    if (day == localDay(_now())) return forecast(lat, lon);
    try {
      final reply = await _fetch(forecastUri(lat, lon, days: 7), timeout).timeout(timeout);
      if (reply.status != 200) return null;
      final json = jsonDecode(reply.body);
      if (json is! Map) return null;
      return summarizeForecastForDay(Map<String, dynamic>.from(json), day);
    } catch (_) {
      return null;
    }
  }

  /// Il meteo previsto per ognuno dei [days] (YYYY-MM-DD) con UNA sola richiesta da 16 giorni (per la valigia).
  /// Un giorno non previsto dalla risposta (o con dati rotti) vale null; con un errore di rete, di stato HTTP
  /// o di risposta tutti i giorni valgono null. Mai il meteo di adesso al posto di quello del giorno.
  Future<Map<String, WeatherSummary?>> forecastForDays(double lat, double lon, List<String> days) async {
    final none = {for (final day in days) day: null as WeatherSummary?};
    if (days.isEmpty) return none;
    try {
      final reply = await _fetch(forecastUri(lat, lon, days: 16), timeout).timeout(timeout);
      if (reply.status != 200) return none;
      final json = jsonDecode(reply.body);
      if (json is! Map) return none;
      final data = Map<String, dynamic>.from(json);
      return {for (final day in days) day: summarizeForecastForDay(data, day)};
    } catch (_) {
      return none;
    }
  }

  Future<WeatherSummary?> forecast(double lat, double lon) async {
    try {
      // Coordinate non valide: forecastUri lancia prima di ogni rete e si risponde null.
      final reply = await _fetch(forecastUri(lat, lon), timeout).timeout(timeout);
      if (reply.status != 200) return null;
      final json = jsonDecode(reply.body);
      if (json is! Map) return null;
      return summarizeForecast(Map<String, dynamic>.from(json));
    } catch (_) {
      return null;
    }
  }
}
