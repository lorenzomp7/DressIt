// Il meteo dei giorni indossati: conversione dal meteo letto e ricerca dei giorni più simili. Dati sintetici.
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter_test/flutter_test.dart';

WornWeatherDay day(String d, int feels, {bool rain = true, List<String> ids = const ['capo']}) => WornWeatherDay(
      day: d,
      weather: WearWeather(feelsLikeC: feels, minC: feels - 3, maxC: feels + 3, rain: rain),
      itemIds: ids,
    );

void main() {
  const reference = WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true);

  group('similarWeatherDays', () {
    // 10 giorni di prova: 8, 9, 7 (più vecchio del 9), 10, 6, 5, 11, 12 tutti con pioggia,
    // un 8 senza pioggia e un 4 con pioggia.
    final days = [
      day('2026-12-01', 8),
      day('2026-12-03', 9),
      day('2026-12-02', 7),
      day('2026-12-04', 10),
      day('2026-12-05', 6),
      day('2026-12-06', 5),
      day('2026-12-07', 11),
      day('2026-12-08', 12),
      day('2026-12-09', 8, rain: false),
      day('2026-12-10', 4),
    ];

    test('per 8 °C con pioggia escono al massimo 5 giorni, in ordine di distanza', () {
      final result = similarWeatherDays(reference: reference, days: days, today: '2026-12-12');
      expect([for (final d in result) d.day], [
        '2026-12-01', // 8: distanza 0
        '2026-12-03', // 9: distanza 1, più recente del 7
        '2026-12-02', // 7: distanza 1
        '2026-12-05', // 6: distanza 2, più recente del 10
        '2026-12-04', // 10: distanza 2
      ]);
      expect([for (final d in result) d.weather.feelsLikeC], [8, 9, 7, 6, 10]);
    });

    test('esclude chi ha la pioggia diversa o più di 3 gradi di differenza', () {
      final result = similarWeatherDays(reference: reference, days: days, today: '2026-12-12', );
      final shown = {for (final d in result) d.day};
      expect(shown.contains('2026-12-08'), isFalse); // 12 °C: distanza 4
      expect(shown.contains('2026-12-10'), isFalse); // 4 °C: distanza 4
      expect(shown.contains('2026-12-09'), isFalse); // 8 °C senza pioggia
    });

    test('i giorni a distanza 3 contano, e senza il limite di 5 ci sono tutti', () {
      final few = [day('2026-12-01', 11), day('2026-12-02', 5), day('2026-12-03', 12)];
      final result = similarWeatherDays(reference: reference, days: few, today: '2026-12-12');
      expect([for (final d in result) d.day], ['2026-12-02', '2026-12-01']);
    });

    test('oggi e i giorni futuri non contano', () {
      final result = similarWeatherDays(
        reference: reference,
        days: [day('2026-12-12', 8), day('2026-12-13', 8), day('2026-12-11', 9)],
        today: '2026-12-12',
      );
      expect([for (final d in result) d.day], ['2026-12-11']);
    });

    test('i giorni senza capi si scartano', () {
      final result = similarWeatherDays(
        reference: reference,
        days: [day('2026-12-01', 8, ids: const []), day('2026-12-02', 9)],
        today: '2026-12-12',
      );
      expect([for (final d in result) d.day], ['2026-12-02']);
    });

    test('senza meteo di riferimento la lista è vuota', () {
      expect(similarWeatherDays(reference: null, days: days, today: '2026-12-12'), isEmpty);
    });

    test('senza pioggia si confrontano solo i giorni senza pioggia', () {
      const dry = WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: false);
      final result = similarWeatherDays(reference: dry, days: days, today: '2026-12-12');
      expect([for (final d in result) d.day], ['2026-12-09']);
    });
  });

  group('WearWeather.fromSummary', () {
    WeatherSummary summary({int feels = 8, int min = 5, int max = 11, int prob = 0, int code = 0}) => WeatherSummary(
          feelsLikeC: feels,
          minC: min,
          maxC: max,
          precipitationProbability: prob,
          weatherCode: code,
        );

    test('prende i tre gradi e la pioggia come la intendono le regole dello stylist', () {
      for (final (prob, code) in [(0, 0), (49, 3), (50, 0), (10, 61), (80, 95)]) {
        final s = summary(prob: prob, code: code);
        final w = WearWeather.fromSummary(s)!;
        expect(w.rain, layeringRules(s).pioggia, reason: 'prob $prob, codice $code');
        expect([w.feelsLikeC, w.minC, w.maxC], [8, 5, 11]);
      }
      expect(WearWeather.fromSummary(summary(prob: 50))!.rain, isTrue);
      expect(WearWeather.fromSummary(summary(prob: 49))!.rain, isFalse);
    });

    test('valori fuori da -60..60 °C: nessun dato', () {
      expect(WearWeather.fromSummary(summary(feels: 61)), isNull);
      expect(WearWeather.fromSummary(summary(min: -61)), isNull);
      expect(WearWeather.fromSummary(summary(max: 100)), isNull);
      expect(WearWeather.fromSummary(summary(feels: 60, min: -60, max: 60)), isNotNull);
    });
  });

  test('l\'etichetta: percepiti, min / max e pioggia', () {
    expect(reference.label, 'percepiti 8 °C · min 5 / max 11 °C · pioggia');
    expect(const WearWeather(feelsLikeC: 20, minC: 15, maxC: 25, rain: false).label,
        'percepiti 20 °C · min 15 / max 25 °C · senza pioggia');
    expect(wornWeatherLine('2026-12-03', reference), 'gio 03/12 · percepiti 8 °C · min 5 / max 11 °C · pioggia');
  });
}
