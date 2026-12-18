import '../ai/garment_labeler.dart' show GarmentSuggestion;
import '../models.dart';
import '../wear_weather.dart';

/// Un capo appena eliminato, con tutto quello che serve a [WardrobeRepository.restoreItem]:
/// la riga di `items` com'era, i giorni indossati, i collegamenti nei look (look, posizione, nome) e la
/// foto nel cestino. Si ottiene da [WardrobeRepository.removeItem].
class DeletedItem {
  DeletedItem({
    required this.row,
    this.wearDays = const [],
    this.lookLinks = const [],
    this.capsuleIds = const [],
    this.packedTripIds = const [],
    this.mismatchRules = const [],
    this.originalPhotoFile,
    this.trashPhotoFile,
  });

  /// La riga grezza di `items`.
  final Map<String, Object?> row;

  /// I giorni YYYY-MM-DD dello storico.
  final List<String> wearDays;

  /// Righe di `look_items` che puntavano al capo: look_id, position, item_name.
  final List<Map<String, Object?>> lookLinks;

  /// Gli id delle capsule di cui il capo faceva parte e dei viaggi in cui era spuntato nella valigia.
  final List<String> capsuleIds;
  final List<String> packedTripIds;

  /// Le righe grezze di `mismatch_rules` che riguardavano il capo (le coppie da non abbinare).
  final List<Map<String, Object?>> mismatchRules;

  /// Il percorso originale della foto, se è stata spostata nel cestino.
  final String? originalPhotoFile;

  /// Il percorso della foto nel cestino, se è stata spostata.
  final String? trashPhotoFile;

  String get id => row['id']! as String;
  String get name => row['name']! as String;
}

/// L'armadio visto dalle schermate: capi, foto, giorni indossati. Non dipende da HTTP né dal database:
/// le schermate lo ricevono da `WardrobeScope.of(context)`. L'implementazione dell'app è
/// `LocalWardrobeRepository` (SQLite sul telefono); i test ne usano una in memoria.
abstract class WardrobeRepository {
  /// I capi, i più recenti per primi. [Item.imageUrl] è il percorso assoluto della foto se nel database
  /// c'è solo il nome del file (vedi [saveItem]).
  Future<List<Item>> listItems();

  /// Il capo con quell'id, o null se non esiste.
  Future<Item?> getItem(String id);

  /// Crea il capo o ne aggiorna gli attributi. Un capo già presente conserva created_at e lo storico.
  /// La foto ([imagePath], o [Item.imageUrl] se manca) si salva come nome del file se sta nella cartella delle foto.
  /// [suggestion] è la proposta dell'AI dalla foto: si scrive solo quando il capo viene creato, mai su un capo
  /// già presente. A ogni salvataggio si aggiornano i campi che l'utente ha corretto rispetto a quella proposta.
  Future<void> saveItem(Item item, {String? imagePath, GarmentSuggestion? suggestion});

  /// Cancella il capo, il suo storico (a cascata) e la sua foto se è nella cartella delle foto.
  /// false se il capo non esiste.
  Future<bool> deleteItem(String id);

  /// Toglie il capo dal database (con storico e riferimenti nei look) e sposta la sua foto nel cestino,
  /// così [restoreItem] può rimettere tutto. null se il capo non esiste.
  /// Chi chiama deve poi chiamare [restoreItem] oppure [purgeDeleted].
  Future<DeletedItem?> removeItem(String id);

  /// Rimette il capo eliminato com'era: riga identica, foto, giorni indossati e collegamenti nei look che
  /// non sono cambiati nel frattempo. false se esiste già un capo con quell'id (niente viene scritto).
  Future<bool> restoreItem(DeletedItem deleted);

  /// Conferma l'eliminazione: cancella la foto nel cestino. Non lancia mai.
  Future<void> purgeDeleted(DeletedItem deleted);

  /// Svuota il cestino delle foto (all'avvio dell'app). Non lancia mai.
  Future<void> emptyPhotoTrash();

  /// Segna il capo come indossato nel giorno [day] (YYYY-MM-DD). false se il capo non esiste
  /// o se quel giorno era già segnato.
  Future<bool> markWorn(String itemId, String day);

  /// Toglie il giorno [day] (YYYY-MM-DD) dallo storico del capo. true se c'era.
  Future<bool> unmarkWorn(String itemId, String day);

  /// Gli id dei capi segnati come indossati nel giorno [day] (YYYY-MM-DD).
  Future<Set<String>> wornOn(String day);

  /// Segna ([add]) e toglie ([remove]) il giorno [day] a più capi in una sola transazione: o si scrive
  /// tutto o niente. [weather] è il meteo di quel giorno: si scrive solo se almeno un capo è stato aggiunto
  /// e il giorno non ne ha già uno. Restituisce quante righe sono state aggiunte e tolte.
  Future<({int added, int removed})> setWornOn(String day,
      {required Set<String> add, required Set<String> remove, WearWeather? weather});

  /// I giorni indossati dal capo, dal più recente, ciascuno con il meteo di quel giorno se è stato salvato.
  Future<List<({String day, WearWeather? weather})>> wearWeatherFor(String itemId);

  /// I giorni con un meteo salvato e i capi indossati quel giorno, dal più recente.
  Future<List<WornWeatherDay>> weatherDays();

  /// Toglie i meteo dei giorni senza più nessun capo indossato. All'avvio dell'app. Non lancia mai.
  Future<void> purgeOrphanWearWeather();

  /// I giorni (YYYY-MM-DD) in cui il capo è stato indossato, dal più recente.
  Future<List<String>> wearDays(String itemId);

  /// Salva la coppia di capi [itemA] e [itemB] da non abbinare. null se uno dei due capi non esiste;
  /// ArgumentError se sono lo stesso capo. Se la coppia c'è già (anche scritta al contrario) restituisce
  /// quella, con `created` false. Solo archivio: lo stylist non le usa ancora.
  Future<({MismatchRule rule, bool created})?> saveItemMismatch(String itemA, String itemB);

  /// Salva la coppia di tipi di capo [a] e [b] da non abbinare (categoria + tipo; tipo vuoto = tutta la
  /// categoria). ArgumentError se una categoria non è nota o se i due lati sono uguali. Se la coppia c'è già
  /// restituisce quella, con `created` false.
  Future<({MismatchRule rule, bool created})> saveCategoryMismatch(CategoryRef a, CategoryRef b);

  /// Le coppie da non abbinare, dalla più recente, con nome e foto dei capi.
  Future<List<MismatchRule>> listMismatchRules();

  /// Cancella la coppia con quell'id. true se c'era.
  Future<bool> deleteMismatchRule(String id);

  /// Per ogni campo proposto dall'AI (categoria, tipo, colore): quante proposte ci sono state e quante
  /// l'utente ha corretto. Solo i capi ancora nell'armadio che hanno una proposta; vuoto se nessuno.
  Future<List<AiFieldCorrection>> aiCorrections();
}

/// Quante volte un campo proposto dall'AI è stato corretto: [field] è `category`, `subcategory` o `colour`.
class AiFieldCorrection {
  const AiFieldCorrection({required this.field, required this.proposed, required this.corrected});
  final String field;

  /// I capi per cui l'AI ha proposto questo campo.
  final int proposed;

  /// Quelli in cui l'utente poi l'ha cambiato.
  final int corrected;

  /// La quota corretta, in percentuale intera (0-100).
  int get percent => proposed == 0 ? 0 : (corrected * 100 / proposed).round();
}
