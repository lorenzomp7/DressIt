// Famiglie di colore e armonia dei colori di un outfit, calcolate sul telefono: niente AI, niente rete,
// niente database. La famiglia di un capo non si salva: si ricava dal testo di `Item.colors` (che vince)
// o, se non si riconosce, dal colore segnaposto della foto (`Item.dominantColor`).
import '../models.dart';
import '../photo_color.dart' show rgbToHsl;
import '../wardrobe_stats.dart' show normalizeColorName;

enum ColourTemperature { neutra, calda, fredda }

/// Una famiglia della palette fissa (l'ordine è quello del selettore, per gruppo).
enum ColourFamily {
  nero('nero', 0xFF000000, 'neutri', ColourTemperature.neutra),
  bianco('bianco', 0xFFFFFFFF, 'neutri', ColourTemperature.neutra),
  grigio('grigio', 0xFF9E9E9E, 'neutri', ColourTemperature.neutra),
  beige('beige', 0xFFD8C3A5, 'neutri', ColourTemperature.neutra),
  bluNavy('blu navy', 0xFF1F2A44, 'neutri', ColourTemperature.neutra),
  denim('denim', 0xFF4F6D8F, 'neutri', ColourTemperature.neutra),
  rosso('rosso', 0xFFC62828, 'rossi e rosa', ColourTemperature.calda),
  bordeaux('bordeaux', 0xFF6D1A2B, 'rossi e rosa', ColourTemperature.calda),
  rosa('rosa', 0xFFF48FB1, 'rossi e rosa', ColourTemperature.fredda),
  arancione('arancione', 0xFFEF6C00, 'aranci e gialli', ColourTemperature.calda),
  giallo('giallo', 0xFFFBC02D, 'aranci e gialli', ColourTemperature.calda),
  senape('senape', 0xFFC49A22, 'aranci e gialli', ColourTemperature.calda),
  marrone('marrone', 0xFF6D4C41, 'terra', ColourTemperature.calda),
  cammello('cammello', 0xFFC19A6B, 'terra', ColourTemperature.calda),
  kaki('kaki', 0xFF708238, 'terra', ColourTemperature.calda),
  blu('blu', 0xFF1E5BB8, 'blu e verdi', ColourTemperature.fredda),
  azzurro('azzurro', 0xFF81B9E6, 'blu e verdi', ColourTemperature.fredda),
  turchese('turchese', 0xFF26A69A, 'blu e verdi', ColourTemperature.fredda),
  verde('verde', 0xFF2E7D32, 'blu e verdi', ColourTemperature.fredda),
  viola('viola', 0xFF6A1B9A, 'viola', ColourTemperature.fredda);

  const ColourFamily(this.label, this.argb, this.group, this.temperature);

  /// Il testo italiano, minuscolo: è anche il valore scritto in `Item.colors`.
  final String label;

  /// L'esadecimale del tondino del selettore.
  final int argb;
  final String group;
  final ColourTemperature temperature;

  bool get neutral => temperature == ColourTemperature.neutra;
}

/// Le coppie armoniche non neutre (non ordinate).
const Set<(ColourFamily, ColourFamily)> harmonicPairs = {
  (ColourFamily.blu, ColourFamily.arancione),
  (ColourFamily.blu, ColourFamily.cammello),
  (ColourFamily.blu, ColourFamily.senape),
  (ColourFamily.blu, ColourFamily.azzurro),
  (ColourFamily.azzurro, ColourFamily.rosa),
  (ColourFamily.azzurro, ColourFamily.cammello),
  (ColourFamily.azzurro, ColourFamily.marrone),
  (ColourFamily.azzurro, ColourFamily.giallo),
  (ColourFamily.verde, ColourFamily.marrone),
  (ColourFamily.verde, ColourFamily.rosa),
  (ColourFamily.turchese, ColourFamily.arancione),
  (ColourFamily.turchese, ColourFamily.marrone),
  (ColourFamily.viola, ColourFamily.giallo),
  (ColourFamily.viola, ColourFamily.rosa),
  (ColourFamily.bordeaux, ColourFamily.cammello),
  (ColourFamily.bordeaux, ColourFamily.rosa),
  (ColourFamily.kaki, ColourFamily.bordeaux),
  (ColourFamily.kaki, ColourFamily.cammello),
};

bool isHarmonic(ColourFamily a, ColourFamily b) => harmonicPairs.contains((a, b)) || harmonicPairs.contains((b, a));

/// Punteggi di coppia (0–10).
const sameColourScore = 7;
const neutralScore = 9;
const harmonicScore = 10;
const sameTemperatureScore = 6;
const warmCoolScore = 3;

