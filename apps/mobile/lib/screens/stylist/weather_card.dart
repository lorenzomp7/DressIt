import 'package:flutter/material.dart';

import '../../storage/settings_repository.dart';
import '../../stylist/weather.dart';
import '../../weather/location.dart';
import '../../wear_day.dart';
import '../../widgets/loading_skeleton.dart';

/// Il perché di una posizione non letta, con cosa fare.
String locationProblemText(LocationStatus status) => switch (status) {
      LocationStatus.negato => 'Permesso di posizione negato. Puoi riprovare o scegliere una città.',
      LocationStatus.negatoSempre =>
        'Permesso di posizione negato. Puoi darlo dalle impostazioni di Android, oppure scegliere una città.',
      LocationStatus.servizioSpento => 'La posizione del telefono è spenta: accendila oppure scegli una città.',
      _ => 'Non sono riuscito a leggere la posizione. Riprova o scegli una città.',
    };

/// La scheda «Meteo» dello stylist: il meteo letto (o il perché manca) e i pulsanti per sceglierlo.
/// Non ha stato: lo tiene la schermata, che le passa i valori e cosa fare ai tocchi.
class StylistWeatherCard extends StatelessWidget {
  const StylistWeatherCard({
    super.key,
    required this.weather,
    required this.source,
    required this.placeText,
    required this.fetching,
    required this.problem,
    required this.needsChoice,
    required this.planDay,
    required this.onUseLocation,
    required this.onPickCity,
    required this.onWithoutWeather,
    required this.onChange,
  });

  final WeatherSummary? weather;
  final WeatherSource? source;

  /// Dove si trova il meteo reale («dalla posizione del telefono», il nome della città) o null.
  final String? placeText;
  final bool fetching;
  final String? problem;
  final bool needsChoice;

  /// Se c'è (YYYY-MM-DD) il meteo è la previsione di quel giorno.
  final String? planDay;
  final VoidCallback onUseLocation;
  final VoidCallback onPickCity;
  final VoidCallback onWithoutWeather;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final weather = this.weather;
    final problem = this.problem;
    final children = <Widget>[
      const Text('Meteo', style: TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
    ];
    if (fetching) {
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
      final planDay = this.planDay;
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
      final place = placeText;
      if (place != null) children.add(Text('Luogo: $place', style: TextStyle(color: muted)));
      if (weather.note != null) children.add(Text(weather.note!, style: TextStyle(color: muted)));
    } else if (source == WeatherSource.nessuna && !needsChoice) {
      children.add(Text('Proposta senza meteo.', style: TextStyle(color: muted)));
    } else if (needsChoice && problem == null) {
      children.add(Text(
        'Per scegliere i capi giusti mi serve il meteo: usa la posizione del telefono (approssimativa) '
        'oppure scegli una città.',
        style: TextStyle(color: muted),
      ));
    }
    if (problem != null && !fetching) {
      children.add(Semantics(liveRegion: true, child: Text(problem, style: TextStyle(color: theme.colorScheme.error))));
    }
    children.add(const SizedBox(height: 12));
    final choosing = needsChoice || (problem != null && !fetching);
    if (fetching) {
      // Niente pulsanti finché la richiesta è in corso.
    } else if (choosing) {
      children.addAll([
        FilledButton.icon(
          onPressed: onUseLocation,
          icon: const Icon(Icons.my_location),
          label: const Text('Usa la mia posizione'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onPickCity,
          icon: const Icon(Icons.location_city),
          label: const Text('Scegli una città'),
        ),
        const SizedBox(height: 4),
        TextButton(onPressed: onWithoutWeather, child: const Text('Senza meteo')),
      ]);
    } else {
      children.add(Align(
        alignment: Alignment.centerLeft,
        child: TextButton(onPressed: onChange, child: const Text('Cambia')),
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
}
