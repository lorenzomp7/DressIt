// Dati dell'API di DressIt (apps/api), come in apps/web/src/lib/types.ts.

const categoryLabels = <String, String>{
  'top': 'Sopra',
  'bottom': 'Sotto',
  'dress': 'Abiti',
  'outerwear': 'Capispalla',
  'shoes': 'Scarpe',
  'accessory': 'Accessori',
  'bag': 'Borse',
};

const seasonLabels = <String, String>{
  'spring': 'Primavera',
  'summer': 'Estate',
  'autumn': 'Autunno',
  'winter': 'Inverno',
};

const formalityLabels = <String, String>{
  'sport': 'Sportivo',
  'casual': 'Casual',
  'smart_casual': 'Smart casual',
  'business': 'Business',
  'formal': 'Elegante',
};

/// Stato di un capo: solo i disponibili finiscono nelle proposte dello stylist.
const itemStatusDisponibile = 'disponibile';
const itemStatusLavanderia = 'lavanderia';
const itemStatusPrestato = 'prestato';
const itemStatusArchiviato = 'archiviato';

const itemStatusLabels = <String, String>{
  itemStatusDisponibile: 'Disponibile',
  itemStatusLavanderia: 'In lavanderia',
  itemStatusPrestato: 'Prestato',
  itemStatusArchiviato: 'Archiviato',
};

/// Lo stato noto per [v]; mancante o sconosciuto = disponibile.
String normalizeItemStatus(Object? v) => v is String && itemStatusLabels.containsKey(v) ? v : itemStatusDisponibile;

String categoryLabel(String c) => categoryLabels[c] ?? c;

List<String> _strings(Object? v) => v is List ? v.map((e) => '$e').toList() : const [];

/// Colore ARGB a 32 bit da un numero JSON; null se manca o non è un numero intero.
int? _argb(Object? v) => v is num && v.isFinite && v == v.roundToDouble() ? v.toInt() & 0xFFFFFFFF : null;

/// Un conteggio da JSON: numero intero non negativo, altrimenti 0.
int _count(Object? v) => v is num && v.isFinite && v >= 0 ? v.toInt() : 0;

class User {
  const User({
    required this.id,
    required this.email,
    required this.displayName,
    required this.isAdmin,
    required this.isGuest,
  });

  final String id;

  /// null per gli ospiti («Continua come ospite»).
  final String? email;
  final String? displayName;
  final bool isAdmin;
  final bool isGuest;

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: '${j['id']}',
        email: j['email'] as String?,
        displayName: j['displayName'] as String?,
        isAdmin: j['isAdmin'] == true,
        isGuest: j['isGuest'] == true,
      );
}

class Item {
  const Item({
    required this.id,
    required this.imageUrl,
    required this.name,
    required this.category,
    required this.subcategory,
    required this.colors,
    required this.pattern,
    required this.material,
    required this.seasons,
    required this.formality,
    required this.warmth,
    required this.tags,
    required this.description,
    required this.lastWornAt,
    required this.createdAt,
    this.dominantColor,
    this.status = itemStatusDisponibile,
    this.wearCount = 0,
  });

  final String id;
  final String imageUrl;
  final String name;
  final String category;
  final String subcategory;
  final List<String> colors;
  final String pattern;
  final String material;
  final List<String> seasons;
  final String formality;
  final int warmth;
  final List<String> tags;
  final String description;

  /// Ultimo giorno indossato (YYYY-MM-DD).
  final String? lastWornAt;

  /// Quanti giorni diversi il capo risulta indossato (righe dello storico); si calcola in lettura.
  final int wearCount;
  final String createdAt;

  /// Colore segnaposto della foto (ARGB opaco, come `Color.toARGB32()`), calcolato sul telefono
  /// quando la foto è stata scelta; null se non c'è. Non va al server.
  final int? dominantColor;

  /// Uno dei valori `itemStatus…` (disponibile, lavanderia, prestato, archiviato).
  final String status;

  factory Item.fromJson(Map<String, dynamic> j) => Item(
        id: '${j['id']}',
        imageUrl: '${j['imageUrl'] ?? ''}',
        name: '${j['name'] ?? ''}',
        category: '${j['category'] ?? 'top'}',
        subcategory: '${j['subcategory'] ?? ''}',
        colors: _strings(j['colors']),
        pattern: '${j['pattern'] ?? ''}',
        material: '${j['material'] ?? ''}',
        seasons: _strings(j['seasons']),
        formality: '${j['formality'] ?? 'casual'}',
        warmth: (j['warmth'] as num?)?.round() ?? 3,
        tags: _strings(j['tags']),
        description: '${j['description'] ?? ''}',
        lastWornAt: j['lastWornAt'] as String?,
        createdAt: '${j['createdAt'] ?? ''}',
        dominantColor: _argb(j['dominantColor']),
        status: normalizeItemStatus(j['status']),
        wearCount: _count(j['wearCount']),
      );

