import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../feedback.dart';
import '../models.dart';
import '../ready_looks.dart';
import '../reduced_motion.dart';
import '../storage/local_looks_repository.dart';
import '../storage/local_plans_repository.dart';
import '../storage/local_wardrobe_repository.dart';
import '../stylist/versatility.dart';
import '../stylist/weather.dart';
import '../today_weather.dart';
import '../wardrobe_filter.dart';
import '../wardrobe_review.dart';
import '../wear_day.dart';
import '../wear_weather.dart';
import '../widgets/item_card.dart';
import '../widgets/loading_skeleton.dart';
import 'about.dart';
import 'item.dart';
import 'look.dart';
import 'settings.dart';
import 'stats.dart';
import 'undo_snackbar.dart';
import 'wardrobe_review.dart';
import 'wishlist.dart';
import 'worn_today.dart';

class WardrobeScreen extends StatefulWidget {
  /// [now] serve ai test per fissare l'orologio.
  const WardrobeScreen({super.key, required this.onAddFirst, this.onOpenStylist, this.now});

  /// «Aggiungi il primo capo» con l'armadio vuoto: apre la sezione Aggiungi.
  final VoidCallback onAddFirst;

  /// «Chiedi allo stylist» quando nessun look salvato va bene per il meteo di oggi: apre la sezione Stylist.
  final VoidCallback? onOpenStylist;

