import 'dart:async';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_style_votes_repository.dart';
import 'package:dressit/weekly_dislikes.dart';

/// Oggi come YYYY-MM-DD nell'ora del telefono, come lo scrive il repository vero.
String _today() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
}

/// I voti di stile in memoria al posto di quelli SQLite, per i test delle schermate. Le regole sono quelle
/// del repository vero (massimo 3 motivi, niente ripetizioni, niente motivi con «Mi piace»).
class MemoryStyleVotes implements LocalStyleVotesRepository {
  /// I voti registrati, nell'ordine.
  final List<StyleVote> votes = [];

  /// Gli argomenti di ogni chiamata a recordVote (anche se fallita).
  final List<({String? lookId, List<String> itemIds, bool liked, List<StyleReason> reasons})> recordCalls = [];

  /// true: ogni scrittura lancia un errore (database che non risponde).
  bool failing = false;

  /// true: weeklyDislikeCount lancia un errore (lettura non riuscita).
  bool countFailing = false;

  /// Se impostato, recordVote aspetta che si completi (salvataggio lento).
  Completer<void>? recordGate;

  int _counter = 0;

  @override
  LocalDatabase get database => throw UnimplementedError('MemoryStyleVotes non ha un database');

  void _check(bool liked, List<StyleReason> reasons) {
    if (reasons.toSet().length != reasons.length ||
        reasons.length > StyleVote.maxReasons ||
        (liked && reasons.isNotEmpty)) {
      throw const StyleVoteException('Voto non valido.');
    }
  }

  @override
  Future<StyleVote> recordVote({
    String? lookId,
    required List<String> itemIds,
    required bool liked,
    List<StyleReason> reasons = const [],
  }) async {
    recordCalls.add((lookId: lookId, itemIds: [...itemIds], liked: liked, reasons: [...reasons]));
    final gate = recordGate;
    if (gate != null) await gate.future;
    if (failing) throw StateError('salvataggio non riuscito');
    _check(liked, reasons);
    _counter++;
    final vote = StyleVote(
      id: 'voto-$_counter',
      lookId: lookId,
      itemIds: [...itemIds],
      liked: liked,
      reasons: {...reasons},
      votedOn: _today(),
      createdAt: '2026-12-11T10:00:${_counter.toString().padLeft(2, '0')}Z',
    );
    votes.add(vote);
    return vote;
  }

  @override
  Future<bool> updateVote(String id, {required bool liked, List<StyleReason> reasons = const []}) async {
    if (failing) throw StateError('salvataggio non riuscito');
    _check(liked, reasons);
    final index = votes.indexWhere((v) => v.id == id);
    if (index < 0) return false;
    final old = votes[index];
    votes[index] = StyleVote(
      id: old.id,
      lookId: old.lookId,
      itemIds: old.itemIds,
      liked: liked,
      reasons: {...reasons},
      votedOn: old.votedOn,
      createdAt: old.createdAt,
    );
    return true;
  }

  @override
  Future<StyleVote?> getVote(String id) async {
    for (final vote in votes) {
      if (vote.id == id) return vote;
    }
    return null;
  }

  @override
  Future<StyleVote?> latestVoteForLook(String lookId) async {
    if (failing) throw StateError('lettura non riuscita');
    for (final vote in votes.reversed) {
      if (vote.lookId == lookId) return vote;
    }
    return null;
  }

  @override
  Future<int> weeklyDislikeCount() async {
    if (countFailing) throw StateError('conteggio non riuscito');
    return weeklyDislikes([
      for (final v in votes) (itemIds: v.itemIds, liked: v.liked, votedOn: v.votedOn),
    ], DateTime.now());
  }
}
