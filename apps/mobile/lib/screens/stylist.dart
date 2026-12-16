import 'package:flutter/material.dart';

import '../app.dart';
import '../item_description.dart';
import '../models.dart';
import '../reduced_motion.dart';
import '../recent_proposals.dart';
import '../storage/local_looks_repository.dart';
import '../storage/local_plans_repository.dart';
import '../storage/local_wardrobe_repository.dart';
import '../storage/settings_repository.dart';
import '../stylist/availability.dart';
import '../stylist/capsule.dart';
import '../stylist/coverage.dart';
import '../stylist/manual_weather.dart';
import '../stylist/outfit_rules.dart';
import '../stylist/weather.dart';
import '../weather/cities.dart';
import '../weather/location.dart';
import '../wear_day.dart';
import '../wear_weather.dart';
import '../weekly_dislikes.dart';
import '../widgets/item_card.dart';
import '../widgets/loading_skeleton.dart';
import '../widgets/stylist_thinking.dart';
import '../widgets/style_vote.dart';

/// Quanto vale un meteo già letto prima di chiederlo di nuovo quando si torna sulla scheda.
const _weatherFreshness = Duration(minutes: 30);

const _credits = 'Dati meteo: Open-Meteo.com (CC BY 4.0)';

/// Lo stylist: il meteo (dalla posizione del telefono o da una città scelta a mano) e una proposta di
/// outfit con i capi dell'armadio, composta dalle regole sul telefono: per ogni ruolo il capo messo da
/// meno tempo. Il permesso di posizione si chiede solo al tocco di «Usa la mia posizione».
class StylistScreen extends StatefulWidget {
  const StylistScreen({super.key, required this.onAddItems, this.planDay, this.startsHidden = false});

  /// La scheda è costruita ma nascosta (HomeShell): le mancanze si contano solo da quando [reload] la mostra.
  final bool startsHidden;

  /// «Aggiungi un capo»: apre la sezione Aggiungi.
  final VoidCallback onAddItems;

  /// Se c'è (YYYY-MM-DD) la schermata è una pagina a sé, aperta dalla pianificazione della settimana: il
  /// meteo è quello previsto per quel giorno e al posto di «Salva come look» c'è «Pianifica per …».
  /// Senza, è la scheda Stylist di sempre.
  final String? planDay;

  @override
  State<StylistScreen> createState() => StylistScreenState();
}

class StylistScreenState extends State<StylistScreen> {
  late AppServices _services;
  late LocalWardrobeRepository _wardrobe;
  bool _started = false;

  /// La scheda è stata mostrata (o non nasce nascosta): solo allora le mancanze entrano nella lista dei desideri.
  late bool _shown = !widget.startsHidden;
  Future<void> _ready = Future.value();

  List<Item>? _items;
  String? _itemsError;

  /// I giorni passati con il meteo salvato e i capi indossati.
  List<WornWeatherDay> _weatherDays = const [];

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

  /// true: subito dopo un voto negativo ci sono già 3 combinazioni con voto negativo questa settimana.
  bool _pairsHint = false;

  /// La sensibilità al freddo delle Impostazioni (-4..+4 °C), riletta a ogni ricarica.
  int _sensitivity = 0;

  /// I meteo salvati dall'utente (preset), riletti a ogni ricarica.
  List<ManualWeather> _presets = const [];

  /// Le capsule e quella scelta per lo stylist (null: tutto l'armadio), rilette a ogni ricarica.
  List<Capsule> _capsules = const [];
  String? _capsuleId;

  /// Il meteo impostato a mano per questa richiesta: solo in memoria, non si salva mai. Se c'è, prevale
  /// su quello reale.
  ManualWeather? _manual;
  bool _manualOpen = false;
  String? _manualName;
  bool _manualRain = false;
  String? _manualError;
  final _manualMin = TextEditingController();
  final _manualMax = TextEditingController();
  final _presetName = TextEditingController();

