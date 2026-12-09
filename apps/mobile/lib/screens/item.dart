import 'package:flutter/material.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../widgets/item_card.dart';

List<String> _splitList(String v) => v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

/// Scheda del capo: modifica dei dati riconosciuti dall'AI, eliminazione e «Non abbinare con…».
class ItemScreen extends StatefulWidget {
  const ItemScreen({super.key, required this.itemId});
  final String itemId;

  @override
  State<ItemScreen> createState() => _ItemScreenState();
}

class _ItemScreenState extends State<ItemScreen> {
  Item? _item;
  Item? _draft;
  String? _error;
  bool _saving = false;
  bool _saved = false;
  final _name = TextEditingController();
  final _subcategory = TextEditingController();
  final _colors = TextEditingController();
  final _material = TextEditingController();
  final _pattern = TextEditingController();
  final _tags = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_item == null && _error == null) _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _subcategory, _colors, _material, _pattern, _tags]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(Item i) {
    _item = i;
    _draft = i;
    _name.text = i.name;
    _subcategory.text = i.subcategory;
    _colors.text = i.colors.join(', ');
    _material.text = i.material;
    _pattern.text = i.pattern;
    _tags.text = i.tags.join(', ');
  }

  Future<void> _load() async {
    try {
      final i = await Session.of(context).api.getItem(widget.itemId);
      if (mounted) setState(() => _fill(i));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _set(Item Function(Item d) change) => setState(() {
        _saved = false;
        _draft = change(_draft!);
      });

  Future<void> _save() async {
    final draft = _draft!.copyWith(
      name: _name.text.trim(),
      subcategory: _subcategory.text.trim(),
      colors: _splitList(_colors.text),
      material: _material.text.trim(),
      pattern: _pattern.text.trim(),
      tags: _splitList(_tags.text),
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await Session.of(context).api.updateItem(draft);
      if (mounted) {
        setState(() {
          _fill(updated);
          _saved = true;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final item = _item!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Eliminare il capo?'),
        content: Text('Eliminare "${item.name}" dal tuo armadio?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Elimina')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await Session.of(context).api.deleteItem(item.id);
      if (mounted) Navigator.of(context).pop();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = _item;
    final draft = _draft;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Capo'),
        actions: [
          if (item != null)
            TextButton.icon(
              onPressed: _delete,
              icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
              label: Text('Elimina', style: TextStyle(color: theme.colorScheme.error)),
            ),
        ],
      ),
      body: item == null || draft == null
          ? Center(
              child: _error != null
                  ? Text(_error!, style: TextStyle(color: theme.colorScheme.error))
                  : const CircularProgressIndicator(),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    height: MediaQuery.sizeOf(context).height * 0.45,
                    child: ItemImage(
                        url: item.imageUrl, label: item.name, fit: BoxFit.contain, dominantColor: item.dominantColor),
                  ),
                ),
                const SizedBox(height: 12),
                if (item.description.isNotEmpty)
                  Text(item.description, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 16),
                _Field('Nome', TextField(controller: _name, onChanged: (_) => _set((d) => d))),
                Row(children: [
                  Expanded(
                    child: _Field(
                      'Categoria',
                      DropdownButtonFormField<String>(
                        initialValue: draft.category,
                        isExpanded: true,
                        items: [
                          for (final e in categoryLabels.entries)
                            DropdownMenuItem(value: e.key, child: Text(e.value)),
                        ],
                        onChanged: (v) => _set((d) => d.copyWith(category: v)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: _Field('Tipo', TextField(controller: _subcategory, onChanged: (_) => _set((d) => d)))),
                ]),
                _Field('Colori (separati da virgola)',
                    TextField(controller: _colors, onChanged: (_) => _set((d) => d))),
                Row(children: [
                  Expanded(
                      child: _Field('Materiale', TextField(controller: _material, onChanged: (_) => _set((d) => d)))),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _Field('Fantasia', TextField(controller: _pattern, onChanged: (_) => _set((d) => d)))),
                ]),
                _Field(
                  'Stile',
                  DropdownButtonFormField<String>(
                    initialValue: draft.formality,
                    isExpanded: true,
                    items: [
                      for (final e in formalityLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => _set((d) => d.copyWith(formality: v)),
                  ),
                ),
                _Field(
                  'Calore: ${draft.warmth}/5',
                  Slider(
                    value: draft.warmth.toDouble().clamp(1, 5),
                    min: 1,
                    max: 5,
                    divisions: 4,
                    label: '${draft.warmth}',
                    onChanged: (v) => _set((d) => d.copyWith(warmth: v.round())),
                  ),
                ),
                _Field(
                  'Stagioni',
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final e in seasonLabels.entries)
                      FilterChip(
                        label: Text(e.value),
                        selected: draft.seasons.contains(e.key),
                        onSelected: (on) => _set((d) => d.copyWith(
                            seasons: on
                                ? [...d.seasons, e.key]
                                : d.seasons.where((s) => s != e.key).toList())),
                      ),
                  ]),
                ),
                _Field('Tag (separati da virgola)', TextField(controller: _tags, onChanged: (_) => _set((d) => d))),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_saved ? 'Salvato ✓' : 'Salva modifiche'),
                ),
                const SizedBox(height: 24),
                _MismatchSection(item: item),
              ],
            ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.child);
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.toUpperCase(),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.6,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 6),
            child,
          ],
        ),
      );
}

