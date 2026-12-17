import 'package:flutter/material.dart';

import 'add_upload.dart';

/// Tre segmenti uguali e il testo «Passo N di 3»: il passo corrente si vede senza animazioni. Per i lettori
/// di schermo è un'unica etichetta, annunciata quando cambia.
class AddFlowProgress extends StatelessWidget {
  const AddFlowProgress({super.key, required this.step}) : assert(step >= 0 && step < 3);

  /// Passo corrente da 0 (Foto) a 2 (Salva: capi salvati).
  final int step;

  static const _titles = ['Foto', 'Controlla i dati', 'Salva'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = _titles[step];
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Passo ${step + 1} di 3: $title',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: i <= step ? scheme.primary : scheme.outline,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 8),
            Text('Passo ${step + 1} di 3 · $title', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

class AddStepHeader extends StatelessWidget {
  const AddStepHeader({required this.step});
  final AddStep step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Aggiungi capi', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          AddFlowProgress(step: step.index),
        ],
      ),
    );
  }
}
