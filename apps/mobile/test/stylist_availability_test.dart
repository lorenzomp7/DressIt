import 'package:dressit/models.dart';
import 'package:dressit/stylist/availability.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item withStatus(String id, String status) => Item.fromJson({...itemJson(id), 'status': status});

void main() {
  test('availableForStylist tiene solo i disponibili, nello stesso ordine', () {
    final items = [
      withStatus('a', itemStatusDisponibile),
      withStatus('b', itemStatusLavanderia),
      withStatus('c', itemStatusPrestato),
      withStatus('d', itemStatusArchiviato),
      Item.fromJson(itemJson('e')),
      withStatus('f', itemStatusDisponibile),
    ];
    expect(availableForStylist(items).map((i) => i.id), ['a', 'e', 'f']);
  });

  test('availableForStylist: elenco vuoto o senza disponibili dà un elenco vuoto; non modifica l\'originale', () {
    expect(availableForStylist(const []), isEmpty);
    final items = [withStatus('a', itemStatusPrestato), withStatus('b', itemStatusArchiviato)];
    expect(availableForStylist(items), isEmpty);
    expect(items, hasLength(2));
  });
}
