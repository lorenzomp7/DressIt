// Il meteo impostato a mano per una singola richiesta dello stylist, con i preset salvati dall'utente
// (es. «Ufficio», «Montagna»). Modulo puro: niente rete né database; i preset li salva SettingsRepository.
import 'dart:convert';

import '../models.dart';
import 'outfit_rules.dart';
import 'weather.dart';

/// Quanti preset si possono salvare al massimo.
const maxWeatherPresets = 10;

/// Lunghezza massima del nome di un preset.
const maxPresetNameLength = 30;

/// Temperature percepite minima e massima (°C) e pioggia, scelte dall'utente al posto del meteo reale.
class ManualWeather {
  const ManualWeather({this.name, required this.minC, required this.maxC, this.rain = false});

  /// Il nome del preset; null per un meteo impostato solo per questa richiesta.
  final String? name;
  final int minC;
  final int maxC;
  final bool rain;

  /// Il motivo per cui il meteo non è valido (in italiano), null se va bene. Il nome conta solo per un preset.
  String? validate({bool preset = false}) {
    if (minC < tempLimitLowC || minC > tempLimitHighC || maxC < tempLimitLowC || maxC > tempLimitHighC) {
      return 'Valore tra $tempLimitLowC e $tempLimitHighC';
    }
    if (minC > maxC) return 'La minima supera la massima';
    if (preset) {
      final n = name?.trim() ?? '';
      if (n.isEmpty || n.length > maxPresetNameLength) return 'Nome da 1 a $maxPresetNameLength caratteri';
    }
    return null;
  }

  /// Il meteo nella forma che capiscono le regole: sorgente «manuale», niente occasione.
  WeatherSummary toSummary() {
    final mid = ((minC + maxC) / 2 + 0.5).floor();
    final label = name == null || name!.trim().isEmpty ? 'meteo impostato a mano' : name!.trim();
    return WeatherSummary(
      feelsLikeC: mid,
      minC: minC,
      maxC: maxC,
      precipitationProbability: rain ? 100 : 0,
      weatherCode: rain ? 61 : 0,
      event: WeatherEvent(
        source: 'manuale',
        label: label,
        minApparentC: minC,
        maxApparentC: maxC,
        precipitationProbability: rain ? 100 : 0,
        weatherCode: rain ? 61 : 0,
      ),
    );
  }

  Map<String, dynamic> toJson() => {'name': name, 'minC': minC, 'maxC': maxC, 'rain': rain};

  /// null se il JSON non è un preset valido.
  static ManualWeather? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final minC = json['minC'];
    final maxC = json['maxC'];
    final rain = json['rain'];
    if (name is! String || minC is! int || maxC is! int || rain is! bool) return null;
    final weather = ManualWeather(name: name.trim(), minC: minC, maxC: maxC, rain: rain);
    return weather.validate(preset: true) == null ? weather : null;
  }
}

/// I preset da un testo JSON: salta le voci non valide, tiene al più [maxWeatherPresets] voci e, se un nome
/// compare due volte (maiuscole a parte), la prima. Testo mancante o rotto = nessun preset.
List<ManualWeather> decodePresets(String? text) {
  if (text == null) return const [];
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return const [];
  }
  if (decoded is! List) return const [];
  final presets = <ManualWeather>[];
  for (final entry in decoded) {
    final preset = ManualWeather.tryFromJson(entry);
    if (preset == null) continue;
    if (presets.any((p) => _sameName(p, preset))) continue;
    presets.add(preset);
    if (presets.length == maxWeatherPresets) break;
  }
  return presets;
}

String encodePresets(List<ManualWeather> presets) =>
    jsonEncode([for (final p in presets.take(maxWeatherPresets)) p.toJson()]);

bool _sameName(ManualWeather a, ManualWeather b) => a.name!.trim().toLowerCase() == b.name!.trim().toLowerCase();

/// [presets] con [preset] aggiunto in fondo; con lo stesso nome (maiuscole a parte) sostituisce quello che c'era.
/// null se il preset non è valido o l'elenco è già pieno.
List<ManualWeather>? withPreset(List<ManualWeather> presets, ManualWeather preset) {
  if (preset.validate(preset: true) != null) return null;
  final clean = ManualWeather(name: preset.name!.trim(), minC: preset.minC, maxC: preset.maxC, rain: preset.rain);
  final index = presets.indexWhere((p) => _sameName(p, clean));
  if (index >= 0) return [...presets]..[index] = clean;
  if (presets.length >= maxWeatherPresets) return null;
  return [...presets, clean];
}

String _signed(int c) => c < 0 ? '−${-c}' : (c > 0 ? '+$c' : '0');

/// La riga «Meteo usato: …» sopra la proposta. [manual] se c'è prevale; altrimenti [weather] con il luogo
/// [place] (null se non lo si conosce); senza né l'uno né l'altro la proposta non tiene conto del tempo.
/// Per il meteo reale dice sempre i gradi che le regole usano davvero ([rules].temperatureC: la media della
/// finestra dell'evento, già con la sensibilità), non i «percepiti» del momento, che possono differire.
/// Con una [sensitivityC] diversa da 0 lo dice, anche per il meteo a mano.
String usedWeatherText({
  ManualWeather? manual,
  WeatherSummary? weather,
  String? place,
  LayeringRules? rules,
  int sensitivityC = 0,
}) {
  final considered = rules?.temperatureC;
  final sens = sensitivityC != 0 && considered != null ? ' (sensibilità ${_signed(sensitivityC)} °C)' : '';
  final String base;
  if (manual != null) {
    final name = manual.name == null || manual.name!.trim().isEmpty ? '' : ' «${manual.name!.trim()}»';
    final extra = sens.isEmpty ? '' : ' · con la tua sensibilità (${_signed(sensitivityC)} °C) considero $considered °C';
    base = 'impostato a mano$name, min ${manual.minC} / max ${manual.maxC} °C${manual.rain ? ', pioggia' : ''}$extra';
  } else if (weather != null) {
    final where = place == null ? '' : '$place, ';
    base = '${where}considero ${considered ?? weather.feelsLikeC} °C$sens';
  } else {
    return 'Meteo usato: nessuno, la proposta non tiene conto del tempo';
  }
  return 'Meteo usato: $base';
}