/// Stesso colore 7; un neutro 9; coppia armonica 10; stessa temperatura 6; caldo con freddo 3.
int pairScore(ColourFamily a, ColourFamily b) {
  if (a == b) return sameColourScore;
  if (a.neutral || b.neutral) return neutralScore;
  if (isHarmonic(a, b)) return harmonicScore;
  if (a.temperature == b.temperature) return sameTemperatureScore;
  return warmCoolScore;
}

/// I nomi di colore riconosciuti per ogni famiglia (oltre all'etichetta, che vale sempre). Ogni nome
/// appartiene a una sola famiglia.
const Map<ColourFamily, List<String>> colourSynonyms = {
  ColourFamily.nero: ['nero', 'black', 'corvino'],
  ColourFamily.bianco: ['bianco', 'bianco ottico', 'off white', 'latte', 'panna', 'avorio', 'ecru', 'écru'],
  ColourFamily.grigio: ['grigio', 'grigio melange', 'antracite', 'argento', 'perla', 'fumo'],
  ColourFamily.beige: ['beige', 'sabbia', 'crema', 'nude', 'tortora'],
  ColourFamily.bluNavy: ['blu navy', 'navy', 'blu notte', 'blu scuro', 'blu marino'],
  ColourFamily.denim: ['denim', 'jeans', 'blu jeans', 'blu denim'],
  ColourFamily.rosso: ['rosso', 'fragola', 'ciliegia', 'corallo', 'scarlatto'],
  ColourFamily.bordeaux: ['bordeaux', 'bordò', 'vinaccia', 'granata', 'amaranto'],
  ColourFamily.rosa: ['rosa', 'fucsia', 'cipria', 'salmone', 'rosa antico', 'magenta'],
  ColourFamily.arancione: ['arancione', 'arancio', 'mattone', 'ruggine'],
  ColourFamily.giallo: ['giallo', 'oro', 'limone'],
  ColourFamily.senape: ['senape', 'ocra'],
  ColourFamily.marrone: ['marrone', 'cioccolato', 'testa di moro', 'tabacco', 'caffè', 'moka'],
  ColourFamily.cammello: ['cammello', 'cuoio', 'cognac', 'caramello', 'nocciola'],
  ColourFamily.kaki: ['kaki', 'khaki', 'oliva', 'verde oliva', 'verde militare'],
  ColourFamily.blu: ['blu', 'blu elettrico', 'cobalto', 'royal'],
  ColourFamily.azzurro: ['azzurro', 'celeste', 'carta da zucchero', 'baby blue'],
  ColourFamily.turchese: ['turchese', 'petrolio', 'ottanio', 'verde acqua', 'acquamarina', 'menta'],
  ColourFamily.verde: ['verde', 'verde bosco', 'verde scuro', 'smeraldo', 'verde bottiglia', 'salvia'],
  ColourFamily.viola: ['viola', 'lilla', 'lavanda', 'prugna', 'melanzana', 'malva', 'porpora'],
};

final Map<String, ColourFamily> _byName = {
  for (final e in colourSynonyms.entries)
    for (final name in e.value) normalizeColorName(name): e.key,
};

/// La famiglia da un nome di colore scritto: prima l'uguaglianza esatta, poi il nome più lungo contenuto
/// come parole intere («rosso fuoco» → rosso). Null se non si riconosce.
ColourFamily? colourFamilyFromName(String raw) {
  final text = normalizeColorName(raw);
  if (text.isEmpty) return null;
  final exact = _byName[text];
  if (exact != null) return exact;
  final padded = ' $text ';
  String? best;
  for (final name in _byName.keys) {
    if (padded.contains(' $name ') && (best == null || name.length > best.length)) best = name;
  }
  return best == null ? null : _byName[best];
}

