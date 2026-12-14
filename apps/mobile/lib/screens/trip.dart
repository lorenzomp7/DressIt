import 'package:flutter/material.dart';

import '../app.dart';
import '../feedback.dart';
import '../models.dart';
import '../storage/local_plans_repository.dart';
import '../storage/local_trips_repository.dart';
import '../storage/settings_repository.dart' show WeatherCity, WeatherSource;
import '../stylist/capsule.dart';
import '../stylist/trip_plan.dart';
import '../stylist/weather.dart';
import '../wear_day.dart';
import '../reduced_motion.dart';
import 'stylist.dart' show CityPicker;

const _credits = 'Dati meteo: Open-Meteo.com (CC BY 4.0)';

String _weatherLine(WeatherSummary w) =>
    'min ${w.minC} / max ${w.maxC} °C · percepiti ${w.feelsLikeC} °C · pioggia ${w.precipitationProbability}%'
    '${w.description == null ? '' : ' · ${w.description}'}';

/// true se l'utente ha scelto «Senza meteo»: allora la Valigia non fa nessuna richiesta di rete. Se la scelta
/// non si legge si procede come se non ci fosse (come nello stylist).
Future<bool> _noWeatherChosen(AppServices services) async {
  try {
    return await services.settings.weatherSource() == WeatherSource.nessuna;
  } catch (_) {
    return false;
  }
}

String _daysLabel(int n) => n == 1 ? '1 giorno' : '$n giorni';

String _tripSubtitle(Trip trip) => trip.days == 1
    ? shortDayLabel(trip.startsOn)
    : 'dal ${shortDayLabel(trip.startsOn)} al ${shortDayLabel(tripLastDay(trip.startsOn, trip.days))}';

/// La valigia: i viaggi già preparati e «Nuovo viaggio». Un viaggio ha una città dell'elenco interno, da 1 a
/// 14 giorni, un look per giorno e una lista unica dei capi da mettere in valigia.
class TripScreen extends StatefulWidget {
  const TripScreen({super.key, this.now});

  /// [now] serve ai test per fissare l'orologio.
  final DateTime Function()? now;

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  late AppServices _services;
  bool _started = false;
  List<Trip>? _list;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _services = ServicesScope.of(context);
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final list = await _services.trips.listTrips();
      if (!mounted) return;
      setState(() {
        _list = list;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Impossibile leggere i viaggi.');
    }
  }

  /// Il nuovo viaggio si crea in una pagina che, se riesce, restituisce l'id: poi si apre il suo dettaglio.
  Future<void> _create() async {
    final id = await Navigator.of(context)
        .push<String>(MaterialPageRoute<String>(builder: (_) => TripCreateScreen(now: widget.now)));
    if (!mounted) return;
    await _load();
    if (id != null && mounted) await _open(id);
  }

  Future<void> _open(String tripId) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute<void>(builder: (_) => TripDetailScreen(tripId: tripId, now: widget.now)));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final list = _list;
    final Widget body;
    if (list == null) {
      body = _error != null
          ? Text(_error!, style: TextStyle(color: theme.colorScheme.error))
          : const Center(child: CircularProgressIndicator());
    } else if (list.isEmpty) {
      body = Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outline, width: 2),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(children: [
          Icon(Icons.luggage_outlined, size: 40, color: muted),
          const SizedBox(height: 12),
          const Text('Nessun viaggio', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('Scegli la città e i giorni: preparo un look per giorno e la lista dei capi da mettere in valigia.',
              textAlign: TextAlign.center, style: TextStyle(color: muted)),
          const SizedBox(height: 16),
          FilledButton(onPressed: _create, child: const Text('Prepara la valigia')),
        ]),
      );
    } else {
      body = Column(children: [
        for (final trip in list)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.luggage_outlined),
              title: Text(trip.cityName, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${_tripSubtitle(trip)} · ${_daysLabel(trip.days)}', style: TextStyle(color: muted)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(trip.id),
            ),
          ),
        const SizedBox(height: 8),
        FilledButton(onPressed: _create, child: const Text('Nuovo viaggio')),
      ]);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Valigia')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [body])),
    );
  }
}

