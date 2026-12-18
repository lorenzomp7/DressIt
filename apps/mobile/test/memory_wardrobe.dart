import 'dart:async';

import 'package:dressit/ai/edited_fields.dart';
import 'package:dressit/ai/garment_labeler.dart';
import 'package:dressit/models.dart';
import 'package:dressit/storage/wardrobe_repository.dart';
import 'package:dressit/wear_weather.dart';

/// Un armadio in memoria al posto di quello SQLite: i test delle schermate non toccano il database.
/// Registra le chiamate e può fallire o rallentare il salvataggio.
class MemoryWardrobe implements WardrobeRepository {
  MemoryWardrobe([Iterable<Item> items = const []]) {
    for (final item in items) {
      this.items[item.id] = item;
    }
  }

  /// I capi salvati, per id.
  final Map<String, Item> items = {};

  /// Le foto (imagePath) con cui è stato chiamato saveItem, nell'ordine.
  final List<String?> savedImagePaths = [];

  /// Gli id passati a deleteItem o removeItem.
  final List<String> deleted = [];

  /// Quante volte è stato chiamato saveItem, anche se fallito.
  int saveCalls = 0;

  /// true: saveItem lancia un errore (database che fallisce).
  bool failSave = false;

  /// true: listItems lancia un errore.
  bool failList = false;

  /// Quante volte è stato chiamato listItems.
  int listCalls = 0;

  /// Se impostati, listItems / getItem aspettano che si completino (lettura lenta).
  Completer<void>? listGate;
  Completer<void>? getGate;

  /// Se impostato, saveItem aspetta che si completi (salvataggio lento).
  Completer<void>? saveGate;

  @override
  Future<List<Item>> listItems() async {
    listCalls++;
    await listGate?.future;
    if (failList) throw StateError('lettura non riuscita');
    return items.values.toList().reversed.map(_withWear).toList();
  }

  /// Come il database: se lo storico ha giorni per il capo, ultimo giorno e conteggio vengono da lì;
  /// altrimenti il capo resta com'è (i test dello stylist impostano lastWornAt a mano).
  Item _withWear(Item item) {
    final days = wear[item.id];
    if (days == null || days.isEmpty) return item;
    return Item(
      id: item.id,
      imageUrl: item.imageUrl,
      name: item.name,
      category: item.category,
      subcategory: item.subcategory,
      colors: item.colors,
      pattern: item.pattern,
      material: item.material,
      seasons: item.seasons,
      formality: item.formality,
      warmth: item.warmth,
      tags: item.tags,
      description: item.description,
      lastWornAt: (days.toList()..sort()).last,
      createdAt: item.createdAt,
      dominantColor: item.dominantColor,
      status: item.status,
      wearCount: days.length,
      priceCents: item.priceCents,
      currency: item.currency,
      purchasedOn: item.purchasedOn,
      pausedForStylist: item.pausedForStylist,
      minTempC: item.minTempC,
      maxTempC: item.maxTempC,
      love: item.love,
      storedUntil: item.storedUntil,
      brand: item.brand,
      size: item.size,
      notes: item.notes,
      care: item.care,
    );
  }

  @override
  Future<Item?> getItem(String id) async {
    await getGate?.future;
    final item = items[id];
    return item == null ? null : _withWear(item);
  }

  @override
  Future<void> saveItem(Item item, {String? imagePath, GarmentSuggestion? suggestion}) async {
    saveCalls++;
    final gate = saveGate;
    if (gate != null) await gate.future;
    if (failSave) throw StateError('salvataggio non riuscito');
    savedImagePaths.add(imagePath);
    // Come il database: la proposta dell'AI si scrive solo alla creazione; i campi corretti si ricalcolano sempre.
    final isNew = !items.containsKey(item.id);
    if (isNew && suggestion != null) aiAttributes[item.id] = suggestion.toAiAttributes();
    suggestions.add(suggestion);
    final ai = aiAttributes[item.id];
    if (ai != null) editedFields[item.id] = editedFieldsFor(ai, item);
    items[item.id] = item.copyWith(imageUrl: imagePath ?? item.imageUrl);
  }

  /// La proposta dell'AI salvata per capo (come la colonna ai_attributes) e i campi corretti (edited_fields).
  final Map<String, Map<String, Object?>> aiAttributes = {};
  final Map<String, List<String>> editedFields = {};

