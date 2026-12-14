import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../storage/local_capsules_repository.dart';
import '../stylist/capsule.dart';
import '../wear_day.dart';
import 'undo_snackbar.dart';

String _countLabel(int n) => n == 1 ? '1 capo' : '$n capi';

/// Le capsule: gruppi di capi con un nome e, se si vuole, un periodo. Lo stylist può limitarsi a una capsula
/// (dalla scheda Stylist). Tutto resta sul telefono.
class CapsulesScreen extends StatefulWidget {
  const CapsulesScreen({super.key});

  @override
  State<CapsulesScreen> createState() => _CapsulesScreenState();
}

class _CapsulesScreenState extends State<CapsulesScreen> {
  late AppServices _services;
  bool _started = false;
  List<Capsule>? _list;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _services = ServicesScope.of(context);
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final list = await _services.capsules.listCapsules();
      if (!mounted) return;
      setState(() {
        _list = list;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Impossibile leggere le capsule.');
    }
  }

  Future<void> _edit(Capsule? capsule) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(builder: (_) => CapsuleEditScreen(capsule: capsule)));
    if (mounted) await _load();
  }

  Future<void> _delete(Capsule capsule) async {
    final messenger = ScaffoldMessenger.of(context);
    DeletedCapsule? deleted;
    try {
      deleted = await _services.capsules.removeCapsule(capsule.id);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Eliminazione non riuscita. Riprova.')));
      return;
    }
    if (!mounted) return;
    await _load();
    if (deleted == null || !mounted) return;
    final capsules = _services.capsules;
    final removed = deleted;
    await showUndoSnackBar(
      context,
      message: 'Capsula eliminata',
      restore: () => capsules.restoreCapsule(removed),
      purge: () async {},
      onRestored: _load,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final list = _list;
    final Widget body;
    if (list == null) {
      body = _error != null
          ? Text(_error!, style: TextStyle(color: theme.colorScheme.error))
          : const Center(child: CircularProgressIndicator());
    } else if (list.isEmpty) {
      body = Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outline, width: 2),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(children: [
          Icon(Icons.workspaces_outline, size: 40, color: muted),
          const SizedBox(height: 12),
          const Text('Non hai ancora capsule', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('Una capsula è un gruppo di capi (per esempio «Ufficio» o «Estate al mare»): lo stylist può usare solo quelli.',
              textAlign: TextAlign.center, style: TextStyle(color: muted)),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => _edit(null), child: const Text('Crea la prima capsula')),
        ]),
      );
    } else {
      body = Column(children: [
        for (final capsule in list)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.workspaces_outline),
              title: Text(capsule.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                [_countLabel(capsule.itemIds.length), if (capsule.hasDates) capsuleDatesText(capsule)].join(' · '),
                style: TextStyle(color: muted),
              ),
              trailing: IconButton(
                tooltip: 'Elimina la capsula ${capsule.name}',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(capsule),
              ),
              onTap: () => _edit(capsule),
            ),
          ),
      ]);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Capsule'),
        actions: [
          if (list != null && list.isNotEmpty)
            IconButton(tooltip: 'Nuova capsula', icon: const Icon(Icons.add), onPressed: () => _edit(null)),
        ],
      ),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [body])),
    );
  }
}

/// Crea o modifica una capsula: nome, date facoltative e capi.
class CapsuleEditScreen extends StatefulWidget {
  const CapsuleEditScreen({super.key, this.capsule});

  /// La capsula da modificare; null per crearne una nuova.
  final Capsule? capsule;

  @override
  State<CapsuleEditScreen> createState() => _CapsuleEditScreenState();
}

class _CapsuleEditScreenState extends State<CapsuleEditScreen> {
  late final TextEditingController _name = TextEditingController(text: widget.capsule?.name ?? '');
  late String? _startsOn = widget.capsule?.startsOn;
  late String? _endsOn = widget.capsule?.endsOn;
  late final Set<String> _chosen = {...?widget.capsule?.itemIds};
  List<Item>? _items;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadItems());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadItems() async {
    if (!mounted) return;
    try {
      final items = await WardrobeScope.of(context).listItems();
      if (!mounted) return;
      setState(() {
        _items = [...items]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Impossibile leggere l\'armadio.');
    }
  }

  String _show(String day) => '${day.substring(8, 10)}/${day.substring(5, 7)}/${day.substring(0, 4)}';

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final current = start ? _startsOn : _endsOn;
    final initial = current == null ? now : DateTime.parse(current);
    // I limiti devono includere la data già scelta (anche vecchia o lontana), altrimenti il selettore lancia.
    final limitFirst = DateTime(now.year - 1);
    final limitLast = DateTime(now.year + 5, 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: initial.isBefore(limitFirst) ? DateTime(initial.year, initial.month, initial.day) : limitFirst,
      lastDate: initial.isAfter(limitLast) ? DateTime(initial.year, initial.month, initial.day) : limitLast,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _startsOn = localDay(picked);
      } else {
        _endsOn = localDay(picked);
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final capsules = ServicesScope.of(context).capsules;
    setState(() => _saving = true);
    try {
      final existing = widget.capsule;
      final itemIds = _chosen.toList();
      if (existing == null) {
        await capsules.createCapsule(name: _name.text, startsOn: _startsOn, endsOn: _endsOn, itemIds: itemIds);
      } else {
        await capsules.updateCapsule(existing.id,
            name: _name.text, dates: (startsOn: _startsOn, endsOn: _endsOn), itemIds: itemIds);
      }
      if (!mounted) return;
      navigator.pop(true);
    } on CapsuleException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      if (mounted) setState(() => _saving = false);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: Text(widget.capsule == null ? 'Nuova capsula' : 'Modifica capsula')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(
            key: const ValueKey('capsula-nome'),
            controller: _name,
            maxLength: LocalCapsulesRepository.maxNameLength,
            decoration: const InputDecoration(labelText: 'Nome della capsula'),
          ),
          const SizedBox(height: 8),
          Text('Date (facoltative)', style: theme.textTheme.titleSmall),
          Text('Fuori da queste date lo stylist propone da tutto l\'armadio.', style: TextStyle(color: muted)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () => _pickDate(start: true),
              icon: const Icon(Icons.event),
              label: Text(_startsOn == null ? 'Dal…' : 'Dal ${_show(_startsOn!)}'),
            ),
            OutlinedButton.icon(
              onPressed: () => _pickDate(start: false),
              icon: const Icon(Icons.event),
              label: Text(_endsOn == null ? 'Al…' : 'Al ${_show(_endsOn!)}'),
            ),
            if (_startsOn != null || _endsOn != null)
              TextButton(
                onPressed: () => setState(() {
                  _startsOn = null;
                  _endsOn = null;
                }),
                child: const Text('Togli le date'),
              ),
          ]),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text('Capi (${_chosen.length})', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ),
          if (items == null)
            if (_error != null)
              Text(_error!, style: TextStyle(color: theme.colorScheme.error))
            else
              const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
          else if (items.isEmpty)
            Text('Non hai ancora capi nell\'armadio.', style: TextStyle(color: muted))
          else
            for (final item in items)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _chosen.contains(item.id),
                title: Text(item.name),
                subtitle: Text(categoryLabel(item.category)),
                onChanged: (on) => setState(() {
                  if (on ?? false) {
                    _chosen.add(item.id);
                  } else {
                    _chosen.remove(item.id);
                  }
                }),
              ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _saving ? null : _save, child: Text(widget.capsule == null ? 'Crea' : 'Salva')),
        ]),
      ),
    );
  }
}
