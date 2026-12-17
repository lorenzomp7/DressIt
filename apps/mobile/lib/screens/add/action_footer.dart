import 'package:flutter/material.dart';

/// Pulsanti fissi in fondo alla schermata, sopra la tastiera: l'azione principale a destra.
class AddActionFooter extends StatelessWidget {
  const AddActionFooter({
    required this.primaryLabel,
    required this.primaryIcon,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.secondaryIcon,
    required this.onSecondary,
    required this.busy,
  });
  final String primaryLabel;
  final IconData? primaryIcon;

  /// null: pulsante disattivato.
  final VoidCallback? onPrimary;

  /// null: un solo pulsante.
  final String? secondaryLabel;
  final IconData? secondaryIcon;
  final VoidCallback? onSecondary;

  /// Operazione in corso: pulsanti disattivati e rotellina al posto del testo principale.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final secondary = secondaryLabel;
    final Widget primary = busy
        ? const FilledButton(
            onPressed: null,
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: 'Attendi'),
            ),
          )
        : FilledButton.icon(
            onPressed: onPrimary,
            icon: primaryIcon == null ? null : Icon(primaryIcon),
            label: Text(primaryLabel),
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outline)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(children: [
          if (secondary != null) ...[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy ? null : onSecondary,
                icon: secondaryIcon == null ? null : Icon(secondaryIcon),
                label: Text(secondary),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(child: primary),
        ]),
      ),
    );
  }
}
