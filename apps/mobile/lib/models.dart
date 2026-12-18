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

/// Valuta di un capo senza altra indicazione.
const defaultCurrency = 'EUR';

/// Prezzo massimo accettato, in centesimi (1 milione).
const maxPriceCents = 100000000;

/// Una valuta di 3 lettere maiuscole A-Z, altrimenti [defaultCurrency].
String normalizeCurrency(Object? v) => v is String && RegExp(r'^[A-Z]{3}$').hasMatch(v) ? v : defaultCurrency;

/// Un prezzo in centesimi: intero tra 0 e [maxPriceCents], altrimenti null.
int? _priceCents(Object? v) =>
    v is num && v.isFinite && v == v.roundToDouble() && v >= 0 && v <= maxPriceCents ? v.toInt() : null;

/// Una data YYYY-MM-DD che esiste nel calendario, altrimenti null.
String? _purchaseDate(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(v);
  if (m == null) return null;
  final y = int.parse(m.group(1)!), mo = int.parse(m.group(2)!), d = int.parse(m.group(3)!);
  final date = DateTime.utc(y, mo, d);
  return date.year == y && date.month == mo && date.day == d ? v : null;
}

/// Come [normalizeCurrency], per chi legge dal database.
int? normalizePriceCents(Object? v) => _priceCents(v);

/// Come sopra, per la data d'acquisto.
String? normalizePurchaseDate(Object? v) => _purchaseDate(v);

/// «Quanto lo ami»: da 1 a 3; senza valore lo stylist conta 2.
const loveMin = 1;
const loveMax = 3;

/// Un valore di «Quanto lo ami»: intero tra [loveMin] e [loveMax], altrimenti null.
int? normalizeLove(Object? v) =>
    v is num && v.isFinite && v == v.roundToDouble() && v >= loveMin && v <= loveMax ? v.toInt() : null;

/// Il giorno fino a cui il capo sta in magazzino (YYYY-MM-DD che esiste nel calendario), altrimenti null.
String? normalizeStoredUntil(Object? v) => _purchaseDate(v);

/// Temperature percepite accettate (°C), le stesse provate da «Pronti per oggi».
const tempLimitLowC = -30;
const tempLimitHighC = 45;

int? _tempLimit(Object? v) =>
    v is num && v.isFinite && v == v.roundToDouble() && v >= tempLimitLowC && v <= tempLimitHighC
        ? v.toInt()
        : null;

/// I limiti di temperatura di un capo: ognuno è un intero tra [tempLimitLowC] e [tempLimitHighC], altrimenti
/// null; se sono entrambi presenti e la minima supera la massima non valgono, e sono entrambi null.
(int?, int?) normalizeTempLimits(Object? minC, Object? maxC) {
  final min = _tempLimit(minC);
  final max = _tempLimit(maxC);
  if (min != null && max != null && min > max) return (null, null);
  return (min, max);
}

/// Lunghezze massime di marca, taglia, note e cura del capo (anche nei vincoli del database).
const maxBrandLength = 60;
const maxSizeLength = 20;
const maxNotesLength = 500;
const maxCareLength = 200;

