// QA punti 18 e 35: bordi dei limiti di temperatura, monotonia della sensibilità, identità con i valori di
// default, schermi stretti con testo grande. Dati sintetici.
import 'package:dressit/models.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';
import 'stylist_screen_test.dart' show garment, pumpStylist;

WeatherSummary _w(int t) => WeatherSummary(feelsLikeC: t, minC: t, maxC: t, precipitationProbability: 0);

Item _limited(String category, {int? min, int? max, int warmth = 3}) => Item.fromJson({
      ...itemJson('x', category: category, name: 'Capo'),
      'warmth': warmth,
      'minTempC': min,
      'maxTempC': max,
    });

void main() {
  group('limiti: bordi', () {
    test('i limiti sono inclusi: 8-16 va bene a 8 e 16, non a 7 e 17 (capo non capospalla)', () {
      final top = _limited('top', min: 8, max: 16, warmth: 3);
      expect([for (final t in [7, 8, 16, 17]) fitsWeather(top, layeringRules(_w(t)))], [false, true, true, false]);
    });

    test('limiti uguali (min == max) valgono un solo grado', () {
      final top = _limited('top', min: 12, max: 12);
      expect([for (final t in [11, 12, 13]) fitsWeather(top, layeringRules(_w(t)))], [false, true, false]);
    });

    test('limiti negativi e agli estremi -30 / 45', () {
      final coat = _limited('bottom', min: -30, max: -10);
      expect(fitsWeather(coat, layeringRules(_w(-20))), isTrue);
      expect(fitsWeather(coat, layeringRules(_w(-9))), isFalse);
      final all = _limited('bottom', min: -30, max: 45);
      expect([for (final t in [-30, 0, 45]) fitsWeather(all, layeringRules(_w(t)))], [true, true, true]);
    });

    test('un capo con i soli limiti vuoti si comporta come uno senza: stesso esito per ogni temperatura', () {
      final plain = Item.fromJson({...itemJson('x', category: 'bottom'), 'warmth': 3});
      final empty = _limited('bottom');
      for (var t = -30; t <= 45; t++) {
        final rules = layeringRules(_w(t));
        expect(fitsWeather(empty, rules), fitsWeather(plain, rules), reason: '$t');
      }
    });
  });

  group('sensibilità', () {
    test('monotonia: più freddo = fasce di calore mai più basse, più caldo = mai più alte', () {
      for (var t = -15; t <= 40; t++) {
        final base = layeringRules(_w(t));
        for (var s = 1; s <= 4; s++) {
          final cold = layeringRules(_w(t), sensitivityC: -s);
          final hot = layeringRules(_w(t), sensitivityC: s);
          expect(cold.warmthMax >= base.warmthMax && cold.warmthMin >= base.warmthMin, isTrue, reason: 't=$t s=-$s');
          expect(hot.warmthMax <= base.warmthMax && hot.warmthMin <= base.warmthMin, isTrue, reason: 't=$t s=+$s');
        }
      }
    });

    test('con sensibilità 0 coverage con baseRules è identico a coverage senza, senza limiti', () {
      final items = [
        for (var w = 1; w <= 5; w++) ...[
          Item.fromJson({...itemJson('t$w', category: 'top'), 'warmth': w}),
          Item.fromJson({...itemJson('b$w', category: 'bottom'), 'warmth': w}),
          Item.fromJson({...itemJson('o$w', category: 'outerwear'), 'warmth': w}),
          Item.fromJson({...itemJson('s$w', category: 'shoes'), 'warmth': w}),
        ],
      ];
      for (var t = -20; t <= 40; t++) {
        final a = coverage(items, _w(t));
        final b = coverage(items, _w(t), baseRules: layeringRules(_w(t), sensitivityC: 0));
        expect([for (final i in a.eligible) i.id], [for (final i in b.eligible) i.id], reason: '$t');
        expect(a.possible, b.possible, reason: '$t');
      }
    });

    test('i limiti del capo e la sensibilità: giacca 8-16 a 20 percepiti esclusa; con -4 (16) entra, con -3 (17) no', () {
      final jacket = _limited('top', min: 8, max: 16);
      expect(fitsWeather(jacket, layeringRules(_w(20))), isFalse);
      expect(fitsWeather(jacket, layeringRules(_w(20), sensitivityC: -4)), isTrue);
      expect(fitsWeather(jacket, layeringRules(_w(20), sensitivityC: -3)), isFalse);
    });

    test('sensibilità estrema non lancia eccezioni ai bordi del meteo e valori enormi si limitano a 4', () {
      for (final t in [-30, 45]) {
        expect(() => layeringRules(_w(t), sensitivityC: -4), returnsNormally);
        expect(() => layeringRules(_w(t), sensitivityC: 4), returnsNormally);
      }
      expect(layeringRules(_w(20), sensitivityC: 1000).toJson(), layeringRules(_w(20), sensitivityC: 4).toJson());
      expect(layeringRules(_w(20), sensitivityC: -1000).toJson(), layeringRules(_w(20), sensitivityC: -4).toJson());
    });

    test('senza meteo, con o senza sensibilità, le regole sono identiche', () {
      expect(layeringRules(null, sensitivityC: -4).toJson(), layeringRules(null).toJson());
    });
  });

  group('schermi stretti e testo grande', () {
    testWidgets('pannello del meteo a mano a 320 px con testo 1,5x: nessun overflow, valori usati', (tester) async {
      final wardrobe = MemoryWardrobe([
        garment('t1', 'top', 'Maglietta', warmth: 2),
        garment('b1', 'bottom', 'Jeans', warmth: 2),
        garment('s1', 'shoes', 'Scarpe', warmth: 2),
        Item.fromJson({
          ...itemJson('j1', category: 'outerwear', name: 'Giacca'),
          'warmth': 3,
          'minTempC': 8,
          'maxTempC': 16,
        }),
      ]);
      await pumpStylist(
        tester,
        wardrobe,
        fakeServices(
          settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
          location: FakeLocation(const LocationResult.ok(45.0, 9.0)),
          weather: FakeWeather(hotWeather),
        ),
      );
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpAndSettle();

      final open = find.text('Imposta il meteo a mano');
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('meteo-min')), '18');
      await tester.enterText(find.byKey(const ValueKey('meteo-max')), '22');
      final use = find.text('Usa per questa proposta');
      await tester.ensureVisible(use);
      await tester.pumpAndSettle();
      await tester.tap(use);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final used = tester.widget<Text>(find.byKey(const ValueKey('meteo-usato'))).data!;
      expect(used, contains('min 18 / max 22 °C'));
      // Giacca 8-16 a 20 gradi percepiti: non proposta.
      expect(find.text('Giacca'), findsNothing);
    });
  });
}
