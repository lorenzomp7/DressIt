import 'package:flutter/material.dart';

import '../../models.dart';
import '../../stylist/colour_harmony.dart';
import '../../widgets/colour_family_picker.dart';
import 'add_upload.dart' show splitList;

/// Editor compatto dei dati del capo. Fantasia e tag restano nella scheda del capo.
class AddReviewForm extends StatelessWidget {
  const AddReviewForm({
    super.key,
    required this.draft,
    required this.name,
    required this.subcategory,
    required this.colors,
    required this.material,
    required this.enabled,
    required this.onChanged,
    required this.onWarmthChanged,
    this.suggested = false,
  });
  final Item draft;
  final TextEditingController name;
  final TextEditingController subcategory;
  final TextEditingController colors;
  final TextEditingController material;

  /// false mentre si salva o si elimina.
  final bool enabled;

  /// Riceve la bozza aggiornata a ogni modifica (anche dei campi di testo, che stanno nei controller).
  final ValueChanged<Item> onChanged;

  /// L'utente ha scelto il calore: da qui in poi non si aggiorna più da solo.
  final ValueChanged<int> onWarmthChanged;

  /// Categoria e tipo sono stati proposti dalla foto: si dice di controllarli.
  final bool suggested;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // Un valore che non è fra le voci farebbe fallire il menu: diventa «nessuna scelta».
    final category = categoryLabels.containsKey(draft.category) ? draft.category : null;
    final formality = formalityLabels.containsKey(draft.formality) ? draft.formality : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledField(
          'Nome',
          TextField(
            controller: name,
            enabled: enabled,
            decoration: InputDecoration(
              errorText: name.text.trim().isEmpty ? 'Il nome non può essere vuoto.' : null,
            ),
            onChanged: (_) => onChanged(draft),
          ),
        ),
        if (suggested)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              liveRegion: true,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.auto_awesome_outlined, size: 16, color: muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Categoria e tipo proposti dalla foto: controllali',
                      key: const ValueKey('proposti-dalla-foto'), style: TextStyle(fontSize: 12, color: muted)),
                ),
              ]),
            ),
          ),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: LabeledField(
              'Categoria',
              DropdownButtonFormField<String>(
                initialValue: category,
                isExpanded: true,
                items: [
                  for (final e in categoryLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: enabled
                    ? (v) {
                        if (v != null) onChanged(draft.copyWith(category: v));
                      }
                    : null,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: LabeledField(
                'Tipo', TextField(controller: subcategory, enabled: enabled, onChanged: (_) => onChanged(draft))),
          ),
        ]),
        LabeledField('Colori (separati da virgola)',
            TextField(controller: colors, enabled: enabled, onChanged: (_) => onChanged(draft))),
        ColourFamilyPicker(
          enabled: enabled,
          current: colourFamilyOf(draft.copyWith(colors: splitList(colors.text))),
          onSelected: (family) {
            colors.text = withMainColour(splitList(colors.text), family).join(', ');
            onChanged(draft);
          },
        ),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: LabeledField(
                'Materiale', TextField(controller: material, enabled: enabled, onChanged: (_) => onChanged(draft))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: LabeledField(
              'Stile',
              DropdownButtonFormField<String>(
                initialValue: formality,
                isExpanded: true,
                items: [
                  for (final e in formalityLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: enabled
                    ? (v) {
                        if (v != null) onChanged(draft.copyWith(formality: v));
                      }
                    : null,
              ),
            ),
          ),
        ]),
        LabeledField(
          'Stagioni',
          group: true,
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in seasonLabels.entries)
              FilterChip(
                label: Text(e.value),
                selected: draft.seasons.contains(e.key),
                onSelected: enabled
                    ? (on) => onChanged(draft.copyWith(
                        seasons: on ? [...draft.seasons, e.key] : draft.seasons.where((s) => s != e.key).toList()))
                    : null,
              ),
          ]),
        ),
        LabeledField(
          'Calore',
          group: true,
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              for (var w = 1; w <= 5; w++)
                ButtonSegment<int>(value: w, label: Text('$w'), tooltip: 'Calore $w su 5'),
            ],
            selected: {draft.warmth.clamp(1, 5)},
            onSelectionChanged: enabled ? (s) => onWarmthChanged(s.first) : null,
          ),
        ),
        Text('Calore: 1 molto leggero, 5 molto pesante. Si imposta da solo in base al tipo di capo, finché non lo cambi tu.',
            style: TextStyle(fontSize: 12, color: muted)),
        const SizedBox(height: 4),
        Text('Fantasia e tag si cambiano dalla scheda del capo, nell\'armadio.',
            style: TextStyle(fontSize: 12, color: muted)),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Etichetta sopra un campo. Per TalkBack l'etichetta si unisce al campo, che viene letto con il suo nome.
/// In un gruppo di controlli ([group], le stagioni) si unirebbero tutti in uno: l'etichetta resta un testo
/// a sé, letto subito prima dei controlli, ognuno selezionabile da solo.
class LabeledField extends StatelessWidget {
  const LabeledField(this.label, this.child, {this.group = false});
  final String label;
  final Widget child;
  final bool group;

  @override
  Widget build(BuildContext context) {
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(),
            // Letta in maiuscolo verrebbe sillabata: al lettore di schermo va l'etichetta normale.
            semanticsLabel: label,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.6,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 6),
        child,
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: group
          ? Semantics(container: true, explicitChildNodes: true, child: column)
          : MergeSemantics(child: column),
    );
  }
}