/// Un dettaglio facoltativo del capo (marca, taglia, note, cura): testo senza spazi ai lati, null se vuoto o
/// se non è testo, tagliato a [max] caratteri.
String? normalizeDetail(Object? v, int max) {
  if (v is! String) return null;
  var t = v.trim();
  if (t.isEmpty) return null;
  if (t.length > max) {
    t = t.substring(0, max);
    // Mai a metà di una coppia surrogata (emoji): se l'ultimo carattere è un surrogato alto, si toglie.
    final last = t.codeUnitAt(t.length - 1);
    if (last >= 0xD800 && last <= 0xDBFF) t = t.substring(0, t.length - 1);
    t = t.trimRight();
  }
  return t;
}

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
    this.priceCents,
    this.currency = defaultCurrency,
    this.purchasedOn,
    this.pausedForStylist = false,
    this.minTempC,
    this.maxTempC,
    this.love,
    this.storedUntil,
    this.brand,
    this.size,
    this.notes,
    this.care,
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

  /// Prezzo d'acquisto in centesimi di [currency]; null se non indicato.
  final int? priceCents;

  /// Valuta del prezzo: 3 lettere maiuscole (default EUR).
  final String currency;

  /// Data d'acquisto (YYYY-MM-DD); null se non indicata.
  final String? purchasedOn;

  /// «Non propormelo per ora»: lo stylist non propone il capo finché non lo si toglie. Il capo resta
  /// nell'armadio e nei look; non cambia lo stato (disponibile, lavanderia…).
  final bool pausedForStylist;

  /// Temperatura percepita minima e massima (°C) in cui il capo va bene; facoltative. Se ce n'è almeno una
  /// lo stylist usa questi gradi al posto della regola del calore. Non valgono per accessori e borse.
  final int? minTempC;
  final int? maxTempC;

  /// «Quanto lo ami» (1-3); facoltativo. A parità di punteggio lo stylist preferisce i più amati.
  final int? love;

  /// «In magazzino fino al»: ultimo giorno (YYYY-MM-DD, incluso) in cui il capo sta fuori dalle proposte
  /// dello stylist; dopo rientra da solo. null = non è in magazzino.
  final String? storedUntil;

  /// Marca, taglia, note e cura del capo: facoltativi (vuoto = null, testo senza spazi ai lati; al più
  /// [maxBrandLength], [maxSizeLength], [maxNotesLength], [maxCareLength] caratteri). Restano sul telefono.
  final String? brand;
  final String? size;
  final String? notes;
  final String? care;

  /// true se il giorno [day] (YYYY-MM-DD) il capo è ancora in magazzino.
  bool storedOn(String day) {
    final until = storedUntil;
    return until != null && day.compareTo(until) <= 0;
  }

  /// Costo per utilizzo in centesimi, arrotondato all'intero più vicino; null senza prezzo o se il capo
  /// non è mai stato indossato.
  int? get costPerWearCents {
    final price = priceCents;
    if (price == null || wearCount <= 0) return null;
    return (price * 2 + wearCount) ~/ (2 * wearCount);
  }

  factory Item.fromJson(Map<String, dynamic> j) {
    final (minTempC, maxTempC) = normalizeTempLimits(j['minTempC'], j['maxTempC']);
    return Item._fromJson(j, minTempC, maxTempC);
  }

  factory Item._fromJson(Map<String, dynamic> j, int? minTempC, int? maxTempC) => Item(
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
        priceCents: _priceCents(j['priceCents']),
        currency: normalizeCurrency(j['currency']),
        purchasedOn: _purchaseDate(j['purchasedOn']),
        pausedForStylist: j['pausedForStylist'] == true,
        minTempC: minTempC,
        maxTempC: maxTempC,
        love: normalizeLove(j['love']),
        storedUntil: normalizeStoredUntil(j['storedUntil']),
        brand: normalizeDetail(j['brand'], maxBrandLength),
        size: normalizeDetail(j['size'], maxSizeLength),
        notes: normalizeDetail(j['notes'], maxNotesLength),
        care: normalizeDetail(j['care'], maxCareLength),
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
    bool? pausedForStylist,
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
        priceCents: priceCents,
        currency: currency,
        purchasedOn: purchasedOn,
        pausedForStylist: pausedForStylist ?? this.pausedForStylist,
        minTempC: minTempC,
        maxTempC: maxTempC,
        love: love,
        storedUntil: storedUntil,
        brand: brand,
        size: size,
        notes: notes,
        care: care,
      );

  /// Sostituisce «Quanto lo ami» (anche con null: [copyWith] non può azzerare). Fuori da 1-3 diventa null.
  Item withLove(int? value) => Item(
        id: id,
        imageUrl: imageUrl,
        name: name,
        category: category,
        subcategory: subcategory,
        colors: colors,
        pattern: pattern,
        material: material,
        seasons: seasons,
        formality: formality,
        warmth: warmth,
        tags: tags,
        description: description,
        lastWornAt: lastWornAt,
        createdAt: createdAt,
        dominantColor: dominantColor,
        status: status,
        wearCount: wearCount,
        priceCents: priceCents,
        currency: currency,
        purchasedOn: purchasedOn,
        pausedForStylist: pausedForStylist,
        minTempC: minTempC,
        maxTempC: maxTempC,
        love: normalizeLove(value),
        storedUntil: storedUntil,
        brand: brand,
        size: size,
        notes: notes,
        care: care,
      );

  /// Sostituisce il giorno fino a cui il capo è in magazzino (anche con null per rimetterlo nell'armadio).
  /// Una data che non esiste nel calendario diventa null.
  Item withStoredUntil(String? day) => Item(
        id: id,
        imageUrl: imageUrl,
        name: name,
        category: category,
        subcategory: subcategory,
        colors: colors,
        pattern: pattern,
        material: material,
        seasons: seasons,
        formality: formality,
        warmth: warmth,
        tags: tags,
        description: description,
        lastWornAt: lastWornAt,
        createdAt: createdAt,
        dominantColor: dominantColor,
        status: status,
        wearCount: wearCount,
        priceCents: priceCents,
        currency: currency,
        purchasedOn: purchasedOn,
        pausedForStylist: pausedForStylist,
        minTempC: minTempC,
        maxTempC: maxTempC,
        love: love,
        storedUntil: normalizeStoredUntil(day),
        brand: brand,
        size: size,
        notes: notes,
        care: care,
      );

  /// Lo stesso capo con un altro ultimo giorno indossato (in memoria, non si salva): lo usa la valigia per
  /// far ruotare i capi tra i giorni del viaggio.
  Item withLastWornAt(String? day) => Item(
        id: id,
        imageUrl: imageUrl,
        name: name,
        category: category,
        subcategory: subcategory,
        colors: colors,
        pattern: pattern,
        material: material,
        seasons: seasons,
        formality: formality,
        warmth: warmth,
        tags: tags,
        description: description,
        lastWornAt: day,
        createdAt: createdAt,
        dominantColor: dominantColor,
        status: status,
        wearCount: wearCount,
        priceCents: priceCents,
        currency: currency,
        purchasedOn: purchasedOn,
        pausedForStylist: pausedForStylist,
        minTempC: minTempC,
        maxTempC: maxTempC,
        love: love,
        storedUntil: storedUntil,
        brand: brand,
        size: size,
        notes: notes,
        care: care,
      );

  /// Sostituisce i limiti di temperatura (anche con null: [copyWith] non può azzerare). Valori fuori
  /// intervallo diventano null; se la minima supera la massima sono entrambi null.
  Item withTemperatureLimits({int? minC, int? maxC}) {
    final (min, max) = normalizeTempLimits(minC, maxC);
    return Item(
      id: id,
      imageUrl: imageUrl,
      name: name,
      category: category,
      subcategory: subcategory,
      colors: colors,
      pattern: pattern,
      material: material,
      seasons: seasons,
      formality: formality,
      warmth: warmth,
      tags: tags,
      description: description,
      lastWornAt: lastWornAt,
      createdAt: createdAt,
      dominantColor: dominantColor,
      status: status,
      wearCount: wearCount,
      priceCents: priceCents,
      currency: currency,
      purchasedOn: purchasedOn,
      pausedForStylist: pausedForStylist,
      minTempC: min,
      maxTempC: max,
      love: love,
      storedUntil: storedUntil,
      brand: brand,
      size: size,
      notes: notes,
      care: care,
    );
  }

  /// Sostituisce prezzo, valuta e data d'acquisto (anche con null: [copyWith] non può azzerare).
  Item withPurchase({int? priceCents, String currency = defaultCurrency, String? purchasedOn}) => Item(
        id: id,
        imageUrl: imageUrl,
        name: name,
        category: category,
        subcategory: subcategory,
        colors: colors,
        pattern: pattern,
        material: material,
        seasons: seasons,
        formality: formality,
        warmth: warmth,
        tags: tags,
        description: description,
        lastWornAt: lastWornAt,
        createdAt: createdAt,
        dominantColor: dominantColor,
        status: status,
        wearCount: wearCount,
        priceCents: _priceCents(priceCents),
        currency: normalizeCurrency(currency),
        purchasedOn: _purchaseDate(purchasedOn),
        pausedForStylist: pausedForStylist,
        minTempC: minTempC,
        maxTempC: maxTempC,
        love: love,
        storedUntil: storedUntil,
        brand: brand,
        size: size,
        notes: notes,
        care: care,
      );

  /// Sostituisce marca, taglia, note e cura (anche con null o vuoto: [copyWith] non può azzerare).
  Item withDetails({String? brand, String? size, String? notes, String? care}) => Item(
        id: id,
        imageUrl: imageUrl,
        name: name,
        category: category,
        subcategory: subcategory,
        colors: colors,
        pattern: pattern,
        material: material,
        seasons: seasons,
        formality: formality,
        warmth: warmth,
        tags: tags,
        description: description,
        lastWornAt: lastWornAt,
        createdAt: createdAt,
        dominantColor: dominantColor,
        status: status,
        wearCount: wearCount,
        priceCents: priceCents,
        currency: currency,
        purchasedOn: purchasedOn,
        pausedForStylist: pausedForStylist,
        minTempC: minTempC,
        maxTempC: maxTempC,
        love: love,
        storedUntil: storedUntil,
        brand: normalizeDetail(brand, maxBrandLength),
        size: normalizeDetail(size, maxSizeLength),
        notes: normalizeDetail(notes, maxNotesLength),
        care: normalizeDetail(care, maxCareLength),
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

/// Una capsula: un gruppo di capi con un nome e, se si vuole, un periodo (per esempio «Ufficio» o «Estate
/// al mare»). Lo stylist può limitarsi ai capi di una capsula. [startsOn] e [endsOn] (YYYY-MM-DD, inclusi)
/// sono facoltativi: senza date la capsula vale sempre; con una sola data l'altro estremo è libero.
class Capsule {
  const Capsule({
    required this.id,
    required this.name,
    this.startsOn,
    this.endsOn,
    this.itemIds = const [],
    this.createdAt = '',
  });

  final String id;
  final String name;
  final String? startsOn;
  final String? endsOn;

  /// I capi della capsula (solo capi che esistono nell'armadio).
  final List<String> itemIds;
  final String createdAt;

  bool get hasDates => startsOn != null || endsOn != null;
}

/// Un viaggio: la città (dall'elenco interno dell'app), la partenza e i giorni (1-14), più la capsula
/// scelta, se c'è. La lista della valigia si calcola dai look pianificati; qui si salvano solo le spunte.
class Trip {
  const Trip({
    required this.id,
    required this.cityName,
    required this.lat,
    required this.lon,
    required this.startsOn,
    required this.days,
    this.capsuleId,
    this.packedItemIds = const {},
    this.createdAt = '',
  });

  final String id;
  final String cityName;
  final double lat;
  final double lon;

  /// Il primo giorno, YYYY-MM-DD.
  final String startsOn;
  final int days;
  final String? capsuleId;

  /// I capi già spuntati nella lista della valigia.
  final Set<String> packedItemIds;
  final String createdAt;
}

/// Perché una proposta o un look non piace. Il codice è quello salvato nel database.
enum StyleReason {
  troppoCaldo('troppo_caldo', 'Troppo caldo'),
  troppoFreddo('troppo_freddo', 'Troppo freddo'),
  colori('colori', 'Colori'),
  troppoFormale('troppo_formale', 'Troppo formale'),
  troppoInformale('troppo_informale', 'Troppo informale'),
  nonMioStile('non_mio_stile', 'Non è il mio stile');

  const StyleReason(this.code, this.label);
  final String code;

  /// Il testo mostrato all'utente.
  final String label;

  /// Il motivo con questo codice, null se non lo conosco.
  static StyleReason? fromCode(Object? code) {
    for (final reason in values) {
      if (reason.code == code) return reason;
    }
    return null;
  }
}

/// Un voto di stile: pollice su o giù per un insieme di capi (una proposta dello stylist o un look),
/// con al più [maxReasons] motivi, solo se non piace.
class StyleVote {
  const StyleVote({
    required this.id,
    required this.lookId,
    required this.itemIds,
    required this.liked,
    required this.reasons,
    required this.votedOn,
    required this.createdAt,
  });

  static const maxReasons = 3;

  final String id;

  /// Il look votato; null per una proposta non salvata, o se il look è stato cancellato.
  final String? lookId;
  final List<String> itemIds;
  final bool liked;
  final Set<StyleReason> reasons;

  /// Giorno del voto (YYYY-MM-DD).
  final String votedOn;
  final String createdAt;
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
