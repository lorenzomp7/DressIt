// Elenco di città italiane dentro l'app, per scegliere a mano il luogo del meteo senza permesso di
// posizione e senza cercare nulla in rete (nessun servizio di geocoding). Le coordinate sono quelle
// del centro della città, a 2 decimali: non sono la posizione dell'utente.
import '../storage/settings_repository.dart';

const italianCities = <WeatherCity>[
  WeatherCity(name: 'Agrigento', lat: 37.31, lon: 13.58),
  WeatherCity(name: 'Alessandria', lat: 44.91, lon: 8.61),
  WeatherCity(name: 'Ancona', lat: 43.62, lon: 13.52),
  WeatherCity(name: 'Aosta', lat: 45.74, lon: 7.32),
  WeatherCity(name: 'Arezzo', lat: 43.46, lon: 11.88),
  WeatherCity(name: 'Ascoli Piceno', lat: 42.85, lon: 13.58),
  WeatherCity(name: 'Asti', lat: 44.90, lon: 8.21),
  WeatherCity(name: 'Avellino', lat: 40.91, lon: 14.79),
  WeatherCity(name: 'Bari', lat: 41.12, lon: 16.87),
  WeatherCity(name: 'Barletta', lat: 41.32, lon: 16.28),
  WeatherCity(name: 'Belluno', lat: 46.14, lon: 12.22),
  WeatherCity(name: 'Benevento', lat: 41.13, lon: 14.78),
  WeatherCity(name: 'Bergamo', lat: 45.70, lon: 9.67),
  WeatherCity(name: 'Biella', lat: 45.57, lon: 8.05),
  WeatherCity(name: 'Bologna', lat: 44.49, lon: 11.34),
  WeatherCity(name: 'Bolzano', lat: 46.50, lon: 11.35),
  WeatherCity(name: 'Brescia', lat: 45.54, lon: 10.22),
  WeatherCity(name: 'Brindisi', lat: 40.63, lon: 17.94),
  WeatherCity(name: 'Cagliari', lat: 39.22, lon: 9.12),
  WeatherCity(name: 'Caltanissetta', lat: 37.49, lon: 14.06),
  WeatherCity(name: 'Campobasso', lat: 41.56, lon: 14.66),
  WeatherCity(name: 'Caserta', lat: 41.07, lon: 14.33),
  WeatherCity(name: 'Catania', lat: 37.50, lon: 15.09),
  WeatherCity(name: 'Catanzaro', lat: 38.91, lon: 16.59),
  WeatherCity(name: 'Cesena', lat: 44.14, lon: 12.24),
  WeatherCity(name: 'Chieti', lat: 42.35, lon: 14.17),
  WeatherCity(name: 'Como', lat: 45.81, lon: 9.09),
  WeatherCity(name: 'Cosenza', lat: 39.30, lon: 16.25),
  WeatherCity(name: 'Cremona', lat: 45.13, lon: 10.02),
  WeatherCity(name: 'Crotone', lat: 39.08, lon: 17.13),
  WeatherCity(name: 'Cuneo', lat: 44.38, lon: 7.54),
  WeatherCity(name: 'Enna', lat: 37.57, lon: 14.28),
  WeatherCity(name: 'Ferrara', lat: 44.84, lon: 11.62),
  WeatherCity(name: 'Firenze', lat: 43.77, lon: 11.26),
  WeatherCity(name: 'Foggia', lat: 41.46, lon: 15.54),
  WeatherCity(name: 'Forlì', lat: 44.22, lon: 12.04),
  WeatherCity(name: 'Frosinone', lat: 41.64, lon: 13.34),
  WeatherCity(name: 'Genova', lat: 44.41, lon: 8.93),
  WeatherCity(name: 'Gorizia', lat: 45.94, lon: 13.62),
  WeatherCity(name: 'Grosseto', lat: 42.76, lon: 11.11),
  WeatherCity(name: 'Imperia', lat: 43.89, lon: 8.03),
  WeatherCity(name: 'Isernia', lat: 41.59, lon: 14.23),
  WeatherCity(name: 'L\'Aquila', lat: 42.35, lon: 13.40),
  WeatherCity(name: 'La Spezia', lat: 44.10, lon: 9.82),
  WeatherCity(name: 'Latina', lat: 41.47, lon: 12.90),
  WeatherCity(name: 'Lecce', lat: 40.35, lon: 18.17),
  WeatherCity(name: 'Lecco', lat: 45.86, lon: 9.40),
  WeatherCity(name: 'Livorno', lat: 43.55, lon: 10.31),
  WeatherCity(name: 'Lodi', lat: 45.31, lon: 9.50),
  WeatherCity(name: 'Lucca', lat: 43.84, lon: 10.50),
  WeatherCity(name: 'Macerata', lat: 43.30, lon: 13.45),
  WeatherCity(name: 'Mantova', lat: 45.16, lon: 10.79),
  WeatherCity(name: 'Massa', lat: 44.04, lon: 10.14),
  WeatherCity(name: 'Matera', lat: 40.67, lon: 16.60),
  WeatherCity(name: 'Messina', lat: 38.19, lon: 15.55),
  WeatherCity(name: 'Milano', lat: 45.46, lon: 9.19),
  WeatherCity(name: 'Modena', lat: 44.65, lon: 10.93),
  WeatherCity(name: 'Monza', lat: 45.58, lon: 9.27),
  WeatherCity(name: 'Napoli', lat: 40.85, lon: 14.27),
  WeatherCity(name: 'Novara', lat: 45.45, lon: 8.62),
  WeatherCity(name: 'Nuoro', lat: 40.32, lon: 9.33),
  WeatherCity(name: 'Olbia', lat: 40.92, lon: 9.50),
  WeatherCity(name: 'Oristano', lat: 39.90, lon: 8.59),
  WeatherCity(name: 'Padova', lat: 45.41, lon: 11.88),
  WeatherCity(name: 'Palermo', lat: 38.12, lon: 13.36),
  WeatherCity(name: 'Parma', lat: 44.80, lon: 10.33),
  WeatherCity(name: 'Pavia', lat: 45.19, lon: 9.16),
  WeatherCity(name: 'Perugia', lat: 43.11, lon: 12.39),
  WeatherCity(name: 'Pesaro', lat: 43.91, lon: 12.91),
  WeatherCity(name: 'Pescara', lat: 42.46, lon: 14.21),
  WeatherCity(name: 'Piacenza', lat: 45.05, lon: 9.69),
  WeatherCity(name: 'Pisa', lat: 43.72, lon: 10.40),
  WeatherCity(name: 'Pistoia', lat: 43.93, lon: 10.92),
  WeatherCity(name: 'Pordenone', lat: 45.96, lon: 12.66),
  WeatherCity(name: 'Potenza', lat: 40.64, lon: 15.80),
  WeatherCity(name: 'Prato', lat: 43.88, lon: 11.10),
  WeatherCity(name: 'Ragusa', lat: 36.93, lon: 14.73),
  WeatherCity(name: 'Ravenna', lat: 44.42, lon: 12.20),
  WeatherCity(name: 'Reggio Calabria', lat: 38.11, lon: 15.65),
  WeatherCity(name: 'Reggio Emilia', lat: 44.70, lon: 10.63),
  WeatherCity(name: 'Rieti', lat: 42.40, lon: 12.86),
  WeatherCity(name: 'Rimini', lat: 44.06, lon: 12.57),
  WeatherCity(name: 'Roma', lat: 41.90, lon: 12.50),
  WeatherCity(name: 'Rovigo', lat: 45.07, lon: 11.79),
  WeatherCity(name: 'Salerno', lat: 40.68, lon: 14.77),
  WeatherCity(name: 'Sassari', lat: 40.73, lon: 8.56),
  WeatherCity(name: 'Savona', lat: 44.31, lon: 8.48),
  WeatherCity(name: 'Siena', lat: 43.32, lon: 11.33),
  WeatherCity(name: 'Siracusa', lat: 37.08, lon: 15.29),
  WeatherCity(name: 'Sondrio', lat: 46.17, lon: 9.87),
  WeatherCity(name: 'Taranto', lat: 40.47, lon: 17.24),
  WeatherCity(name: 'Teramo', lat: 42.66, lon: 13.70),
  WeatherCity(name: 'Terni', lat: 42.56, lon: 12.64),
  WeatherCity(name: 'Torino', lat: 45.07, lon: 7.69),
  WeatherCity(name: 'Trapani', lat: 38.02, lon: 12.51),
  WeatherCity(name: 'Trento', lat: 46.07, lon: 11.12),
  WeatherCity(name: 'Treviso', lat: 45.67, lon: 12.24),
  WeatherCity(name: 'Trieste', lat: 45.65, lon: 13.78),
  WeatherCity(name: 'Udine', lat: 46.06, lon: 13.24),
  WeatherCity(name: 'Varese', lat: 45.82, lon: 8.83),
  WeatherCity(name: 'Venezia', lat: 45.44, lon: 12.32),
  WeatherCity(name: 'Verbania', lat: 45.92, lon: 8.55),
  WeatherCity(name: 'Vercelli', lat: 45.32, lon: 8.42),
  WeatherCity(name: 'Verona', lat: 45.44, lon: 10.99),
  WeatherCity(name: 'Vibo Valentia', lat: 38.68, lon: 16.10),
  WeatherCity(name: 'Vicenza', lat: 45.55, lon: 11.55),
  WeatherCity(name: 'Viterbo', lat: 42.42, lon: 12.11),
];

String _normalize(String text) => text
    .toLowerCase()
    .replaceAll(RegExp('[àáâä]'), 'a')
    .replaceAll(RegExp('[èéêë]'), 'e')
    .replaceAll(RegExp('[ìíîï]'), 'i')
    .replaceAll(RegExp('[òóôö]'), 'o')
    .replaceAll(RegExp('[ùúûü]'), 'u')
    .replaceAll(RegExp('[’\']'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Le città dell'elenco che corrispondono a [query] (senza maiuscole, accenti e apostrofi): prima quelle
/// che cominciano così, poi quelle che lo contengono. Query vuota: tutte, in ordine alfabetico.
List<WeatherCity> searchCities(String query) {
  final q = _normalize(query);
  if (q.isEmpty) return italianCities;
  final starts = <WeatherCity>[];
  final contains = <WeatherCity>[];
  for (final city in italianCities) {
    final name = _normalize(city.name);
    if (name.startsWith(q)) {
      starts.add(city);
    } else if (name.contains(q)) {
      contains.add(city);
    }
  }
  return [...starts, ...contains];
}
