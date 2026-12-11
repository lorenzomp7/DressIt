import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_info.dart';

/// Informazioni: versione, crediti, sito, privacy e contatto. Gli indirizzi si possono selezionare e copiare
/// (l'app non apre link esterni: niente dipendenze in più).
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Informazioni')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('DressIt', style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('Versione $appVersion', style: TextStyle(color: muted)),
            const SizedBox(height: 16),
            const Text('Tutto resta sul tuo telefono: niente account, niente server.'),
            const SizedBox(height: 24),
            const _Entry(label: weatherCredits, value: weatherCreditsUrl),
            const _Entry(label: 'Sito', value: siteUrl),
            const _Entry(label: 'Informativa privacy', value: privacyUrl),
            const _Entry(label: 'Contatto', value: contactEmail),
          ],
        ),
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.label, required this.value});

  final String label;
  final String value;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: value));
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(const SnackBar(content: Text('Copiato')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                SelectableText(value, style: TextStyle(color: theme.colorScheme.onSurface)),
              ],
            ),
          ),
          // Il testo visibile resta «Copia»; per lo screen reader ogni pulsante dice cosa copia.
          Semantics(
            container: true,
            button: true,
            label: 'Copia $label',
            excludeSemantics: true,
            onTap: () => _copy(context),
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => _copy(context),
              child: const Text('Copia'),
            ),
          ),
        ],
      ),
    );
  }
}