/// «Non abbinare con…»: le coppie di questo capo che lo stylist non propone mai, più le regole per tipo
/// di capo che lo riguardano (in sola lettura).
class _MismatchSection extends StatefulWidget {
  const _MismatchSection({required this.item});
  final Item item;

  @override
  State<_MismatchSection> createState() => _MismatchSectionState();
}

class _MismatchSectionState extends State<_MismatchSection> {
  List<MismatchRule>? _rules;
  int _limit = 100;
  String? _error;
  String? _notice;
  final Set<String> _removing = {};
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_rules == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final (rules, limit) = await Session.of(context).api.listRules();
      if (mounted) {
        setState(() {
          _rules = rules;
          _limit = limit;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _remove(MismatchRule r) async {
    if (_removing.contains(r.id)) return;
    setState(() {
      _removing.add(r.id);
      _error = null;
      _notice = null;
    });
    try {
      await Session.of(context).api.deleteRule(r.id);
      if (mounted) setState(() => _rules = _rules?.where((x) => x.id != r.id).toList());
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _removing.remove(r.id));
    }
  }

  Future<void> _pick(Set<String> excluded) async {
    final api = Session.of(context).api;
    List<Item> all;
    try {
      all = await api.listItems();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    }
    if (!mounted) return;
    final candidates = all.where((i) => !excluded.contains(i.id)).toList();
    final chosen = await showModalBottomSheet<Item>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * 0.7,
          child: candidates.isEmpty
              ? const Center(child: Text('Nessun altro capo da scegliere.'))
              : ListView(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text('Scegli il capo da non abbinare', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    for (final cat in categoryLabels.keys)
                      if (candidates.any((i) => i.category == cat)) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: Text(categoryLabel(cat).toUpperCase(),
                              style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.onSurfaceVariant)),
                        ),
                        for (final i in candidates.where((i) => i.category == cat))
                          ListTile(
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                  width: 40, height: 40, child: ItemImage(url: i.imageUrl, dominantColor: i.dominantColor)),
                            ),
                            title: Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            onTap: () => Navigator.pop(c, i),
                          ),
                      ],
                  ],
                ),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final (rule, created) = await api.createItemRule(widget.item.id, chosen.id);
      if (mounted) {
        setState(() {
          if (!created) _notice = 'C\'è già questa regola.';
          if (!(_rules ?? const []).any((r) => r.id == rule.id)) _rules = [rule, ...?_rules];
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final rules = _rules;
    if (rules == null) {
      return _error == null ? const SizedBox.shrink() : Text(_error!, style: TextStyle(color: theme.colorScheme.error));
    }
    final item = widget.item;
    final pairs = <(MismatchRule, RuleItem)>[];
    for (final r in rules) {
      if (r.kind != 'capo' || !r.items.any((i) => i.id == item.id)) continue;
      final other = r.items.where((i) => i.id != item.id);
      if (other.isNotEmpty) pairs.add((r, other.first));
    }
    final sub = subcategoryKey(item.subcategory);
    final byType = rules.where((r) =>
        r.kind == 'categoria' &&
        r.categories.any((c) => c.category == item.category && (c.subcategory.isEmpty || c.subcategory == sub)));
    final full = rules.length >= _limit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 8),
        Row(children: [
          Icon(Icons.block, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          const Text('Non abbinare con…', style: TextStyle(fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 4),
        Text('Lo stylist non proporrà mai questo capo insieme a questi.', style: TextStyle(color: muted)),
        const SizedBox(height: 12),
        if (pairs.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (rule, other) in pairs)
              InputChip(
                label: Text(other.name, overflow: TextOverflow.ellipsis),
                onDeleted: _removing.contains(rule.id) ? null : () => _remove(rule),
                deleteButtonTooltipMessage: 'Togli la regola con ${other.name}',
              ),
          ]),
        if (byType.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Valgono anche le regole per tipo di capo:', style: TextStyle(color: muted)),
          for (final r in byType)
            Text('• ${r.categories.map((c) => c.label).join(' + ')}', style: TextStyle(color: muted)),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        ],
        if (_notice != null) ...[
          const SizedBox(height: 12),
          Text(_notice!, style: TextStyle(color: muted)),
        ],
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: full || _busy ? null : () => _pick({item.id, for (final (_, o) in pairs) o.id}),
          child: const Text('Non abbinare con…'),
        ),
        if (full) ...[
          const SizedBox(height: 8),
          Text('Hai raggiunto il limite di $_limit regole.',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.error)),
        ],
      ],
    );
  }
}
