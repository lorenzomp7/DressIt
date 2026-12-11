import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../storage/local_looks_repository.dart';
import 'look.dart';
import 'undo_snackbar.dart';
import 'week_plan.dart';

/// I look salvati sul telefono: i preferiti in cima, poi i più recenti. Se ne crea uno dal titolo e poi si
/// scelgono i capi; dallo stylist se ne salva uno già composto.
class LooksScreen extends StatefulWidget {
  const LooksScreen({super.key});

  @override
  State<LooksScreen> createState() => LooksScreenState();
}

class LooksScreenState extends State<LooksScreen> {
  late LocalLooksRepository _looks;
  bool _started = false;
  List<Look>? _list;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _looks = ServicesScope.of(context).looks;
    if (!_started) {
      _started = true;
      reload();
    }
  }

  /// Rilegge i look: chiamata quando la scheda diventa visibile e al ritorno da un look.
  Future<void> reload() async {
    try {
      final list = await _looks.listLooks();
      if (!mounted) return;
      setState(() {
        _list = list;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Impossibile leggere i look.');
    }
  }

  Future<void> _create() async {
    final title = await askLookTitle(context, heading: 'Nuovo look', confirmLabel: 'Crea');
    if (title == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final look = await _looks.createLook(title: title);
      if (!mounted) return;
      await _open(look.id);
    } on LookException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
    }
  }

  Future<void> _openWeek() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WeekPlanScreen()));
    if (mounted) await reload();
  }

  Future<void> _open(String id) async {
    final deleted =
        await Navigator.of(context).push<DeletedLook>(MaterialPageRoute(builder: (_) => LookScreen(lookId: id)));
    if (!mounted) return;
    if (deleted != null) showLookDeletedSnackBar(context, deleted, onRestored: reload);
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final list = _list;
    final List<Widget> body;
    if (list == null) {
      body = [
        if (_error != null)
          Text(_error!, style: TextStyle(color: theme.colorScheme.error))
        else
          const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator())),
      ];
    } else if (list.isEmpty) {
      body = [
        Container(
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outline, width: 2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(children: [
            Icon(Icons.layers_outlined, size: 40, color: muted),
            const SizedBox(height: 12),
            const Text('Non hai ancora look', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Crea un look con i capi del tuo armadio, oppure salva una proposta dello stylist.',
                textAlign: TextAlign.center, style: TextStyle(color: muted)),
            const SizedBox(height: 16),
            FilledButton(onPressed: _create, child: const Text('Crea il primo look')),
          ]),
        ),
      ];
    } else {
      body = [
        for (final look in list)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(look.favourite ? Icons.star : Icons.layers_outlined,
                  semanticLabel: look.favourite ? 'Preferito' : null),
              title: Text(look.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${look.items.length == 1 ? '1 capo' : '${look.items.length} capi'}'
                '${look.source == lookSourceStylist ? ' · dallo stylist' : ''}',
                style: TextStyle(color: muted),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(look.id),
            ),
          ),
      ];
    }
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Expanded(
              child: Text('Look', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
            ),
            IconButton(tooltip: 'Pianifica la settimana', icon: const Icon(Icons.calendar_month_outlined), onPressed: _openWeek),
            if (list != null && list.isNotEmpty)
              IconButton(tooltip: 'Nuovo look', icon: const Icon(Icons.add), onPressed: _create),
          ]),
          const SizedBox(height: 16),
          ...body,
        ],
      ),
    );
  }
}
