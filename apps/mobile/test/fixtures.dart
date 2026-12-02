// Dati di prova comuni ai test.

Map<String, dynamic> itemJson(String id, {String category = 'top', String name = 'Maglia'}) => {
      'id': id,
      'imageUrl': '',
      'name': name,
      'category': category,
      'subcategory': 'maglione',
      'colors': ['blu', 'bianco'],
      'pattern': 'tinta unita',
      'material': 'lana',
      'seasons': ['winter'],
      'formality': 'casual',
      'warmth': 4,
      'tags': ['morbido'],
      'description': 'Un maglione',
      'lastWornAt': null,
      'createdAt': '2026-12-01T10:00:00Z',
    };
