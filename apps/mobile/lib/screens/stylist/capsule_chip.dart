import 'package:flutter/material.dart';

import '../../models.dart';
import '../../stylist/capsule.dart';

/// «Capsula: Ufficio» (o «Capsula: tutto l'armadio»): apre la scelta della capsula. Compare solo se ci sono
/// capsule da scegliere.
class StylistCapsuleChip extends StatelessWidget {
  const StylistCapsuleChip({super.key, required this.capsules, required this.active, required this.onPressed});

  final List<Capsule> capsules;

  /// La capsula scelta per lo stylist, se c'è.
  final Capsule? active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (capsules.isEmpty) return const SizedBox.shrink();
    final capsule = active;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ActionChip(
          key: const ValueKey('capsula-scelta'),
          avatar: const Icon(Icons.workspaces_outline, size: 18),
          label: Text(capsule == null ? 'Capsula: tutto l\'armadio' : 'Capsula: ${capsule.name}'),
          onPressed: onPressed,
        ),
      ),
    );
  }
}

/// Il contenuto della scelta della capsula: chiude con `(id: …)`, con id null per «Tutto l'armadio». Il foglio
/// lo apre la schermata (con il movimento ridotto se serve).
class CapsuleChoiceSheet extends StatelessWidget {
  const CapsuleChoiceSheet({super.key, required this.capsules, required this.selectedId});

  final List<Capsule> capsules;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: const Text('Tutto l\'armadio'),
            trailing: selectedId == null ? const Icon(Icons.check) : null,
            onTap: () => Navigator.of(context).pop((id: null)),
          ),
          for (final capsule in capsules)
            ListTile(
              title: Text(capsule.name),
              subtitle: Text([
                capsule.itemIds.length == 1 ? '1 capo' : '${capsule.itemIds.length} capi',
                if (capsule.hasDates) capsuleDatesText(capsule),
              ].join(' · ')),
              trailing: selectedId == capsule.id ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop((id: capsule.id)),
            ),
        ]),
      ),
    );
  }
}
