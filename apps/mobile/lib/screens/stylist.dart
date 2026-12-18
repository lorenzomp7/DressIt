import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../ai/stylist_writer.dart';
import '../app.dart';
import '../models.dart';
import '../reduced_motion.dart';
import '../recent_proposals.dart';
import '../storage/local_looks_repository.dart';
import '../storage/local_plans_repository.dart';
import '../storage/wardrobe_repository.dart';
import '../storage/settings_repository.dart';
import '../stylist/availability.dart';
import '../stylist/capsule.dart';
import '../stylist/colour_harmony.dart';
import '../stylist/coverage.dart';
import '../stylist/manual_weather.dart';
import '../stylist/outfit_rules.dart';
import '../stylist/required_item.dart';
import '../stylist/shuffle.dart';
import '../stylist/weather.dart';
import '../weather/location.dart';
import '../wear_day.dart';
import '../wear_weather.dart';
import '../weekly_dislikes.dart';
import '../widgets/loading_skeleton.dart';
import '../widgets/stylist_thinking.dart';
import '../widgets/style_vote.dart';

import 'stylist/capsule_chip.dart';
import 'stylist/city_picker.dart';
import 'stylist/manual_weather_section.dart';
import 'stylist/proposal_view.dart';
import 'stylist/weather_card.dart';

export 'stylist/city_picker.dart' show CityPicker;

/// Quanto vale un meteo già letto prima di chiederlo di nuovo quando si torna sulla scheda.
const _weatherFreshness = Duration(minutes: 30);

const _credits = 'Dati meteo: Open-Meteo.com (CC BY 4.0)';

/// Lo stylist: il meteo (dalla posizione del telefono o da una città scelta a mano) e una proposta di
/// outfit con i capi dell'armadio, composta dalle regole sul telefono: per ogni ruolo il capo messo da
/// meno tempo. Il permesso di posizione si chiede solo al tocco di «Usa la mia posizione».
class StylistScreen extends StatefulWidget {
  const StylistScreen({
    super.key,
    required this.onAddItems,
    this.planDay,
    this.startsHidden = false,
    this.requiredItemId,
    this.random,
  });

  /// La scheda è costruita ma nascosta (HomeShell): le mancanze si contano solo da quando [reload] la mostra.
  final bool startsHidden;

  /// «Aggiungi un capo»: apre la sezione Aggiungi.
  final VoidCallback onAddItems;

  /// Se c'è (YYYY-MM-DD) la schermata è una pagina a sé, aperta dalla pianificazione della settimana: il
  /// meteo è quello previsto per quel giorno e al posto di «Salva come look» c'è «Pianifica per …».
  /// Senza, è la scheda Stylist di sempre.
  final String? planDay;

  /// Se c'è, la schermata è la pagina «Abbinalo ora»: ogni proposta contiene questo capo (anche un accessorio,
  /// una borsa o un capospalla facoltativo). Il meteo è quello della scheda Stylist; la capsula non si applica.
  final String? requiredItemId;

  /// Il generatore casuale di «Mescola»; senza, uno nuovo (nei test è fisso).
  final Random? random;

  @override
  State<StylistScreen> createState() => StylistScreenState();
}

class StylistScreenState extends State<StylistScreen> {
  late AppServices _services;
  late WardrobeRepository _wardrobe;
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

  late final Random _random = widget.random ?? Random();

  /// «Mescola»: i capi dell'ultima combinazione scelta, valida finché meteo, capsula e capi adatti non cambiano
  /// ([_shuffleBase]); le combinazioni già viste si ricordano per non ripeterle finché ce ne sono altre.
  List<String>? _shuffledIds;
  String? _shuffleBase;
  final Set<String> _seenKeys = {};

