// Dati di prova comuni ai test.

Map<String, dynamic> itemJson(
  String id, {
  String category = 'top',
  String name = 'Maglia',
  List<String> seasons = const ['winter'],
  int warmth = 4,
  String? status,
  int? priceCents,
  String? currency,
  String? purchasedOn,
  int? minTempC,
  int? maxTempC,
}) =>
    {
      'id': id,
      'imageUrl': '',
      'name': name,
      'category': category,
      'subcategory': 'maglione',
      'colors': ['blu', 'bianco'],
      'pattern': 'tinta unita',
      'material': 'lana',
      'seasons': seasons,
      'formality': 'casual',
      'warmth': warmth,
      'tags': ['morbido'],
      'description': 'Un maglione',
      'lastWornAt': null,
      'createdAt': '2026-12-01T10:00:00Z',
      if (status != null) 'status': status,
      if (priceCents != null) 'priceCents': priceCents,
      if (currency != null) 'currency': currency,
      if (purchasedOn != null) 'purchasedOn': purchasedOn,
      if (minTempC != null) 'minTempC': minTempC,
      if (maxTempC != null) 'maxTempC': maxTempC,
    };
