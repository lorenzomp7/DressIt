// Regole pure dello stylist migrate da apps/api/src/services/outfitRules.ts.
import '../models.dart';
import 'weather.dart';

class LayeringRules {
  const LayeringRules({
    required this.band,
    required this.temperatureC,
    required this.minCapospallaC,
    required this.escursioneC,
    required this.warmthMin,
    required this.warmthMax,
    required this.outerwear,
    required this.pioggia,
    required this.neve,
    required this.strati,
    required this.capospallaPerFreddo,
    required this.stratoRimovibile,
    required this.perOccasione,
    required this.occasione,
  });

  final String? band;
  final int? temperatureC;
  final int? minCapospallaC;
  final int? escursioneC;
  final int warmthMin;
  final int warmthMax;
  final String outerwear;
  final bool pioggia;
  final bool neve;
  final bool strati;
  final bool capospallaPerFreddo;
  final bool stratoRimovibile;
  final bool perOccasione;
  final String? occasione;

  Map<String, dynamic> toJson() => {
        'band': band,
        'temperatureC': temperatureC,
        'minCapospallaC': minCapospallaC,
        'escursioneC': escursioneC,
        'warmthMin': warmthMin,
        'warmthMax': warmthMax,
        'outerwear': outerwear,
        'pioggia': pioggia,
        'neve': neve,
        'strati': strati,
        'capospallaPerFreddo': capospallaPerFreddo,
        'stratoRimovibile': stratoRimovibile,
        'perOccasione': perOccasione,
        'occasione': occasione,
      };
}

const _snowCodes = <int>{71, 73, 75, 77, 85, 86};

/// Arrotonda come Math.round di JavaScript (le metà verso +∞: -1,5 → -1), non come num.round
/// di Dart (le metà lontano da zero: -1,5 → -2), così i risultati restano uguali all'oracolo TypeScript.
int _jsRound(double value) => (value + 0.5).floor();

LayeringRules layeringRules(WeatherSummary? weather) {
  final w = weatherForRules(weather);
  if (w == null) {
    return const LayeringRules(
      band: null,
      temperatureC: null,
      minCapospallaC: null,
      escursioneC: null,
      warmthMin: 1,
      warmthMax: 5,
      outerwear: 'facoltativo',
      pioggia: false,
      neve: false,
      strati: false,
      capospallaPerFreddo: false,
      stratoRimovibile: false,
      perOccasione: false,
      occasione: null,
    );
  }

  final temp = _jsRound((w.eventApparentMinC + w.eventApparentMaxC) / 2);
  late final String band;
  var warmthMin = 1;
  late final int warmthMax;
  if (temp >= 25) {
    band = 'caldo';
    warmthMax = 3;
  } else if (temp >= 18) {
    band = 'tiepido';
    warmthMax = 4;
  } else if (temp >= 12) {
    band = 'mite';
    warmthMax = 5;
    if (temp < 15) warmthMin = 2;
  } else {
    band = 'freddo';
    warmthMin = 2;
    warmthMax = 5;
  }

  final layers = w.swingMinC < 15;
  final coatMin = w.source == 'attuale' ? w.eventApparentMinC : w.swingMinC;
  final coldNeedsCoat = coatMin < 10;
  final rain = w.weatherCode >= 61 || w.precipitationProbability >= 50;
  final snow = _snowCodes.contains(w.weatherCode);
  final outerwear = coldNeedsCoat || rain
      ? 'obbligatorio'
      : coatMin >= 25
          ? 'escluso'
          : 'facoltativo';
  final event = weather?.event;
  final occasion = (w.source == 'selettore' || w.source == 'testo') &&
          event != null &&
          event.label.isNotEmpty &&
          !event.label.startsWith('oggi')
      ? event.label
      : null;

  return LayeringRules(
    band: band,
    temperatureC: temp,
    minCapospallaC: coatMin,
    escursioneC: w.rangeC,
    warmthMin: warmthMin,
    warmthMax: warmthMax,
    outerwear: outerwear,
    pioggia: rain,
    neve: snow,
    strati: layers,
    capospallaPerFreddo: coldNeedsCoat,
    stratoRimovibile: layers && w.rangeC >= 8,
    perOccasione: w.source == 'selettore' || w.source == 'testo',
    occasione: occasion,
  );
}

bool fitsWeather(Item item, LayeringRules rules) {
  if (item.category == 'accessory' || item.category == 'bag') return true;
  if (item.category == 'outerwear' && rules.outerwear == 'escluso') return false;
  const maxWarmthCategories = {'top', 'bottom', 'dress', 'outerwear', 'shoes'};
  const minWarmthCategories = {'bottom', 'dress', 'outerwear', 'shoes'};
  if (maxWarmthCategories.contains(item.category) && item.warmth > rules.warmthMax) return false;
  if (minWarmthCategories.contains(item.category) && item.warmth < rules.warmthMin) return false;
  return true;
}

