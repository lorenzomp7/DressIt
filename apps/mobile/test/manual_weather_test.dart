// Meteo impostato a mano (modulo puro): conversione, validazione, preset e riga «Meteo usato».
import 'package:dressit/stylist/manual_weather.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stylist_fakes.dart' show hotWeather;

void main() {
  test('toSummary + layeringRules: 2-8 gradi con pioggia dà «freddo», capospalla obbligatorio, nessuna occasione', () {
    const manual = ManualWeather(minC: 2, maxC: 8, rain: true);
    final summary = manual.toSummary();
    expect(summary.event!.source, 'manuale');
    expect(summary.feelsLikeC, 5);
    expect(summary.precipitationProbability, 100);
    final rules = layeringRules(summary);
    expect(rules.band, 'freddo');
    expect(rules.temperatureC, 5);
    expect(rules.pioggia, isTrue);
    expect(rules.outerwear, 'obbligatorio');
    expect(rules.occasione, isNull);
    expect(rules.perOccasione, isFalse);
  });

  test('senza pioggia: nessuna pioggia nelle regole; il nome del preset diventa l\'etichetta', () {
    const manual = ManualWeather(name: 'Ufficio', minC: 18, maxC: 22);
    final rules = layeringRules(manual.toSummary());
    expect(rules.pioggia, isFalse);
    expect(rules.band, 'tiepido');
    expect(manual.toSummary().event!.label, 'Ufficio');
    expect(rules.occasione, isNull);
  });

  test('i gradi negativi si arrotondano come il resto delle regole (metà verso +∞)', () {
    expect(const ManualWeather(minC: -4, maxC: -1).toSummary().feelsLikeC, -2);
    expect(const ManualWeather(minC: 3, maxC: 4).toSummary().feelsLikeC, 4);
  });

  group('validazione', () {
    test('gradi tra -30 e 45, minima non oltre la massima', () {
      expect(const ManualWeather(minC: -30, maxC: 45).validate(), isNull);
      expect(const ManualWeather(minC: 5, maxC: 5).validate(), isNull);
      expect(const ManualWeather(minC: -31, maxC: 5).validate(), 'Valore tra -30 e 45');
      expect(const ManualWeather(minC: 5, maxC: 46).validate(), 'Valore tra -30 e 45');
      expect(const ManualWeather(minC: 9, maxC: 3).validate(), 'La minima supera la massima');
    });

    test('il nome conta solo per un preset: da 1 a 30 caratteri', () {
      expect(const ManualWeather(minC: 1, maxC: 2).validate(), isNull);
      expect(const ManualWeather(minC: 1, maxC: 2).validate(preset: true), isNotNull);
      expect(const ManualWeather(name: '  ', minC: 1, maxC: 2).validate(preset: true), isNotNull);
      expect(ManualWeather(name: 'a' * 30, minC: 1, maxC: 2).validate(preset: true), isNull);
      expect(ManualWeather(name: 'a' * 31, minC: 1, maxC: 2).validate(preset: true), isNotNull);
    });
  });

  group('preset', () {
    test('roundtrip', () {
      const presets = [
        ManualWeather(name: 'Ufficio', minC: 18, maxC: 22),
        ManualWeather(name: 'Montagna', minC: 0, maxC: 8, rain: true),
      ];
      final back = decodePresets(encodePresets(presets));
      expect(back.map((p) => p.toJson()), presets.map((p) => p.toJson()));
    });

    test('testo mancante, rotto o non una lista: nessun preset', () {
      expect(decodePresets(null), isEmpty);
      expect(decodePresets('non json'), isEmpty);
      expect(decodePresets('{"name":"x"}'), isEmpty);
    });

    test('le voci non valide si saltano', () {
      final decoded = decodePresets('['
          '{"name":"Buono","minC":1,"maxC":5,"rain":false},'
          '{"name":"","minC":1,"maxC":5,"rain":false},'
          '{"name":"Invertito","minC":9,"maxC":5,"rain":false},'
          '{"name":"Fuori","minC":-50,"maxC":5,"rain":false},'
          '{"name":"Testo","minC":"1","maxC":5,"rain":false},'
          '{"name":"SenzaPioggia","minC":1,"maxC":5},'
          '"stringa", 3, null]');
      expect(decoded.map((p) => p.name), ['Buono']);
    });

    test('al massimo 10 preset; un nome ripetuto conta una volta sola', () {
      final many = [
        for (var i = 0; i < 15; i++) {'name': 'P$i', 'minC': 1, 'maxC': 5, 'rain': false},
      ];
      final text = '[${many.map((m) => '{"name":"${m['name']}","minC":1,"maxC":5,"rain":false}').join(',')}]';
      expect(decodePresets(text), hasLength(maxWeatherPresets));
      expect(
          decodePresets('[{"name":"Uno","minC":1,"maxC":5,"rain":false},{"name":"uno","minC":2,"maxC":6,"rain":false}]'),
          hasLength(1));
    });

    test('withPreset: stesso nome (maiuscole a parte) sostituisce, uno nuovo si aggiunge, pieno o non valido: null', () {
      const base = [ManualWeather(name: 'Ufficio', minC: 18, maxC: 22)];
      final replaced = withPreset(base, const ManualWeather(name: 'ufficio', minC: 10, maxC: 12, rain: true))!;
      expect(replaced, hasLength(1));
      expect((replaced.single.name, replaced.single.minC, replaced.single.rain), ('ufficio', 10, true));

      final added = withPreset(base, const ManualWeather(name: 'Montagna', minC: 0, maxC: 8))!;
      expect(added.map((p) => p.name), ['Ufficio', 'Montagna']);

      final full = [for (var i = 0; i < maxWeatherPresets; i++) ManualWeather(name: 'P$i', minC: 1, maxC: 5)];
      expect(withPreset(full, const ManualWeather(name: 'Nuovo', minC: 1, maxC: 5)), isNull);
      // Con il pieno, sostituire uno esistente si può.
      expect(withPreset(full, const ManualWeather(name: 'p3', minC: 2, maxC: 6)), isNotNull);
      expect(withPreset(base, const ManualWeather(name: '', minC: 1, maxC: 5)), isNull);
      expect(withPreset(base, const ManualWeather(name: 'X', minC: 9, maxC: 5)), isNull);
    });
  });

  group('usedWeatherText', () {
    test('meteo reale con evento: riporta la temperatura delle regole, non i percepiti del momento', () {
      // Percepiti ora 16, ma la finestra dell'evento va da 16 a 18: le regole usano 17.
      const weather = WeatherSummary(
        feelsLikeC: 16,
        minC: 10,
        maxC: 20,
        precipitationProbability: 0,
        event: WeatherEvent(
          source: 'attuale',
          label: 'adesso',
          minApparentC: 16,
          maxApparentC: 18,
          precipitationProbability: 0,
          weatherCode: 0,
        ),
      );
      final rules = layeringRules(weather);
      expect(rules.temperatureC, 17);
      expect(usedWeatherText(weather: weather, rules: rules), 'Meteo usato: considero 17 °C');
      final shifted = layeringRules(weather, sensitivityC: -2);
      expect(usedWeatherText(weather: weather, place: 'Roma', rules: shifted, sensitivityC: -2),
          'Meteo usato: Roma, considero 15 °C (sensibilità −2 °C)');
    });

    test('meteo a mano con nome e pioggia', () {
      expect(
        usedWeatherText(manual: const ManualWeather(name: 'Montagna', minC: 0, maxC: 8, rain: true)),
        'Meteo usato: impostato a mano «Montagna», min 0 / max 8 °C, pioggia',
      );
    });

    test('meteo a mano senza nome né pioggia', () {
      expect(usedWeatherText(manual: const ManualWeather(minC: 2, maxC: 9)),
          'Meteo usato: impostato a mano, min 2 / max 9 °C');
    });

    test('meteo reale con la città, senza luogo e senza meteo', () {
      expect(usedWeatherText(weather: hotWeather, place: 'Milano'), 'Meteo usato: Milano, considero 30 °C');
      expect(usedWeatherText(weather: hotWeather), 'Meteo usato: considero 30 °C');
      expect(usedWeatherText(), 'Meteo usato: nessuno, la proposta non tiene conto del tempo');
    });

    test('con sensibilità: dice i gradi considerati, anche per il meteo a mano; con 0 no', () {
      final rules = layeringRules(hotWeather, sensitivityC: -3);
      expect(
        usedWeatherText(weather: hotWeather, place: 'Milano', rules: rules, sensitivityC: -3),
        'Meteo usato: Milano, considero 27 °C (sensibilità −3 °C)',
      );
      const manual = ManualWeather(minC: 10, maxC: 14);
      final manualRules = layeringRules(manual.toSummary(), sensitivityC: 2);
      expect(usedWeatherText(manual: manual, rules: manualRules, sensitivityC: 2), contains('(+2 °C) considero 14 °C'));
      expect(usedWeatherText(weather: hotWeather, rules: layeringRules(hotWeather)), isNot(contains('sensibilità')));
    });
  });
}
