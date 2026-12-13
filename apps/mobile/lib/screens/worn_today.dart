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

/// «Oggi ho indossato»: l'elenco dei capi non archiviati con una spunta per quelli indossati oggi.
/// I capi già segnati partono spuntati; «Salva» scrive solo la differenza (aggiunte e rimozioni).
/// Il giorno si calcola una volta sola all'apertura, così lettura e salvataggio usano lo stesso giorno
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
  late final String _day = localDay(_opened);

  List<Item>? _items;
  Set<String> _initial = {};
  Set<String> _selected = {};
  bool _loading = false;
  bool _saving = false;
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
      final message = result.added > 0
          ? (result.added == 1 ? 'Segnato 1 capo per oggi' : 'Segnati ${result.added} capi per oggi')
          : (result.removed > 0 ? 'Segnature di oggi aggiornate' : null);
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
    final dd = _opened.day.toString().padLeft(2, '0');
    final mm = _opened.month.toString().padLeft(2, '0');
    final canSave = items != null && _changed && !_saving;

    final Widget content;
    if (items != null) {
      content = ListView.builder(
        itemCount: items.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text('Spunta i capi che hai indossato oggi.',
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
    } else if (_error != null) {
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
    } else {
      content = const WornTodayLoadingSkeleton();
    }

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text('Oggi, $dd/$mm')),
        body: SafeArea(
          child: Column(
            children: [
              if (_error != null && items != null)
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
