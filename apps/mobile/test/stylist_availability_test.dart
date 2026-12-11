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

  test('availableForStylist esclude i capi «Non propormelo per ora», anche se disponibili, e tiene l\'ordine', () {
    final items = [
      Item.fromJson(itemJson('a')),
      Item.fromJson({...itemJson('b'), 'pausedForStylist': true}),
      withStatus('c', itemStatusDisponibile),
      Item.fromJson({...itemJson('d'), 'pausedForStylist': true, 'status': 'lavanderia'}),
      Item.fromJson(itemJson('e')),
    ];
    expect(availableForStylist(items).map((i) => i.id), ['a', 'c', 'e']);
  });

  test('availableForStylist senza capi in pausa dà lo stesso elenco di prima', () {
    final items = [withStatus('a', itemStatusDisponibile), withStatus('b', itemStatusLavanderia), Item.fromJson(itemJson('c'))];
    expect(items.every((i) => !i.pausedForStylist), isTrue);
    expect(availableForStylist(items).map((i) => i.id), ['a', 'c']);
  });

  test('availableForStylist: elenco vuoto o senza disponibili dà un elenco vuoto; non modifica l\'originale', () {
    expect(availableForStylist(const []), isEmpty);
    final items = [withStatus('a', itemStatusPrestato), withStatus('b', itemStatusArchiviato)];
    expect(availableForStylist(items), isEmpty);
    expect(items, hasLength(2));
  });
}