/// Il nuovo viaggio: città (dall'elenco interno, niente posizione), partenza da oggi a oggi+13, giorni da 1 a
/// 14 e, se si vuole, una capsula.
class TripCreateScreen extends StatefulWidget {
  const TripCreateScreen({super.key, this.now});

  final DateTime Function()? now;

  @override
  State<TripCreateScreen> createState() => _TripCreateScreenState();
}

class _TripCreateScreenState extends State<TripCreateScreen> {
  late AppServices _services;
  bool _started = false;
  WeatherCity? _city;
  late String _start = localDay((widget.now ?? DateTime.now)());
  int _days = 3;
  String? _capsuleId;
  List<Capsule> _capsules = const [];
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _services = ServicesScope.of(context);
    if (!_started) {
      _started = true;
      _loadCapsules();
    }
  }

  Future<void> _loadCapsules() async {
    try {
      final list = await _services.capsules.listCapsules();
      if (!mounted) return;
      setState(() => _capsules = list);
    } catch (_) {
      // Senza capsule si usa tutto l'armadio.
    }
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
    setState(() => _city = city);
  }

  Capsule? get _capsule => _capsules.where((c) => c.id == _capsuleId).firstOrNull;

  Future<void> _prepare() async {
    final city = _city;
    if (city == null || _busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      final items = await WardrobeScope.of(context).listItems();
      var sensitivity = 0;
      try {
        sensitivity = await _services.settings.sensitivity();
      } catch (_) {
        sensitivity = 0;
      }
      final days = tripDays(_start, _days);
      // Con «Senza meteo» non parte nessuna richiesta. Altrimenti una richiesta per tutti i giorni; un giorno
      // senza previsione si compone senza meteo.
      final Map<String, WeatherSummary?> weather = await _noWeatherChosen(_services)
          ? {for (final day in days) day: null}
          : await _services.weather.forecastForDays(city.lat, city.lon, days);
      final capsule = _capsule;
      // I giorni che hanno già un look non si ricompongono e non contano per la rotazione.
      final existing = await _services.plans.plansBetween(days.first, days.last);
      final planned = planTripOutfits(
        items: items,
        days: days,
        weather: weather,
        capsule: capsule,
        sensitivityC: sensitivity,
        alreadyPlanned: {for (final plan in existing) plan.day},
      );
      final trip = await _services.trips.createTrip(
        city: city,
        startsOn: _start,
        days: _days,
        capsuleId: capsule?.id,
        outfits: {
          for (final day in planned)
            if (day.outfit.isNotEmpty) day.day: [for (final item in day.outfit) item.id],
        },
      );
      if (!mounted) return;
      navigator.pop(trip.id);
    } on TripException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      if (mounted) setState(() => _busy = false);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Preparazione non riuscita. Riprova.')));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final today = (widget.now ?? DateTime.now)();
    final startChoices = [for (var n = 0; n < 14; n++) dayAfter(today, n)];
    final city = _city;
    final capsule = _capsule;
    return Scaffold(
      appBar: AppBar(title: const Text('Nuovo viaggio')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          OutlinedButton.icon(
            key: const ValueKey('viaggio-citta'),
            onPressed: _busy ? null : _pickCity,
            icon: const Icon(Icons.location_city),
            label: Text(city == null ? 'Scegli la città' : city.name),
          ),
          const SizedBox(height: 4),
          Text('Solo le città dell\'elenco dell\'app: non serve la posizione.', style: TextStyle(color: muted)),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: const ValueKey('viaggio-partenza'),
            initialValue: _start,
            decoration: const InputDecoration(labelText: 'Partenza'),
            items: [
              for (final day in startChoices)
                DropdownMenuItem(value: day, child: Text(day == startChoices.first ? 'oggi · ${shortDayLabel(day)}' : shortDayLabel(day))),
            ],
            onChanged: _busy ? null : (day) => setState(() => _start = day ?? _start),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            key: const ValueKey('viaggio-giorni'),
            initialValue: _days,
            decoration: const InputDecoration(labelText: 'Quanti giorni'),
            items: [for (var n = 1; n <= LocalTripsRepository.maxDays; n++) DropdownMenuItem(value: n, child: Text(_daysLabel(n)))],
            onChanged: _busy ? null : (n) => setState(() => _days = n ?? _days),
          ),
          if (_capsules.isNotEmpty) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<String?>(
              key: const ValueKey('viaggio-capsula'),
              initialValue: _capsuleId,
              decoration: const InputDecoration(labelText: 'Capsula (facoltativa)'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Tutto l\'armadio')),
                for (final c in _capsules) DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
              ],
              onChanged: _busy ? null : (id) => setState(() => _capsuleId = id),
            ),
            if (capsule != null && capsule.hasDates)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                    'La capsula vale ${capsuleDatesText(capsule)}: nei giorni fuori da queste date uso tutto l\'armadio.',
                    style: TextStyle(color: muted)),
              ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            key: const ValueKey('viaggio-prepara'),
            onPressed: city == null || _busy ? null : _prepare,
            child: Text(_busy ? 'Sto preparando…' : 'Prepara'),
          ),
          const SizedBox(height: 16),
          Text(_credits, style: TextStyle(fontSize: 12, color: muted)),
        ]),
      ),
    );
  }
}

