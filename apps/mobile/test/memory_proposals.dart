import 'dart:async';

import 'package:dressit/recent_proposals.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_proposals_repository.dart';
import 'package:dressit/wear_day.dart';
import 'package:dressit/wear_weather.dart';

import 'memory_wardrobe.dart';

/// Le ultime proposte dello stylist in memoria al posto di quelle SQLite, per i test delle schermate. Le
/// regole sono quelle del repository vero (vuoto o duplicati rifiutati, capi inesistenti saltati, niente
/// doppione consecutivo, al massimo 20); i nomi li legge dall'armadio passato: un capo tolto dall'armadio
/// resta nella proposta con il nome salvato e `itemId` null.
class MemoryProposals implements LocalProposalsRepository {
  MemoryProposals(this.wardrobe, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final MemoryWardrobe wardrobe;
  final DateTime Function() _now;

  /// (id, giorno, tipo di meteo, meteo, [(id capo, nome)]), dalla più vecchia alla più nuova.
  final List<_Stored> _stored = [];
  int _counter = 0;

  /// true: recordProposal lancia un errore (scrittura non riuscita).
  bool failWriting = false;

  /// true: listRecent e getProposal lanciano un errore (lettura non riuscita).
  bool failReading = false;

  /// Quante volte è stato chiamato recordProposal, anche se non ha scritto.
  int recordCalls = 0;

  /// Se impostato, getProposal aspetta che si completi (lettura lenta).
  Completer<void>? getGate;

  @override
  LocalDatabase get database => throw UnimplementedError('MemoryProposals non ha un database');

  ProposalItem _item((String, String) entry) => wardrobe.items.containsKey(entry.$1)
      ? ProposalItem(itemId: entry.$1, name: wardrobe.items[entry.$1]!.name)
      : ProposalItem(itemId: null, name: entry.$2);

  StylistProposal _proposal(_Stored s) => StylistProposal(
        id: s.id,
        proposedOn: s.day,
        createdAt: '2026-12-12T10:00:${s.number.toString().padLeft(2, '0')}Z',
        weatherKind: s.kind,
        weather: s.weather,
        items: [for (final e in s.items) _item(e)],
      );

  /// Le proposte registrate, dalla più recente, per i controlli dei test.
  List<StylistProposal> get all => [for (final s in _stored.reversed) _proposal(s)];

  /// Aggiunge una proposta già pronta (senza passare dalle regole), per preparare un test.
  StylistProposal seed({
    required List<String> itemIds,
    ProposalWeatherKind kind = ProposalWeatherKind.nessuno,
    WearWeather? weather,
    String? day,
  }) {
    _counter++;
    final stored = _Stored(
      'proposta-$_counter',
      _counter,
      day ?? localDay(_now()),
      kind,
      weather,
      [for (final id in itemIds) (id, wardrobe.items[id]?.name ?? id)],
    );
    _stored.add(stored);
    return _proposal(stored);
  }

  @override
  Future<StylistProposal?> recordProposal({
    required List<String> itemIds,
    required ProposalWeatherKind weatherKind,
    WearWeather? weather,
  }) async {
    recordCalls++;
    if (failWriting) throw StateError('proposta non scrivibile');
    if (itemIds.isEmpty) throw const ProposalException('Una proposta ha almeno un capo.');
    if (itemIds.toSet().length != itemIds.length) throw const ProposalException('Capo ripetuto.');
    final kept = weatherKind == ProposalWeatherKind.nessuno ? null : weather;
    final names = [
      for (final id in itemIds)
        if (wardrobe.items.containsKey(id)) (id, wardrobe.items[id]!.name),
    ];
    if (names.isEmpty) return null;
    final day = localDay(_now());
    if (_stored.isNotEmpty) {
      final last = _stored.last;
      if (last.day == day &&
          last.kind == weatherKind &&
          last.weather == kept &&
          last.items.map((e) => e.$1).join(',') == names.map((e) => e.$1).join(',')) {
        return null;
      }
    }
    _counter++;
    final stored = _Stored('proposta-$_counter', _counter, day, weatherKind, kept, names);
    _stored.add(stored);
    while (_stored.length > LocalProposalsRepository.maxRecentProposals) {
      _stored.removeAt(0);
    }
    return _proposal(stored);
  }

  @override
  Future<List<StylistProposal>> listRecent() async {
    if (failReading) throw StateError('proposte non leggibili');
    return all;
  }

  @override
  Future<StylistProposal?> getProposal(String id) async {
    await getGate?.future;
    if (failReading) throw StateError('proposta non leggibile');
    for (final s in _stored) {
      if (s.id == id) return _proposal(s);
    }
    return null;
  }
}

class _Stored {
  _Stored(this.id, this.number, this.day, this.kind, this.weather, this.items);
  final String id;
  final int number;
  final String day;
  final ProposalWeatherKind kind;
  final WearWeather? weather;
  final List<(String, String)> items;
}
