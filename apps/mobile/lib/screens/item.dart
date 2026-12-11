import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../wear_day.dart';
import '../widgets/item_card.dart';

List<String> _splitList(String v) => v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

/// Scheda del capo: modifica dei dati ed eliminazione. Il capo sta nel database del telefono.
class ItemScreen extends StatefulWidget {
  /// [now] serve ai test per fissare l'orologio.
  const ItemScreen({super.key, required this.itemId, this.now});
  final String itemId;
  final DateTime Function()? now;

  @override
  State<ItemScreen> createState() => _ItemScreenState();
}

class _ItemScreenState extends State<ItemScreen> {
  Item? _item;
  Item? _draft;
  String? _error;
  bool _saving = false;
  bool _saved = false;
  bool _deleting = false;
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
    final repository = WardrobeScope.of(context);
    try {
      final i = await repository.getItem(widget.itemId);
      if (!mounted) return;
      setState(() {
        if (i == null) {
          _error = 'Capo non trovato.';
        } else {
          _fill(i);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Impossibile leggere il capo.');
    }
  }

  void _set(Item Function(Item d) change) => setState(() {
        _saved = false;
        _draft = change(_draft!);
      });

  Future<void> _save() async {
    final repository = WardrobeScope.of(context);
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
      await repository.saveItem(draft);
      // Si rilegge dal database: la scheda mostra quello che c'è davvero salvato.
      final saved = await repository.getItem(draft.id);
      if (mounted) {
        setState(() {
          if (saved == null) {
            _error = 'Capo non trovato.';
          } else {
            _fill(saved);
            _saved = true;
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Salvataggio non riuscito. Riprova.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    if (_deleting) return;
    final item = _item!;
    final repository = WardrobeScope.of(context);
    setState(() => _deleting = true);
    try {
      // Il capo esce dal database e la foto va nel cestino; «Annulla» (in chi apre questa scheda) li rimette.
      final deleted = await repository.removeItem(item.id);
      if (!mounted) {
        // Nessuno può più mostrare «Annulla»: l'eliminazione diventa definitiva.
        if (deleted != null) unawaited(repository.purgeDeleted(deleted));
        return;
      }
      if (deleted == null) {
        setState(() {
          _deleting = false;
          _error = 'Capo non trovato.';
        });
        return;
      }
      Navigator.of(context).pop(deleted);
    } catch (_) {
      if (mounted) {
        setState(() {
          _deleting = false;
          _error = 'Eliminazione non riuscita. Riprova.';
        });
      }
    }
  }

  /// «Indossato 3 volte · ultima volta ieri», oppure «Mai indossato».
  String _usageText(Item item) {
    final count = wearCountLabel(item.wearCount);
    if (item.wearCount <= 0) return count;
    final last = lastWornLabel(item.lastWornAt, (widget.now ?? DateTime.now)());
    return last == null ? count : '$count · ultima volta $last';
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
              onPressed: _deleting ? null : _delete,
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
                const SizedBox(height: 8),
                // Un solo testo, quindi un solo nodo per lo screen reader.
                Text(
                  _usageText(item),
                  key: const ValueKey('utilizzi-capo'),
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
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
                  'Stato',
                  DropdownButtonFormField<String>(
                    initialValue: draft.status,
                    isExpanded: true,
                    items: [
                      for (final e in itemStatusLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => _set((d) => d.copyWith(status: v)),
                  ),
                ),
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
                  onPressed: _saving || _deleting ? null : _save,
                  child: _saving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_saved ? 'Salvato ✓' : 'Salva modifiche'),
                ),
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
