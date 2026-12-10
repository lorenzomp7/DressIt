// Calore suggerito per un capo nuovo, dalla categoria e dal tipo. Serve solo ad «Aggiungi capi»:
// i capi già salvati non cambiano mai e l'utente può sempre correggere il valore.
import '../models.dart';

/// Il calore (da 1 leggerissimo a 5 molto pesante) per tipo di capo. I nomi sono quelli di
/// [subcategoryKey]: minuscoli, spazi singoli.
const _warmthByType = <String, int>{
  'canotta': 1,
  'shorts': 1,
  'sandali': 1,
  't-shirt': 2,
  'polo': 2,
  'camicia': 2,
  'gonna': 2,
  'felpa': 3,
  'jeans': 3,
  'pantaloni': 3,
  'scarpe': 3,
  'maglione': 4,
  'giacca': 4,
  'trench': 4,
  'stivaletti': 4,
  'piumino': 5,
  'cappotto': 5,
  'parka': 5,
};

/// Senza un tipo noto: 3 per ogni categoria, capispalla compresi.
int suggestedWarmth(String category, String subcategory) {
  final byType = _warmthByType[subcategoryKey(subcategory)];
  if (byType != null) return byType;
  return 3;
}
