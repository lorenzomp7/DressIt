import 'package:flutter/material.dart';

import '../../models.dart';
import '../../stylist/capsule.dart';
import '../../stylist/coverage.dart';
import '../../stylist/manual_weather.dart';
import '../../stylist/weather.dart';
import '../../wear_day.dart';
import '../../wear_weather.dart';
import 'outfit_row.dart';

/// Il risultato dei calcoli della proposta (capsula, meteo usato, copertura, capi scelti), fatti dalla schermata.
class ProposalData {
  const ProposalData({
    required this.capsule,
    required this.capsuleOn,
    required this.effective,
    required this.coverage,
    required this.outfit,
    this.shuffled = false,
    this.weakPair,
    this.requiredItem,
    this.requiredMessage,
    this.requiredWarnings = const [],
  });

  /// La capsula scelta per lo stylist, e se vale per il giorno della proposta.
  final Capsule? capsule;
  final bool capsuleOn;

  /// Il meteo messo nelle regole: quello a mano se c'è, altrimenti quello reale.
  final WeatherSummary? effective;
  final Coverage coverage;
  final List<Item> outfit;

  /// La combinazione viene da «Mescola».
  final bool shuffled;

  /// La coppia di colori poco armonici dell'outfit (caldo con freddo, non armonici), se c'è.
  final ({Item a, Item b})? weakPair;

  /// Con «Abbinalo ora»: il capo da abbinare, la spiegazione se non c'è un outfit e gli avvisi (capo fuori meteo).
  final Item? requiredItem;
  final String? requiredMessage;
  final List<String> requiredWarnings;
}

/// «di oggi» o «del giorno»: con la pagina di un altro giorno i capi adatti non sono quelli di oggi.
String shuffleDayWord(String? planDay) => planDay == null || planDay == localDay(DateTime.now()) ? 'di oggi' : 'del giorno';

/// I figli della proposta, da mettere nella lista della schermata (restano figli separati: la lista li costruisce
/// uno alla volta). Con [data] null nessun capo è disponibile. Non fa calcoli con effetti: quelli sono nella schermata.
List<Widget> proposalChildren({
  required ThemeData theme,
  required List<Item> items,
  required ProposalData? data,
  required String? planDay,
  required ManualWeather? manual,
  required WeatherSummary? weather,
  required String? placeText,
  required int sensitivityC,
  String? introText,
  bool introFromAi = false,
  required List<Widget> Function(List<Item> outfit) outfitActions,
  required VoidCallback onUseWholeWardrobe,
  required VoidCallback onAddItems,
}) {
  final muted = theme.colorScheme.onSurfaceVariant;
  if (data == null) {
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
  final capsule = data.capsule;
  final capsuleOn = data.capsuleOn;
  final cov = data.coverage;
  final outfit = data.outfit;
  final requiredItem = data.requiredItem;
  final title = requiredItem != null
      ? 'Con «${requiredItem.name}»'
      : (planDay == null ? 'La proposta di oggi' : 'La proposta per ${shortDayLabel(planDay)}');
  return [
    Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    Text(
      usedWeatherText(
        manual: manual,
        weather: weather,
        place: placeText,
        rules: cov.rules,
        sensitivityC: sensitivityC,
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
        child: Text('Solo capi della capsula «${capsule!.name}».',
            key: const ValueKey('capsula-attiva'), style: TextStyle(color: muted)),
      ),
    const SizedBox(height: 8),
    if (outfit.isNotEmpty) ...[
      if (data.shuffled)
        // Il lettore di schermo annuncia anche i capi: a ogni «Mescola» il testo cambia e viene riletto.
        Semantics(
          liveRegion: true,
          label: 'Ti propongo un\'altra combinazione con i capi adatti ${shuffleDayWord(planDay)}: '
              '${outfit.map((i) => i.name).join(', ')}.',
          excludeSemantics: true,
          child: Text('Ti propongo un\'altra combinazione con i capi adatti ${shuffleDayWord(planDay)}.',
              style: TextStyle(color: muted)),
        )
      else ...[
        Text(
          // Il testo di Gemini Nano, se è arrivato; altrimenti quello fisso delle regole.
          introText ??
              (requiredItem != null
                  ? 'Ti propongo questi capi insieme a «${requiredItem.name}».'
                  : 'Ti propongo questi capi, tra quelli che metti da più tempo.'),
          style: TextStyle(color: muted),
        ),
        if (introText != null && introFromAi)
          Text('Scritto da Gemini Nano sul telefono',
              key: const ValueKey('scritto-da-nano'), style: TextStyle(fontSize: 12, color: muted)),
      ],
      const SizedBox(height: 8),
      for (final item in outfit) StylistOutfitRow(item: item),
      if (data.weakPair case final weak?) ...[
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline, size: 18, color: muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Colori poco armonici: «${weak.a.name}» con «${weak.b.name}». Prova «Mescola».',
                style: TextStyle(color: muted)),
          ),
        ]),
      ],
      ...outfitActions(outfit),
    ],
    // Con «Abbinalo ora» la spiegazione è quella del capo scelto: il messaggio della copertura parla di «pochi capi».
    if (requiredItem == null && data.requiredMessage == null && cov.message != null) ...[
      const SizedBox(height: 8),
      Semantics(liveRegion: true, child: Text(cov.message!)),
    ],
    if (data.requiredMessage != null) ...[
      const SizedBox(height: 8),
      Semantics(liveRegion: true, child: Text(data.requiredMessage!)),
    ],
    if (outfit.isEmpty && data.requiredMessage == null) ...[
      const SizedBox(height: 12),
      if (capsuleOn) ...[
        Semantics(
          liveRegion: true,
          child: Text('Nella capsula «${capsule!.name}» non ci sono capi adatti per un outfit: '
              'aggiungine dalle capsule oppure usa tutto l\'armadio.'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onUseWholeWardrobe,
          icon: const Icon(Icons.checkroom_outlined),
          label: const Text('Usa tutto l\'armadio'),
        ),
        const SizedBox(height: 8),
      ],
      OutlinedButton.icon(
        onPressed: onAddItems,
        icon: const Icon(Icons.add),
        label: const Text('Aggiungi un capo'),
      ),
    ],
    for (final warning in [...data.requiredWarnings, ...cov.warnings]) ...[
      const SizedBox(height: 8),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline, size: 18, color: muted),
        const SizedBox(width: 8),
        Expanded(child: Text(warning, style: TextStyle(color: muted))),
      ]),
    ],
  ];
}

/// La sezione con i giorni passati più simili al meteo della proposta e i capi indossati quel giorno.
/// Vuota senza meteo, senza giorni simili o se i capi di quei giorni non ci sono più.
List<Widget> similarDaysChildren(
  ThemeData theme,
  List<Item> items,
  WeatherSummary? effective,
  List<WornWeatherDay> weatherDays,
) {
  if (effective == null) return const [];
  final reference = WearWeather.fromSummary(effective);
  final byId = {for (final item in items) item.id: item};
  final known = [
    for (final d in weatherDays)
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
