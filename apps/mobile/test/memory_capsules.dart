import 'dart:async';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_capsules_repository.dart';
import 'package:dressit/storage/local_database.dart';

import 'memory_wardrobe.dart';

/// Le capsule in memoria al posto di quelle SQLite, per i test delle schermate. Le regole sono quelle del
/// repository vero (nome, date, capi che esistono); i capi li legge dall'armadio passato.
class MemoryCapsules implements LocalCapsulesRepository {
  MemoryCapsules(this.wardrobe);

  final MemoryWardrobe wardrobe;

  final Map<String, Capsule> stored = {};
  int _counter = 0;

  /// true: ogni operazione lancia un errore (database che non risponde).
  bool failing = false;

  /// Se impostato, listCapsules aspetta che si completi (lettura lenta).
  Completer<void>? listGate;

  @override
  LocalDatabase get database => throw UnimplementedError('MemoryCapsules non ha un database');

  List<String> _checkedItems(List<String> itemIds) {
    final ids = itemIds.toSet().toList();
    for (final id in ids) {
      if (!wardrobe.items.containsKey(id)) throw const CapsuleException('Capo inesistente.');
    }
    return ids;
  }

  @override
  Future<List<Capsule>> listCapsules() async {
    await listGate?.future;
    if (failing) throw StateError('lettura non riuscita');
    final all = stored.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return all;
  }

  @override
  Future<Capsule?> getCapsule(String id) async {
    if (failing) throw StateError('lettura non riuscita');
    return stored[id];
  }

  @override
  Future<Capsule> createCapsule({
    required String name,
    String? startsOn,
    String? endsOn,
    List<String> itemIds = const [],
  }) async {
    if (failing) throw StateError('salvataggio non riuscito');
    final checked = LocalCapsulesRepository.checkedName(name);
    LocalCapsulesRepository.checkDates(startsOn, endsOn);
    final ids = _checkedItems(itemIds);
    _counter++;
    final capsule = Capsule(
        id: 'capsula-$_counter', name: checked, startsOn: startsOn, endsOn: endsOn, itemIds: ids, createdAt: '$_counter');
    stored[capsule.id] = capsule;
    return capsule;
  }

  @override
  Future<bool> updateCapsule(
    String id, {
    String? name,
    ({String? startsOn, String? endsOn})? dates,
    List<String>? itemIds,
  }) async {
    if (failing) throw StateError('salvataggio non riuscito');
    final checked = name == null ? null : LocalCapsulesRepository.checkedName(name);
    if (dates != null) LocalCapsulesRepository.checkDates(dates.startsOn, dates.endsOn);
    final ids = itemIds == null ? null : _checkedItems(itemIds);
    final old = stored[id];
    if (old == null) return false;
    stored[id] = Capsule(
      id: id,
      name: checked ?? old.name,
      startsOn: dates != null ? dates.startsOn : old.startsOn,
      endsOn: dates != null ? dates.endsOn : old.endsOn,
      itemIds: ids ?? old.itemIds,
      createdAt: old.createdAt,
    );
    return true;
  }

  @override
  Future<DeletedCapsule?> removeCapsule(String id) async {
    if (failing) throw StateError('eliminazione non riuscita');
    final old = stored.remove(id);
    if (old == null) return null;
    return DeletedCapsule(
      row: {
        'id': old.id,
        'name': old.name,
        'starts_on': old.startsOn,
        'ends_on': old.endsOn,
        'created_at': old.createdAt,
        'updated_at': old.createdAt,
      },
      itemIds: old.itemIds,
    );
  }

  @override
  Future<bool> restoreCapsule(DeletedCapsule deleted) async {
    if (stored.containsKey(deleted.id)) return false;
    stored[deleted.id] = Capsule(
      id: deleted.id,
      name: deleted.name,
      startsOn: deleted.row['starts_on'] as String?,
      endsOn: deleted.row['ends_on'] as String?,
      itemIds: [
        for (final id in deleted.itemIds)
          if (wardrobe.items.containsKey(id)) id,
      ],
      createdAt: deleted.row['created_at']! as String,
    );
    return true;
  }
}
