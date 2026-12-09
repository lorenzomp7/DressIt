import 'package:flutter/material.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../widgets/item_card.dart';
import '../widgets/loading_skeleton.dart';
import 'account.dart';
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
    try {
      final items = await Session.of(context).api.listItems();
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
          if (_filter != 'all' && !items.any((i) => i.category == _filter)) _filter = 'all';
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _signOut() async {
    final session = Session.of(context);
    // Un ospite non ha email né password: uscendo non rientra più in questo armadio.
    if (session.user?.isGuest == true) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Uscire?'),
          content: const Text('Stai usando DressIt come ospite: se esci non potrai più rientrare in questo '
              'armadio. Per tenerlo, crea prima un account. Vuoi uscire comunque?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Esci')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await session.signOut();
  }

  Future<void> _open(Item item) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ItemScreen(itemId: item.id)));
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final session = Session.of(context);
    final user = session.user;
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Ciao${user?.displayName != null ? ' ${user!.displayName}' : ''} 👋',
                              style: TextStyle(color: muted)),
                          Text('Il tuo armadio',
                              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    IconButton(tooltip: 'Esci', onPressed: _signOut, icon: const Icon(Icons.logout)),
                  ],
                ),
              ),
            ),
            if (user?.isGuest == true)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      leading: Icon(Icons.person_outline, color: theme.colorScheme.primary),
                      title: const Text('Stai usando DressIt come ospite',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: const Text('Crea un account per non perdere l\'armadio se esci o cambi telefono.'),
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const AccountScreen())),
                    ),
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
                        Text('Fotografa i tuoi capi: l\'AI li cataloga per te.',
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
