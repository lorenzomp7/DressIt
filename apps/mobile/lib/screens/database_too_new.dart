import 'package:flutter/material.dart';

import '../storage/migrations.dart';

/// Mostra [child] (l'armadio) finché non si sa che il database è più nuovo dell'app: allora mostra
/// [DatabaseTooNewScreen] al posto suo. Ogni altro errore di apertura resta alle schermate, come prima.
class DatabaseGate extends StatefulWidget {
  const DatabaseGate({super.key, required this.ready, required this.child});

  final Future<Object?> ready;
  final Widget child;

  @override
  State<DatabaseGate> createState() => _DatabaseGateState();
}

class _DatabaseGateState extends State<DatabaseGate> {
  DatabaseTooNewException? _tooNew;

  @override
  void initState() {
    super.initState();
    // L'errore è sempre gestito qui: niente errori non gestiti.
    widget.ready.then<void>(
      (_) {},
      onError: (Object e) {
        if (e is DatabaseTooNewException && mounted) {
          setState(() => _tooNew = e);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tooNew = _tooNew;
    return tooNew == null
        ? widget.child
        : DatabaseTooNewScreen(exception: tooNew);
  }
}

/// «Questa versione di DressIt è più vecchia dei tuoi dati»: nessun pulsante, nessuna rete, niente è toccato.
class DatabaseTooNewScreen extends StatelessWidget {
  const DatabaseTooNewScreen({super.key, required this.exception});

  final DatabaseTooNewException exception;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.system_update_outlined,
                  size: 56,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  'Questa versione di DressIt è più vecchia dei tuoi dati',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  'I tuoi capi sono stati salvati da una versione più recente di DressIt '
                  '(archivio versione ${exception.found}; questa app legge fino alla ${exception.supported}). '
                  'Per non rovinarli, DressIt non li apre e non li modifica. '
                  'Installa di nuovo la versione più recente di DressIt: ritroverai tutto com\'era.',
                  style: theme.textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
