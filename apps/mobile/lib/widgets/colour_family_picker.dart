import 'package:flutter/material.dart';

import '../stylist/colour_harmony.dart';

/// La riga «Colore principale»: 20 tondini colorati. La famiglia attuale è evidenziata (anche quando viene
/// solo dalla foto); un tocco la conferma o la cambia. Condivisa da Aggiungi (passo «Controlla») e dalla
/// scheda del capo. Nessuna animazione.
class ColourFamilyPicker extends StatelessWidget {
  const ColourFamilyPicker({super.key, required this.current, required this.onSelected, this.enabled = true});

  /// La famiglia attuale del capo (`colourFamilyOf` della bozza), o null.
  final ({ColourFamily family, ColourSource source})? current;
  final ValueChanged<ColourFamily> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final now = current;
    final caption = switch (now) {
      null => null,
      (:final family, source: ColourSource.testo) => 'Scelto: ${family.label}',
      (:final family, source: ColourSource.foto) =>
        'Dalla foto: ${family.label}. Tocca un colore per confermarlo.',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('COLORE PRINCIPALE',
              // Letta in maiuscolo verrebbe sillabata: al lettore di schermo va l'etichetta normale.
              semanticsLabel: 'Colore principale',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: 0.6, color: muted)),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final family in ColourFamily.values)
                _Dot(
                  family: family,
                  highlighted: now?.family == family,
                  selected: now?.family == family && now?.source == ColourSource.testo,
                  onTap: enabled ? () => onSelected(family) : null,
                ),
            ]),
          ),
          if (caption != null) ...[
            const SizedBox(height: 4),
            Text(caption, style: TextStyle(fontSize: 12, color: muted)),
          ],
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.family, required this.highlighted, required this.selected, required this.onTap});
  final ColourFamily family;

  /// Evidenziato a vista (anche il suggerimento dalla foto); [selected] vale per il lettore di schermo solo se salvato.
  final bool highlighted;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = Color(family.argb);
    // Spunta a contrasto con il colore del tondino: bianco o nero, il più contrastato (soglia di luminanza ~0,18).
    final tick = color.computeLuminance() > 0.179 ? Colors.black : Colors.white;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: 'Colore principale: ${family.label}',
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: family.label,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  // Il bordo serve per bianco e beige su sfondo chiaro.
                  border: Border.all(color: Theme.of(context).colorScheme.outline, width: highlighted ? 3 : 1),
                ),
                child: highlighted ? Icon(Icons.check, size: 18, color: tick) : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