/// Il viaggio: i giorni con il meteo previsto e il look, e la lista unica dei capi da mettere in valigia
/// con la spunta e una barra di avanzamento.
class TripDetailScreen extends StatefulWidget {
  const TripDetailScreen({super.key, required this.tripId, this.now});
  final String tripId;

  /// [now] serve ai test per fissare l'orologio.
  final DateTime Function()? now;

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  late AppServices _services;
  bool _started = false;
  Trip? _trip;
  List<LookPlan> _plans = const [];
  Map<String, Item> _items = const {};
  Map<String, WeatherSummary?>? _weather;
  bool _noWeather = false;
  Set<String> _packed = {};
  String? _error;
  bool _gone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _services = ServicesScope.of(context);
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final wardrobe = WardrobeScope.of(context);
    try {
      final trip = await _services.trips.getTrip(widget.tripId);
      if (!mounted) return;
      if (trip == null) {
        setState(() => _gone = true);
        return;
      }
      final plans = await _services.trips.tripPlans(trip);
      final items = await wardrobe.listItems();
      if (!mounted) return;
      setState(() {
        _trip = trip;
        _plans = plans;
        _items = {for (final item in items) item.id: item};
        _packed = {...trip.packedItemIds};
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Impossibile leggere il viaggio.');
      return;
    }
    await _loadWeather();
  }

  /// Il meteo previsto per i giorni che si possono ancora prevedere: una sola richiesta a ogni apertura. Se
  /// non arriva i giorni dicono «Previsione non ancora disponibile». Con «Senza meteo» non si chiede niente e
  /// i giorni dicono «Senza meteo».
  Future<void> _loadWeather() async {
    final trip = _trip;
    if (trip == null) return;
    if (await _noWeatherChosen(_services)) {
      if (!mounted) return;
      setState(() {
        _noWeather = true;
        _weather = const {};
      });
      return;
    }
    final today = localDay((widget.now ?? DateTime.now)());
    final days = [for (final day in tripDays(trip.startsOn, trip.days)) if (day.compareTo(today) >= 0) day];
    Map<String, WeatherSummary?> weather = const {};
    if (days.isNotEmpty) {
      try {
        weather = await _services.weather.forecastForDays(trip.lat, trip.lon, days);
      } catch (_) {
        weather = const {};
      }
    }
    if (!mounted) return;
    setState(() => _weather = weather);
  }

  /// I capi della valigia: quelli dei look dei giorni, senza doppioni (i capi eliminati non ci sono).
  List<Item> get _packing => packingList([
        for (final plan in _plans)
          [
            for (final lookItem in plan.look.items)
              if (lookItem.itemId != null && _items[lookItem.itemId] != null) _items[lookItem.itemId]!,
          ],
      ]);

  Future<void> _toggle(Item item, bool packed) async {
    final messenger = ScaffoldMessenger.of(context);
    final trip = _trip;
    if (trip == null) return;
    lightHaptic(context);
    setState(() => packed ? _packed.add(item.id) : _packed.remove(item.id));
    try {
      await _services.trips.setPacked(trip.id, item.id, packed);
    } catch (_) {
      if (!mounted) return;
      setState(() => packed ? _packed.remove(item.id) : _packed.add(item.id));
      messenger.showSnackBar(const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
    }
  }

  Future<void> _delete() async {
    final trip = _trip;
    if (trip == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      animationStyle: reducedMotionStyle(context),
      builder: (dialog) => AlertDialog(
        title: const Text('Elimina il viaggio?'),
        content: const Text('Si cancellano il viaggio e le spunte della valigia. I look dei giorni restano tra i look e la pianificazione.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: const Text('Elimina')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _services.trips.deleteTrip(trip.id);
      if (!mounted) return;
      navigator.pop();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Eliminazione non riuscita. Riprova.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final trip = _trip;
    if (_gone) {
      return Scaffold(
        appBar: AppBar(title: const Text('Viaggio')),
        body: const Center(child: Text('Questo viaggio non c\'è più.')),
      );
    }
    if (trip == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Viaggio')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: _error != null
              ? Text(_error!, style: TextStyle(color: theme.colorScheme.error))
              : const Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final planByDay = {for (final plan in _plans) plan.day: plan};
    final packing = _packing;
    final packedCount = packing.where((item) => _packed.contains(item.id)).length;
    final weather = _weather;
    return Scaffold(
      appBar: AppBar(title: Text('Valigia ${trip.cityName}')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('${_tripSubtitle(trip)} · ${_daysLabel(trip.days)}', style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text('Giorno per giorno', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 8),
          for (final day in tripDays(trip.startsOn, trip.days))
            Card(
              key: ValueKey('giorno-$day'),
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(shortDayLabel(day), style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  if (weather == null)
                    Text('Cerco il meteo…', style: TextStyle(color: muted))
                  else if (weather[day] != null)
                    Text(_weatherLine(weather[day]!), style: TextStyle(color: muted))
                  else if (_noWeather)
                    Text('Senza meteo (scelta fatta nello stylist)', style: TextStyle(color: muted))
                  else
                    Text('Previsione non ancora disponibile', style: TextStyle(color: muted)),
                  const SizedBox(height: 4),
                  if (planByDay[day] case final plan?) ...[
                    Text(plan.look.title),
                    Text(
                      [for (final item in plan.look.items) item.deleted ? 'Capo eliminato: ${item.name}' : item.name].join(', '),
                      style: TextStyle(color: muted),
                    ),
                  ] else
                    Text('Nessun look per questo giorno', style: TextStyle(color: muted)),
                ]),
              ),
            ),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text('In valigia', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 8),
          if (packing.isEmpty)
            Text('Nessun capo da mettere in valigia.', style: TextStyle(color: muted))
          else ...[
            Semantics(
              liveRegion: true,
              label: '$packedCount di ${packing.length} in valigia',
              child: ExcludeSemantics(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$packedCount di ${packing.length} in valigia'),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(value: packedCount / packing.length),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            for (final item in packing)
              CheckboxListTile(
                key: ValueKey('valigia-${item.id}'),
                contentPadding: EdgeInsets.zero,
                value: _packed.contains(item.id),
                title: Text(item.name),
                subtitle: Text(categoryLabel(item.category)),
                onChanged: (on) => _toggle(item, on ?? false),
              ),
          ],
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Elimina viaggio'),
          ),
          const SizedBox(height: 16),
          Text(_credits, style: TextStyle(fontSize: 12, color: muted)),
        ]),
      ),
    );
  }
}
