import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../recent_proposals.dart';
import '../storage/local_looks_repository.dart';
import '../storage/local_proposals_repository.dart';
import '../storage/local_wardrobe_repository.dart';
import '../wear_day.dart';
import '../widgets/loading_skeleton.dart';
import 'capsules.dart';
import 'look.dart';
import 'proposal.dart';
import 'trip.dart';
import 'undo_snackbar.dart';
import 'week_plan.dart';

/// I look salvati sul telefono: i preferiti in cima, poi i più recenti. Se ne crea uno dal titolo e poi si
/// scelgono i capi; dallo stylist se ne salva uno già composto.
class LooksScreen extends StatefulWidget {
  const LooksScreen({super.key});

  @override
  State<LooksScreen> createState() => LooksScreenState();
}

class LooksScreenState extends State<LooksScreen> {
  late LocalLooksRepository _looks;
  late LocalProposalsRepository _proposalsRepository;
  late LocalWardrobeRepository _wardrobeRepository;
  bool _started = false;
  List<Look>? _list;
  String? _error;

  /// Le ultime proposte dello stylist (null se non si sono lette) e l'armadio per sapere quali capi ci sono ancora.
  List<StylistProposal>? _recent;
  Map<String, Item> _wardrobe = const {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _looks = ServicesScope.of(context).looks;
    _proposalsRepository = ServicesScope.of(context).proposals;
    _wardrobeRepository = WardrobeScope.of(context);
    if (!_started) {
      _started = true;
      reload();
    }
  }

  /// Rilegge i look: chiamata quando la scheda diventa visibile e al ritorno da un look.
  Future<void> reload() async {
    // Le ultime proposte: se non si leggono (o non si legge l'armadio) la sezione non compare.
    List<StylistProposal>? recent;
    Map<String, Item> wardrobe = const {};
    try {
      recent = await _proposalsRepository.listRecent();
      wardrobe = {for (final item in await _wardrobeRepository.listItems()) item.id: item};
    } catch (_) {
      recent = null;
    }
    try {
      final list = await _looks.listLooks();
      if (!mounted) return;
      setState(() {
        _list = list;
        _error = null;
        _recent = recent;
        _wardrobe = wardrobe;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Impossibile leggere i look.';
        _recent = recent;
        _wardrobe = wardrobe;
      });
    }
  }

  Future<void> _openProposal(String id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProposalScreen(proposalId: id)));
    if (mounted) await reload();
  }

  /// «Ultime proposte»: le ultime 20 dello stylist, dalla più recente. Vuota se non ce n'è nessuna o non si leggono.
  List<Widget> _recentSection(ThemeData theme) {
    final recent = _recent;
    if (recent == null || recent.isEmpty) return const [];
    final muted = theme.colorScheme.onSurfaceVariant;
    return [
      const SizedBox(height: 16),
      Semantics(
        header: true,
        child: Text('Ultime proposte', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
      ),
      const SizedBox(height: 8),
      for (final proposal in recent)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Text(shortDayLabel(proposal.proposedOn)),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(proposalWeatherText(proposal), style: TextStyle(color: muted)),
              Text([for (final item in proposal.items) item.name].join(', ')),
              if (proposalProblems(proposal, _wardrobe).isNotEmpty)
                Text('Contiene capi eliminati o non disponibili', style: TextStyle(color: muted, fontStyle: FontStyle.italic)),
            ]),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openProposal(proposal.id),
          ),
        ),
    ];
  }

  Future<void> _create() async {
    final title = await askLookTitle(context, heading: 'Nuovo look', confirmLabel: 'Crea');
    if (title == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final look = await _looks.createLook(title: title);
      if (!mounted) return;
      await _open(look.id);
    } on LookException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
    }
  }

  Future<void> _openWeek() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WeekPlanScreen()));
    if (mounted) await reload();
  }

  Future<void> _openCapsules() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CapsulesScreen()));
    if (mounted) await reload();
  }

  Future<void> _openTrips() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TripScreen()));
    if (mounted) await reload();
  }

  Future<void> _open(String id) async {
    final deleted =
        await Navigator.of(context).push<DeletedLook>(MaterialPageRoute(builder: (_) => LookScreen(lookId: id)));
    if (!mounted) return;
    if (deleted != null) showLookDeletedSnackBar(context, deleted, onRestored: reload);
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final list = _list;
    final List<Widget> body;
    if (list == null) {
      body = [
        if (_error != null)
          Text(_error!, style: TextStyle(color: theme.colorScheme.error))
        else
          const LooksLoadingSkeleton(),
      ];
    } else if (list.isEmpty) {
      body = [
        Container(
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outline, width: 2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(children: [
            Icon(Icons.layers_outlined, size: 40, color: muted),
            const SizedBox(height: 12),
            const Text('Non hai ancora look', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Crea un look con i capi del tuo armadio, oppure salva una proposta dello stylist.',
                textAlign: TextAlign.center, style: TextStyle(color: muted)),
            const SizedBox(height: 16),
            FilledButton(onPressed: _create, child: const Text('Crea il primo look')),
          ]),
        ),
      ];
    } else {
      body = [
        for (final look in list)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(look.favourite ? Icons.star : Icons.layers_outlined,
                  semanticLabel: look.favourite ? 'Preferito' : null),
              title: Text(look.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${look.items.length == 1 ? '1 capo' : '${look.items.length} capi'}'
                '${look.source == lookSourceStylist ? ' · dallo stylist' : ''}',
                style: TextStyle(color: muted),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(look.id),
            ),
          ),
      ];
    }
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Expanded(
              child: Text('Look', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
            ),
            IconButton(tooltip: 'Capsule', icon: const Icon(Icons.workspaces_outline), onPressed: _openCapsules),
            IconButton(tooltip: 'Prepara la valigia', icon: const Icon(Icons.luggage_outlined), onPressed: _openTrips),
            IconButton(tooltip: 'Pianifica la settimana', icon: const Icon(Icons.calendar_month_outlined), onPressed: _openWeek),
            if (list != null && list.isNotEmpty)
              IconButton(tooltip: 'Nuovo look', icon: const Icon(Icons.add), onPressed: _create),
          ]),
          const SizedBox(height: 16),
          ...body,
          ..._recentSection(theme),
        ],
      ),
    );
  }
}
