// Dati meteo usati dalle regole dello stylist. Le classi restano pure e non fanno richieste di rete.

class WeatherEvent {
  const WeatherEvent({
    required this.source,
    required this.label,
    required this.minApparentC,
    required this.maxApparentC,
    required this.precipitationProbability,
    required this.weatherCode,
  });

  final String source;
  final String label;
  final int minApparentC;
  final int maxApparentC;
  final int precipitationProbability;
  final int weatherCode;

  factory WeatherEvent.fromJson(Map<String, dynamic> json) => WeatherEvent(
        source: '${json['source']}',
        label: '${json['label']}',
        minApparentC: (json['minApparentC'] as num).round(),
        maxApparentC: (json['maxApparentC'] as num).round(),
        precipitationProbability: (json['precipitationProbability'] as num).round(),
        weatherCode: (json['weatherCode'] as num).round(),
      );
}

class WeatherSwing {
  const WeatherSwing({
    required this.minApparentC,
    required this.maxApparentC,
    required this.precipitationProbability,
    required this.weatherCode,
  });

  final int minApparentC;
  final int maxApparentC;
  final int precipitationProbability;
  final int weatherCode;

  factory WeatherSwing.fromJson(Map<String, dynamic> json) => WeatherSwing(
        minApparentC: (json['minApparentC'] as num).round(),
        maxApparentC: (json['maxApparentC'] as num).round(),
        precipitationProbability: (json['precipitationProbability'] as num).round(),
        weatherCode: (json['weatherCode'] as num).round(),
      );
}

class WeatherSummary {
  const WeatherSummary({
    required this.feelsLikeC,
    required this.minC,
    required this.maxC,
    required this.precipitationProbability,
    this.weatherCode = 0,
    this.event,
    this.swing,
    this.temperatureC,
    this.description,
    this.windKmh,
    this.note,
  });

  final int feelsLikeC;
  final int minC;
  final int maxC;
  final int precipitationProbability;
  final int weatherCode;
  final WeatherEvent? event;
  final WeatherSwing? swing;

  /// Solo per mostrare il meteo all'utente (le regole non li usano): temperatura di adesso, descrizione
  /// («sereno»), vento in km/h e, se la previsione oraria non è utilizzabile, il perché.
  final int? temperatureC;
  final String? description;
  final int? windKmh;
  final String? note;

  factory WeatherSummary.fromJson(Map<String, dynamic> json) => WeatherSummary(
        feelsLikeC: (json['feelsLikeC'] as num).round(),
        minC: (json['minC'] as num).round(),
        maxC: (json['maxC'] as num).round(),
        precipitationProbability: (json['precipitationProbability'] as num).round(),
        weatherCode: (json['weatherCode'] as num?)?.round() ?? 0,
        event: json['event'] is Map ? WeatherEvent.fromJson(Map<String, dynamic>.from(json['event'] as Map)) : null,
        swing: json['swing'] is Map ? WeatherSwing.fromJson(Map<String, dynamic>.from(json['swing'] as Map)) : null,
        temperatureC: (json['temperatureC'] as num?)?.round(),
        description: json['description'] as String?,
        windKmh: (json['windKmh'] as num?)?.round(),
        note: json['note'] as String?,
      );
}

class WeatherForRules {
  const WeatherForRules({
    required this.source,
    required this.eventApparentMinC,
    required this.eventApparentMaxC,
    required this.swingMinC,
    required this.swingMaxC,
    required this.rangeC,
    required this.precipitationProbability,
    required this.weatherCode,
  });

  final String source;
  final int eventApparentMinC;
  final int eventApparentMaxC;
  final int swingMinC;
  final int swingMaxC;
  final int rangeC;
  final int precipitationProbability;
  final int weatherCode;

  Map<String, dynamic> toJson() => {
        'source': source,
        'eventApparentMinC': eventApparentMinC,
        'eventApparentMaxC': eventApparentMaxC,
        'swingMinC': swingMinC,
        'swingMaxC': swingMaxC,
        'rangeC': rangeC,
        'precipitationProbability': precipitationProbability,
        'weatherCode': weatherCode,
      };
}

WeatherForRules? weatherForRules(WeatherSummary? weather) {
  if (weather == null) return null;
  final event = weather.event;
  if (event != null) {
    final swingMin = weather.swing?.minApparentC ?? event.minApparentC;
    final swingMax = weather.swing?.maxApparentC ?? event.maxApparentC;
    return WeatherForRules(
      source: event.source,
      eventApparentMinC: event.minApparentC,
      eventApparentMaxC: event.maxApparentC,
      swingMinC: swingMin,
      swingMaxC: swingMax,
      rangeC: swingMax - swingMin,
      precipitationProbability: weather.swing?.precipitationProbability ?? event.precipitationProbability,
      weatherCode: weather.swing?.weatherCode ?? event.weatherCode,
    );
  }
  final swingMin = weather.feelsLikeC < weather.minC ? weather.feelsLikeC : weather.minC;
  final swingMax = weather.feelsLikeC > weather.maxC ? weather.feelsLikeC : weather.maxC;
  return WeatherForRules(
    source: 'attuale',
    eventApparentMinC: weather.feelsLikeC,
    eventApparentMaxC: weather.feelsLikeC,
    swingMinC: swingMin,
    swingMaxC: swingMax,
    rangeC: swingMax - swingMin,
    precipitationProbability: weather.precipitationProbability,
    weatherCode: weather.weatherCode,
  );
}
