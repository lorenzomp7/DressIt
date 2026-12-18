// Da una foto a «categoria e tipo proposti»: le etichette di ML Kit (sul telefono) si traducono nelle
// categorie e nei tipi che l'app già usa. Il colore resta quello calcolato dai pixel (photo_color.dart).
// La proposta non decide niente: in «Aggiungi» l'utente la controlla e la corregge.
import 'dart:async';
import 'dart:typed_data';

import '../stylist/colour_harmony.dart';
import 'ai_channel.dart';

/// Sotto questa confidenza (0-1) un'etichetta non conta.
const minLabelConfidence = 0.5;

/// Quante etichette si salvano al massimo in `ai_attributes`.
const maxStoredLabels = 5;

/// Da dove viene la proposta: scritto in `ai_attributes`.
const aiAttributesSource = 'mlkit-image-labeling-17.0.9';

/// Le sole etichette di ML Kit utili ai vestiti, con la categoria e il tipo dell'app. [specificity]: più è
/// alta più l'etichetta è precisa («Sneakers» batte «Shoe»). Tutto il resto (Person, Selfie, Hand…) si scarta.
const clothingLabels = <String, ({String category, String subcategory, int specificity})>{
  'Jeans': (category: 'bottom', subcategory: 'jeans', specificity: 3),
  'Shorts': (category: 'bottom', subcategory: 'shorts', specificity: 3),
  'Leggings': (category: 'bottom', subcategory: 'leggings', specificity: 3),
  'Tights': (category: 'bottom', subcategory: 'collant', specificity: 2),
  'Dress': (category: 'dress', subcategory: 'vestito', specificity: 2),
  'Gown': (category: 'dress', subcategory: 'abito lungo', specificity: 3),
  'Sari': (category: 'dress', subcategory: 'sari', specificity: 3),
  'Jacket': (category: 'outerwear', subcategory: 'giacca', specificity: 2),
  'Blazer': (category: 'outerwear', subcategory: 'blazer', specificity: 3),
  'Outerwear': (category: 'outerwear', subcategory: '', specificity: 1),
  'Tuxedo': (category: 'outerwear', subcategory: 'smoking', specificity: 3),
  'Jersey': (category: 'top', subcategory: 'maglia', specificity: 2),
  'Polo': (category: 'top', subcategory: 'polo', specificity: 3),
  'Shoe': (category: 'shoes', subcategory: 'scarpe', specificity: 1),
  'Sneakers': (category: 'shoes', subcategory: 'sneakers', specificity: 3),
  'Hat': (category: 'accessory', subcategory: 'cappello', specificity: 2),
  'Cap': (category: 'accessory', subcategory: 'cappellino', specificity: 3),
  'Beanie': (category: 'accessory', subcategory: 'berretto', specificity: 3),
  'Scarf': (category: 'accessory', subcategory: 'sciarpa', specificity: 3),
  'Tie': (category: 'accessory', subcategory: 'cravatta', specificity: 3),
  'Sunglasses': (category: 'accessory', subcategory: 'occhiali da sole', specificity: 3),
  'Glasses': (category: 'accessory', subcategory: 'occhiali', specificity: 2),
  'Necklace': (category: 'accessory', subcategory: 'collana', specificity: 3),
  'Bracelet': (category: 'accessory', subcategory: 'bracciale', specificity: 3),
  'Bangle': (category: 'accessory', subcategory: 'bracciale rigido', specificity: 3),
  'Ring': (category: 'accessory', subcategory: 'anello', specificity: 3),
  'Jewellery': (category: 'accessory', subcategory: 'gioiello', specificity: 1),
  'Handbag': (category: 'bag', subcategory: 'borsa', specificity: 3),
  'Bag': (category: 'bag', subcategory: 'borsa', specificity: 1),
  'Umbrella': (category: 'accessory', subcategory: 'ombrello', specificity: 3),
};

/// Quello che la foto suggerisce. [labels] sono solo le etichette dei vestiti con confidenza sufficiente,
/// dalla più sicura.
class GarmentSuggestion {
  const GarmentSuggestion({this.category, this.subcategory, this.colour, this.labels = const []});
  final String? category;
  final String? subcategory;
  final ColourFamily? colour;
  final List<ImageLabel> labels;

  /// La proposta com'è stata fatta, da salvare in `items.ai_attributes` (JSON): niente foto, percorsi né
  /// etichette che non siano di vestiti, al massimo [maxStoredLabels] etichette.
  Map<String, Object?> toAiAttributes() => {
        'v': 1,
        'source': aiAttributesSource,
        if (category != null) 'category': category,
        if (subcategory != null) 'subcategory': subcategory,
        // Il colore viene dai pixel della foto, non da ML Kit: `source` vale solo per le etichette.
        if (colour != null) 'colour': colour!.label,
        if (colour != null) 'colour_source': 'pixels',
        'labels': [
          for (final l in labels.take(maxStoredLabels))
            {'label': l.text, 'confidence': (l.confidence * 100).round() / 100},
        ],
      };
}

/// La proposta dalle etichette di ML Kit. Pura: conta solo ciò che sta in [clothingLabels] con confidenza
/// almeno [minLabelConfidence]. Vince l'etichetta più specifica, poi la più sicura, poi l'ordine alfabetico.
/// Il colore, se c'è [dominantColor] (il segnaposto della foto), è la sua famiglia.
GarmentSuggestion suggestFromLabels(List<ImageLabel> labels, {int? dominantColor}) {
  final kept = [
    for (final l in labels)
      if (clothingLabels.containsKey(l.text) && l.confidence >= minLabelConfidence) l,
  ];
  int byConfidence(ImageLabel a, ImageLabel b) {
    final c = b.confidence.compareTo(a.confidence);
    return c != 0 ? c : a.text.compareTo(b.text);
  }

  final best = [...kept]..sort((a, b) {
      final s = clothingLabels[b.text]!.specificity.compareTo(clothingLabels[a.text]!.specificity);
      return s != 0 ? s : byConfidence(a, b);
    });
  final colour = dominantColor == null ? null : colourFamilyFromArgb(dominantColor);
  final sortedLabels = [...kept]..sort(byConfidence);
  if (best.isEmpty) return GarmentSuggestion(colour: colour);
  final winner = clothingLabels[best.first.text]!;
  return GarmentSuggestion(
    category: winner.category,
    // «Outerwear» non dice il tipo: senza tipo non c'è nessuna proposta da correggere.
    subcategory: winner.subcategory.isEmpty ? null : winner.subcategory,
    colour: colour,
    labels: sortedLabels,
  );
}

/// Chiede le etichette alla [source] e ne ricava la proposta, senza mai bloccare «Aggiungi».
class GarmentLabeler {
  const GarmentLabeler(this.source, {this.timeout = const Duration(seconds: 5)});
  final ImageLabelSource source;
  final Duration timeout;

  /// La proposta per la foto, o null se la sorgente fallisce, non risponde entro [timeout] o la foto non
  /// mostra nessun capo riconosciuto (in quel caso non c'è niente da proporre né da salvare).
  Future<GarmentSuggestion?> suggest(Uint8List jpeg, {int? dominantColor}) async {
    try {
      final labels = await source.labels(jpeg).timeout(timeout);
      final suggestion = suggestFromLabels(labels, dominantColor: dominantColor);
      return suggestion.category == null ? null : suggestion;
    } catch (_) {
      return null;
    }
  }
}
