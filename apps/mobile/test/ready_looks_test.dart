// «Pronti per oggi»: quali look salvati vanno bene per il meteo, in che ordine e per quali gradi. Dati sintetici.
import 'package:dressit/models.dart';
import 'package:dressit/ready_looks.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item item(
  String id,
  String category, {
  int warmth = 3,
  String? status,
  String? lastWornAt,
  bool paused = false,
}) =>
    Item.fromJson({
      ...itemJson(id, category: category, name: 'Capo $id', warmth: warmth, status: status),
      'lastWornAt': lastWornAt,
      'pausedForStylist': paused,
    });

Look look(String id, List<Item?> items) => Look(
      id: id,
      title: 'Look $id',
      source: lookSourceManual,
      favourite: false,
      createdAt: '2026-12-01T10:00:00Z',
      updatedAt: '2026-12-01T10:00:00Z',
      items: [
        for (final i in items) i == null ? LookItem(itemId: null, name: 'Vecchio') : LookItem(itemId: i.id, name: i.name),
      ],
    );

const hot28 = WeatherSummary(feelsLikeC: 28, minC: 22, maxC: 30, precipitationProbability: 0);
const rain16 = WeatherSummary(feelsLikeC: 16, minC: 14, maxC: 18, precipitationProbability: 80);

List<String> ids(List<ReadyLook> ready) => [for (final r in ready) r.look.id];