  final DateTime Function()? now;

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

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Tornando all'app il giorno dopo si rilegge solo il piano di oggi; lo stesso giorno non si rilegge nulla.
    _lifecycle = AppLifecycleListener(onResume: () {
      if (mounted && _items != null && _today() != _planDay) _loadPlan();
    });
  }

  TodayWeather? _todayWeather;

  void _onTodayWeather() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _todayWeather?.removeListener(_onTodayWeather);
    _lifecycle.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _setCategory(String category) => setState(() => _filter = _filter.copyWith(category: category));

  void _setQuery(String query) => setState(() => _filter = _filter.copyWith(query: query));

  void _clearPanelFilters() =>
      _filter = _filter
          .copyWith(statuses: {}, seasons: {}, warmthMin: 1, warmthMax: 5, orphansOnly: false, colors: {}, formalities: {})
          .withIdleDays(null);

  // Le combinazioni per capo si calcolano solo con «Più versatili» o «Capi orfani» attivi e restano in
  // memoria finché non si rilegge l'armadio.
  Map<String, int?> _versatility = const {};
  List<Item>? _versatilityItems;

  Map<String, int?> _combinationsFor(List<Item> items) {
    if (_sort != WardrobeSort.versatili && !_filter.orphansOnly) return _versatility;
    if (!identical(items, _versatilityItems)) {
      _versatility = computeVersatility(items, today: _today()).counts;
      _versatilityItems = items;
    }
    return _versatility;
  }

  /// «Azzera filtri»: stato, stagione, calore, colore, stile, non indossati da e ricerca; la categoria e
  /// l'ordine restano.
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
      sheetAnimationStyle: reducedMotionStyle(context),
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
          final colorOptions = wardrobeColorOptions(_items ?? const <Item>[],
              archived: archivedView, selected: _filter.colors);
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
                  if (colorOptions.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Colore', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in colorOptions)
                          FilterChip(
                            label: Text(c),
                            selected: _filter.colors.contains(c),
                            onSelected: (on) => change(() {
                              final next = {..._filter.colors};
                              on ? next.add(c) : next.remove(c);
                              _filter = _filter.copyWith(colors: next);
                            }),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text('Stile', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final e in formalityLabels.entries)
                        FilterChip(
                          label: Text(e.value),
                          selected: _filter.formalities.contains(e.key),
                          onSelected: (on) => change(() {
                            final next = {..._filter.formalities};
                            on ? next.add(e.key) : next.remove(e.key);
                            _filter = _filter.copyWith(formalities: next);
                          }),
                        ),
                    ],
                  ),
                  if (!archivedView) ...[
                    const SizedBox(height: 16),
                    Text('Non indossati da', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final days in wardrobeIdleDaysOptions)
                          ChoiceChip(
                            label: Text('$days giorni'),
                            selected: _filter.idleDays == days,
                            // Ritoccare la scelta attiva la toglie.
                            onSelected: (_) =>
                                change(() => _filter = _filter.withIdleDays(_filter.idleDays == days ? null : days)),
                          ),
                      ],
                    ),
                  ],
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
                      ChoiceChip(
                        label: const Text('Più versatili'),
                        selected: _sort == WardrobeSort.versatili,
                        onSelected: (_) => change(() => _sort = WardrobeSort.versatili),
                      ),
                      ChoiceChip(
                        label: const Text('Non indossati da più tempo'),
                        selected: _sort == WardrobeSort.ultimoUtilizzo,
                        onSelected: (_) => change(() => _sort = WardrobeSort.ultimoUtilizzo),
                      ),
                    ],
                  ),
                  if (!archivedView) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilterChip(
                          label: const Text('Capi orfani'),
                          selected: _filter.orphansOnly,
                          onSelected: (on) => change(() => _filter = _filter.copyWith(orphansOnly: on)),
                        ),
                      ],
                    ),
                  ],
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
    final today = ServicesScope.of(context).todayWeather;
    if (!identical(today, _todayWeather)) {
      _todayWeather?.removeListener(_onTodayWeather);
      _todayWeather = today..addListener(_onTodayWeather);
    }
    if (_items == null && _error == null) reload();
  }

  /// Il look in programma per oggi, se c'è. Il giorno si calcola a ogni lettura e la conferma usa quello
  /// stesso giorno; se nel frattempo è cambiato (mezzanotte) la conferma non scrive e rilegge.
  /// Se la lettura fallisce il riquadro non compare.
  LookPlan? _plan;
  String? _planDay;
  bool _confirming = false;

  String _today() => localDay((widget.now ?? DateTime.now)());

  Future<void> _loadPlan() async {
    final day = _today();
    LookPlan? plan;
    try {
      final plans = ServicesScope.of(context).plans;
      plan = await plans.planFor(day);
    } catch (_) {
      plan = null;
    }
    if (!mounted) return;
    setState(() {
      _plan = plan;
      _planDay = day;
    });
  }

  /// Gli id dei capi del look che si possono segnare: ancora nell'armadio e non archiviati, come in
  /// «Oggi ho indossato».
  Set<String> _wearable(LookPlan plan, Iterable<Item> items) {
    final active = {
      for (final i in items)
        if (i.status != itemStatusArchiviato) i.id,
    };
    return {
      for (final item in plan.look.items)
        if (item.itemId != null && active.contains(item.itemId)) item.itemId!,
    };
  }

  /// «Confermo»: segna come indossati i capi del look rimasti nell'armadio e non archiviati (mai ne toglie)
  /// e poi segna il piano come confermato. Se la seconda parte fallisce, riprovare non crea doppioni: lo
  /// storico ha una riga sola per capo e giorno. Il messaggio conta i capi davvero scritti.
  Future<void> _confirmPlan() async {
    final plan = _plan;
    final day = _planDay;
    if (plan == null || day == null || _confirming) return;
    if (_today() != day) {
      await reload();
      return;
    }
    final wardrobe = WardrobeScope.of(context);
    final plans = ServicesScope.of(context).plans;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _confirming = true);
    try {
      final ids = _wearable(plan, await wardrobe.listItems());
      if (ids.isEmpty) {
        if (!mounted) return;
        setState(() => _confirming = false);
        await reload();
        return;
      }
      final summary = _todayWeather?.forDay(day);
      final r = await wardrobe.setWornOn(day,
          add: ids, remove: const {}, weather: summary == null ? null : WearWeather.fromSummary(summary));
      final confirmed = await plans.confirmPlan(day);
      if (mounted && (r.added > 0 || confirmed)) {
        showSuccessCheck(context);
        lightHaptic(context);
      }
      final message = r.added > 0
          ? (r.added == 1 ? 'Segnato 1 capo per oggi' : 'Segnati ${r.added} capi per oggi')
          : (confirmed ? null : 'Look già confermato');
      if (message != null) messenger.showSnackBar(SnackBar(content: Text(message)));
      if (!mounted) return;
      setState(() => _confirming = false);
      await reload();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Conferma non riuscita. Riprova.')));
      if (mounted) setState(() => _confirming = false);
    }
  }

  Widget _planCard(ThemeData theme, LookPlan plan) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final names = [for (final i in plan.look.items) i.deleted ? 'Capo eliminato: ${i.name}' : i.name];
    final canConfirm = _wearable(plan, _items ?? const <Item>[]).isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('In programma oggi: «${plan.look.title}»', style: const TextStyle(fontWeight: FontWeight.w600)),
              if (names.isNotEmpty) Text(names.join(', '), style: TextStyle(color: muted)),
              const SizedBox(height: 8),
              if (plan.confirmed)
                Row(children: [
                  Icon(Icons.check_circle_outline, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Look di oggi confermato')),
                ])
              else ...[
                if (!canConfirm)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('Il look non ha più capi da segnare (eliminati o archiviati): scegline un altro dalla pianificazione.',
                        style: TextStyle(color: muted)),
                  ),
                FilledButton(
                  onPressed: canConfirm && !_confirming ? _confirmPlan : null,
                  child: const Text('Confermo'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// I look salvati, per «Pronti per oggi». Se la lettura fallisce la sezione non compare.
  List<Look>? _looks;

  /// Aumenta a ogni lettura dei look: una lettura più vecchia di un'altra già partita non sovrascrive il risultato.
  int _looksGeneration = 0;

  Future<void> _loadLooks() async {
    final generation = ++_looksGeneration;
    final repository = ServicesScope.of(context).looks;
    List<Look>? looks;
    try {
      looks = await repository.listLooks();
    } catch (_) {
      looks = null;
    }
    if (!mounted || generation != _looksGeneration) return;
    setState(() => _looks = looks);
  }

  // Il risultato di «Pronti per oggi» resta in memoria finché non cambiano look, capi o meteo.
  List<ReadyLook>? _readyCache;
  List<Look>? _readyCacheLooks;
  List<Item>? _readyCacheItems;
  WeatherSummary? _readyCacheWeather;

  List<ReadyLook> _readyFor(List<Look> looks, List<Item> items, WeatherSummary weather) {
    final cached = _readyCache;
    if (cached != null &&
        identical(_readyCacheLooks, looks) &&
        identical(_readyCacheItems, items) &&
        identical(_readyCacheWeather, weather)) {
      return cached;
    }
    final ready = readyLooks(looks: looks, items: items, weather: weather, today: _today());
    _readyCache = ready;
    _readyCacheLooks = looks;
    _readyCacheItems = items;
    _readyCacheWeather = weather;
    return ready;
  }

  Future<void> _openLook(Look look) async {
    final deleted = await Navigator.of(context)
        .push<DeletedLook>(MaterialPageRoute<DeletedLook>(builder: (_) => LookScreen(lookId: look.id)));
    if (!mounted) return;
    if (deleted != null) showLookDeletedSnackBar(context, deleted, onRestored: reload);
    await reload();
  }

  /// «Pronti per oggi»: i look salvati che vanno bene per il meteo che lo Stylist ha già letto oggi.
  /// La home non chiede mai il meteo da sé: senza quello di oggi la sezione non c'è.
  Widget? _readyLooksSection(ThemeData theme, List<Item> items) {
    final weather = _todayWeather?.forDay(_today());
    final looks = _looks;
    if (weather == null || looks == null || items.isEmpty) return null;
    final muted = theme.colorScheme.onSurfaceVariant;
    final now = (widget.now ?? DateTime.now)();
    final ready = _readyFor(looks, items, weather);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Pronti per oggi', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (ready.isEmpty) ...[
            Text('Nessun look salvato va bene per il meteo di oggi', style: TextStyle(color: muted)),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: widget.onOpenStylist,
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: const Text('Chiedi allo stylist'),
            ),
          ] else
            for (final r in ready)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _openLook(r.look),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.look.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text([for (final i in r.items) i.name].join(', '), style: TextStyle(color: muted)),
                          if (r.range != null)
                            Text('Va bene da ${r.range!.minC} a ${r.range!.maxC} °C', style: TextStyle(color: muted)),
                          Text(
                            r.lastWornAt == null
                                ? 'Mai indossato'
                                : switch (lastWornLabel(r.lastWornAt, now)) {
                                    final label? => 'Ultimo utilizzo: $label',
                                    null => 'Ultimo utilizzo sconosciuto',
                                  },
                            style: TextStyle(color: muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  /// I capi del riordino mensile; vuoto se non è il momento o non si è potuto leggere (la scheda non compare).
  List<Item> _review = const [];

  /// Se è ora del riordino (ultimo giorno salvato in `settings`) calcola i capi da riordinare.
  Future<List<Item>> _readReview(List<Item> items) async {
    try {
      final now = (widget.now ?? DateTime.now)();
      final lastOn = await ServicesScope.of(context).settings.wardrobeReviewLastOn();
      return reviewDue(lastOn, now) ? reviewCandidates(items, now) : const [];
    } catch (_) {
      return const [];
    }
  }

  /// Salva oggi come giorno dell'ultimo riordino; se non riesce si va avanti lo stesso.
  Future<void> _rememberReviewDay() async {
    try {
      await ServicesScope.of(context).settings.setWardrobeReviewLastOn(_today());
    } catch (_) {
      // Il riordino riapparirà alla prossima lettura: meglio che bloccare l'utente.
    }
  }

  Future<void> _startReview() async {
    final candidates = _review;
    await _rememberReviewDay();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => WardrobeReviewScreen(items: candidates, now: widget.now)));
    if (mounted) await reload();
  }

  Future<void> _skipReview() async {
    await _rememberReviewDay();
    if (mounted) setState(() => _review = const []);
  }

  Widget _reviewCard(ThemeData theme) {
    final n = _review.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Card(
        key: const ValueKey('riordina-armadio'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Riordina l\'armadio', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(n == 1 ? '1 capo non lo metti da almeno $reviewUnwornDays giorni' : '$n capi non li metti da almeno $reviewUnwornDays giorni',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _startReview,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    child: const Text('Inizia'),
                  ),
                  TextButton(
                    onPressed: _skipReview,
                    style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                    child: const Text('Non ora'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> reload() async {
    final repository = WardrobeScope.of(context);
    unawaited(_loadPlan());
    unawaited(_loadLooks());
    try {
      final items = await repository.listItems();
      final review = await _readReview(items);
      if (mounted) {
        setState(() {
          _items = items;
          _review = review;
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
    final todayWeather = ServicesScope.of(context).todayWeather;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WornTodayScreen(todayWeather: todayWeather)));
    reload();
  }

  /// «Lista dei desideri»: se si tocca «Comprato» la pagina si chiude con `true` e si apre «Aggiungi».
  Future<void> _openWishlist() async {
    final bought = await Navigator.of(context)
        .push<bool>(MaterialPageRoute<bool>(builder: (_) => const WishlistScreen()));
    if (bought == true && mounted) widget.onAddFirst();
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
    final combinations = _combinationsFor(all);
    final now = (widget.now ?? DateTime.now)();
    final visible = sortWardrobe(filterWardrobe(all, _filter, combinations: combinations, now: now), _sort,
        combinations: combinations);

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
                      icon: const Icon(Icons.shopping_bag_outlined),
                      tooltip: 'Lista dei desideri',
                      onPressed: _openWishlist,
                    ),
                    IconButton(
                      icon: const Icon(Icons.settings_outlined),
                      tooltip: 'Impostazioni',
                      onPressed: () => Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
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
            if (_plan != null) SliverToBoxAdapter(child: _planCard(theme, _plan!)),
            if (_review.isNotEmpty) SliverToBoxAdapter(child: _reviewCard(theme)),
            if (_readyLooksSection(theme, all) case final section?) SliverToBoxAdapter(child: section),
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
                    (context, i) => ItemCard(
                      item: visible[i],
                      onTap: () => _open(visible[i]),
                      usageNote: wardrobeUsageBadge(visible[i], now),
                    ),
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
