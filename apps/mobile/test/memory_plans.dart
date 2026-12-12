import 'dart:async';

import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_plans_repository.dart';
import 'package:dressit/wear_day.dart';

import 'memory_looks.dart';

/// I piani della settimana in memoria al posto di quelli SQLite, per i test delle schermate. Le regole sono
/// quelle del repository vero (finestra da oggi a oggi+6, look esistente, giorno confermato non
/// modificabile); il look lo legge da [looks]: un look cancellato fa sparire il suo piano.
class MemoryPlans implements LocalPlansRepository {
  MemoryPlans(this.looks, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final MemoryLooks looks;
  final DateTime Function() _now;

  /// giorno -> (id del look, confermato).
  final Map<String, ({String lookId, bool confirmed})> stored = {};

  /// Se impostato, plansBetween aspetta che si completi (lettura lenta).
  Completer<void>? gate;

  /// true: planFor e plansBetween lanciano un errore (lettura non riuscita).
  bool failReading = false;

  /// true: planLook, removePlan e confirmPlan lanciano un errore (scrittura non riuscita).
  bool failWriting = false;

  /// Quante volte è stato chiamato confirmPlan, anche se fallito.
  int confirmCalls = 0;

  /// true: solo confirmPlan lancia un errore (dopo che lo storico è già stato scritto).
  bool failConfirm = false;

  @override
  LocalDatabase get database => throw UnimplementedError('MemoryPlans non ha un database');

  static void _checkDay(String day) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(day);
    if (match != null) {
      final y = int.parse(match.group(1)!);
      final m = int.parse(match.group(2)!);
      final d = int.parse(match.group(3)!);
      final date = DateTime.utc(y, m, d);
      if (date.year == y && date.month == m && date.day == d) return;
    }
    throw const PlanException('Giorno non valido.');
  }

  Future<LookPlan?> _plan(String day) async {
    final entry = stored[day];
    if (entry == null) return null;
    final look = await looks.getLook(entry.lookId);
    if (look == null) return null;
    return LookPlan(day: day, look: look, confirmedAt: entry.confirmed ? '2026-12-11T08:00:00Z' : null);
  }

  @override
  Future<LookPlan?> planLook(String day, String lookId) async {
    if (failWriting) throw StateError('piano non scrivibile');
    _checkDay(day);
    final today = _now();
    if (day.compareTo(localDay(today)) < 0) throw const PlanException('Non si pianificano i giorni passati.');
    if (day.compareTo(dayAfter(today, planWindowDays - 1)) > 0) {
      throw const PlanException('Si pianifica solo da oggi a 6 giorni da oggi.');
    }
    if (await looks.getLook(lookId) == null) throw const PlanException('Il look non esiste più.');
    final replaced = await _plan(day);
    if (stored[day]?.confirmed ?? false) throw const PlanException('Il look di quel giorno è già stato confermato.');
    stored[day] = (lookId: lookId, confirmed: false);
    return replaced;
  }

  @override
  Future<List<LookPlan>> plansBetween(String from, String to) async {
    await gate?.future;
    if (failReading) throw StateError('piani non leggibili');
    _checkDay(from);
    _checkDay(to);
    final days = stored.keys.where((d) => d.compareTo(from) >= 0 && d.compareTo(to) <= 0).toList()..sort();
    return [
      for (final day in days) ...[if (await _plan(day) case final plan?) plan],
    ];
  }

  @override
  Future<LookPlan?> planFor(String day) async {
    if (failReading) throw StateError('piani non leggibili');
    _checkDay(day);
    return _plan(day);
  }

  @override
  Future<LookPlan?> removePlan(String day) async {
    if (failWriting) throw StateError('piano non scrivibile');
    _checkDay(day);
    final plan = await _plan(day);
    if (plan == null) return null;
    if (plan.confirmed) throw const PlanException('Il look di quel giorno è già stato confermato.');
    stored.remove(day);
    return plan;
  }

  @override
  Future<bool> confirmPlan(String day) async {
    confirmCalls++;
    if (failWriting || failConfirm) throw StateError('piano non scrivibile');
    _checkDay(day);
    if (day.compareTo(localDay(_now())) > 0) throw const PlanException('Un giorno futuro non si può confermare.');
    final entry = stored[day];
    if (entry == null || entry.confirmed) return false;
    stored[day] = (lookId: entry.lookId, confirmed: true);
    return true;
  }
}
