import '../wear_day.dart';
import '../wishlist.dart';
import 'local_database.dart';

/// Una categoria sconosciuta: niente è stato scritto.
class WishlistException implements Exception {
  const WishlistException(this.message);
  final String message;

  @override
  String toString() => 'WishlistException: $message';
}

/// La lista dei desideri sul telefono (tabella `wishlist`): le categorie di capo che lo stylist ha detto
/// mancare, con quante volte e in che giorni. Le query rispettano i limiti della SQLite di Android 8
/// descritti in [LocalDatabase.instance]: niente UPSERT né RETURNING.
class LocalWishlistRepository {
  /// [now] si sostituisce solo nei test.
  LocalWishlistRepository(this.database, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final LocalDatabase database;
  final DateTime Function() _now;

  /// Conta un suggerimento per ognuna delle [categories] (ripetizioni nella stessa chiamata contano una
  /// volta): se la categoria c'è già aumenta il conteggio e aggiorna l'ultimo giorno, altrimenti la crea con 1.
  /// Lancia [WishlistException], senza scrivere niente, se una categoria non esiste.
  Future<void> recordMissing(List<String> categories) async {
    for (final category in categories) {
      if (!isWishlistCategory(category)) throw WishlistException('Categoria sconosciuta: $category.');
    }
    final distinct = categories.toSet();
    if (distinct.isEmpty) return;
    final day = localDay(_now());
    final db = await database.instance;
    await db.transaction((txn) async {
      for (final category in distinct) {
        final changed = await txn.rawUpdate(
          'UPDATE wishlist SET times_suggested = times_suggested + 1, last_suggested_on = ? WHERE category = ?',
          [day, category],
        );
        if (changed == 0) {
          await txn.insert('wishlist', {
            'category': category,
            'times_suggested': 1,
            'first_suggested_on': day,
            'last_suggested_on': day,
          });
        }
      }
    });
  }

  /// Le voci: dalla più suggerita, a parità dall'ultima volta più recente, poi per categoria.
  Future<List<WishlistEntry>> list() async {
    final db = await database.instance;
    final rows = await db.query('wishlist', orderBy: 'times_suggested DESC, last_suggested_on DESC, category');
    return [
      for (final row in rows)
        WishlistEntry(
          category: row['category']! as String,
          timesSuggested: row['times_suggested']! as int,
          firstSuggestedOn: row['first_suggested_on']! as String,
          lastSuggestedOn: row['last_suggested_on']! as String,
        ),
    ];
  }

  /// Toglie la voce della [category]. true se c'era, false se no.
  Future<bool> remove(String category) async {
    final db = await database.instance;
    final deleted = await db.delete('wishlist', where: 'category = ?', whereArgs: [category]);
    return deleted > 0;
  }
}
