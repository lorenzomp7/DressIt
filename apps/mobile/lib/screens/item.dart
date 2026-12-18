import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;

import '../app.dart';
import '../cost_per_wear.dart';
import '../item_description.dart';
import '../models.dart';
import '../reduced_motion.dart';
import '../storage/wardrobe_repository.dart';
import '../stylist/colour_harmony.dart';
import '../stylist/versatility.dart';
import '../wardrobe_review.dart' show dayLabel;
import '../wear_day.dart';
import '../wear_weather.dart';
import '../widgets/colour_family_picker.dart';
import '../widgets/item_card.dart';
import '../widgets/loading_skeleton.dart';

/// Quanti giorni con il meteo si mostrano nella scheda.
const _maxWeatherRows = 5;

const _currencies = ['EUR', 'CHF', 'GBP', 'USD'];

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

  /// I giorni indossati con il meteo di quel giorno (se salvato), dal più recente; null se non letti.
  List<({String day, WearWeather? weather})>? _wearWeather;
  /// Le combinazioni di tutto l'armadio (dati salvati); null se non lette.
  Versatility? _versatility;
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
  final _price = TextEditingController();
  final _purchasedOn = TextEditingController();
  final _minTemp = TextEditingController();
  final _maxTemp = TextEditingController();
  final _brand = TextEditingController();
  final _size = TextEditingController();
  final _notes = TextEditingController();
  final _care = TextEditingController();
  String? _priceError;
  String? _dateError;
  String? _minTempError;
  String? _maxTempError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_item == null && _error == null) _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _subcategory, _colors, _material, _pattern, _tags, _price, _purchasedOn, _minTemp, _maxTemp, _brand, _size, _notes, _care]) {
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
    final cents = i.priceCents;
    _price.text = cents == null
        ? ''
        : cents % 100 == 0
            ? '${cents ~/ 100}'
            : '${cents ~/ 100},${(cents % 100).toString().padLeft(2, '0')}';
    _purchasedOn.text = formatPurchaseDate(i.purchasedOn);
    _minTemp.text = i.minTempC == null ? '' : '${i.minTempC}';
    _maxTemp.text = i.maxTempC == null ? '' : '${i.maxTempC}';
    _brand.text = i.brand ?? '';
    _size.text = i.size ?? '';
    _notes.text = i.notes ?? '';
    _care.text = i.care ?? '';
    _priceError = null;
    _dateError = null;
    _minTempError = null;
    _maxTempError = null;
  }

  /// Un limite di temperatura dal testo: vuoto = null; altrimenti un intero tra -30 e 45 (il segno meno può
  /// essere anche «−»), o FormatException.
  static int? _parseTemp(String text) {
    final t = text.trim().replaceAll('−', '-');
    if (t.isEmpty) return null;
    final v = int.tryParse(t);
    if (v == null || v < tempLimitLowC || v > tempLimitHighC) throw const FormatException('fuori intervallo');
    return v;
  }

  Future<void> _load() async {
    final repository = WardrobeScope.of(context);
    try {
      final i = await repository.getItem(widget.itemId);
      // Il meteo degli utilizzi è un di più: se non si legge la sezione non compare e la scheda si apre.
      List<({String day, WearWeather? weather})>? weather;
      if (i != null) {
        try {
          weather = await repository.wearWeatherFor(widget.itemId);
        } catch (_) {
          weather = null;
        }
      }
      // Anche le combinazioni sono un di più: se la lista non si legge la sezione non compare.
      Versatility? versatility;
      if (i != null) versatility = await _readVersatility(repository);
      if (!mounted) return;
      setState(() {
        if (i == null) {
          _error = 'Capo non trovato.';
        } else {
          _wearWeather = weather;
          _versatility = versatility;
          _fill(i);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Impossibile leggere il capo.');
    }
  }

  /// Le combinazioni di tutto l'armadio, null se la lista non si legge.
  Future<Versatility?> _readVersatility(WardrobeRepository repository) async {
    try {
      return computeVersatility(await repository.listItems(), today: _today());
    } catch (_) {
      return null;
    }
  }

  String _today() => localDay((widget.now ?? DateTime.now)());

  bool _unstoring = false;

  /// «Rimetti nell'armadio»: toglie il magazzino al capo salvato (le altre modifiche non salvate restano
  /// nella bozza) e rifà il conteggio degli abbinamenti.
  Future<void> _unstore() async {
    final item = _item;
    if (item == null || _unstoring) return;
    final repository = WardrobeScope.of(context);
    setState(() {
      _unstoring = true;
      _error = null;
    });
    try {
      await repository.saveItem(item.withStoredUntil(null));
      final versatility = await _readVersatility(repository);
      if (!mounted) return;
      setState(() {
        _item = item.withStoredUntil(null);
        _draft = _draft?.withStoredUntil(null);
        _versatility = versatility;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Salvataggio non riuscito. Riprova.');
    } finally {
      if (mounted) setState(() => _unstoring = false);
    }
  }

  /// «Quanto lo ami»: «—» (nessun valore) e da 1 a 3. Toccare di nuovo il valore scelto lo toglie.
  Widget _loveField(Item draft) => _Field(
        'Quanto lo ami',
        SegmentedButton<int>(
          key: const ValueKey('quanto-lo-ami'),
          emptySelectionAllowed: true,
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 0, label: Text('—'), tooltip: 'Nessun valore'),
            ButtonSegment(value: 1, label: Text('1'), tooltip: 'Lo amo poco'),
            ButtonSegment(value: 2, label: Text('2'), tooltip: 'Lo amo'),
            ButtonSegment(value: 3, label: Text('3'), tooltip: 'Lo amo molto'),
          ],
          selected: {draft.love ?? 0},
          onSelectionChanged: (s) => _set((d) {
            final v = s.isEmpty ? null : s.first;
            return d.withLove(v == null || v == 0 ? null : v);
          }),
        ),
      );

  void _set(Item Function(Item d) change) => setState(() {
        _saved = false;
        _draft = change(_draft!);
      });

  Future<void> _save() async {
    final repository = WardrobeScope.of(context);
    int? priceCents;
    String? purchasedOn;
    String? priceError;
    String? dateError;
    try {
      priceCents = parsePriceCents(_price.text);
    } on FormatException {
      priceError = 'Prezzo non valido';
    }
    try {
      purchasedOn = parsePurchaseDate(_purchasedOn.text, now: (widget.now ?? DateTime.now)());
    } on FormatException {
      dateError = 'Data non valida';
    }
    int? minTemp;
    int? maxTemp;
    String? minTempError;
    String? maxTempError;
    try {
      minTemp = _parseTemp(_minTemp.text);
    } on FormatException {
      minTempError = 'Valore tra $tempLimitLowC e $tempLimitHighC';
    }
    try {
      maxTemp = _parseTemp(_maxTemp.text);
    } on FormatException {
      maxTempError = 'Valore tra $tempLimitLowC e $tempLimitHighC';
    }
    if (minTempError == null && maxTempError == null && minTemp != null && maxTemp != null && minTemp > maxTemp) {
      minTempError = 'La minima supera la massima';
    }
    if (priceError != null || dateError != null || minTempError != null || maxTempError != null) {
      setState(() {
        _priceError = priceError;
        _dateError = dateError;
        _minTempError = minTempError;
        _maxTempError = maxTempError;
        _saved = false;
      });
      return;
    }
    final draft = _draft!
        .copyWith(
          name: _name.text.trim(),
          subcategory: _subcategory.text.trim(),
          colors: _splitList(_colors.text),
          material: _material.text.trim(),
          pattern: _pattern.text.trim(),
          tags: _splitList(_tags.text),
        )
        .withPurchase(priceCents: priceCents, currency: _draft!.currency, purchasedOn: purchasedOn)
        .withTemperatureLimits(minC: minTemp, maxC: maxTemp)
        .withDetails(brand: _brand.text, size: _size.text, notes: _notes.text, care: _care.text);
    setState(() {
      _priceError = null;
      _dateError = null;
      _minTempError = null;
      _maxTempError = null;
      _saving = true;
      _error = null;
    });
    try {
      await repository.saveItem(draft);
      // Si rilegge dal database: la scheda mostra quello che c'è davvero salvato.
      final saved = await repository.getItem(draft.id);
      // Il conteggio si rifà sui dati salvati.
      final versatility = saved == null ? null : await _readVersatility(repository);
      if (mounted) {
        setState(() {
          if (saved == null) {
            _error = 'Capo non trovato.';
          } else {
            _versatility = versatility;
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

  /// «Date in cui l'hai indossato»: i giorni dello storico dal più recente, gg/mm/aaaa, dentro un elenco
  /// chiuso. Solo giorni nel formato giusto. null se non ce n'è nessuno (o se lo storico non si è letto).
  Widget? _datesSection(ThemeData theme) {
    final days = _wearWeather;
    if (days == null) return null;
    final valid = [
      for (final d in days)
        if (isDayString(d.day)) d.day,
    ]..sort((a, b) => b.compareTo(a));
    if (valid.isEmpty) return null;
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    return ExpansionTile(
      key: const ValueKey('date-utilizzi'),
      title: Text('Date in cui l\'hai indossato', style: muted.copyWith(fontWeight: FontWeight.w600)),
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      expandedAlignment: Alignment.centerLeft,
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      shape: const Border(),
      collapsedShape: const Border(),
      expansionAnimationStyle: reducedMotionStyle(context),
      children: [
        for (final day in valid) Text(dayLabel(day), style: muted),
      ],
    );
  }

  /// «Con che tempo»: gli ultimi giorni indossati che hanno il meteo salvato. null se nessun utilizzo ce l'ha
  /// (anche se la lettura non è riuscita).
  Widget? _weatherSection(ThemeData theme) {
    final days = _wearWeather;
    if (days == null) return null;
    final withWeather = [
      for (final d in days)
        if (d.weather != null) (day: d.day, weather: d.weather!),
    ];
    if (withWeather.isEmpty) return null;
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final shown = withWeather.take(_maxWeatherRows);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        key: const ValueKey('meteo-utilizzi'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('Con che tempo l\'hai indossato', style: muted.copyWith(fontWeight: FontWeight.w600)),
          ),
          for (final d in shown) Text(wornWeatherLine(d.day, d.weather), style: muted),
          if (withWeather.length < days.length) Text('Gli altri utilizzi non hanno il meteo', style: muted),
        ],
      ),
    );
  }

  /// «Si abbina in N look» e i 3 abbinamenti migliori. Solo per sopra, sotto, scarpe e abiti; un capo che lo
  /// stylist non propone (lavanderia, prestato, archiviato, in pausa) ha un messaggio dedicato.
  /// null se le combinazioni non si leggono o per capospalla, accessori e borse.
  Widget? _combinationsSection(ThemeData theme, Item item) {
    final v = _versatility;
    if (v == null || !const {'top', 'bottom', 'shoes', 'dress'}.contains(item.category)) return null;
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final count = v.counts[item.id];
    if (count == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text('Non disponibile: non conta negli abbinamenti',
            key: const ValueKey('abbinamenti-capo'), style: muted),
      );
    }
    final best = [
      for (final others in v.bestFor(item.id))
        if (others.isNotEmpty) 'con ${_joinNames([for (final o in others) o.name])}',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Un solo testo, quindi un solo nodo per lo screen reader.
          Text('Si abbina in $count look', key: const ValueKey('abbinamenti-capo'), style: muted),
          if (best.isNotEmpty)
            Column(
              key: const ValueKey('abbinamenti-migliori'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final line in best) Text(line, style: muted)],
            ),
        ],
      ),
    );
  }

  /// «A», «A e B», «A, B e C».
  static String _joinNames(List<String> names) =>
      names.length <= 1 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} e ${names.last}';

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
          ? (_error != null
              ? Center(child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)))
              : const ItemLoadingSkeleton())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    height: MediaQuery.sizeOf(context).height * 0.45,
                    child: ItemImage(
                        url: item.imageUrl, label: itemPhotoDescription(item), fit: BoxFit.contain, dominantColor: item.dominantColor),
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
                if (_datesSection(theme) case final section?) section,
                if (_weatherSection(theme) case final section?) section,
                if (costPerWearLabel(item) != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    costPerWearLabel(item)!,
                    key: const ValueKey('costo-per-utilizzo'),
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
                if (_combinationsSection(theme, item) case final section?) section,
                if (item.storedOn(_today()))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      key: const ValueKey('in-magazzino'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('In magazzino fino al ${dayLabel(item.storedUntil!)}',
                            style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                        const SizedBox(height: 4),
                        OutlinedButton(
                          onPressed: _unstoring || _deleting ? null : _unstore,
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                          child: const Text('Rimetti nell\'armadio'),
                        ),
                      ],
                    ),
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
                ColourFamilyPicker(
                  current: colourFamilyOf(draft.copyWith(colors: _splitList(_colors.text))),
                  onSelected: (family) {
                    _colors.text = withMainColour(_splitList(_colors.text), family).join(', ');
                    _set((d) => d);
                  },
                ),
                Row(children: [
                  Expanded(
                      child: _Field('Materiale', TextField(controller: _material, onChanged: (_) => _set((d) => d)))),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _Field('Fantasia', TextField(controller: _pattern, onChanged: (_) => _set((d) => d)))),
                ]),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    flex: 3,
                    child: _Field(
                      'Prezzo',
                      TextField(
                        controller: _price,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(hintText: 'es. 59,90', errorText: _priceError),
                        onChanged: (_) => _set((d) => d),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: _Field(
                      'Valuta',
                      DropdownButtonFormField<String>(
                        initialValue: draft.currency,
                        isExpanded: true,
                        items: [
                          for (final c in {..._currencies, draft.currency}) DropdownMenuItem(value: c, child: Text(c)),
                        ],
                        onChanged: (v) => _set((d) => d.withPurchase(
                            priceCents: d.priceCents, currency: v ?? d.currency, purchasedOn: d.purchasedOn)),
                      ),
                    ),
                  ),
                ]),
                _Field(
                  'Data d\'acquisto (gg/mm/aaaa)',
                  TextField(
                    controller: _purchasedOn,
                    keyboardType: TextInputType.datetime,
                    decoration: InputDecoration(hintText: 'gg/mm/aaaa', errorText: _dateError),
                    onChanged: (_) => _set((d) => d),
                  ),
                ),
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
                _loveField(draft),
                // Fuori dal _Field: l'interruttore ha già la sua etichetta, letta insieme al sottotitolo.
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Non propormelo per ora'),
                  subtitle: const Text('Lo stylist non lo propone finché non lo togli'),
                  value: draft.pausedForStylist,
                  onChanged: (on) => _set((d) => d.copyWith(pausedForStylist: on)),
                ),
                const SizedBox(height: 8),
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
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: _Field(
                      'Temperatura min °C',
                      TextField(
                        key: const ValueKey('temp-min'),
                        controller: _minTemp,
                        keyboardType: const TextInputType.numberWithOptions(signed: true),
                        decoration: InputDecoration(hintText: 'facoltativa', errorText: _minTempError),
                        onChanged: (_) => _set((d) => d),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _Field(
                      'Temperatura max °C',
                      TextField(
                        key: const ValueKey('temp-max'),
                        controller: _maxTemp,
                        keyboardType: const TextInputType.numberWithOptions(signed: true),
                        decoration: InputDecoration(hintText: 'facoltativa', errorText: _maxTempError),
                        onChanged: (_) => _set((d) => d),
                      ),
                    ),
                  ),
                ]),
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    'Se li compili, lo stylist usa questi gradi al posto del calore. Non valgono per accessori e borse.',
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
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
                Semantics(
                  header: true,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('Dettagli', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                  ),
                ),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    flex: 3,
                    child: _Field(
                      'Marca',
                      TextField(
                        key: const ValueKey('dettaglio-marca'),
                        controller: _brand,
                        inputFormatters: [LengthLimitingTextInputFormatter(maxBrandLength)],
                        onChanged: (_) => _set((d) => d),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: _Field(
                      'Taglia',
                      TextField(
                        key: const ValueKey('dettaglio-taglia'),
                        controller: _size,
                        inputFormatters: [LengthLimitingTextInputFormatter(maxSizeLength)],
                        onChanged: (_) => _set((d) => d),
                      ),
                    ),
                  ),
                ]),
                _Field(
                  'Note',
                  TextField(
                    key: const ValueKey('dettaglio-note'),
                    controller: _notes,
                    minLines: 2,
                    maxLines: 5,
                    inputFormatters: [LengthLimitingTextInputFormatter(maxNotesLength)],
                    onChanged: (_) => _set((d) => d),
                  ),
                ),
                _Field(
                  'Cura del capo',
                  TextField(
                    key: const ValueKey('dettaglio-cura'),
                    controller: _care,
                    decoration: const InputDecoration(hintText: 'es. lavare a 30 gradi'),
                    inputFormatters: [LengthLimitingTextInputFormatter(maxCareLength)],
                    onChanged: (_) => _set((d) => d),
                  ),
                ),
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
