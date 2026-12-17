import 'package:flutter/material.dart';

import '../../stylist/manual_weather.dart';

/// Legge i campi del pannello del meteo a mano: il meteo oppure l'errore da mostrare (mai tutti e due).
({ManualWeather? weather, String? error}) readManualWeather({
  required String minText,
  required String maxText,
  required bool rain,
  String? name,
  bool preset = false,
}) {
  final min = int.tryParse(minText.trim().replaceAll('−', '-'));
  final max = int.tryParse(maxText.trim().replaceAll('−', '-'));
  if (min == null || max == null) {
    return (weather: null, error: 'Scrivi la minima e la massima in gradi');
  }
  final weather = ManualWeather(name: name, minC: min, maxC: max, rain: rain);
  final error = weather.validate(preset: preset);
  return (weather: error == null ? weather : null, error: error);
}

/// Il pulsante per impostare il meteo a mano, il pannello e «Torna al meteo reale». Non ha stato: i campi
/// di testo (e il loro dispose) sono della schermata, che passa i valori e cosa fare ai tocchi.
class ManualWeatherSection extends StatelessWidget {
  const ManualWeatherSection({
    super.key,
    required this.fetching,
    required this.manual,
    required this.open,
    required this.presets,
    required this.chosenName,
    required this.rain,
    required this.error,
    required this.minController,
    required this.maxController,
    required this.nameController,
    required this.onOpen,
    required this.onBackToReal,
    required this.onChoosePreset,
    required this.onRainChanged,
    required this.onUse,
    required this.onSavePreset,
    required this.onClose,
  });

  /// Si sta cercando il meteo reale: senza meteo a mano la sezione non si vede.
  final bool fetching;
  final ManualWeather? manual;
  final bool open;
  final List<ManualWeather> presets;
  final String? chosenName;
  final bool rain;
  final String? error;
  final TextEditingController minController;
  final TextEditingController maxController;
  final TextEditingController nameController;
  final VoidCallback onOpen;
  final VoidCallback onBackToReal;
  final ValueChanged<ManualWeather> onChoosePreset;
  final ValueChanged<bool> onRainChanged;
  final VoidCallback onUse;
  final VoidCallback onSavePreset;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    if (fetching && manual == null) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      if (!open)
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(
            onPressed: onOpen,
            icon: const Icon(Icons.tune),
            label: Text(manual == null ? 'Imposta il meteo a mano' : 'Cambia il meteo a mano'),
          ),
          if (manual != null) TextButton(onPressed: onBackToReal, child: const Text('Torna al meteo reale')),
        ]),
      if (open)
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Meteo a mano', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Vale solo per questa proposta, a meno che tu lo salvi come preset.', style: TextStyle(color: muted)),
              if (presets.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final preset in presets)
                    ChoiceChip(
                      label: Text(preset.name ?? ''),
                      selected: chosenName == preset.name,
                      onSelected: (_) => onChoosePreset(preset),
                    ),
                ]),
              ],
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('meteo-min'),
                    controller: minController,
                    keyboardType: const TextInputType.numberWithOptions(signed: true),
                    decoration: const InputDecoration(labelText: 'Minima percepita °C'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const ValueKey('meteo-max'),
                    controller: maxController,
                    keyboardType: const TextInputType.numberWithOptions(signed: true),
                    decoration: const InputDecoration(labelText: 'Massima percepita °C'),
                  ),
                ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pioggia'),
                value: rain,
                onChanged: onRainChanged,
              ),
              TextField(
                key: const ValueKey('meteo-nome'),
                controller: nameController,
                maxLength: maxPresetNameLength,
                decoration: const InputDecoration(labelText: 'Nome del preset (per salvarlo)'),
              ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(error!, style: TextStyle(color: theme.colorScheme.error)),
                ),
              const SizedBox(height: 8),
              FilledButton(onPressed: onUse, child: const Text('Usa per questa proposta')),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: onSavePreset, child: const Text('Salva come preset')),
              TextButton(onPressed: onClose, child: const Text('Chiudi')),
            ]),
          ),
        ),
    ]);
  }
}
