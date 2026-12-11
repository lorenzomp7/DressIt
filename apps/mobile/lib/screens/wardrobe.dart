import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../models.dart';
import '../storage/local_wardrobe_repository.dart';
import '../wardrobe_filter.dart';
import '../widgets/item_card.dart';
import '../widgets/loading_skeleton.dart';
import 'about.dart';
import 'item.dart';
import 'stats.dart';
import 'undo_snackbar.dart';
import 'worn_today.dart';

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
  WardrobeFilter _filter = const WardrobeFilter();

  /// Ordine della griglia: non è un filtro (non conta nel badge e «Azzera» non lo tocca).
  WardrobeSort _sort = WardrobeSort.recenti;
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _setCategory(String category) => setState(() => _filter = _filter.copyWith(category: category));

  void _setQuery(String query) => setState(() => _filter = _filter.copyWith(query: query));

  void _clearPanelFilters() =>
      _filter = _filter.copyWith(statuses: {}, seasons: {}, warmthMin: 1, warmthMax: 5);

  /// «Azzera filtri»: stato, stagione, calore e ricerca; la categoria resta.
  void _resetAll() {
    _searchController.clear();
    setState(() {
      _clearPanelFilters();
      _filter = _filter.copyWith(query: '');
    });
  }

  Future<void> _openFilters() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheet) {
          void change(void Function() f) {
            setState(f);
            setSheet(() {});
          }

          final theme = Theme.of(context);
          final archivedView = _filter.category == wardrobeFilterArchived;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Filtri', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                  if (!archivedView) ...[
                    const SizedBox(height: 16),
                    Text('Stato', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in [itemStatusDisponibile, itemStatusLavanderia, itemStatusPrestato])
                          FilterChip(
                            label: Text(itemStatusLabels[s]!),
                            selected: _filter.statuses.contains(s),
                            onSelected: (on) => change(() {
                              final next = {..._filter.statuses};
                              on ? next.add(s) : next.remove(s);
                              _filter = _filter.copyWith(statuses: next);
                            }),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text('Stagione', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final e in seasonLabels.entries)
                        FilterChip(
                          label: Text(e.value),
                          selected: _filter.seasons.contains(e.key),
                          onSelected: (on) => change(() {
                            final next = {..._filter.seasons};
                            on ? next.add(e.key) : next.remove(e.key);
                            _filter = _filter.copyWith(seasons: next);
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Ordina per', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Più recenti'),
                        selected: _sort == WardrobeSort.recenti,
                        onSelected: (_) => change(() => _sort = WardrobeSort.recenti),
                      ),
                      ChoiceChip(
                        label: const Text('Costo per utilizzo'),
                        selected: _sort == WardrobeSort.costoPerUtilizzo,
                        onSelected: (_) => change(() => _sort = WardrobeSort.costoPerUtilizzo),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Calore: da ${_filter.warmthMin} a ${_filter.warmthMax}', style: theme.textTheme.titleSmall),
                  RangeSlider(
                    values: RangeValues(_filter.warmthMin.toDouble(), _filter.warmthMax.toDouble()),
                    min: 1,
                    max: 5,
                    divisions: 4,
                    labels: RangeLabels('${_filter.warmthMin}', '${_filter.warmthMax}'),
                    semanticFormatterCallback: (v) => 'Calore ${v.round()}',
                    onChanged: (v) => change(
                        () => _filter = _filter.copyWith(warmthMin: v.start.round(), warmthMax: v.end.round())),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => change(_clearPanelFilters),
                      child: const Text('Azzera'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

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
          final category = _filter.category;
          if (category == wardrobeFilterArchived) {
            if (active.length == items.length) _filter = _filter.copyWith(category: wardrobeFilterAll);
          } else if (category != wardrobeFilterAll && !active.any((i) => i.category == category)) {
            _filter = _filter.copyWith(category: wardrobeFilterAll);
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Impossibile leggere l\'armadio.');
    }
  }

  Future<void> _open(Item item) async {
    final repository = WardrobeScope.of(context);
    final deleted = await Navigator.of(context)
        .push<DeletedItem>(MaterialPageRoute<DeletedItem>(builder: (_) => ItemScreen(itemId: item.id)));
    if (!mounted) {
      // Senza schermata non c'è «Annulla»: l'eliminazione diventa definitiva.
      if (deleted != null) unawaited(repository.purgeDeleted(deleted));
      return;
    }
    reload();
    if (deleted != null) showItemDeletedSnackBar(context, deleted, onRestored: reload);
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
    final visible = sortWardrobe(filterWardrobe(all, _filter), _sort);

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: reload,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(
                      // Una riga sola: con schermo stretto e testo grande non spinge la griglia fuori dallo schermo.
                      child: Text('Il tuo armadio',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                    ),
                    if (active.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.event_available),
                        tooltip: 'Oggi ho indossato',
                        onPressed: _openWornToday,
                      ),
                    if (active.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.insights_outlined),
                        tooltip: 'Statistiche',
                        onPressed: () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => const StatsScreen())),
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
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: _setQuery,
                          keyboardType: TextInputType.text,
                          textInputAction: TextInputAction.search,
                          // Fino a 2 righe (senza andare a capo): così il campo non crea uno Scrollable
                          // orizzontale e con il testo ingrandito la ricerca lunga resta leggibile.
                          minLines: 1,
                          maxLines: 2,
                          inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'[\r\n]'), replacementString: ' ')],
                          decoration: InputDecoration(
                            hintText: 'Cerca per nome',
                            prefixIcon: const Icon(Icons.search),
                            isDense: true,
                            border: const OutlineInputBorder(),
                            suffixIcon: _filter.query.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.close),
                                    tooltip: 'Cancella ricerca',
                                    onPressed: () {
                                      _searchController.clear();
                                      _setQuery('');
                                    },
                                  ),
                          ),
                        ),
                      ),
                      Badge(
                        isLabelVisible: _filter.activeCount > 0,
                        label: Text('${_filter.activeCount}'),
                        child: IconButton(
                          icon: const Icon(Icons.tune),
                          tooltip: 'Filtri',
                          onPressed: _openFilters,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final c in [wardrobeFilterAll, ...categories, if (archived.isNotEmpty) wardrobeFilterArchived])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(c == wardrobeFilterAll
                                ? 'Tutti (${active.length})'
                                : c == wardrobeFilterArchived
                                    ? 'Archiviati (${archived.length})'
                                    : categoryLabel(c)),
                            selected: _filter.category == c,
                            onSelected: (_) => _setCategory(c),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (visible.isEmpty && (_filter.activeCount > 0 || normalizeSearch(_filter.query).isNotEmpty))
                SliverPadding(
                  padding: const EdgeInsets.all(16),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      children: [
                        Text('Nessun capo corrisponde alla ricerca o ai filtri',
                            textAlign: TextAlign.center, style: TextStyle(color: muted)),
                        const SizedBox(height: 8),
                        TextButton(onPressed: _resetAll, child: const Text('Azzera filtri')),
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
