import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../widgets/item_card.dart';
import '../widgets/loading_skeleton.dart';
import 'about.dart';
import 'item.dart';
import 'worn_today.dart';

/// Valore del filtro per il chip «Archiviati»: non è una categoria.
const _archivedFilter = 'archiviati';

class WardrobeScreen extends StatefulWidget {
  const WardrobeScreen({super.key, required this.onAddFirst});

  /// «Aggiungi il primo capo» con l'armadio vuoto: apre la sezione Aggiungi.
  final VoidCallback onAddFirst;

  @override
  State<WardrobeScreen> createState() => WardrobeScreenState();
}

class WardrobeScreenState extends State<WardrobeScreen> {
  List<Item>? _items;
  String? _error;
  String _filter = 'all';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_items == null && _error == null) reload();
  }

  Future<void> reload() async {
    final repository = WardrobeScope.of(context);
    try {
      final items = await repository.listItems();
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
          final active = items.where((i) => i.status != itemStatusArchiviato);
          if (_filter == _archivedFilter) {
            if (active.length == items.length) _filter = 'all';
          } else if (_filter != 'all' && !active.any((i) => i.category == _filter)) {
            _filter = 'all';
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Impossibile leggere l\'armadio.');
    }
  }

  Future<void> _open(Item item) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ItemScreen(itemId: item.id)));
    reload();
  }

  Future<void> _openWornToday() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WornTodayScreen()));
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final items = _items;
    if (items == null && _error == null) {
      return const SafeArea(child: WardrobeLoadingSkeleton());
    }
    final all = items ?? const <Item>[];
    final archived = all.where((i) => i.status == itemStatusArchiviato).toList();
    final active = all.where((i) => i.status != itemStatusArchiviato).toList();
    final categories = <String>{for (final i in active) i.category}.toList();
    final List<Item> visible;
    if (_filter == _archivedFilter) {
      visible = archived;
    } else if (_filter == 'all') {
      visible = active;
    } else {
      visible = active.where((i) => i.category == _filter).toList();
    }

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: reload,
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Il tuo armadio',
                          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                    ),
                    if (active.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.event_available),
                        tooltip: 'Oggi ho indossato',
                        onPressed: _openWornToday,
                      ),
                    IconButton(
                      icon: const Icon(Icons.info_outline),
                      tooltip: 'Informazioni',
                      onPressed: () => Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const AboutScreen())),
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null)
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverToBoxAdapter(
                  child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                ),
              ),
            if (items != null && items.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverToBoxAdapter(
                  child: Container(
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.colorScheme.outline, width: 2),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.photo_camera_outlined, size: 40, color: muted),
                        const SizedBox(height: 12),
                        const Text('Il tuo armadio è vuoto', style: TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text('Fotografa i tuoi capi: restano sul tuo telefono.',
                            textAlign: TextAlign.center, style: TextStyle(color: muted)),
                        const SizedBox(height: 16),
                        FilledButton(onPressed: widget.onAddFirst, child: const Text('Aggiungi il primo capo')),
                      ],
                    ),
                  ),
                ),
              ),
            if (items != null && items.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final c in ['all', ...categories, if (archived.isNotEmpty) _archivedFilter])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(c == 'all'
                                ? 'Tutti (${active.length})'
                                : c == _archivedFilter
                                    ? 'Archiviati (${archived.length})'
                                    : categoryLabel(c)),
                            selected: _filter == c,
                            onSelected: (_) => setState(() => _filter = c),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.62,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => ItemCard(item: visible[i], onTap: () => _open(visible[i])),
                    childCount: visible.length,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
