import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../storage/local_looks_repository.dart';
import '../storage/local_wardrobe_repository.dart';
import '../storage/settings_repository.dart';
import '../stylist/availability.dart';
import '../stylist/coverage.dart';
import '../stylist/weather.dart';
import '../weather/cities.dart';
import '../weather/location.dart';
import '../widgets/item_card.dart';
import '../widgets/style_vote.dart';

/// Quanto vale un meteo già letto prima di chiederlo di nuovo quando si torna sulla scheda.
const _weatherFreshness = Duration(minutes: 30);

const _credits = 'Dati meteo: Open-Meteo.com (CC BY 4.0)';

/// Lo stylist: il meteo (dalla posizione del telefono o da una città scelta a mano) e una proposta di
/// outfit con i capi dell'armadio, composta dalle regole sul telefono: per ogni ruolo il capo messo da
/// meno tempo. Il permesso di posizione si chiede solo al tocco di «Usa la mia posizione».
class StylistScreen extends StatefulWidget {
  const StylistScreen({super.key, required this.onAddItems});

  /// «Aggiungi un capo»: apre la sezione Aggiungi.
  final VoidCallback onAddItems;

  @override
  State<StylistScreen> createState() => StylistScreenState();
}

class StylistScreenState extends State<StylistScreen> {
  late AppServices _services;
  late LocalWardrobeRepository _wardrobe;
  bool _started = false;
  Future<void> _ready = Future.value();

  List<Item>? _items;
  String? _itemsError;

  WeatherSource? _source;
  WeatherCity? _city;

  /// L'utente ha toccato «Cambia»: si rivedono le scelte del meteo.
  bool _changing = false;
  bool _fetching = false;
  WeatherSummary? _weather;
  String? _problem;
  DateTime? _weatherAt;

  /// Numera le richieste di meteo: una risposta arrivata dopo una richiesta più nuova si butta.
  int _generation = 0;

  bool _savingLook = false;

  /// I capi della proposta già salvata come look (per non salvarla due volte di seguito).
  String? _savedOutfitKey;

  /// L'id del look creato dal salvataggio: serve a sapere se esiste ancora (può essere cancellato dalla scheda Look).
  String? _savedLookId;

