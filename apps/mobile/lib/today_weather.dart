import 'package:flutter/foundation.dart';

import 'stylist/weather.dart';
import 'wear_day.dart';

/// Il meteo di oggi che lo Stylist ha già letto in questa sessione. Vive solo in memoria e vale solo nel
/// giorno in cui è stato letto: la home non chiede mai il meteo da sé. Solo quando l'utente segna cosa ha
/// indossato («Oggi ho indossato», «Confermo») se ne copiano quattro numeri (percepita, minima, massima,
/// pioggia) nel database, vedi `WearWeather`.
/// Per un giorno passato scelto in «Oggi ho indossato» il meteo si salva solo se lo Stylist lo ha letto
/// quello stesso giorno (di solito è null: nessuna rete, mai il luogo).
class TodayWeather extends ChangeNotifier {
  WeatherSummary? _summary;
  String? _day;

  WeatherSummary? get summary => _summary;
  String? get day => _day;

  /// Memorizza [summary] come meteo del giorno di [now].
  void publish(WeatherSummary summary, DateTime now) {
    _summary = summary;
    _day = localDay(now);
    notifyListeners();
  }

  /// Dimentica il meteo (non disponibile, «Senza meteo», posizione non leggibile).
  void clear() {
    if (_summary == null && _day == null) return;
    _summary = null;
    _day = null;
    notifyListeners();
  }

  /// Il meteo se è stato letto nel giorno [day] (YYYY-MM-DD), altrimenti null.
  WeatherSummary? forDay(String day) => _day == day ? _summary : null;
}
