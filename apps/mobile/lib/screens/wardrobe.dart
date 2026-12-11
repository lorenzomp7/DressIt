import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../widgets/item_card.dart';
import '../widgets/loading_skeleton.dart';
import 'about.dart';
import 'item.dart';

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
          if (_filter != 'all' && !items.any((i) => i.category == _filter)) _filter = 'all';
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final items = _items;
    if (items == null && _error == null) {
      return const SafeArea(child: WardrobeLoadingSkeleton());
    }
    final categories = <String>{for (final i in items ?? const <Item>[]) i.category}.toList();
    final visible = items == null
        ? const <Item>[]
        : (_filter == 'all' ? items : items.where((i) => i.category == _filter).toList());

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
                      for (final c in ['all', ...categories])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(c == 'all' ? 'Tutti (${items.length})' : categoryLabel(c)),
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