class Eligibility {
  const Eligibility({required this.eligible, required this.warnings, required this.rescuedIds, required this.rules});
  final List<Item> eligible;
  final List<String> warnings;
  final List<String> rescuedIds;
  final LayeringRules rules;

  Map<String, dynamic> toJson() => {
        'eligible': eligible.map((item) => {
              'id': item.id,
              'name': item.name,
              'category': item.category,
              'warmth': item.warmth,
            }).toList(),
        'warnings': warnings,
        'rescuedIds': rescuedIds,
        'rules': rules.toJson(),
      };
}

int _warmthDistance(Item item, LayeringRules rules) {
  if (item.warmth > rules.warmthMax) return item.warmth - rules.warmthMax;
  if (item.warmth < rules.warmthMin) return rules.warmthMin - item.warmth;
  return 0;
}

/// Il capo col calore più vicino all'intervallo (a parità il più leggero, poi il primo dell'elenco).
/// Scansione lineare invece di sort: List.sort di Dart non è stabile, Array.sort di TypeScript sì.
Item _closestWarmth(List<Item> items, LayeringRules rules) {
  var best = items.first;
  for (final item in items.skip(1)) {
    final distance = _warmthDistance(item, rules).compareTo(_warmthDistance(best, rules));
    if (distance < 0 || (distance == 0 && item.warmth < best.warmth)) best = item;
  }
  return best;
}

Eligibility selectEligible(List<Item> wardrobe, LayeringRules rules) {
  final eligible = wardrobe.where((item) => fitsWeather(item, rules)).toList();
  final warnings = <String>[];
  final rescuedIds = <String>[];
  bool hasCategory(String category) => eligible.any((item) => item.category == category);

  final shoes = wardrobe.where((item) => item.category == 'shoes').toList();
  if (shoes.isNotEmpty && !hasCategory('shoes')) {
    final best = _closestWarmth(shoes, rules);
    eligible.add(best);
    rescuedIds.add(best.id);
    warnings.add('Nessuna delle tue scarpe è davvero adatta a ${rules.temperatureC} °C: le più vicine sono «${best.name}».');
  }

  if (rules.outerwear == 'obbligatorio' && !hasCategory('outerwear')) {
    final coats = wardrobe.where((item) => item.category == 'outerwear').toList();
    final best = coats.isNotEmpty ? _closestWarmth(coats, rules) : null;
    if (best != null && _warmthDistance(best, rules) <= 1) {
      eligible.add(best);
      rescuedIds.add(best.id);
      final reason = [
        if (rules.capospallaPerFreddo) '${rules.minCapospallaC} °C',
        if (rules.pioggia) rules.neve ? 'neve' : 'pioggia',
      ].join(' e ');
      final where = rules.capospallaPerFreddo ? '' : ' a ${rules.temperatureC} °C';
      final when = rules.occasione == null ? 'Oggi' : 'Per ${rules.occasione}';
      warnings.add('$when serve un capospalla ($reason) e nessuno dei tuoi è davvero adatto$where: il più vicino è «${best.name}».');
    } else if (best != null) {
      final when = rules.occasione == null ? 'Oggi' : 'Per ${rules.occasione}';
      final temperature = '${rules.temperatureC} °C';
      final message = rules.neve
          ? '$when nevica: nessun tuo capospalla è adatto a $temperature, copriti con quello che hai.'
          : rules.pioggia
              ? '$when piove: nessun tuo capospalla è adatto a $temperature, porta un ombrello.'
              : '$when servirebbe un capospalla (${[if (rules.capospallaPerFreddo) '${rules.minCapospallaC} °C', if (rules.pioggia) rules.neve ? 'neve' : 'pioggia'].join(' e ')}), ma nessuno dei tuoi è adatto.';
      rules = LayeringRules(
        band: rules.band,
        temperatureC: rules.temperatureC,
        minCapospallaC: rules.minCapospallaC,
        escursioneC: rules.escursioneC,
        warmthMin: rules.warmthMin,
        warmthMax: rules.warmthMax,
        outerwear: 'facoltativo',
        pioggia: rules.pioggia,
        neve: rules.neve,
        strati: rules.strati,
        capospallaPerFreddo: rules.capospallaPerFreddo,
        stratoRimovibile: rules.stratoRimovibile,
        perOccasione: rules.perOccasione,
        occasione: rules.occasione,
      );
      warnings.add(message);
    } else {
      final reason = [
        if (rules.capospallaPerFreddo) '${rules.minCapospallaC} °C',
        if (rules.pioggia) rules.neve ? 'neve' : 'pioggia',
      ].join(' e ');
      final when = rules.occasione == null ? 'Oggi' : 'Per ${rules.occasione}';
      warnings.add('$when servirebbe un capospalla ($reason), ma non ne trovo nel tuo armadio.');
    }
  }
  return Eligibility(eligible: eligible, warnings: warnings, rescuedIds: rescuedIds, rules: rules);
}