  /// L'ultimo calcolo della proposta, per «Mescola» (capi adatti, regole e copertura).
  ProposalData? _lastData;
  List<Item> _lastEligible = const [];
  String _lastBaseKey = '';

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
    if (widget.planDay != null || widget.requiredItemId != null) await _reloadNow();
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
      builder: (sheet) => CapsuleChoiceSheet(capsules: _capsules, selectedId: _capsuleId),
    );
    if (choice == null || !mounted) return;
    setState(() => _capsuleId = choice.id);
    await _remember(() => _services.settings.setStylistCapsuleId(choice.id));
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
    if (widget.planDay != null || widget.requiredItemId != null) return;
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
              : locationProblemText(located.status);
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
        _problem = locationProblemText(located.status);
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
    final read = readManualWeather(
      minText: _manualMin.text,
      maxText: _manualMax.text,
      rain: _manualRain,
      name: name,
      preset: preset,
    );
    setState(() => _manualError = read.error);
    return read.weather;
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
        if (widget.requiredItemId == null)
          StylistCapsuleChip(capsules: _capsules, active: _activeCapsule, onPressed: _chooseCapsule),
        StylistWeatherCard(
          weather: _weather,
          source: _source,
          placeText: _placeText,
          fetching: _fetching,
          problem: _problem,
          needsChoice: _needsChoice,
          planDay: widget.planDay,
          onUseLocation: _useLocation,
          onPickCity: _pickCity,
          onWithoutWeather: _withoutWeather,
          onChange: () => setState(() => _changing = true),
        ),
        ManualWeatherSection(
          fetching: _fetching,
          manual: _manual,
          open: _manualOpen,
          presets: _presets,
          chosenName: _manualName,
          rain: _manualRain,
          error: _manualError,
          minController: _manualMin,
          maxController: _manualMax,
          nameController: _presetName,
          onOpen: _openManualPanel,
          onBackToReal: _backToRealWeather,
          onChoosePreset: _choosePreset,
          onRainChanged: (on) => setState(() => _manualRain = on),
          onUse: _useManual,
          onSavePreset: _savePreset,
          onClose: () => setState(() => _manualOpen = false),
        ),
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
    if (planDay != null || widget.requiredItemId != null) {
      return Scaffold(
        appBar: AppBar(title: Text(planDay != null ? 'Proposta per ${shortDayLabel(planDay)}' : 'Abbinalo ora')),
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

  static String _outfitKey(List<Item> outfit) => outfitKey(outfit);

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

  /// I calcoli della proposta, con i loro effetti (le «Ultime proposte» e la lista dei desideri). Null se
  /// nessun capo è disponibile. Si chiama dalla costruzione della schermata, nello stesso punto di sempre.
  ProposalData? _computeProposal(List<Item> items) {
    final day = widget.planDay ?? localDay(DateTime.now());
    final allAvailable = availableForStylist(items, today: day);
    final requiredId = widget.requiredItemId;
    final requiredItem = requiredId == null ? null : items.where((i) => i.id == requiredId).firstOrNull;
    // «Abbinalo ora» con un capo che non c'è più o che lo stylist non può usare: si dice, senza proposta.
    if (requiredId != null && (requiredItem == null || !allAvailable.any((i) => i.id == requiredId))) {
      return ProposalData(
        capsule: null,
        capsuleOn: false,
        effective: _effectiveWeather,
        coverage: coverage(const [], _effectiveWeather),
        outfit: const [],
        requiredItem: requiredItem,
        requiredMessage: requiredItem == null
            ? 'Questo capo non è più nell\'armadio.'
            : 'Oggi «${requiredItem.name}» non è disponibile per lo stylist: cambialo dalla sua scheda.',
      );
    }
    if (allAvailable.isEmpty) return null;
    // La capsula limita i capi PRIMA delle regole: così nemmeno il «ripescaggio» di selectEligible può
    // riportare capi che non ne fanno parte. Fuori dalle sue date non vale e si dice. Con «Abbinalo ora» non si applica.
    final capsule = requiredId == null ? _activeCapsule : null;
    final capsuleOn = capsule != null && capsuleApplies(capsule, day);
    final available = capsuleOn ? onlyCapsule(allAvailable, capsule) : allAvailable;
    final effective = _effectiveWeather;
    final cov = coverage(available, effective, baseRules: layeringRules(effective, sensitivityC: _sensitivity));
    List<Item> outfit;
    var warnings = const <String>[];
    String? requiredMessage;
    var shuffleEligible = cov.eligible;
    if (requiredItem != null) {
      final r = requiredOutfit(cov, requiredItem);
      outfit = r.outfit;
      warnings = r.warnings;
      requiredMessage = r.message;
      if (!cov.eligible.any((i) => i.id == requiredItem.id)) shuffleEligible = [...cov.eligible, requiredItem];
    } else {
      outfit = cov.possible ? composeOutfit(cov.eligible, cov.rules, rescuedIds: cov.rescuedIds) : const <Item>[];
    }
    // «Mescola»: la combinazione scelta vale finché meteo, capsula e capi adatti restano gli stessi.
    final baseKey = '${(shuffleEligible.map((i) => i.id).toList()..sort()).join(',')}|'
        '${jsonEncode(cov.rules.toJson())}|${requiredId ?? ''}';
    var shuffled = false;
    final shuffledIds = _shuffledIds;
    if (shuffledIds != null) {
      final byId = {for (final i in shuffleEligible) i.id: i};
      if (_shuffleBase == baseKey && shuffledIds.every(byId.containsKey)) {
        outfit = [for (final id in shuffledIds) byId[id]!];
        shuffled = true;
      } else {
        _shuffledIds = null;
        _shuffleBase = null;
        _seenKeys.clear();
      }
    }
    final planDay = widget.planDay;
    if (planDay == null && outfit.isNotEmpty) _recordProposal(outfit, effective);
    // Non a scheda nascosta e non mentre il meteo è atteso: una sola apertura conta una volta.
    final weatherAwaited = !_needsChoice &&
        _source != WeatherSource.nessuna &&
        _weather == null &&
        _manual == null &&
        _problem == null;
    // Con una capsula che vale, le mancanze sono quelle della capsula e non dell'armadio: non vanno nella lista dei desideri.
    // Con «Abbinalo ora» nemmeno: il capo scelto non c'entra con ciò che manca.
    if (planDay == null &&
        requiredId == null &&
        _shown &&
        !weatherAwaited &&
        !capsuleOn &&
        cov.missing.isNotEmpty) {
      _recordMissing(cov.missing, effective);
    }
    final weak = weakestColourPair(outfit);
    final data = ProposalData(
      capsule: capsule,
      capsuleOn: capsuleOn,
      effective: effective,
      coverage: cov,
      outfit: outfit,
      shuffled: shuffled,
      weakPair: weak == null ? null : (a: weak.a, b: weak.b),
      requiredItem: requiredItem,
      requiredMessage: requiredMessage,
      requiredWarnings: warnings,
    );
    _lastData = data;
    _lastEligible = shuffleEligible;
    _lastBaseKey = baseKey;
    return data;
  }

  /// «Mescola»: un'altra combinazione valida con gli stessi capi adatti (la migliore per colori tra diversi
  /// tentativi casuali), mai una già vista finché ce ne sono altre. Subito, sul telefono, senza rete.
  void _shuffle() {
    final data = _lastData;
    if (data == null || data.outfit.isEmpty || _savingLook) return;
    final cov = data.coverage;
    final current = outfitKey(data.outfit);
    List<List<Item>> pick(Set<String> exclude) => shuffledOutfits(
          _lastEligible,
          cov.rules,
          random: _random,
          rescuedIds: cov.rescuedIds,
          requiredItemId: widget.requiredItemId,
          exclude: exclude,
        );
    _seenKeys.add(current);
    var found = pick(_seenKeys);
    if (found.isEmpty && _seenKeys.length > 1) {
      // Le ha viste tutte: ricomincia il giro (ma non con quella che sta guardando).
      _seenKeys
        ..clear()
        ..add(current);
      found = pick(_seenKeys);
    }
    if (found.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Con i capi adatti ${shuffleDayWord(widget.planDay)} non ci sono altre combinazioni.')));
      return;
    }
    final next = found.first;
    setState(() {
      _shuffledIds = [for (final i in next) i.id];
      _shuffleBase = _lastBaseKey;
      _seenKeys.add(outfitKey(next));
    });
  }

  Widget _shuffleButton() => OutlinedButton.icon(
        onPressed: _savingLook ? null : _shuffle,
        icon: const Icon(Icons.shuffle),
        label: const Text('Mescola'),
      );

  /// I pulsanti sotto il capo proposto: «Pianifica per …» come pagina di un giorno, altrimenti «Salva come look» e il voto.
  List<Widget> _outfitActions(List<Item> outfit) {
    final planDay = widget.planDay;
    if (planDay != null) return [_shuffleButton(), _planButton(outfit, planDay)];
    return [
      _shuffleButton(),
      _saveLookButton(outfit),
      StyleVoteBar(
        vote: _voteKey == _outfitKey(outfit) ? _vote : null,
        showPairsHint: _voteKey == _outfitKey(outfit) && _pairsHint,
        onChanged: (liked, reasons) => _voteOutfit(outfit, liked, reasons),
      ),
    ];
  }

  /// La frase di presentazione scritta da Gemini Nano per la proposta con la chiave [_introKey], se è arrivata.
  /// Finché manca (o se Nano non c'è) si mostra il testo fisso. [_introRequest] numera le richieste: una
  /// risposta di una proposta superata (dopo «Mescola» o un cambio di capi, giorno o meteo) si butta.
  String? _introKey;
  String? _introText;
  bool _introFromAi = false;
  int _introRequest = 0;

  /// Chiede la frase al [StylistWriter] dell'app quando la proposta cambia. Con le sole regole (il caso di
  /// sempre) non fa niente e la frase resta quella fissa. Con «Mescola» la frase è quella della combinazione
  /// mescolata: si smette di aspettare Nano.
  void _requestIntro(ProposalData? data) {
    final writer = _services.stylistWriter;
    if (writer is RuleStylist || data == null || data.outfit.isEmpty || data.shuffled) {
      if (_introKey != null) {
        _introKey = null;
        _introText = null;
        _introFromAi = false;
        _introRequest++;
      }
      return;
    }
    final effective = data.effective;
    final weather = effective == null ? null : WearWeather.fromSummary(effective);
    final key = '${outfitKey(data.outfit)}|${widget.requiredItemId}|${widget.planDay}|'
        '${weather?.feelsLikeC}|${weather?.minC}|${weather?.maxC}|${weather?.rain}';
    if (key == _introKey) return;
    _introKey = key;
    _introText = null;
    _introFromAi = false;
    final request = ++_introRequest;
    final input = ProposalTextInput(
      items: [
        for (final i in data.outfit)
          (name: i.name, category: categoryLabel(i.category), colour: colourFamilyOf(i)?.family.label),
      ],
      feelsC: weather?.feelsLikeC,
      minC: weather?.minC,
      maxC: weather?.maxC,
      rain: weather?.rain,
      requiredItemName: data.requiredItem?.name,
    );
    writeIntro(writer, input).then((result) {
      if (!mounted || request != _introRequest) return;
      setState(() {
        _introText = result.text;
        _introFromAi = result.fromAi;
      });
    }, onError: (Object _) {});
  }

  List<Widget> _proposal(ThemeData theme, List<Item> items) {
    final data = _computeProposal(items);
    _requestIntro(data);
    return [
      ...proposalChildren(
        theme: theme,
        items: items,
        data: data,
        planDay: widget.planDay,
        manual: _manual,
        weather: _weather,
        placeText: _placeText,
        sensitivityC: _sensitivity,
        introText: _introText,
        introFromAi: _introFromAi,
        outfitActions: _outfitActions,
        onUseWholeWardrobe: _useWholeWardrobe,
        onAddItems: widget.onAddItems,
      ),
      if (data != null) ...similarDaysChildren(theme, items, data.effective, _weatherDays),
    ];
  }
}
