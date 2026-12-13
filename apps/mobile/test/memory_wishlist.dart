import 'dart:async';

import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wishlist_repository.dart';
import 'package:dressit/wear_day.dart';
import 'package:dressit/wishlist.dart';

/// La lista dei desideri in memoria al posto di quella SQLite, per i test delle schermate. Le regole sono
/// quelle del repository vero (categorie note, duplicati nella stessa chiamata contano una volta, ordine).
class MemoryWishlist implements LocalWishlistRepository {
  MemoryWishlist({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Map<String, WishlistEntry> _entries = {};

  /// true: list lancia un errore (lettura non riuscita).
  bool failReading = false;

  /// true: recordMissing e remove lanciano un errore (scrittura non riuscita).
  bool failWriting = false;

  /// Quante volte è stato chiamato recordMissing, anche se fallito.
  int recordCalls = 0;

  /// Se impostato, list aspetta che si completi (lettura lenta).
  Completer<void>? gate;

  @override
  LocalDatabase get database => throw UnimplementedError('MemoryWishlist non ha un database');

  /// Le voci per i controlli dei test, nell'ordine dell'elenco.
  List<WishlistEntry> get all => _sorted();

  /// Aggiunge una voce già pronta, per preparare un test.
  void seed(String category, {int times = 1, String first = '2026-12-01', String last = '2026-12-10'}) {
    _entries[category] = WishlistEntry(
      category: category,
      timesSuggested: times,
      firstSuggestedOn: first,
      lastSuggestedOn: last,
    );
  }

  List<WishlistEntry> _sorted() {
    final list = _entries.values.toList();
    list.sort((a, b) {
      final byTimes = b.timesSuggested.compareTo(a.timesSuggested);
      if (byTimes != 0) return byTimes;
      final byLast = b.lastSuggestedOn.compareTo(a.lastSuggestedOn);
      return byLast != 0 ? byLast : a.category.compareTo(b.category);
    });
    return list;
  }

  @override
  Future<void> recordMissing(List<String> categories) async {
    recordCalls++;
    if (failWriting) throw StateError('lista dei desideri non scrivibile');
    for (final category in categories) {
      if (!isWishlistCategory(category)) throw WishlistException('Categoria sconosciuta: $category.');
    }
    final day = localDay(_now());
    for (final category in categories.toSet()) {
      final existing = _entries[category];
      _entries[category] = existing == null
          ? WishlistEntry(category: category, timesSuggested: 1, firstSuggestedOn: day, lastSuggestedOn: day)
          : WishlistEntry(
              category: category,
              timesSuggested: existing.timesSuggested + 1,
              firstSuggestedOn: existing.firstSuggestedOn,
              lastSuggestedOn: day,
            );
    }
  }

  @override
  Future<List<WishlistEntry>> list() async {
    await gate?.future;
    if (failReading) throw StateError('lista dei desideri non leggibile');
    return _sorted();
  }

  @override
  Future<bool> remove(String category) async {
    if (failWriting) throw StateError('lista dei desideri non scrivibile');
    return _entries.remove(category) != null;
  }
}
