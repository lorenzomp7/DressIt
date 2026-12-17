import 'package:flutter/material.dart';

import '../app.dart';
import '../feedback.dart';
import '../item_description.dart';
import '../models.dart';
import '../today_weather.dart';
import '../wear_day.dart';
import '../wear_weather.dart';
import '../widgets/item_card.dart';
import '../widgets/loading_skeleton.dart';

/// «Oggi ho indossato»: l'elenco dei capi non archiviati con una spunta per quelli indossati nel giorno scelto.
/// Si parte da oggi; «Ieri» e «Altro giorno…» (mai il futuro, fino a 1 anno indietro) segnano un giorno passato.
/// I capi già segnati partono spuntati; «Salva» scrive solo la differenza (aggiunte e rimozioni).
/// Cambiando giorno le spunte non salvate si perdono: si riparte da ciò che è salvato per il nuovo giorno.
/// «Oggi» si calcola una volta sola all'apertura, così lettura e salvataggio usano gli stessi giorni
/// anche se la schermata resta aperta oltre la mezzanotte.
class WornTodayScreen extends StatefulWidget {
  /// [now] serve ai test per fissare l'orologio. [todayWeather] è il meteo che lo Stylist ha già letto oggi:
  /// se c'è (e vale per il giorno della schermata) si salva insieme ai capi segnati; la schermata non lo
  /// chiede mai da sé.
  const WornTodayScreen({super.key, this.now, this.todayWeather});

  final DateTime Function()? now;
  final TodayWeather? todayWeather;

  @override
  State<WornTodayScreen> createState() => _WornTodayScreenState();
}

class _WornTodayScreenState extends State<WornTodayScreen> {
  static const _saveErrorText = 'Salvataggio non riuscito. Riprova.';
  static const _loadErrorText = 'Non riesco a leggere l\'armadio.';

  late final DateTime _opened = (widget.now ?? DateTime.now)();
  late final String _today = localDay(_opened);
  late final String _yesterday = dayAfter(_opened, -1);

  /// Il giorno che si sta segnando (YYYY-MM-DD): oggi, ieri o un altro giorno passato.
  late String _day = _today;

  List<Item>? _items;
  Set<String> _initial = {};
  Set<String> _selected = {};
  bool _loading = false;
  bool _saving = false;

  /// Si sta rileggendo cosa è segnato per il giorno appena scelto.
  bool _dayLoading = false;

