// Testi della lista dei desideri: titolo, esempi e riga del conteggio.
import 'package:dressit/models.dart';
import 'package:dressit/wishlist.dart';
import 'package:flutter_test/flutter_test.dart';

WishlistEntry entry({int times = 1, String last = '2026-12-10'}) => WishlistEntry(
      category: 'top',
      timesSuggested: times,
      firstSuggestedOn: '2026-12-01',
      lastSuggestedOn: last,
    );

void main() {
  final now = DateTime(2026, 12, 10, 9);

  test('ogni categoria ha un titolo sensato', () {
    expect(wishlistTitle('dress'), 'Un abito');
    expect(wishlistTitle('outerwear'), 'Un capospalla');
    expect(wishlistTitle('accessory'), 'Un accessorio');
    expect(wishlistTitle('bag'), 'Una borsa');
    for (final category in categoryLabels.keys) {
      expect(wishlistTitle(category), isNot(startsWith('Un capo ')), reason: category);
    }
    expect(wishlistTitle('cappelli'), 'Un capo cappelli');
  });

  test('il titolo di sopra e sotto', () {
    expect(wishlistTitle('top'), 'Qualcosa da mettere sopra');
    expect(wishlistTitle('bottom'), 'Qualcosa da mettere sotto');
    expect(wishlistTitle('shoes'), 'Un paio di scarpe');
  });

  test('ogni categoria ha degli esempi, e «Sopra» quelli dello stylist', () {
    for (final category in categoryLabels.keys) {
      expect(wishlistHint(category), isNotEmpty, reason: category);
    }
    expect(wishlistHint('top'), 'magliette, camicie o maglie');
    expect(wishlistHint('bottom'), 'pantaloni, gonne o shorts');
  });

  test('la riga del conteggio: singolare, plurale, oggi, ieri e data', () {
    expect(wishlistLine(entry(), now), 'Suggerito 1 volta · ultima volta oggi');
    expect(wishlistLine(entry(times: 3, last: '2026-12-09'), now), 'Suggerito 3 volte · ultima volta ieri');
    expect(wishlistLine(entry(times: 2, last: '2026-11-30'), now), 'Suggerito 2 volte · ultima volta 30/11/2026');
  });

  test('se l\'ultimo giorno non è leggibile resta solo il conteggio', () {
    expect(wishlistLine(entry(times: 2, last: 'boh'), now), 'Suggerito 2 volte');
  });

  test('le categorie valide sono quelle dei capi', () {
    expect(isWishlistCategory('bag'), isTrue);
    expect(isWishlistCategory('cappelli'), isFalse);
  });
}
