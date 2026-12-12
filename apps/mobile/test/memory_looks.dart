import 'dart:async';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_looks_repository.dart';

import 'memory_wardrobe.dart';

/// I look in memoria al posto di quelli SQLite, per i test delle schermate. Le regole sono quelle del
/// repository vero (titolo, capi ripetuti, capi inesistenti); i nomi dei capi li legge dall'armadio
/// passato: un capo tolto dall'armadio resta nel look con il nome salvato e `itemId` null.
class MemoryLooks implements LocalLooksRepository {
  MemoryLooks(this.wardrobe);

  final MemoryWardrobe wardrobe;

  final Map<String, _Stored> _looks = {};
  int _counter = 0;

  /// true: ogni operazione lancia un errore (database che non risponde).
  bool failing = false;

  /// Se impostati, listLooks / getLook aspettano che si completino (lettura lenta).
  Completer<void>? listGate;
  Completer<void>? getGate;

  @override
  LocalDatabase get database => throw UnimplementedError('MemoryLooks non ha un database');

  List<LookItem> _itemsOf(_Stored stored) => [
        for (final (id, name) in stored.items)
          wardrobe.items.containsKey(id)
              ? LookItem(itemId: id, name: wardrobe.items[id]!.name)
              : LookItem(itemId: null, name: name),
      ];

  Look _look(_Stored s) => Look(
        id: s.id,
        title: s.title,
        source: s.source,
        favourite: s.favourite,
        createdAt: s.createdAt,
        updatedAt: s.updatedAt,
        items: _itemsOf(s),
      );

  List<(String, String)> _checked(List<String> itemIds) {
    if (itemIds.toSet().length != itemIds.length) throw const LookException('Capo ripetuto.');
    return [
      for (final id in itemIds)
        (id, wardrobe.items[id]?.name ?? (throw const LookException('Capo inesistente.'))),
    ];
  }

  @override
  Future<List<Look>> listLooks() async {
    await listGate?.future;
    if (failing) throw StateError('lettura non riuscita');
    final all = _looks.values.toList()
      ..sort((a, b) {
        if (a.favourite != b.favourite) return a.favourite ? -1 : 1;
        return b.createdAt.compareTo(a.createdAt);
      });
    return [for (final s in all) _look(s)];
  }

  @override
  Future<Look?> getLook(String id) async {
    await getGate?.future;
    if (failing) throw StateError('lettura non riuscita');
    final s = _looks[id];
    return s == null ? null : _look(s);
  }

  @override
  Future<Look> createLook({
    required String title,
    List<String> itemIds = const [],
    String source = lookSourceManual,
    bool favourite = false,
  }) async {
    if (failing) throw StateError('salvataggio non riuscito');
    final checkedTitle = LocalLooksRepository.checkedTitle(title);
    final items = _checked(itemIds);
    _counter++;
    final stamp = '2026-12-10T10:00:${_counter.toString().padLeft(2, '0')}Z';
    final stored = _Stored('look-$_counter', checkedTitle, source, favourite, stamp, stamp, items);
    _looks[stored.id] = stored;
    return _look(stored);
  }

  @override
  Future<bool> updateLook(String id, {String? title, bool? favourite, List<String>? itemIds}) async {
    if (failing) throw StateError('salvataggio non riuscito');
    final checkedTitle = title == null ? null : LocalLooksRepository.checkedTitle(title);
    final items = itemIds == null ? null : _checked(itemIds);
    final s = _looks[id];
    if (s == null) return false;
    if (checkedTitle != null) s.title = checkedTitle;
    if (favourite != null) s.favourite = favourite;
    if (items != null) s.items = items;
    return true;
  }

  @override
  Future<bool> deleteLook(String id) async {
    if (failing) throw StateError('eliminazione non riuscita');
    return _looks.remove(id) != null;
  }

  /// true: restoreLook lancia un errore (ripristino non riuscito).
  bool failRestore = false;

  @override
  Future<DeletedLook?> removeLook(String id) async {
    if (failing) throw StateError('eliminazione non riuscita');
    final s = _looks.remove(id);
    if (s == null) return null;
    return DeletedLook(
      row: {
        'id': s.id,
        'title': s.title,
        'source': s.source,
        'favourite': s.favourite ? 1 : 0,
        'created_at': s.createdAt,
        'updated_at': s.updatedAt,
      },
      items: [
        for (var i = 0; i < s.items.length; i++)
          {'look_id': s.id, 'position': i, 'item_id': s.items[i].$1, 'item_name': s.items[i].$2},
      ],
    );
  }

  @override
  Future<bool> restoreLook(DeletedLook deleted) async {
    if (failRestore) throw StateError('ripristino non riuscito');
    final id = deleted.id;
    if (_looks.containsKey(id)) return false;
    _looks[id] = _Stored(
      id,
      deleted.title,
      deleted.row['source']! as String,
      deleted.row['favourite'] == 1,
      deleted.row['created_at']! as String,
      deleted.row['updated_at']! as String,
      [for (final item in deleted.items) (item['item_id']! as String, item['item_name']! as String)],
    );
    return true;
  }

  /// I look salvati, per i controlli dei test (nell'ordine di creazione).
  List<Look> get all => [for (final s in _looks.values) _look(s)];
}

class _Stored {
  _Stored(this.id, this.title, this.source, this.favourite, this.createdAt, this.updatedAt, this.items);
  final String id;
  String title;
  final String source;
  bool favourite;
  final String createdAt;
  final String updatedAt;
  List<(String, String)> items;
}