  /// La lettura del giorno scelto è fallita: si mostra «Riprova» al posto dell'elenco.
  bool _dayError = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_items == null && !_loading) _load();
  }

  Future<void> _load() async {
    _loading = true;
    final repository = WardrobeScope.of(context);
    try {
      final items = (await repository.listItems()).where((i) => i.status != itemStatusArchiviato).toList();
      final worn = await repository.wornOn(_day);
      if (!mounted) return;
      final ids = {for (final i in items) i.id};
      setState(() {
        _items = items;
        _initial = worn.intersection(ids);
        _selected = {..._initial};
      });
    } catch (_) {
      if (mounted) setState(() => _error = _loadErrorText);
    } finally {
      _loading = false;
    }
  }

  /// Dopo aver scelto un altro giorno: si rilegge solo cosa è segnato per quel giorno e le spunte ripartono da lì.
  Future<void> _loadDay() async {
    final day = _day;
    final repository = WardrobeScope.of(context);
    setState(() {
      _dayLoading = true;
      _dayError = false;
      _error = null;
    });
    try {
      final worn = await repository.wornOn(day);
      if (!mounted || day != _day) return;
      final ids = {for (final i in _items ?? const <Item>[]) i.id};
      setState(() {
        _initial = worn.intersection(ids);
        _selected = {..._initial};
        _dayLoading = false;
      });
    } catch (_) {
      if (mounted && day == _day) {
        setState(() {
          _dayLoading = false;
          _dayError = true;
          _error = _loadErrorText;
        });
      }
    }
  }

  /// Passa al giorno [day]: solo se è un giorno passato (o oggi) entro il limite di 1 anno.
  Future<void> _changeDay(String day) async {
    if (day == _day || _saving || _dayLoading || _items == null) return;
    if (!isLoggableWearDay(day, _opened) || day.compareTo(earliestWearDay(_opened)) < 0) return;
    setState(() => _day = day);
    await _loadDay();
  }

  Future<void> _pickOtherDay() async {
    final last = DateTime(_opened.year, _opened.month, _opened.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_day),
      firstDate: DateTime.parse(earliestWearDay(_opened)),
      lastDate: last,
      currentDate: last,
      helpText: 'Scegli il giorno',
    );
    if (picked == null || !mounted) return;
    await _changeDay(localDay(picked));
  }

  bool get _changed => _selected.length != _initial.length || !_selected.containsAll(_initial);

  Future<void> _save() async {
    final repository = WardrobeScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final summary = widget.todayWeather?.forDay(_day);
      final result = await repository.setWornOn(_day,
          add: _selected.difference(_initial),
          remove: _initial.difference(_selected),
          weather: summary == null ? null : WearWeather.fromSummary(summary));
      if (!mounted) return;
      showSuccessCheck(context);
      lightHaptic(context);
      navigator.pop();
      final when = relativeDayLabel(_day, _opened);
      final message = result.added > 0
          ? (result.added == 1 ? 'Segnato 1 capo per $when' : 'Segnati ${result.added} capi per $when')
          : (result.removed > 0 ? 'Segnature di $when aggiornate' : null);
      if (message != null) messenger.showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _saveErrorText;
        });
      }
    }
  }

  void _retryLoad() {
    if (_items != null) {
      _loadDay();
      return;
    }
    setState(() => _error = null);
    _load();
  }

  void _toggle(String id, bool? value) {
    setState(() {
      if (value ?? false) {
        _selected.add(id);
      } else {
        _selected.remove(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _items;
    // Il giorno scelto è sempre YYYY-MM-DD: giorno e mese per il titolo.
    final dayMonth = '${_day.substring(8, 10)}/${_day.substring(5, 7)}';
    final title = _day == _today
        ? 'Oggi, $dayMonth'
        : (_day == _yesterday ? 'Ieri, $dayMonth' : shortDayLabel(_day));
    final when = relativeDayLabel(_day, _opened);
    final canSave = items != null && _changed && !_saving && !_dayLoading && !_dayError;
    final canChangeDay = items != null && !_saving && !_dayLoading;

    final Widget content;
    if (_dayError || (items == null && _error != null)) {
      content = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            const SizedBox(height: 8),
            TextButton(onPressed: _retryLoad, child: const Text('Riprova')),
          ],
        ),
      );
    } else if (items != null && !_dayLoading) {
      content = ListView.builder(
        itemCount: items.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text('Spunta i capi che hai indossato ${_day == _today || _day == _yesterday ? when : 'il $when'}.',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            );
          }
          final item = items[index - 1];
          return CheckboxListTile(
            value: _selected.contains(item.id),
            onChanged: _saving ? null : (value) => _toggle(item.id, value),
            controlAffinity: ListTileControlAffinity.trailing,
            secondary: SizedBox(
              width: 48,
              height: 48,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ItemImage(
                    url: item.imageUrl, label: itemPhotoDescription(item), dominantColor: item.dominantColor),
              ),
            ),
            title: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(categoryLabel(item.category), overflow: TextOverflow.ellipsis),
          );
        },
      );
    } else {
      content = const WornTodayLoadingSkeleton();
    }

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(spacing: 8, runSpacing: 4, children: [
                    ChoiceChip(
                      label: const Text('Oggi'),
                      selected: _day == _today,
                      onSelected: canChangeDay ? (_) => _changeDay(_today) : null,
                    ),
                    ChoiceChip(
                      label: const Text('Ieri'),
                      selected: _day == _yesterday,
                      onSelected: canChangeDay ? (_) => _changeDay(_yesterday) : null,
                    ),
                    ActionChip(
                      label: const Text('Altro giorno…'),
                      onPressed: canChangeDay ? _pickOtherDay : null,
                    ),
                  ]),
                ),
              ),
              if (_error != null && items != null && !_dayError)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ),
                ),
              Expanded(child: content),
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: canSave ? _save : null,
                    child: _saving
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Salva'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