  /// La proposta passata a ogni saveItem riuscito, nell'ordine (null se non c'era).
  final List<GarmentSuggestion?> suggestions = [];

  @override
  Future<List<AiFieldCorrection>> aiCorrections() async {
    const fields = ['category', 'subcategory', 'colour'];
    final result = <AiFieldCorrection>[];
    for (final f in fields) {
      var proposed = 0, corrected = 0;
      for (final entry in aiAttributes.entries) {
        if (!items.containsKey(entry.key) || entry.value[f] is! String) continue;
        proposed++;
        if ((editedFields[entry.key] ?? const []).contains(f)) corrected++;
      }
      if (proposed > 0) result.add(AiFieldCorrection(field: f, proposed: proposed, corrected: corrected));
    }
    return result;
  }

  @override
  Future<bool> deleteItem(String id) async {
    deleted.add(id);
    return items.remove(id) != null;
  }

  /// I capi tolti con removeItem e non ancora ripristinati né confermati: id -> capo e suoi giorni.
  final Map<String, (Item, Set<String>)> _trash = {};

  /// Gli id passati a restoreItem (anche se fallito) e a purgeDeleted.
  final List<String> restored = [];
  final List<String> purged = [];

  /// true: removeItem lancia un errore (database che fallisce).
  bool failRemove = false;

  /// true: restoreItem lancia un errore (ripristino non riuscito).
  bool failRestore = false;

  @override
  Future<DeletedItem?> removeItem(String id) async {
    if (failRemove) throw StateError('eliminazione non riuscita');
    final item = items.remove(id);
    if (item == null) return null;
    deleted.add(id);
    _trash[id] = (item, wear.remove(id) ?? <String>{});
    return DeletedItem(row: {'id': id, 'name': item.name}, wearDays: [...?_trash[id]?.$2]);
  }

  @override
  Future<bool> restoreItem(DeletedItem deleted) async {
    restored.add(deleted.id);
    if (failRestore) throw StateError('ripristino non riuscito');
    final entry = _trash[deleted.id];
    if (entry == null || items.containsKey(deleted.id)) return false;
    _trash.remove(deleted.id);
    items[deleted.id] = entry.$1;
    if (entry.$2.isNotEmpty) wear[deleted.id] = entry.$2;
    return true;
  }

  @override
  Future<void> purgeDeleted(DeletedItem deleted) async {
    purged.add(deleted.id);
    _trash.remove(deleted.id);
  }

  @override
  Future<void> emptyPhotoTrash() async {}

  /// I giorni indossati: id del capo -> giorni YYYY-MM-DD.
  final Map<String, Set<String>> wear = {};

  /// true: markWorn, unmarkWorn, wornOn e setWornOn lanciano un errore.
  bool failWear = false;

  /// Gli argomenti di ogni chiamata a setWornOn: (giorno, add, remove).
  final List<(String, Set<String>, Set<String>)> setWornOnCalls = [];

  @override
  Future<bool> markWorn(String itemId, String day) async {
    if (failWear) throw StateError('storico non scrivibile');
    if (!items.containsKey(itemId)) return false;
    return wear.putIfAbsent(itemId, () => {}).add(day);
  }

  @override
  Future<bool> unmarkWorn(String itemId, String day) async {
    if (failWear) throw StateError('storico non scrivibile');
    return wear[itemId]?.remove(day) ?? false;
  }

  @override
  Future<List<String>> wearDays(String itemId) async => (wear[itemId]?.toList() ?? <String>[])..sort((a, b) => b.compareTo(a));

  @override
  Future<Set<String>> wornOn(String day) async {
    if (failWear) throw StateError('storico non leggibile');
    return {
      for (final entry in wear.entries)
        if (entry.value.contains(day)) entry.key,
    };
  }

  /// Il meteo salvato per giorno (come la tabella wear_weather): giorno -> meteo.
  final Map<String, WearWeather> dayWeather = {};

  /// Il meteo passato a ogni chiamata a setWornOn, nello stesso ordine di [setWornOnCalls] (null se non c'era).
  final List<WearWeather?> setWornOnWeather = [];

