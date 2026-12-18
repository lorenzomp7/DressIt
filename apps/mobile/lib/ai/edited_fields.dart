// Quali campi della proposta dell'AI l'utente ha poi corretto. Serve a una sola cosa: le statistiche «Proposte
// dalla foto». Tornare al valore proposto non conta come correzione.
import '../models.dart';
import '../stylist/colour_harmony.dart';

/// I campi di [item] diversi dalla proposta [ai] (il JSON di `ai_attributes`), in ordine alfabetico:
/// `category` (uguaglianza), `subcategory` (minuscolo, senza spazi ai lati) e `colour` (la famiglia di
/// colore del capo, come la mostra l'app). Solo i campi presenti nella proposta.
List<String> editedFieldsFor(Map<String, Object?>? ai, Item item) {
  if (ai == null) return const [];
  final edited = <String>[];
  final category = ai['category'];
  if (category is String && category != item.category) edited.add('category');
  final subcategory = ai['subcategory'];
  if (subcategory is String && subcategory.trim().toLowerCase() != item.subcategory.trim().toLowerCase()) {
    edited.add('subcategory');
  }
  final colour = ai['colour'];
  if (colour is String && colour != colourFamilyOf(item)?.family.label) edited.add('colour');
  edited.sort();
  return edited;
}