  Item copyWith({
    String? imageUrl,
    String? name,
    String? category,
    String? subcategory,
    List<String>? colors,
    String? pattern,
    String? material,
    List<String>? seasons,
    String? formality,
    int? warmth,
    List<String>? tags,
    int? dominantColor,
    String? status,
  }) =>
      Item(
        id: id,
        imageUrl: imageUrl ?? this.imageUrl,
        name: name ?? this.name,
        category: category ?? this.category,
        subcategory: subcategory ?? this.subcategory,
        colors: colors ?? this.colors,
        pattern: pattern ?? this.pattern,
        material: material ?? this.material,
        seasons: seasons ?? this.seasons,
        formality: formality ?? this.formality,
        warmth: warmth ?? this.warmth,
        tags: tags ?? this.tags,
        description: description,
        lastWornAt: lastWornAt,
        createdAt: createdAt,
        dominantColor: dominantColor ?? this.dominantColor,
        status: status == null ? this.status : normalizeItemStatus(status),
        wearCount: wearCount,
      );

  /// Campi modificabili, come li manda «Salva modifiche» della scheda del capo.
  Map<String, dynamic> editableJson() => {
        'name': name,
        'category': category,
        'subcategory': subcategory,
        'colors': colors,
        'pattern': pattern,
        'material': material,
        'seasons': seasons,
        'formality': formality,
        'warmth': warmth,
        'tags': tags,
        'description': description,
      };
}

/// Da dove viene un look: proposto dallo stylist e salvato, oppure composto a mano.
const lookSourceStylist = 'stylist';
const lookSourceManual = 'manuale';

/// Un capo dentro un look. [itemId] è null se il capo è stato cancellato dall'armadio: il look
/// tiene il nome che il capo aveva, per mostrare «Capo eliminato: nome».
class LookItem {
  const LookItem({required this.itemId, required this.name});
  final String? itemId;
  final String name;

  bool get deleted => itemId == null;
}

/// Un look salvato sul telefono: un titolo e dei capi dell'armadio, in ordine.
class Look {
  const Look({
    required this.id,
    required this.title,
    required this.source,
    required this.favourite,
    required this.createdAt,
    required this.updatedAt,
    required this.items,
  });

  final String id;
  final String title;

  /// [lookSourceStylist] o [lookSourceManual].
  final String source;
  final bool favourite;
  final String createdAt;
  final String updatedAt;
  final List<LookItem> items;
}

/// Tipo di capo come lo confrontano le regole: minuscolo, spazi singoli, al più 40 caratteri.
String subcategoryKey(String v) {
  final s = v.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  return (s.length > 40 ? s.substring(0, 40) : s).trimRight();
}

class RuleItem {
  const RuleItem({required this.id, required this.name, required this.category, required this.imageUrl});
  final String id;
  final String name;
  final String category;
  final String imageUrl;

  factory RuleItem.fromJson(Map<String, dynamic> j) => RuleItem(
        id: '${j['id']}',
        name: '${j['name'] ?? ''}',
        category: '${j['category'] ?? ''}',
        imageUrl: '${j['imageUrl'] ?? ''}',
      );
}

class CategoryRef {
  const CategoryRef(this.category, this.subcategory);
  final String category;

  /// Vuoto = tutta la categoria.
  final String subcategory;

  factory CategoryRef.fromJson(Map<String, dynamic> j) =>
      CategoryRef('${j['category']}', '${j['subcategory'] ?? ''}');

  Map<String, dynamic> toJson() => {'category': category, 'subcategory': subcategory};

  String get label => '${categoryLabel(category)} · ${subcategory.isEmpty ? 'tutti' : subcategory}';
}

/// Regola «Non abbinare»: due capi precisi (kind «capo») o due tipi di capo («categoria»).
class MismatchRule {
  const MismatchRule({required this.id, required this.kind, this.items = const [], this.categories = const []});
  final String id;
  final String kind;
  final List<RuleItem> items;
  final List<CategoryRef> categories;

  factory MismatchRule.fromJson(Map<String, dynamic> j) => MismatchRule(
        id: '${j['id']}',
        kind: '${j['kind']}',
        items: (j['items'] as List? ?? const [])
            .map((e) => RuleItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        categories: (j['categories'] as List? ?? const [])
            .map((e) => CategoryRef.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
