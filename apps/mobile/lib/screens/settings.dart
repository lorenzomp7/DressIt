import 'package:flutter/material.dart';

import '../app.dart';
import '../stylist/manual_weather.dart';
import '../stylist/outfit_rules.dart';

/// Impostazioni: la sensibilità personale al freddo o al caldo dello stylist, i meteo salvati a mano e
/// «Animazioni e vibrazione». Le scelte stanno nel database del telefono (tabella `settings`).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _started = false;
  bool _loaded = false;
  String? _error;
  int _sensitivity = 0;
  int _saved = 0; // l'ultimo valore salvato davvero
  List<ManualWeather> _presets = const [];
  bool _feedback = true;
  bool _savingFeedback = false; // interruttore bloccato finché il salvataggio non finisce

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final settings = ServicesScope.of(context).settings;
    try {
      final sensitivity = await settings.sensitivity();
      final presets = await settings.weatherPresets();
      final feedback = await settings.feedbackEnabled();
      if (!mounted) return;
      setState(() {
        _feedback = feedback;
        _sensitivity = sensitivity;
        _saved = sensitivity;
        _presets = presets;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Impossibile leggere le impostazioni.');
    }
  }

  Future<void> _saveSensitivity(int value) async {
    final settings = ServicesScope.of(context).settings;
    final messenger = ScaffoldMessenger.of(context);
    final previous = _saved;
    try {
      await settings.setSensitivity(value);
      _saved = value;
    } catch (_) {
      if (mounted) setState(() => _sensitivity = previous);
      messenger.showSnackBar(const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
    }
  }

  /// Cambia subito; se il salvataggio fallisce l'interruttore torna com'era.
  Future<void> _saveFeedback(bool value) async {
    final services = ServicesScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final previous = _feedback;
    setState(() {
      _feedback = value;
      _savingFeedback = true;
    });
    try {
      await services.settings.setFeedbackEnabled(value);
      services.feedback.set(value);
    } catch (_) {
      if (mounted) setState(() => _feedback = previous);
      messenger.showSnackBar(const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
    } finally {
      if (mounted) setState(() => _savingFeedback = false);
    }
  }

  Future<void> _deletePreset(ManualWeather preset) async {
    final settings = ServicesScope.of(context).settings;
    final messenger = ScaffoldMessenger.of(context);
    final remaining = [for (final p in _presets) if (p != preset) p];
    try {
      await settings.setWeatherPresets(remaining);
      if (mounted) setState(() => _presets = remaining);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Eliminazione non riuscita. Riprova.')));
    }
  }

  static String _signed(int v) => v < 0 ? '−${-v}' : (v > 0 ? '+$v' : '0');

  static String _describe(int v) => v == 0
      ? 'Nessuna correzione'
      : v < 0
          ? 'Sento più freddo: considero ${-v} °C in meno'
          : 'Sento più caldo: considero $v °C in più';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final Widget body;
    if (_error != null) {
      body = Center(child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)));
    } else if (!_loaded) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            key: const ValueKey('animazioni'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Animazioni e vibrazione'),
            subtitle: const Text(
                'Un piccolo riscontro dopo i salvataggi. Se in Android hai attivato «Rimuovi animazioni», le animazioni restano spente.'),
            value: _feedback,
            onChanged: _savingFeedback ? null : _saveFeedback,
          ),
          const SizedBox(height: 16),
          Text('Sensibilità al freddo', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
            'Sposta i gradi percepiti prima che lo stylist scelga i capi. Vale anche per il meteo impostato a mano.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Text('Sento freddo', style: TextStyle(color: muted)),
            const Spacer(),
            Text('Sento caldo', style: TextStyle(color: muted)),
          ]),
          Slider(
            key: const ValueKey('sensibilita'),
            value: _sensitivity.toDouble(),
            min: minSensitivityC.toDouble(),
            max: maxSensitivityC.toDouble(),
            divisions: maxSensitivityC - minSensitivityC,
            label: '${_signed(_sensitivity)} °C',
            semanticFormatterCallback: (v) => _describe(v.round()),
            onChanged: (v) => setState(() => _sensitivity = v.round()),
            onChangeEnd: (v) => _saveSensitivity(v.round()),
          ),
          Semantics(
            liveRegion: true,
            child: Text('${_signed(_sensitivity)} °C · ${_describe(_sensitivity)}', key: const ValueKey('sensibilita-testo')),
          ),
          const SizedBox(height: 24),
          Text('Meteo salvati', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
            'Li crei dallo Stylist, con «Imposta il meteo a mano» e «Salva come preset».',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 8),
          if (_presets.isEmpty)
            Text('Nessun meteo salvato.', style: TextStyle(color: muted))
          else
            for (final preset in _presets)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(preset.name ?? ''),
                subtitle: Text('min ${preset.minC} / max ${preset.maxC} °C${preset.rain ? ', pioggia' : ''}'),
                trailing: TextButton(
                  onPressed: () => _deletePreset(preset),
                  child: Semantics(label: 'Elimina ${preset.name}', excludeSemantics: true, child: const Text('Elimina')),
                ),
              ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Impostazioni')),
      body: SafeArea(child: body),
    );
  }
}