/// La famiglia da un colore ARGB (di solito `Item.dominantColor`, il segnaposto della foto: grigi con
/// luminosità 0,20–0,85, colori saturi 0,30–0,70). Soglie in HSL.
ColourFamily colourFamilyFromArgb(int argb) {
  final hsl = rgbToHsl(((argb >> 16) & 0xFF).toDouble(), ((argb >> 8) & 0xFF).toDouble(), (argb & 0xFF).toDouble());
  final h = hsl.hue;
  final s = hsl.saturation;
  final l = hsl.lightness;
  if (s < 0.15) {
    if (l <= 0.25) return ColourFamily.nero;
    if (l >= 0.80) return ColourFamily.bianco;
    return ColourFamily.grigio;
  }
  if (h >= 345 || h < 15) {
    if (l < 0.38) return ColourFamily.bordeaux;
    if (l >= 0.60) return ColourFamily.rosa;
    return ColourFamily.rosso;
  }
  if (h < 40) {
    if (l < 0.40) return ColourFamily.marrone;
    if (s < 0.50) return l >= 0.60 ? ColourFamily.beige : ColourFamily.cammello;
    return ColourFamily.arancione;
  }
  if (h < 70) {
    if (s < 0.50 && l >= 0.60) return ColourFamily.beige;
    if (l < 0.50 || s < 0.50) return ColourFamily.senape;
    return ColourFamily.giallo;
  }
  if (h < 100) return ColourFamily.kaki;
  if (h < 165) return ColourFamily.verde;
  if (h < 195) return ColourFamily.turchese;
  if (h < 250) {
    if (l < 0.35) return ColourFamily.bluNavy;
    if (s < 0.45) return ColourFamily.denim;
    if (l >= 0.60) return ColourFamily.azzurro;
    return ColourFamily.blu;
  }
  if (h < 290) return ColourFamily.viola;
  if (h < 320) return l >= 0.60 ? ColourFamily.rosa : ColourFamily.viola;
  if (l < 0.38) return ColourFamily.bordeaux;
  return ColourFamily.rosa;
}

/// Da dove viene la famiglia: scritta nei colori o ricavata dalla foto.
enum ColourSource { testo, foto }

/// La famiglia del capo: il primo colore di `Item.colors` che si riconosce; altrimenti `dominantColor`;
/// altrimenti null.
({ColourFamily family, ColourSource source})? colourFamilyOf(Item item) {
  for (final name in item.colors) {
    final family = colourFamilyFromName(name);
    if (family != null) return (family: family, source: ColourSource.testo);
  }
  final argb = item.dominantColor;
  if (argb != null) return (family: colourFamilyFromArgb(argb), source: ColourSource.foto);
  return null;
}

/// Il punteggio usato solo per ordinare quando [colourScore] è null.
const unknownColourScore = 5.0;

List<(Item, ColourFamily)> _known(List<Item> outfit) => [
      for (final item in outfit)
        if (colourFamilyOf(item) case final f?) (item, f.family),
    ];

/// Vero se il colore del capo è scritto dall'utente: la famiglia dalla foto è solo una stima e può sbagliare
/// (panna → giallo, cioccolato → bordeaux).
bool _written(Item item) => colourFamilyOf(item)?.source == ColourSource.testo;

/// La media dei punteggi di tutte le coppie dei capi con una famiglia nota; null con meno di 2 capi noti.
double? colourScore(List<Item> outfit) {
  final known = _known(outfit);
  if (known.length < 2) return null;
  var sum = 0;
  var count = 0;
  for (var i = 0; i < known.length; i++) {
    for (var j = i + 1; j < known.length; j++) {
      sum += pairScore(known[i].$2, known[j].$2);
      count++;
    }
  }
  return sum / count;
}

/// La coppia peggiore se è debole (punteggio <= [warmCoolScore]); a parità la prima nell'ordine dell'outfit.
/// Conta solo una coppia in cui almeno un capo ha il colore scritto dall'utente: se entrambi lo hanno solo
/// dalla foto non c'è avviso (la stima dalla foto darebbe falsi «poco armonici»).
({Item a, Item b, int score})? weakestColourPair(List<Item> outfit) {
  final known = _known(outfit);
  ({Item a, Item b, int score})? worst;
  for (var i = 0; i < known.length; i++) {
    for (var j = i + 1; j < known.length; j++) {
      if (!_written(known[i].$1) && !_written(known[j].$1)) continue;
      final score = pairScore(known[i].$2, known[j].$2);
      if (worst == null || score < worst.score) worst = (a: known[i].$1, b: known[j].$1, score: score);
    }
  }
  return worst != null && worst.score <= warmCoolScore ? worst : null;
}

/// I colori con [family] come colore principale (primo): se c'è già lo porta in testa; altrimenti, se il
/// primo colore si riconosce come una famiglia, lo sostituisce; altrimenti la mette davanti. Senza doppioni.
List<String> withMainColour(List<String> colors, ColourFamily family) {
  final rest = List<String>.of(colors);
  final existing = rest.indexWhere((c) => normalizeColorName(c) == family.label);
  if (existing >= 0) {
    rest.removeAt(existing);
  } else if (rest.isNotEmpty && colourFamilyFromName(rest.first) != null) {
    rest.removeAt(0);
  }
  return [family.label, ...rest.where((c) => normalizeColorName(c) != family.label)];
}