  /// true: wearWeatherFor e weatherDays lanciano un errore.
  bool failWeatherRead = false;

  @override
  Future<({int added, int removed})> setWornOn(String day,
      {required Set<String> add, required Set<String> remove, WearWeather? weather}) async {
    setWornOnCalls.add((day, {...add}, {...remove}));
    setWornOnWeather.add(weather);
    if (failWear) throw StateError('storico non scrivibile');
    var added = 0;
    var removed = 0;
    for (final id in add) {
      if (items.containsKey(id) && wear.putIfAbsent(id, () => {}).add(day)) added++;
    }
    for (final id in remove) {
      if (wear[id]?.remove(day) ?? false) removed++;
    }
    if (weather != null && added > 0) dayWeather.putIfAbsent(day, () => weather);
    if (removed > 0 && !wear.values.any((days) => days.contains(day))) dayWeather.remove(day);
    return (added: added, removed: removed);
  }

  @override
  Future<List<({String day, WearWeather? weather})>> wearWeatherFor(String itemId) async {
    if (failWeatherRead) throw StateError('meteo non leggibile');
    final days = (wear[itemId]?.toList() ?? <String>[])..sort((a, b) => b.compareTo(a));
    return [for (final day in days) (day: day, weather: dayWeather[day])];
  }

  @override
  Future<List<WornWeatherDay>> weatherDays() async {
    if (failWeatherRead) throw StateError('meteo non leggibile');
    final days = dayWeather.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final day in days)
        WornWeatherDay(
          day: day,
          weather: dayWeather[day]!,
          itemIds: [
            for (final entry in wear.entries)
              if (entry.value.contains(day)) entry.key,
          ],
        ),
    ];
  }

  @override
  Future<void> purgeOrphanWearWeather() async {}

  /// Le coppie da non abbinare salvate (in memoria), nell'ordine di salvataggio.
  final List<MismatchRule> mismatchRules = [];

  @override
  Future<({MismatchRule rule, bool created})?> saveItemMismatch(String itemA, String itemB) async {
    if (itemA == itemB) throw ArgumentError.value(itemB, 'itemB', 'una coppia ha due capi diversi');
    final a = items[itemA];
    final b = items[itemB];
    if (a == null || b == null) return null;
    final ids = [itemA, itemB]..sort();
    for (final rule in mismatchRules) {
      if (rule.kind == 'capo' && rule.items.first.id == ids.first && rule.items.last.id == ids.last) {
        return (rule: rule, created: false);
      }
    }
    RuleItem side(Item i) => RuleItem(id: i.id, name: i.name, category: i.category, imageUrl: i.imageUrl);
    final rule = MismatchRule(
      id: 'regola-${mismatchRules.length + 1}',
      kind: 'capo',
      items: [side(items[ids.first]!), side(items[ids.last]!)],
    );
    mismatchRules.add(rule);
    return (rule: rule, created: true);
  }

  @override
  Future<({MismatchRule rule, bool created})> saveCategoryMismatch(CategoryRef a, CategoryRef b) async {
    final sides = [
      CategoryRef(a.category, subcategoryKey(a.subcategory)),
      CategoryRef(b.category, subcategoryKey(b.subcategory)),
    ]..sort((x, y) => '${x.category}:${x.subcategory}'.compareTo('${y.category}:${y.subcategory}'));
    if (sides.first.category == sides.last.category && sides.first.subcategory == sides.last.subcategory) {
      throw ArgumentError('una coppia ha due tipi di capo diversi');
    }
    for (final rule in mismatchRules) {
      if (rule.kind == 'categoria' &&
          rule.categories.first.label == sides.first.label &&
          rule.categories.last.label == sides.last.label) {
        return (rule: rule, created: false);
      }
    }
    final rule = MismatchRule(id: 'regola-${mismatchRules.length + 1}', kind: 'categoria', categories: sides);
    mismatchRules.add(rule);
    return (rule: rule, created: true);
  }

  @override
  Future<List<MismatchRule>> listMismatchRules() async => mismatchRules.reversed.toList();

  @override
  Future<bool> deleteMismatchRule(String id) async {
    final before = mismatchRules.length;
    mismatchRules.removeWhere((r) => r.id == id);
    return mismatchRules.length < before;
  }
}