  /// Il voto dato alla proposta con i capi di [_voteKey]: se la proposta cambia non vale più.
  StyleVote? _vote;
  String? _voteKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _services = ServicesScope.of(context);
    _wardrobe = WardrobeScope.of(context);
    if (!_started) {
      _started = true;
      _ready = _start();
    }
  }

  /// All'apertura dell'app si leggono solo impostazioni e capi: il meteo e la posizione partono
  /// quando la scheda viene mostrata (prima [reload]).
  Future<void> _start() async {
    try {
      _source = await _services.settings.weatherSource();
      _city = await _services.settings.weatherCity();
    } catch (_) {
      // Impostazioni non leggibili: si ripartisce dalla scelta del meteo, niente di grave.
      _source = null;
      _city = null;
    }
    if (!mounted) return;
    await _loadItems();
  }

  /// Rilegge l'armadio e, se il meteo è vecchio, lo richiede. Non chiede mai il permesso di posizione.
  /// Chiamata quando la scheda diventa visibile; senza capi non fa nessuna richiesta di rete.
  Future<void> reload() async {
    await _ready;
    if (!mounted) return;
    final at = _weatherAt;
    final stale = at == null || DateTime.now().difference(at) > _weatherFreshness;
    final wasFetching = _fetching;
    // Se il meteo si dovrà chiedere, lo stato «in caricamento» parte PRIMA di rileggere i capi: nei
    // fotogrammi di attesa non si vede una proposta calcolata senza meteo che poi sparisce. Con l'armadio
    // vuoto non cambia niente a schermo (c'è l'invito ad aggiungere un capo).
    final early = stale && !wasFetching && !_needsChoice && _source != WeatherSource.nessuna;
    if (early) setState(() => _fetching = true);
    await _loadItems();
    if (!mounted) return;
    await _checkSavedLook();
    if (!mounted) return;
    // Si rimette com'era: se il meteo serve davvero, _refreshWeather lo riaccende subito, senza un fotogramma in mezzo.
    if (early) setState(() => _fetching = false);
    if ((_items ?? const <Item>[]).isEmpty) return;
    if (stale && !wasFetching) await _refreshWeather();
  }

  /// Se il look salvato non esiste più (cancellato dalla scheda Look) si può salvare di nuovo la proposta.
  /// Se la lettura fallisce non si cambia niente.
  Future<void> _checkSavedLook() async {
    final id = _savedLookId;
    if (id == null) return;
    try {
      final look = await _services.looks.getLook(id);
      if (!mounted || _savedLookId != id) return;
      if (look == null) {
        setState(() {
          _savedLookId = null;
          _savedOutfitKey = null;
        });
      }
    } catch (_) {
      // Look non leggibile: il pulsante resta com'è.
    }
  }

  Future<void> _loadItems() async {
    try {
      final items = await _wardrobe.listItems();
      if (!mounted) return;
      setState(() {
        _items = items;
        _itemsError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _itemsError = 'Impossibile leggere l\'armadio.');
    }
  }

  bool get _needsChoice =>
      _changing || _source == null || (_source == WeatherSource.citta && _city == null);

  /// Il meteo per la scelta salvata (senza permesso: con la posizione solo se già concesso).
  Future<void> _refreshWeather() async {
    final source = _source;
    final city = _city;
    if (_needsChoice || source == WeatherSource.nessuna) {
      if (mounted) {
        setState(() {
          _weather = null;
          _problem = null;
        });
      }
      return;
    }
    final generation = ++_generation;
    setState(() {
      _fetching = true;
      _problem = null;
    });
    if (source == WeatherSource.posizione) {
      final located = await _services.location.locate(askPermission: false);
      if (!mounted || generation != _generation) return;
      if (located.status != LocationStatus.ok) {
        setState(() {
          _fetching = false;
          _weather = null;
          _problem = located.status == LocationStatus.negato
              ? 'Non ho il permesso di leggere la posizione: tocca «Usa la mia posizione» oppure scegli una città.'
              : _locationProblem(located.status);
        });
        return;
      }
      await _loadWeather(located.lat!, located.lon!, generation);
    } else {
      await _loadWeather(city!.lat, city.lon, generation);
    }
  }

  Future<void> _loadWeather(double lat, double lon, int generation) async {
    final weather = await _services.weather.forecast(lat, lon);
    if (!mounted || generation != _generation) return;
    setState(() {
      _fetching = false;
      _weather = weather;
      _weatherAt = weather == null ? null : DateTime.now();
      _problem = weather == null
          ? 'Meteo non disponibile (serve Internet). La proposta non tiene conto del tempo.'
          : null;
    });
  }

  String _locationProblem(LocationStatus status) => switch (status) {
        LocationStatus.negato => 'Permesso di posizione negato. Puoi riprovare o scegliere una città.',
        LocationStatus.negatoSempre =>
          'Permesso di posizione negato. Puoi darlo dalle impostazioni di Android, oppure scegliere una città.',
        LocationStatus.servizioSpento => 'La posizione del telefono è spenta: accendila oppure scegli una città.',
        _ => 'Non sono riuscito a leggere la posizione. Riprova o scegli una città.',
      };

  /// Salva la scelta; se il database non risponde la scelta vale per questa sessione e basta.
  Future<void> _remember(Future<void> Function() save) async {
    try {
      await save();
    } catch (_) {
      // Niente di grave: alla prossima apertura si sceglie di nuovo.
    }
  }

  Future<void> _useLocation() async {
    final generation = ++_generation;
    setState(() {
      _fetching = true;
      _problem = null;
    });
    final located = await _services.location.locate(askPermission: true);
    if (!mounted || generation != _generation) return;
    if (located.status != LocationStatus.ok) {
      setState(() {
        _fetching = false;
        _problem = _locationProblem(located.status);
      });
      return;
    }
    setState(() {
      _source = WeatherSource.posizione;
      _changing = false;
    });
    await _remember(() => _services.settings.setWeatherSource(WeatherSource.posizione));
    if (!mounted || generation != _generation) return;
    await _loadWeather(located.lat!, located.lon!, generation);
  }

  Future<void> _pickCity() async {
    final city = await showModalBottomSheet<WeatherCity>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _CityPicker(),
    );
    if (city == null || !mounted) return;
    final generation = ++_generation;
    setState(() {
      _source = WeatherSource.citta;
      _city = city;
      _changing = false;
      _fetching = true;
      _problem = null;
    });
    await _remember(() async {
      await _services.settings.setWeatherCity(city);
      await _services.settings.setWeatherSource(WeatherSource.citta);
    });
    if (!mounted || generation != _generation) return;
    await _loadWeather(city.lat, city.lon, generation);
  }

  Future<void> _withoutWeather() async {
    _generation++;
    setState(() {
      _source = WeatherSource.nessuna;
      _changing = false;
      _fetching = false;
      _weather = null;
      _problem = null;
    });
    await _remember(() => _services.settings.setWeatherSource(WeatherSource.nessuna));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final items = _items;
    final title = Text('Stylist', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold));
    final List<Widget> body;
    if (items == null) {
      body = [
        if (_itemsError != null) Text(_itemsError!, style: TextStyle(color: theme.colorScheme.error))
        else const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator())),
      ];
    } else if (items.isEmpty) {
      body = [
        Container(
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outline, width: 2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(children: [
            Icon(Icons.auto_awesome_outlined, size: 40, color: muted),
            const SizedBox(height: 12),
            const Text('Non ho ancora capi da proporti', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Aggiungi qualche capo: poi ti propongo cosa mettere in base al meteo.',
                textAlign: TextAlign.center, style: TextStyle(color: muted)),
            const SizedBox(height: 16),
            FilledButton(onPressed: widget.onAddItems, child: const Text('Aggiungi un capo')),
          ]),
        ),
      ];
    } else {
      body = [
        _weatherCard(theme),
        const SizedBox(height: 16),
        // Mentre si cerca il meteo non si mostra una proposta calcolata senza.
        if (!(_fetching && _source != WeatherSource.nessuna)) ..._proposal(theme, items),
        const SizedBox(height: 24),
        Text(_credits, style: TextStyle(fontSize: 12, color: muted)),
      ];
    }
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [title, const SizedBox(height: 16), ...body],
      ),
    );
  }

  Widget _weatherCard(ThemeData theme) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final weather = _weather;
    final source = _source;
    final place = source == WeatherSource.posizione
        ? 'dalla posizione del telefono'
        : (source == WeatherSource.citta ? _city?.name : null);
    final children = <Widget>[
      const Text('Meteo', style: TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
    ];
    if (_fetching) {
      children.add(Semantics(
        liveRegion: true,
        child: const Row(children: [
          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 8),
          Flexible(child: Text('Sto cercando il meteo…')),
        ]),
      ));
    } else if (weather != null) {
      final now = weather.temperatureC ?? weather.feelsLikeC;
      children
        ..add(Text('$now °C${weather.description == null ? '' : ', ${weather.description}'}',
            style: theme.textTheme.titleMedium))
        ..add(Text(
          'Percepiti ${weather.feelsLikeC} °C · min ${weather.minC} / max ${weather.maxC} °C · '
          'pioggia ${weather.precipitationProbability}%',
          style: TextStyle(color: muted),
        ));
      if (place != null) children.add(Text('Luogo: $place', style: TextStyle(color: muted)));
      if (weather.note != null) children.add(Text(weather.note!, style: TextStyle(color: muted)));
    } else if (source == WeatherSource.nessuna && !_needsChoice) {
      children.add(Text('Proposta senza meteo.', style: TextStyle(color: muted)));
    } else if (_needsChoice && _problem == null) {
      children.add(Text(
        'Per scegliere i capi giusti mi serve il meteo: usa la posizione del telefono (approssimativa) '
        'oppure scegli una città.',
        style: TextStyle(color: muted),
      ));
    }
    final problem = _problem;
    if (problem != null && !_fetching) {
      children.add(Semantics(liveRegion: true, child: Text(problem, style: TextStyle(color: theme.colorScheme.error))));
    }
    children.add(const SizedBox(height: 12));
    final choosing = _needsChoice || (problem != null && !_fetching);
    if (_fetching) {
      // Niente pulsanti finché la richiesta è in corso.
    } else if (choosing) {
      children.addAll([
        FilledButton.icon(
          onPressed: _useLocation,
          icon: const Icon(Icons.my_location),
          label: const Text('Usa la mia posizione'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _pickCity,
          icon: const Icon(Icons.location_city),
          label: const Text('Scegli una città'),
        ),
        const SizedBox(height: 4),
        TextButton(onPressed: _withoutWeather, child: const Text('Senza meteo')),
      ]);
    } else {
      children.add(Align(
        alignment: Alignment.centerLeft,
        child: TextButton(onPressed: () => setState(() => _changing = true), child: const Text('Cambia')),
      ));
    }
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
  }

  static String _outfitKey(List<Item> outfit) => outfit.map((i) => i.id).join(',');

  Widget _saveLookButton(List<Item> outfit) {
    final saved = _savedOutfitKey == _outfitKey(outfit);
    return OutlinedButton.icon(
      onPressed: saved || _savingLook ? null : () => _saveLook(outfit),
      icon: Icon(saved ? Icons.check : Icons.bookmark_add_outlined),
      label: Text(saved ? 'Look salvato' : 'Salva come look'),
    );
  }

  /// Salva la proposta nei look (origine «stylist», gli stessi capi). Una proposta già salvata non si
  /// salva due volte di seguito.
  Future<void> _saveLook(List<Item> outfit) async {
    if (_savingLook) return;
    final key = _outfitKey(outfit);
    final messenger = ScaffoldMessenger.of(context);
    final now = DateTime.now();
    final day = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
    setState(() => _savingLook = true);
    try {
      final look = await _services.looks.createLook(
        title: 'Look dello stylist del $day',
        itemIds: [for (final item in outfit) item.id],
        source: lookSourceStylist,
      );
      if (!mounted) return;
      setState(() {
        _savedOutfitKey = key;
        _savedLookId = look.id;
      });
      messenger.showSnackBar(const SnackBar(content: Text('Look salvato nella scheda Look.')));
    } on LookException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
    } finally {
      if (mounted) setState(() => _savingLook = false);
    }
  }

  /// Salva il voto della proposta [outfit]: il primo voto lo crea, quelli dopo lo cambiano. Solo i capi
  /// della proposta e il voto; non tocca lo storico dei capi indossati. Gli errori li mostra il widget del voto.
  Future<void> _voteOutfit(List<Item> outfit, bool liked, List<StyleReason> reasons) async {
    final key = _outfitKey(outfit);
    final current = _voteKey == key ? _vote : null;
    StyleVote? saved;
    if (current != null && await _services.votes.updateVote(current.id, liked: liked, reasons: reasons)) {
      saved = await _services.votes.getVote(current.id);
    }
    saved ??= await _services.votes.recordVote(
      itemIds: [for (final item in outfit) item.id],
      liked: liked,
      reasons: reasons,
    );
    if (!mounted) return;
    setState(() {
      _vote = saved;
      _voteKey = key;
    });
  }

  List<Widget> _proposal(ThemeData theme, List<Item> items) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final available = availableForStylist(items);
    if (available.isEmpty) {
      // Ci sono capi, ma nessuno disponibile: messaggio dedicato, non il «non ne hai» della copertura.
      final anyPaused = items.any((item) => item.pausedForStylist);
      return [
        Text('La proposta di oggi', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(anyPaused
              ? 'Oggi nessun capo è disponibile: cambia lo stato di qualche capo o togli «Non propormelo per ora» dalla sua scheda.'
              : 'Oggi nessun capo è disponibile: cambia lo stato di qualche capo dalla sua scheda.'),
        ),
      ];
    }
    final cov = coverage(available, _weather);
    final outfit = cov.possible
        ? composeOutfit(cov.eligible, cov.rules, rescuedIds: cov.rescuedIds)
        : const <Item>[];
    return [
      Text('La proposta di oggi', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      if (outfit.isNotEmpty) ...[
        Text('Ti propongo questi capi, tra quelli che metti da più tempo.', style: TextStyle(color: muted)),
        const SizedBox(height: 8),
        for (final item in outfit) _OutfitRow(item: item),
        _saveLookButton(outfit),
        StyleVoteBar(
          vote: _voteKey == _outfitKey(outfit) ? _vote : null,
          onChanged: (liked, reasons) => _voteOutfit(outfit, liked, reasons),
        ),
      ],
      if (cov.message != null) ...[
        const SizedBox(height: 8),
        Semantics(liveRegion: true, child: Text(cov.message!)),
      ],
      if (outfit.isEmpty) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: widget.onAddItems,
          icon: const Icon(Icons.add),
          label: const Text('Aggiungi un capo'),
        ),
      ],
      for (final warning in cov.warnings) ...[
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline, size: 18, color: muted),
          const SizedBox(width: 8),
          Expanded(child: Text(warning, style: TextStyle(color: muted))),
        ]),
      ],
    ];
  }
}

/// Un capo della proposta: foto, nome e categoria.
class _OutfitRow extends StatelessWidget {
  const _OutfitRow({required this.item});
  final Item item;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        SizedBox(
          width: 72,
          height: 72,
          child: ItemImage(url: item.imageUrl, label: item.name, dominantColor: item.dominantColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
            Text(categoryLabel(item.category), style: TextStyle(fontSize: 12, color: muted)),
          ]),
        ),
      ]),
    );
  }
}

/// Scelta della città dall'elenco dell'app, con ricerca: niente rete.
class _CityPicker extends StatefulWidget {
  const _CityPicker();

  @override
  State<_CityPicker> createState() => _CityPickerState();
}

class _CityPickerState extends State<_CityPicker> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final cities = searchCities(_query);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Cerca una città', prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: cities.isEmpty
                  ? const Center(child: Text('Nessuna città trovata nell\'elenco.'))
                  : ListView.builder(
                      itemCount: cities.length,
                      itemBuilder: (context, i) => ListTile(
                        title: Text(cities[i].name),
                        onTap: () => Navigator.of(context).pop(cities[i]),
                      ),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
