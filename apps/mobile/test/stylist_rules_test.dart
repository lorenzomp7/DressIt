import 'dart:convert';
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('regole e selezione dei capi corrispondono all’oracolo TypeScript', () {
    final fixture = jsonDecode(File('test/fixtures/stylist_oracle.json').readAsStringSync()) as Map<String, dynamic>;
    expect(fixture['version'], 1);
    final cases = fixture['cases'] as List<dynamic>;
    expect(cases, isNotEmpty);

    for (final rawCase in cases) {
      final testCase = rawCase as Map<String, dynamic>;
      final input = testCase['input'] as Map<String, dynamic>;
      final expected = testCase['expected'] as Map<String, dynamic>;
      final weatherJson = input['weather'];
      final weather = weatherJson == null ? null : WeatherSummary.fromJson(Map<String, dynamic>.from(weatherJson as Map));
      final wardrobe = (input['wardrobe'] as List<dynamic>).map((rawItem) {
        final item = Map<String, dynamic>.from(rawItem as Map);
        return Item.fromJson({
          'id': item['id'],
          'imageUrl': '',
          'name': item['name'],
          'category': item['category'],
          'subcategory': '',
          'colors': const [],
          'pattern': '',
          'material': '',
          'seasons': const [],
          'formality': 'casual',
          'warmth': item['warmth'],
          'tags': const [],
          'description': '',
          'lastWornAt': null,
          'createdAt': '2026-01-01T00:00:00Z',
        });
      }).toList();

      final actual = selectEligible(wardrobe, layeringRules(weather)).toJson();
      expect(actual, expected, reason: 'Scenario: ${testCase['name']}');
    }
  });

  test('con sensibilità 0 e senza limiti i risultati sono quelli dell’oracolo', () {
    final fixture = jsonDecode(File('test/fixtures/stylist_oracle.json').readAsStringSync()) as Map<String, dynamic>;
    for (final rawCase in fixture['cases'] as List<dynamic>) {
      final testCase = rawCase as Map<String, dynamic>;
      final input = testCase['input'] as Map<String, dynamic>;
      final weatherJson = input['weather'];
      final weather = weatherJson == null ? null : WeatherSummary.fromJson(Map<String, dynamic>.from(weatherJson as Map));
      final wardrobe = [
        for (final rawItem in input['wardrobe'] as List<dynamic>)
          Item.fromJson({
            'id': (rawItem as Map)['id'],
            'name': rawItem['name'],
            'category': rawItem['category'],
            'warmth': rawItem['warmth'],
          }),
      ];
      expect(wardrobe.every((i) => i.minTempC == null && i.maxTempC == null), isTrue);
      final actual = selectEligible(wardrobe, layeringRules(weather, sensitivityC: 0)).toJson();
      expect(actual, testCase['expected'], reason: 'Scenario: ${testCase['name']}');
    }
  });

  test('assenza di meteo non filtra alcun capo e usa il capospalla facoltativo', () {
    expect(layeringRules(null).toJson(), {
      'band': null,
      'temperatureC': null,
      'minCapospallaC': null,
      'escursioneC': null,
      'warmthMin': 1,
      'warmthMax': 5,
      'outerwear': 'facoltativo',
      'pioggia': false,
      'neve': false,
      'strati': false,
      'capospallaPerFreddo': false,
      'stratoRimovibile': false,
      'perOccasione': false,
      'occasione': null,
    });
  });
}
