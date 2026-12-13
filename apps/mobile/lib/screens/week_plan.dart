import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../reduced_motion.dart';
import '../storage/local_plans_repository.dart';
import '../wear_day.dart';
import '../widgets/loading_skeleton.dart';
import 'stylist.dart';
import 'undo_snackbar.dart';

/// La settimana: oggi e i 6 giorni dopo, un look pianificato per giorno. Si pianifica con la proposta dello
/// stylist (col meteo previsto per quel giorno) o scegliendo un look salvato. Il giorno stesso la scheda
/// Armadio propone «Confermo», che lo segna come indossato.
class WeekPlanScreen extends StatefulWidget {
  /// [now] serve ai test per fissare l'orologio.
  const WeekPlanScreen({super.key, this.now});

  final DateTime Function()? now;

  @override
  State<WeekPlanScreen> createState() => _WeekPlanScreenState();
}

enum _Way { stylist, saved }

class _WeekPlanScreenState extends State<WeekPlanScreen> {
  /// La finestra si ricalcola a ogni lettura: dopo la mezzanotte parte dal giorno nuovo.
  late List<String> _days = planWindow((widget.now ?? DateTime.now)());
  late AppServices _services;
  bool _started = false;
  bool _busy = false;
  Map<String, LookPlan>? _plans;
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
    final days = planWindow((widget.now ?? DateTime.now)());
    try {
      final list = await _services.plans.plansBetween(days.first, days.last);
      if (!mounted) return;
      setState(() {
        _days = days;
        _plans = {for (final plan in list) plan.day: plan};
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Impossibile leggere la pianificazione.');
    }
  }

  String _messageOf(Object error) =>
      error is PlanException ? error.message : 'Pianificazione non riuscita. Riprova.';

  /// Dopo un cambio che ha sostituito [previous]: «Look sostituito» con «Annulla» che lo ripianifica.
  void _offerUndoReplace(String day, LookPlan previous) {
    final plans = _services.plans;
    showUndoSnackBar(
      context,
      message: 'Look sostituito',
      restore: () async {
        await plans.planLook(day, previous.look.id);
        return true;
      },
      purge: () async {},
      onRestored: _load,
    );
  }

  Future<void> _plan(String day) async {
    if (_busy) return;
    final way = await showModalBottomSheet<_Way>(
      context: context,
      sheetAnimationStyle: reducedMotionStyle(context),
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Chiedi allo stylist'),
            onTap: () => Navigator.of(sheet).pop(_Way.stylist),
          ),
          ListTile(
            leading: const Icon(Icons.layers_outlined),
            title: const Text('Scegli un look salvato'),
            onTap: () => Navigator.of(sheet).pop(_Way.saved),
          ),
        ]),
      ),
    );
    if (way == null || !mounted) return;
    if (way == _Way.stylist) {
      await _askStylist(day);
    } else {
      await _pickSaved(day);
    }
  }

  Future<void> _askStylist(String day) async {
    final before = _plans?[day];
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
      builder: (page) => StylistScreen(planDay: day, onAddItems: () => Navigator.of(page).pop()),
    ));
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    final now = _plans?[day];
    if (done == true && before != null && now != null && now.look.id != before.look.id) {
      _offerUndoReplace(day, before);
    }
  }

  Future<void> _pickSaved(String day) async {
    final messenger = ScaffoldMessenger.of(context);
    final List<Look> looks;
    try {
      looks = await _services.looks.listLooks();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Impossibile leggere i look.')));
      return;
    }
    if (!mounted) return;
    final chosen = await showModalBottomSheet<Look>(
      context: context,
      sheetAnimationStyle: reducedMotionStyle(context),
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheet).size.height * 0.6,
          child: looks.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Non hai ancora look salvati: creane uno dalla scheda Look.', textAlign: TextAlign.center),
                  ),
                )
              : ListView(children: [
                  for (final look in looks)
                    ListTile(
                      leading: Icon(look.favourite ? Icons.star : Icons.layers_outlined),
                      title: Text(look.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(look.items.length == 1 ? '1 capo' : '${look.items.length} capi'),
                      onTap: () => Navigator.of(sheet).pop(look),
                    ),
                ]),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final replaced = await _services.plans.planLook(day, chosen.id);
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      if (replaced != null && replaced.look.id != chosen.id) _offerUndoReplace(day, replaced);
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(_messageOf(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(String day) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final removed = await _services.plans.removePlan(day);
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      if (removed != null) {
        final plans = _services.plans;
        showUndoSnackBar(
          context,
          message: 'Look tolto dal giorno',
          restore: () async {
            await plans.planLook(day, removed.look.id);
            return true;
          },
          purge: () async {},
          onRestored: _load,
        );
      }
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(_messageOf(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _row(ThemeData theme, int index, String day) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final plan = _plans![day];
    final label = index == 0 ? 'Oggi, ${shortDayLabel(day)}' : shortDayLabel(day);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            if (plan == null)
              Text('Nessun look', style: TextStyle(color: muted))
            else ...[
              Text(plan.look.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                plan.look.items.map((i) => i.deleted ? 'Capo eliminato: ${i.name}' : i.name).join(', '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted),
              ),
            ],
            if (plan != null && plan.confirmed)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Icon(Icons.check_circle_outline, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  const Text('Indossato'),
                ]),
              )
            else
              Wrap(spacing: 8, runSpacing: 0, children: [
                TextButton(onPressed: _busy ? null : () => _plan(day), child: const Text('Pianifica')),
                if (plan != null) TextButton(onPressed: _busy ? null : () => _remove(day), child: const Text('Togli')),
              ]),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget body;
    if (_plans != null) {
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [for (var i = 0; i < _days.length; i++) _row(theme, i, _days[i])],
      );
    } else if (_error != null) {
      body = Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () {
              setState(() => _error = null);
              _load();
            },
            child: const Text('Riprova'),
          ),
        ]),
      );
    } else {
      body = const WeekPlanLoadingSkeleton();
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Settimana')),
      body: SafeArea(child: body),
    );
  }
}