  @override
  void dispose() {
    _manualMin.dispose();
    _manualMax.dispose();
    _presetName.dispose();
    super.dispose();
  }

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
    await _loadStylistSettings();
    if (!mounted) return;
    await _loadItems();
    // Come pagina a sé non c'è nessuna scheda che la mostri chiamando reload(): parte da sola.
    if (widget.planDay != null) await _reloadNow();
  }

  /// Rilegge l'armadio e, se il meteo è vecchio, lo richiede. Non chiede mai il permesso di posizione.
  /// Chiamata quando la scheda diventa visibile; senza capi non fa nessuna richiesta di rete.
  Future<void> reload() async {
    _shown = true;
    await _ready;
    if (!mounted) return;
    await _reloadNow();
  }

  Future<void> _reloadNow() async {
    final at = _weatherAt;
    final stale = at == null || DateTime.now().difference(at) > _weatherFreshness;
    final wasFetching = _fetching;
    // Se il meteo si dovrà chiedere, lo stato «in caricamento» parte PRIMA di rileggere i capi: nei
    // fotogrammi di attesa non si vede una proposta calcolata senza meteo che poi sparisce. Con l'armadio
    // vuoto non cambia niente a schermo (c'è l'invito ad aggiungere un capo).
    final early = stale && !wasFetching && !_needsChoice && _source != WeatherSource.nessuna;
    if (early) setState(() => _fetching = true);
    await _loadStylistSettings();
    if (!mounted) return;
    await _loadItems();
    if (!mounted) return;
    await _loadWeatherDays();
    if (!mounted) return;
    await _checkSavedLook();
    if (!mounted) return;
    // Si rimette com'era: se il meteo serve davvero, _refreshWeather lo riaccende subito, senza un fotogramma in mezzo.
    if (early) setState(() => _fetching = false);
    if ((_items ?? const <Item>[]).isEmpty) return;
    if (stale && !wasFetching) await _refreshWeather();
  }

  /// Rilegge sensibilità e preset (cambiano dalle Impostazioni). Se non si leggono valgono 0 e nessun preset.
  Future<void> _loadStylistSettings() async {
    int sensitivity;
    List<ManualWeather> presets;
    try {
      sensitivity = await _services.settings.sensitivity();
    } catch (_) {
      sensitivity = 0;
    }
    try {
      presets = await _services.settings.weatherPresets();
    } catch (_) {
      presets = const [];
    }
    // La capsula scelta: se non si legge, o non esiste più, vale tutto l'armadio (e la scelta si toglie).
    var capsules = const <Capsule>[];
    String? capsuleId;
    try {
      capsules = await _services.capsules.listCapsules();
      capsuleId = await _services.settings.stylistCapsuleId();
      if (capsuleId != null && !capsules.any((c) => c.id == capsuleId)) {
        capsuleId = null;
        await _remember(() => _services.settings.setStylistCapsuleId(null));
      }
    } catch (_) {
      capsuleId = null;
    }
    if (!mounted) return;
    _sensitivity = sensitivity;
    _presets = presets;
    _capsules = capsules;
    _capsuleId = capsuleId;
  }

  /// La capsula scelta per lo stylist, se c'è.
  Capsule? get _activeCapsule {
    final id = _capsuleId;
    if (id == null) return null;
    return _capsules.where((c) => c.id == id).firstOrNull;
  }

  Future<void> _chooseCapsule() async {
    final choice = await showModalBottomSheet<({String? id})>(
      context: context,
      sheetAnimationStyle: reducedMotionStyle(context),
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              title: const Text('Tutto l\'armadio'),
              trailing: _capsuleId == null ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(sheet).pop((id: null)),
            ),
            for (final capsule in _capsules)
              ListTile(
                title: Text(capsule.name),
                subtitle: Text([
                  capsule.itemIds.length == 1 ? '1 capo' : '${capsule.itemIds.length} capi',
                  if (capsule.hasDates) capsuleDatesText(capsule),
                ].join(' · ')),
                trailing: _capsuleId == capsule.id ? const Icon(Icons.check) : null,
                onTap: () => Navigator.of(sheet).pop((id: capsule.id)),
              ),
          ]),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => _capsuleId = choice.id);
    await _remember(() => _services.settings.setStylistCapsuleId(choice.id));
  }

  /// «Capsula: Ufficio» (o «Capsula: tutto l'armadio»): apre la scelta della capsula. Compare solo se ci sono
  /// capsule da scegliere.
  Widget _capsuleChip() {
    if (_capsules.isEmpty) return const SizedBox.shrink();
    final capsule = _activeCapsule;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ActionChip(
          key: const ValueKey('capsula-scelta'),
          avatar: const Icon(Icons.workspaces_outline, size: 18),
          label: Text(capsule == null ? 'Capsula: tutto l\'armadio' : 'Capsula: ${capsule.name}'),
          onPressed: _chooseCapsule,
        ),
      ),
    );
  }

  /// «Usa tutto l'armadio»: toglie la capsula dalla scelta.
  Future<void> _useWholeWardrobe() async {
    setState(() => _capsuleId = null);
    await _remember(() => _services.settings.setStylistCapsuleId(null));
  }

  /// I giorni passati con il meteo salvato, per «Cosa hai messo con questo tempo». Se la lettura fallisce
  /// la sezione non compare.
  Future<void> _loadWeatherDays() async {
    List<WornWeatherDay> days;
    try {
      days = await _wardrobe.weatherDays();
    } catch (_) {
      days = const [];
    }
    if (!mounted) return;
    setState(() => _weatherDays = days);
  }

  /// La sezione con i giorni passati più simili al meteo della proposta e i capi indossati quel giorno.
  /// Vuota senza meteo, senza giorni simili o se i capi di quei giorni non ci sono più.
  List<Widget> _similarDays(ThemeData theme, List<Item> items, WeatherSummary? effective) {
    if (effective == null) return const [];
    final reference = WearWeather.fromSummary(effective);
    final byId = {for (final item in items) item.id: item};
    final known = [
      for (final d in _weatherDays)
        WornWeatherDay(day: d.day, weather: d.weather, itemIds: [
          for (final id in d.itemIds)
            if (byId.containsKey(id)) id,
        ]),
    ];
    final similar = similarWeatherDays(reference: reference, days: known, today: localDay(DateTime.now()));
    if (similar.isEmpty) return const [];
    final muted = theme.colorScheme.onSurfaceVariant;
    return [
      const SizedBox(height: 16),
      Column(
        key: const ValueKey('stessi-giorni'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('Cosa hai messo con questo tempo',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ),
          for (final d in similar) ...[
            const SizedBox(height: 8),
            Text(wornWeatherLine(d.day, d.weather), style: TextStyle(color: muted)),
            Text([for (final id in d.itemIds) byId[id]!.name].join(', ')),
          ],
        ],
      ),
    ];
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

  /// Mette il meteo della proposta a disposizione della home, da chiamare subito dopo il `setState` che lo
  /// assegna a `_weather` (mai dentro la closure). Solo la scheda Stylist (senza [StylistScreen.planDay]) lo
  /// pubblica, in memoria e solo per oggi; la pagina di un altro giorno no.
  void _publishWeather(WeatherSummary? weather) {
    if (widget.planDay != null) return;
    if (weather == null) {
      _services.todayWeather.clear();
    } else {
      _services.todayWeather.publish(weather, DateTime.now());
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
        _publishWeather(null);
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
        _publishWeather(null);
        return;
      }
      await _loadWeather(located.lat!, located.lon!, generation);
    } else {
      await _loadWeather(city!.lat, city.lon, generation);
    }
  }

  Future<void> _loadWeather(double lat, double lon, int generation) async {
    final planDay = widget.planDay;
    final weather = planDay == null
        ? await _services.weather.forecast(lat, lon)
        : await _services.weather.forecastForDay(lat, lon, planDay);
    if (!mounted || generation != _generation) return;
    setState(() {
      _fetching = false;
      _weather = weather;
      _weatherAt = weather == null ? null : DateTime.now();
      _problem = weather != null
          ? null
          : (planDay == null
              ? 'Meteo non disponibile (serve Internet). La proposta non tiene conto del tempo.'
              : 'Previsione per ${shortDayLabel(planDay)} non disponibile. La proposta non tiene conto del tempo.');
    });
    _publishWeather(weather);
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
      sheetAnimationStyle: reducedMotionStyle(context),
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const CityPicker(),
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
    _publishWeather(null);
    await _remember(() => _services.settings.setWeatherSource(WeatherSource.nessuna));
  }

  /// Il meteo da mettere nelle regole: quello a mano se c'è, altrimenti quello reale.
  WeatherSummary? get _effectiveWeather => _manual?.toSummary() ?? _weather;

  /// Legge i campi del pannello; null (con l'errore mostrato) se non sono validi.
  ManualWeather? _readManualFields({String? name, bool preset = false}) {
    final min = int.tryParse(_manualMin.text.trim().replaceAll('−', '-'));
    final max = int.tryParse(_manualMax.text.trim().replaceAll('−', '-'));
    String? error;
    ManualWeather? weather;
    if (min == null || max == null) {
      error = 'Scrivi la minima e la massima in gradi';
    } else {
      weather = ManualWeather(name: name, minC: min, maxC: max, rain: _manualRain);
      error = weather.validate(preset: preset);
    }
    setState(() => _manualError = error);
    return error == null ? weather : null;
  }

  void _useManual() {
    // Il nome del preset scelto resta solo se i gradi e la pioggia non sono stati cambiati.
    final chosen = _manualName == null ? null : _presets.where((p) => p.name == _manualName).firstOrNull;
    final fields = _readManualFields();
    if (fields == null) return;
    final same = chosen != null &&
        chosen.minC == fields.minC &&
        chosen.maxC == fields.maxC &&
        chosen.rain == fields.rain;
    setState(() {
      _manual = ManualWeather(name: same ? chosen.name : null, minC: fields.minC, maxC: fields.maxC, rain: fields.rain);
      _manualOpen = false;
    });
  }

  Future<void> _savePreset() async {
    final messenger = ScaffoldMessenger.of(context);
    final fields = _readManualFields(name: _presetName.text.trim(), preset: true);
    if (fields == null) return;
    final updated = withPreset(_presets, fields);
    if (updated == null) {
      setState(() => _manualError = 'Hai già $maxWeatherPresets meteo salvati: eliminane uno dalle Impostazioni');
      return;
    }
    try {
      await _services.settings.setWeatherPresets(updated);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
      return;
    }
    if (!mounted) return;
    setState(() {
      _presets = updated;
      _manualName = fields.name;
    });
    messenger.showSnackBar(SnackBar(content: Text('Meteo «${fields.name}» salvato.')));
  }

  void _choosePreset(ManualWeather preset) => setState(() {
        _manualMin.text = '${preset.minC}';
        _manualMax.text = '${preset.maxC}';
        _manualRain = preset.rain;
        _manualName = preset.name;
        _presetName.text = preset.name ?? '';
        _manualError = null;
      });

  void _backToRealWeather() => setState(() {
        _manual = null;
        _manualOpen = false;
        _manualName = null;
        _manualError = null;
      });

  void _openManualPanel() {
    final manual = _manual;
    setState(() {
      _manualOpen = true;
      _manualError = null;
      if (manual != null) {
        _manualMin.text = '${manual.minC}';
        _manualMax.text = '${manual.maxC}';
        _manualRain = manual.rain;
        _manualName = manual.name;
      }
    });
  }

  /// Il pulsante per impostare il meteo a mano, il pannello e «Torna al meteo reale».
  Widget _manualSection(ThemeData theme) {
    final muted = theme.colorScheme.onSurfaceVariant;
    if (_fetching && _manual == null) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      if (!_manualOpen)
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _openManualPanel,
            icon: const Icon(Icons.tune),
            label: Text(_manual == null ? 'Imposta il meteo a mano' : 'Cambia il meteo a mano'),
          ),
          if (_manual != null) TextButton(onPressed: _backToRealWeather, child: const Text('Torna al meteo reale')),
        ]),
      if (_manualOpen)
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Meteo a mano', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Vale solo per questa proposta, a meno che tu lo salvi come preset.', style: TextStyle(color: muted)),
              if (_presets.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final preset in _presets)
                    ChoiceChip(
                      label: Text(preset.name ?? ''),
                      selected: _manualName == preset.name,
                      onSelected: (_) => _choosePreset(preset),
                    ),
                ]),
              ],
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('meteo-min'),
                    controller: _manualMin,
                    keyboardType: const TextInputType.numberWithOptions(signed: true),
                    decoration: const InputDecoration(labelText: 'Minima percepita °C'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const ValueKey('meteo-max'),
                    controller: _manualMax,
                    keyboardType: const TextInputType.numberWithOptions(signed: true),
                    decoration: const InputDecoration(labelText: 'Massima percepita °C'),
                  ),
                ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pioggia'),
                value: _manualRain,
                onChanged: (on) => setState(() => _manualRain = on),
              ),
              TextField(
                key: const ValueKey('meteo-nome'),
                controller: _presetName,
                maxLength: maxPresetNameLength,
                decoration: const InputDecoration(labelText: 'Nome del preset (per salvarlo)'),
              ),
              if (_manualError != null)
                Semantics(
                  liveRegion: true,
                  child: Text(_manualError!, style: TextStyle(color: theme.colorScheme.error)),
                ),
              const SizedBox(height: 8),
              FilledButton(onPressed: _useManual, child: const Text('Usa per questa proposta')),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: _savePreset, child: const Text('Salva come preset')),
              TextButton(
                onPressed: () => setState(() => _manualOpen = false),
                child: const Text('Chiudi'),
              ),
            ]),
          ),
        ),
    ]);
  }

  /// Dove si trova il meteo reale, per la riga «Meteo usato».
  String? get _placeText => _source == WeatherSource.posizione
      ? 'dalla posizione del telefono'
      : (_source == WeatherSource.citta ? _city?.name : null);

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
        else const StylistProposalSkeleton(),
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
        _capsuleChip(),
        _weatherCard(theme),
        _manualSection(theme),
        const SizedBox(height: 16),
        // Mentre si cerca il meteo non si mostra una proposta calcolata senza (col meteo a mano non serve).
        if (_manual != null || !(_fetching && _source != WeatherSource.nessuna))
          ..._proposal(theme, items)
        else ...const [StylistThinking(), SizedBox(height: 12), StylistProposalSkeleton()],
        const SizedBox(height: 24),
        Text(_credits, style: TextStyle(fontSize: 12, color: muted)),
      ];
    }
    final planDay = widget.planDay;
    if (planDay != null) {
      return Scaffold(
        appBar: AppBar(title: Text('Proposta per ${shortDayLabel(planDay)}')),
        body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: body)),
      );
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
          SkeletonPulse(child: SkeletonBlock(width: 16, height: 16, circle: true)),
          SizedBox(width: 8),
          Flexible(child: Text('Sto cercando il meteo…')),
        ]),
      ));
    } else if (weather != null) {
      final now = weather.temperatureC ?? weather.feelsLikeC;
      final planDay = widget.planDay;
      // Per un giorno futuro non c'è una temperatura di adesso: si dice per quale giorno è la previsione.
      final headline = planDay == null
          ? '$now °C${weather.description == null ? '' : ', ${weather.description}'}'
          : '${weather.event?.label ?? shortDayLabel(planDay)}${weather.description == null ? '' : ', ${weather.description}'}';
      children
        ..add(Text(headline, style: theme.textTheme.titleMedium))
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

  Widget _planButton(List<Item> outfit, String day) => FilledButton.icon(
        onPressed: _savingLook ? null : () => _planOutfit(outfit, day),
        icon: const Icon(Icons.event_available),
        label: Text('Pianifica per ${shortDayLabel(day)}'),
      );

  /// Crea il look della proposta (origine «stylist»), lo pianifica per [day] e chiude la pagina. Se la
  /// pianificazione non riesce prova a togliere il look appena creato, per non lasciarne uno che nessuno ha chiesto.
  Future<void> _planOutfit(List<Item> outfit, String day) async {
    if (_savingLook) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final plans = _services.plans;
    final looks = _services.looks;
    setState(() => _savingLook = true);
    Look? created;
    try {
      created = await looks.createLook(
        title: 'Look dello stylist per ${shortDayLabel(day)}',
        itemIds: [for (final item in outfit) item.id],
        source: lookSourceStylist,
      );
      await plans.planLook(day, created.id);
      if (!mounted) return;
      navigator.pop(true);
    } on PlanException catch (e) {
      await _discardCreated(looks, created);
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      if (mounted) setState(() => _savingLook = false);
    } on LookException catch (e) {
      await _discardCreated(looks, created);
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      if (mounted) setState(() => _savingLook = false);
    } catch (_) {
      await _discardCreated(looks, created);
      messenger.showSnackBar(const SnackBar(content: Text('Pianificazione non riuscita. Riprova.')));
      if (mounted) setState(() => _savingLook = false);
    }
  }

  Future<void> _discardCreated(LocalLooksRepository looks, Look? created) async {
    if (created == null) return;
    try {
      await looks.deleteLook(created.id);
    } catch (_) {
      // Il look resta tra quelli salvati: si può cancellare dalla scheda Look.
    }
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
    final hint = await pairsHintDue(_services.votes.weeklyDislikeCount, saved);
    if (!mounted) return;
    setState(() {
      _vote = saved;
      _voteKey = key;
      _pairsHint = hint;
    });
  }

  /// La proposta (capi, tipo di meteo e numeri) già registrata tra le «Ultime proposte»: se la schermata si
  /// ricostruisce con la stessa proposta non si scrive di nuovo.
  String? _recordedKey;

  /// Registra la proposta mostrata tra le ultime 20, una volta per ogni proposta diversa. Si chiama dalla
  /// costruzione della schermata: niente `setState` e la scrittura parte dopo il fotogramma. Un errore non
  /// cambia la schermata.
  void _recordProposal(List<Item> outfit, WeatherSummary? effective) {
    final kind = _manual != null
        ? ProposalWeatherKind.manuale
        : (_weather != null ? ProposalWeatherKind.reale : ProposalWeatherKind.nessuno);
    final weather = effective == null ? null : WearWeather.fromSummary(effective);
    final ids = [for (final item in outfit) item.id];
    final key = '${ids.join(',')}|${kind.code}|${weather?.label}';
    if (key == _recordedKey) return;
    _recordedKey = key;
    final proposals = _services.proposals;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await proposals.recordProposal(itemIds: ids, weatherKind: kind, weather: weather);
      } catch (e) {
        debugPrint('Proposta non registrata: $e');
      }
    });
  }

  /// Le mancanze (categorie e meteo) già contate nella lista dei desideri in questa sessione: se la schermata si
  /// ricostruisce con lo stesso suggerimento non si conta di nuovo.
  String? _missingKey;

  /// Conta nella lista dei desideri le categorie che lo stylist dice mancare, una volta per ogni suggerimento
  /// diverso. Come [_recordProposal]: niente `setState`, la scrittura parte dopo il fotogramma e un errore
  /// non cambia la schermata.
  void _recordMissing(List<String> missing, WeatherSummary? effective) {
    final kind = _manual != null
        ? ProposalWeatherKind.manuale
        : (_weather != null ? ProposalWeatherKind.reale : ProposalWeatherKind.nessuno);
    final weather = effective == null ? null : WearWeather.fromSummary(effective);
    final key = '${missing.join(',')}|${kind.code}|${weather?.label}';
    if (key == _missingKey) return;
    _missingKey = key;
    final wishlist = _services.wishlist;
    final categories = List<String>.of(missing);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await wishlist.recordMissing(categories);
      } catch (e) {
        debugPrint('Mancanza non registrata: $e');
      }
    });
  }

  List<Widget> _proposal(ThemeData theme, List<Item> items) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final day = widget.planDay ?? localDay(DateTime.now());
    final allAvailable = availableForStylist(items, today: day);
    if (allAvailable.isEmpty) {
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
    // La capsula limita i capi PRIMA delle regole: così nemmeno il «ripescaggio» di selectEligible può
    // riportare capi che non ne fanno parte. Fuori dalle sue date non vale e si dice.
    final capsule = _activeCapsule;
    final capsuleOn = capsule != null && capsuleApplies(capsule, day);
    final available = capsuleOn ? onlyCapsule(allAvailable, capsule) : allAvailable;
    final effective = _effectiveWeather;
    final cov = coverage(available, effective, baseRules: layeringRules(effective, sensitivityC: _sensitivity));
    final outfit = cov.possible
        ? composeOutfit(cov.eligible, cov.rules, rescuedIds: cov.rescuedIds)
        : const <Item>[];
    final planDay = widget.planDay;
    if (planDay == null && outfit.isNotEmpty) _recordProposal(outfit, effective);
    // Non a scheda nascosta e non mentre il meteo è atteso: una sola apertura conta una volta.
    final weatherAwaited = !_needsChoice &&
        _source != WeatherSource.nessuna &&
        _weather == null &&
        _manual == null &&
        _problem == null;
    // Con una capsula che vale, le mancanze sono quelle della capsula e non dell'armadio: non vanno nella lista dei desideri.
    if (planDay == null && _shown && !weatherAwaited && !capsuleOn && cov.missing.isNotEmpty) {
      _recordMissing(cov.missing, effective);
    }
    return [
      Text(planDay == null ? 'La proposta di oggi' : 'La proposta per ${shortDayLabel(planDay)}',
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text(
        usedWeatherText(
          manual: _manual,
          weather: _weather,
          place: _placeText,
          rules: cov.rules,
          sensitivityC: _sensitivity,
        ),
        key: const ValueKey('meteo-usato'),
        style: TextStyle(color: muted),
      ),
      if (capsule != null && !capsuleOn) ...[
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            'La capsula «${capsule.name}» vale ${capsuleDatesText(capsule)}: propongo da tutto l\'armadio.',
            key: const ValueKey('capsula-fuori-date'),
            style: TextStyle(color: muted),
          ),
        ),
      ],
      if (capsuleOn)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Solo capi della capsula «${capsule.name}».',
              key: const ValueKey('capsula-attiva'), style: TextStyle(color: muted)),
        ),
      const SizedBox(height: 8),
      if (outfit.isNotEmpty) ...[
        Text('Ti propongo questi capi, tra quelli che metti da più tempo.', style: TextStyle(color: muted)),
        const SizedBox(height: 8),
        for (final item in outfit) _OutfitRow(item: item),
        if (planDay != null)
          _planButton(outfit, planDay)
        else ...[
          _saveLookButton(outfit),
          StyleVoteBar(
            vote: _voteKey == _outfitKey(outfit) ? _vote : null,
            showPairsHint: _voteKey == _outfitKey(outfit) && _pairsHint,
            onChanged: (liked, reasons) => _voteOutfit(outfit, liked, reasons),
          ),
        ],
      ],
      if (cov.message != null) ...[
        const SizedBox(height: 8),
        Semantics(liveRegion: true, child: Text(cov.message!)),
      ],
      if (outfit.isEmpty) ...[
        const SizedBox(height: 12),
        if (capsuleOn) ...[
          Semantics(
            liveRegion: true,
            child: Text('Nella capsula «${capsule.name}» non ci sono capi adatti per un outfit: '
                'aggiungine dalle capsule oppure usa tutto l\'armadio.'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _useWholeWardrobe,
            icon: const Icon(Icons.checkroom_outlined),
            label: const Text('Usa tutto l\'armadio'),
          ),
          const SizedBox(height: 8),
        ],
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
      ..._similarDays(theme, items, effective),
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
          child: ItemImage(url: item.imageUrl, label: itemPhotoDescription(item), dominantColor: item.dominantColor),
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

/// Scelta della città dall'elenco dell'app, con ricerca: niente rete. La usano anche i viaggi.
class CityPicker extends StatefulWidget {
  const CityPicker({super.key});

  @override
  State<CityPicker> createState() => _CityPickerState();
}

class _CityPickerState extends State<CityPicker> {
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
