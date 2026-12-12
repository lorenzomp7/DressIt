// Limiti di temperatura del capo (minTempC / maxTempC): se ci sono sostituiscono la regola del calore.
import 'package:dressit/models.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item _item(String id, String category, {int warmth = 3, int? min, int? max}) => Item.fromJson(
    itemJson(id, category: category, name: id, warmth: warmth, minTempC: min, maxTempC: max));

WeatherSummary _weather(int t, {bool rain = false}) => WeatherSummary(
      feelsLikeC: t,
      minC: t,
      maxC: t,
      precipitationProbability: rain ? 100 : 0,
      weatherCode: rain ? 61 : 0,
    );

void main() {
  test('giacca 8-16 gradi esclusa a 20 gradi anche con calore 3; senza limiti andrebbe bene', () {
    final rules = layeringRules(_weather(20));
    expect(rules.temperatureC, 20);
    expect(rules.band, 'tiepido');
    expect(fitsWeather(_item('g', 'outerwear', warmth: 3, min: 8, max: 16), rules), isFalse);
    expect(fitsWeather(_item('g', 'outerwear', warmth: 3), rules), isTrue);
  });

  test('a 12 gradi un capo con limiti 8-16 e calore 1 va bene (la regola del calore lo escluderebbe)', () {
    final rules = layeringRules(_weather(12));
    expect(rules.warmthMin, 2);
    expect(fitsWeather(_item('g', 'outerwear', warmth: 1), rules), isFalse);
    expect(fitsWeather(_item('g', 'outerwear', warmth: 1, min: 8, max: 16), rules), isTrue);
  });

  test('solo la minima o solo la massima', () {
    final onlyMin = _item('a', 'top', warmth: 5, min: 10);
    final onlyMax = _item('b', 'top', warmth: 1, max: 22);
    expect(fitsWeather(onlyMin, layeringRules(_weather(30))), isTrue);
    expect(fitsWeather(onlyMin, layeringRules(_weather(9))), isFalse);
    expect(fitsWeather(onlyMax, layeringRules(_weather(5))), isTrue);
    expect(fitsWeather(onlyMax, layeringRules(_weather(23))), isFalse);
    // Gli estremi sono inclusi.
    expect(fitsWeather(onlyMin, layeringRules(_weather(10))), isTrue);
    expect(fitsWeather(onlyMax, layeringRules(_weather(22))), isTrue);
  });

  test('senza meteo i limiti si ignorano', () {
    final rules = layeringRules(null);
    expect(fitsWeather(_item('g', 'outerwear', min: 8, max: 16), rules), isTrue);
    expect(temperatureMismatch(_item('g', 'outerwear', min: 8, max: 16), rules), isNull);
  });

  test('accessori e borse passano sempre', () {
    final rules = layeringRules(_weather(20));
    expect(fitsWeather(_item('a', 'accessory', min: 0, max: 5), rules), isTrue);
    expect(fitsWeather(_item('b', 'bag', min: 0, max: 5), rules), isTrue);
  });

  test('il capospalla escluso dal caldo forte resta escluso anche con limiti che lo includerebbero', () {
    final rules = layeringRules(_weather(30));
    expect(rules.outerwear, 'escluso');
    expect(fitsWeather(_item('g', 'outerwear', min: 0, max: 40), rules), isFalse);
  });

  test('temperatureMismatch: pesanti se fa più caldo del massimo, leggeri se più freddo della minima', () {
    final coat = _item('g', 'outerwear', min: 8, max: 16);
    expect(temperatureMismatch(coat, layeringRules(_weather(20))), 'pesanti');
    expect(temperatureMismatch(coat, layeringRules(_weather(5))), 'leggeri');
    expect(temperatureMismatch(coat, layeringRules(_weather(12))), isNull);
    expect(temperatureMismatch(_item('g', 'outerwear'), layeringRules(_weather(20))), isNull);
  });

  test('blockingMessage nomina il verso dei limiti: abito troppo pesante o troppo leggero', () {
    final heavy = [_item('d', 'dress', min: 0, max: 16)];
    expect(blockingMessage(heavy, const ['top', 'bottom'], layeringRules(_weather(20))), contains('troppo pesante'));
    final light = [_item('d', 'dress', min: 12, max: 30)];
    expect(blockingMessage(light, const ['top', 'bottom'], layeringRules(_weather(5))), contains('troppo leggero'));
  });

  test('blockingMessage per i top fuori dai limiti chiede capi più leggeri o più caldi', () {
    final tops = [_item('t', 'top', min: 0, max: 16)];
    expect(blockingMessage(tops, const ['top'], layeringRules(_weather(20))), contains('leggeri (magliette'));
    final cold = [_item('b', 'bottom', min: 12, max: 30)];
    expect(blockingMessage(cold, const ['bottom'], layeringRules(_weather(5))), contains('più caldi'));
  });

  test('scarpe: se nessuna va bene si ripesca la più vicina, un punto di calore ogni 5 gradi (gap+4)~/5', () {
    final far = _item('lontane', 'shoes', min: 0, max: 5); // a 20 °C: fuori di 15, distanza 3
    final near = _item('vicine', 'shoes', min: 8, max: 10); // fuori di 10, distanza 2
    final result = selectEligible([far, near], layeringRules(_weather(20)));
    expect(result.rescuedIds, ['vicine']);
    expect(result.warnings.single, contains('«vicine»'));
  });

  test('capospalla obbligatorio con pioggia: ripescato se è fuori di meno di 6 gradi, altrimenti no', () {
    final rules = layeringRules(_weather(20, rain: true));
    expect(rules.outerwear, 'obbligatorio');
    // gap 4 -> (4+4)~/5 = 1: ripescato.
    final close = selectEligible([_item('vicina', 'outerwear', min: 8, max: 16)], rules);
    expect(close.rescuedIds, ['vicina']);
    expect(close.rules.outerwear, 'obbligatorio');
    // gap 5 -> 1, gap 6 -> 2: ripescato fino a 5 gradi.
    expect(selectEligible([_item('c5', 'outerwear', min: 0, max: 15)], rules).rescuedIds, ['c5']);
    expect(selectEligible([_item('c6', 'outerwear', min: 0, max: 14)], rules).rescuedIds, isEmpty);
    // gap 10 -> 2: non ripescato, il capospalla diventa facoltativo con l'avviso della pioggia.
    final far = selectEligible([_item('lontana', 'outerwear', min: 0, max: 10)], rules);
    expect(far.rescuedIds, isEmpty);
    expect(far.rules.outerwear, 'facoltativo');
    expect(far.warnings.single, contains('piove'));
  });

  test('senza limiti il capospalla ripescato segue il calore come prima', () {
    final rules = layeringRules(_weather(20, rain: true));
    final result = selectEligible([_item('c', 'outerwear', warmth: 5)], rules);
    expect(result.rescuedIds, ['c']);
  });

  test('coverage: i capi con limiti fuori meteo non entrano nella proposta', () {
    final wardrobe = [
      _item('t1', 'top', warmth: 2),
      _item('t2', 'top', warmth: 2),
      _item('b1', 'bottom', warmth: 2),
      _item('b2', 'bottom', warmth: 2, min: 0, max: 10),
    ];
    final cov = coverage(wardrobe, _weather(20));
    expect(cov.eligible.map((i) => i.id), ['t1', 't2', 'b1']);
  });
}
