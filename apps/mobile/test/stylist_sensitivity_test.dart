// Sensibilità personale (-4..+4 °C): sposta le temperature percepite prima delle fasce di calore.
import 'package:dressit/models.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

WeatherSummary _weather(int t) =>
    WeatherSummary(feelsLikeC: t, minC: t, maxC: t, precipitationProbability: 0);

void main() {
  test('con sensibilità 0 le regole sono quelle di sempre', () {
    for (final t in [-5, 3, 9, 10, 12, 14, 17, 18, 24, 25, 33]) {
      expect(layeringRules(_weather(t), sensitivityC: 0).toJson(), layeringRules(_weather(t)).toJson(), reason: '$t');
    }
  });

  test('a 19 gradi percepiti la fascia è «tiepido»; con sensibilità -3 è «mite» e la temperatura è 16', () {
    final plain = layeringRules(_weather(19));
    expect(plain.band, 'tiepido');
    expect(plain.temperatureC, 19);
    final cold = layeringRules(_weather(19), sensitivityC: -3);
    expect(cold.band, 'mite');
    expect(cold.temperatureC, 16);
    expect(cold.warmthMax, 5);
  });

  test('sensibilità positiva verso il caldo: +4 a 22 gradi dà «caldo» (26)', () {
    final hot = layeringRules(_weather(22), sensitivityC: 4);
    expect(hot.band, 'caldo');
    expect(hot.temperatureC, 26);
    expect(hot.outerwear, 'escluso');
  });

  test('a 12 gradi con -3 il capospalla diventa obbligatorio (minima 9)', () {
    expect(layeringRules(_weather(12)).outerwear, 'facoltativo');
    final rules = layeringRules(_weather(12), sensitivityC: -3);
    expect(rules.outerwear, 'obbligatorio');
    expect(rules.minCapospallaC, 9);
    expect(rules.capospallaPerFreddo, isTrue);
    expect(rules.band, 'freddo');
  });

  test('l\'escursione non cambia con la sensibilità, e i valori fuori da -4..4 si limitano', () {
    final weather = WeatherSummary(feelsLikeC: 15, minC: 8, maxC: 20, precipitationProbability: 0);
    final base = layeringRules(weather);
    final shifted = layeringRules(weather, sensitivityC: -2);
    expect(shifted.escursioneC, base.escursioneC);
    expect(shifted.temperatureC, base.temperatureC! - 2);
    expect(layeringRules(weather, sensitivityC: -9).temperatureC, base.temperatureC! - 4);
    expect(layeringRules(weather, sensitivityC: 9).temperatureC, base.temperatureC! + 4);
  });

  test('senza meteo la sensibilità non cambia niente', () {
    expect(layeringRules(null, sensitivityC: -4).toJson(), layeringRules(null).toJson());
  });

  test('la fascia più fredda cambia i capi proposti: una maglia pesante entra a 19 gradi solo con -3', () {
    final heavy = Item.fromJson(itemJson('m', warmth: 5));
    final wardrobe = [heavy];
    expect(fitsWeather(heavy, layeringRules(_weather(19))), isFalse);
    expect(fitsWeather(heavy, layeringRules(_weather(19), sensitivityC: -3)), isTrue);
    final cov = coverage(wardrobe, _weather(19), baseRules: layeringRules(_weather(19), sensitivityC: -3));
    expect(cov.eligible.map((i) => i.id), ['m']);
  });

  test('i limiti del capo si confrontano con la temperatura già spostata dalla sensibilità', () {
    final coat = Item.fromJson(itemJson('g', category: 'outerwear', warmth: 3, minTempC: 8, maxTempC: 16));
    expect(fitsWeather(coat, layeringRules(_weather(19))), isFalse);
    expect(fitsWeather(coat, layeringRules(_weather(19), sensitivityC: -3)), isTrue);
  });
}
