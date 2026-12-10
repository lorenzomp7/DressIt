import 'package:dressit/weather/cities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('le città sono uniche, in ordine alfabetico e con coordinate italiane a 2 decimali', () {
    final names = [for (final c in italianCities) c.name];
    expect(names.toSet().length, names.length, reason: 'nomi doppi');
    expect(names, containsAll(['Roma', 'Milano', 'Napoli', 'Torino', 'Palermo', 'Cagliari', 'Bolzano', 'Trieste']));
    for (final c in italianCities) {
      expect(c.lat, inInclusiveRange(35.4, 47.2), reason: c.name);
      expect(c.lon, inInclusiveRange(6.5, 18.6), reason: c.name);
      expect(((c.lat * 100).roundToDouble() / 100), c.lat, reason: c.name);
      expect(((c.lon * 100).roundToDouble() / 100), c.lon, reason: c.name);
    }
    final sorted = [...names]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    expect(names, sorted);
  });

  test('la ricerca ignora maiuscole, accenti e apostrofi: prima chi comincia così, poi chi lo contiene', () {
    expect(searchCities('rom').map((c) => c.name).first, 'Roma');
    expect(searchCities('FORLI').map((c) => c.name), ['Forlì']);
    expect(searchCities('forlì').map((c) => c.name), ['Forlì']);
    expect(searchCities('l aquila').map((c) => c.name), isEmpty);
    expect(searchCities("l'aquila").map((c) => c.name), ['L\'Aquila']);
    expect(searchCities('laquila').map((c) => c.name), ['L\'Aquila']);
    final ra = searchCities('ra').map((c) => c.name).toList();
    expect(ra.first.toLowerCase().startsWith('ra'), isTrue);
    expect(ra, contains('Trapani'), reason: 'contiene «ra» in mezzo');
    expect(ra.indexOf('Ragusa'), lessThan(ra.indexOf('Trapani')));
    expect(searchCities('zzzz'), isEmpty);
    expect(searchCities('  '), italianCities);
  });
}