void main() {
  test('lookTemperatureRange rispecchia i limiti di temperatura di un capo (8-16 gradi)', () {
    final top = item('t', 'top');
    final bottom = item('b', 'bottom');
    final coat = Item.fromJson({
      ...itemJson('c', category: 'outerwear', name: 'Giacca', warmth: 3),
      'minTempC': 8,
      'maxTempC': 16,
    });
    final range = lookTemperatureRange([top, bottom, coat]);
    expect(range!.minC, 8);
    expect(range.maxC, 16);
    // Senza limiti la stessa giacca va bene su un intervallo diverso (secondo il calore).
    final plain = lookTemperatureRange([top, bottom, item('c', 'outerwear', warmth: 3)]);
    expect([plain!.minC, plain.maxC], isNot([8, 16]));
  });

  test('un look con un capo fuori dai suoi limiti non è «pronto» per oggi', () {
    final top = item('t', 'top');
    final bottom = item('b', 'bottom');
    final coat = Item.fromJson({
      ...itemJson('c', category: 'outerwear', name: 'Giacca', warmth: 3),
      'minTempC': 8,
      'maxTempC': 16,
    });
    const mild20 = WeatherSummary(feelsLikeC: 20, minC: 18, maxC: 22, precipitationProbability: 0);
    expect(ids(readyLooks(looks: [look('l', [top, bottom, coat])], items: [top, bottom, coat], weather: mild20)), isEmpty);
    const mild12 = WeatherSummary(feelsLikeC: 12, minC: 10, maxC: 14, precipitationProbability: 0);
    expect(ids(readyLooks(looks: [look('l', [top, bottom, coat])], items: [top, bottom, coat], weather: mild12)), ['l']);
  });

  group('meteo caldo', () {
    test('il look con il cappotto non compare, quello leggero sì', () {
      final tshirt = item('t', 'top', warmth: 1);
      final shorts = item('s', 'bottom', warmth: 1);
      final shirt = item('m', 'top', warmth: 2);
      final jeans = item('j', 'bottom', warmth: 2);
      final coat = item('c', 'outerwear', warmth: 5);
      final ready = readyLooks(
        looks: [
          look('cappotto', [shirt, jeans, coat]),
          look('estate', [tshirt, shorts]),
        ],
        items: [tshirt, shorts, shirt, jeans, coat],
        weather: hot28,
      );
      expect(ids(ready), ['estate']);
      expect(ready.single.range, isNotNull);
    });
  });

  group('pioggia', () {
    test('a 16 °C con 80% di pioggia solo il look con un capospalla adatto', () {
      final top = item('t', 'top');
      final bottom = item('b', 'bottom');
      final coat = item('c', 'outerwear', warmth: 3);
      final ready = readyLooks(
        looks: [
          look('senza', [top, bottom]),
          look('con', [top, bottom, coat]),
        ],
        items: [top, bottom, coat],
        weather: rain16,
      );
      expect(ids(ready), ['con']);
    });

    test('senza pioggia il capospalla non è richiesto', () {
      final top = item('t', 'top');
      final bottom = item('b', 'bottom');
      const dry = WeatherSummary(feelsLikeC: 16, minC: 14, maxC: 18, precipitationProbability: 10);
      expect(ids(readyLooks(looks: [look('senza', [top, bottom])], items: [top, bottom], weather: dry)), ['senza']);
    });
  });

  group('freddo', () {
    test('a 4 °C senza pioggia serve il capospalla, come nello stylist', () {
      const cold = WeatherSummary(feelsLikeC: 4, minC: 3, maxC: 5, precipitationProbability: 0);
      expect(layeringRules(cold).outerwear, 'obbligatorio');
      final top = item('t', 'top');
      final bottom = item('b', 'bottom');
      final coat = item('c', 'outerwear', warmth: 3);
      final ready = readyLooks(
        looks: [
          look('senza', [top, bottom]),
          look('con', [top, bottom, coat]),
        ],
        items: [top, bottom, coat],
        weather: cold,
      );
      expect(ids(ready), ['con']);
      expect(4, inInclusiveRange(ready.single.range!.minC, ready.single.range!.maxC));
    });

    test('a 28 °C senza pioggia il capospalla non è richiesto', () {
      final top = item('t', 'top', warmth: 1);
      final bottom = item('b', 'bottom', warmth: 1);
      expect(ids(readyLooks(looks: [look('estate', [top, bottom])], items: [top, bottom], weather: hot28)), ['estate']);
    });
  });

  group('esclusioni', () {
    final top = item('t', 'top');
    final bottom = item('b', 'bottom');
    const mild = WeatherSummary(feelsLikeC: 16, minC: 14, maxC: 18, precipitationProbability: 0);

    test('capi in lavanderia, prestati, archiviati, in pausa o eliminati', () {
      final cases = <String, Item?>{
        'lavanderia': item('x1', 'bottom', status: itemStatusLavanderia),
        'prestato': item('x2', 'bottom', status: itemStatusPrestato),
        'archiviato': item('x3', 'bottom', status: itemStatusArchiviato),
        'pausa': item('x4', 'bottom', paused: true),
      };
      for (final entry in cases.entries) {
        final bad = entry.value!;
        final ready = readyLooks(
          looks: [look(entry.key, [top, bad])],
          items: [top, bad],
          weather: mild,
        );
        expect(ready, isEmpty, reason: entry.key);
      }
      expect(readyLooks(looks: [look('eliminato', [top, null])], items: [top, bottom], weather: mild), isEmpty);
    });

    test('un capo non più nell\'armadio esclude il look', () {
      expect(readyLooks(looks: [look('fuori', [top, bottom])], items: [top], weather: mild), isEmpty);
    });

    test('un look vuoto non compare; non si chiede la composizione top+bottom o abito', () {
      final dress = item('d', 'dress');
      final shoes = item('s', 'shoes');
      final ready = readyLooks(
        looks: [
          look('solo-top', [top, shoes]),
          look('vuoto', const []),
          look('abito', [dress, shoes]),
        ],
        items: [top, bottom, dress, shoes],
        weather: mild,
      );
      expect(ids(ready), ['solo-top', 'abito']);
    });

    test('un capo troppo caldo per il meteo esclude il look', () {
      final heavy = item('h', 'top', warmth: 5);
      expect(readyLooks(looks: [look('pesante', [heavy, bottom])], items: [heavy, bottom], weather: hot28), isEmpty);
    });
  });

  group('ordine', () {
    final bottom = item('b', 'bottom');
    test('mai indossati per primi, poi dal più vecchio; a parità resta l\'ordine; massimo 3', () {
      final never1 = item('n1', 'top');
      final never2 = item('n2', 'top');
      final old = item('o', 'top', lastWornAt: '2026-10-01');
      final recent = item('r', 'top', lastWornAt: '2026-12-09');
      final mixed = item('m', 'top', lastWornAt: '2026-11-01');
      const mild = WeatherSummary(feelsLikeC: 16, minC: 14, maxC: 18, precipitationProbability: 0);
      final looks = [
        look('recente', [recent, bottom]),
        look('mai1', [never1, bottom]),
        look('vecchio', [old, bottom]),
        look('mai2', [never2, bottom]),
        look('medio', [mixed, bottom]),
      ];
      final all = [never1, never2, old, recent, mixed, bottom];
      final ready = readyLooks(looks: looks, items: all, weather: mild);
      expect(ids(ready), ['mai1', 'mai2', 'vecchio']);
      expect(ready.first.lastWornAt, isNull);
      expect(ready.last.lastWornAt, '2026-10-01');
    });

    test('l\'ultimo utilizzo è il giorno più recente tra i capi del look', () {
      final a = item('a', 'top', lastWornAt: '2026-09-01');
      final b = item('b2', 'bottom', lastWornAt: '2026-11-20');
      const mild = WeatherSummary(feelsLikeC: 16, minC: 14, maxC: 18, precipitationProbability: 0);
      final ready = readyLooks(looks: [look('x', [a, b])], items: [a, b], weather: mild);
      expect(ready.single.lastWornAt, '2026-11-20');
    });
  });

  group('intervallo di temperatura', () {
    test('coerente con fitsWeather per ogni grado da -30 a 45', () {
      final samples = <List<Item>>[
        [item('a', 'top', warmth: 1), item('b', 'bottom', warmth: 1)],
        [item('c', 'top', warmth: 3), item('d', 'bottom', warmth: 3), item('e', 'outerwear', warmth: 3)],
        [item('f', 'top', warmth: 5), item('g', 'bottom', warmth: 5), item('h', 'outerwear', warmth: 5)],
        [item('i', 'dress', warmth: 2), item('l', 'shoes', warmth: 2)],
      ];
      for (final items in samples) {
        final range = lookTemperatureRange(items);
        for (var t = -30; t <= 45; t++) {
          final rules = layeringRules(WeatherSummary(feelsLikeC: t, minC: t, maxC: t, precipitationProbability: 0));
          final fits = lookFitsWeather(items, rules);
          final inside = range != null && t >= range.minC && t <= range.maxC;
          expect(inside, fits, reason: '$t °C');
        }
      }
    });

    test('con la pioggia di oggi l\'intervallo contiene i gradi di oggi (25 °C, pioggia 80)', () {
      const rain25 = WeatherSummary(feelsLikeC: 25, minC: 25, maxC: 25, precipitationProbability: 80);
      final top = item('t', 'top', warmth: 3);
      final bottom = item('b', 'bottom', warmth: 3);
      final coat = item('c', 'outerwear', warmth: 1);
      final ready = readyLooks(
        looks: [look('pioggia', [top, bottom, coat])],
        items: [top, bottom, coat],
        weather: rain25,
      );
      expect(ids(ready), ['pioggia']);
      final range = ready.single.range!;
      expect(25, inInclusiveRange(range.minC, range.maxC));
    });

    test('gli accessori non hanno limiti di caldo; sotto i 10 °C manca il capospalla obbligatorio', () {
      final range = lookTemperatureRange([item('a', 'accessory')]);
      expect(range!.minC, 10);
      expect(range.maxC, 45);
      final withCoat = lookTemperatureRange([item('a', 'accessory'), item('c', 'outerwear', warmth: 3)]);
      expect(withCoat!.minC, -30);
    });
  });
}
