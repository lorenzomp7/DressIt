import 'package:flutter/material.dart';

import '../app.dart';
import '../item_description.dart';
import '../models.dart';
import '../recent_proposals.dart';
import '../storage/local_looks_repository.dart';
import '../wear_day.dart';
import '../wear_weather.dart';
import '../widgets/item_card.dart';
import '../widgets/loading_skeleton.dart';

/// Una delle ultime proposte dello stylist: giorno, meteo usato e capi com'erano. Si può segnare come
/// indossata oggi (col meteo di oggi, se lo Stylist l'ha letto) o salvare come look. Non ricalcola niente:
/// non usa le regole dello stylist né il meteo, legge solo la proposta salvata e l'armadio.
class ProposalScreen extends StatefulWidget {
  const ProposalScreen({super.key, required this.proposalId});
  final String proposalId;

  @override
  State<ProposalScreen> createState() => _ProposalScreenState();
}

class _ProposalScreenState extends State<ProposalScreen> {
  bool _started = false;
  bool _loading = true;
  String? _error;
  StylistProposal? _proposal;
  Map<String, Item> _wardrobe = const {};
  bool _busy = false;
  bool _lookSaved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final services = ServicesScope.of(context);
    final wardrobe = WardrobeScope.of(context);
    try {
      final proposal = await services.proposals.getProposal(widget.proposalId);
      final items = await wardrobe.listItems();
      if (!mounted) return;
      setState(() {
        _proposal = proposal;
        _wardrobe = {for (final item in items) item.id: item};
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Impossibile leggere la proposta.';
      });
    }
  }

  /// Segna i capi della proposta come indossati oggi, come «Confermo» del look di oggi: stessa scrittura, col
  /// meteo di oggi se l'ha letto lo Stylist. Rilegge l'armadio e ricontrolla prima di scrivere.
  Future<void> _wearToday() async {
    final proposal = _proposal;
    if (proposal == null || _busy) return;
    final services = ServicesScope.of(context);
    final repository = WardrobeScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final items = await repository.listItems();
      final byId = {for (final item in items) item.id: item};
      if (!mounted) return;
      if (!canWear(proposal, byId)) {
        setState(() {
          _wardrobe = byId;
          _busy = false;
        });
        messenger.showSnackBar(const SnackBar(content: Text('Questa proposta non si può più segnare: controlla i capi.')));
        return;
      }
      final day = localDay(DateTime.now());
      final summary = services.todayWeather.forDay(day);
      final result = await repository.setWornOn(
        day,
        add: {for (final item in proposal.items) item.itemId!},
        remove: const {},
        weather: summary == null ? null : WearWeather.fromSummary(summary),
      );
      final message = result.added == 0
          ? 'Già segnata per oggi'
          : (result.added == 1 ? 'Segnato 1 capo per oggi' : 'Segnati ${result.added} capi per oggi');
      messenger.showSnackBar(SnackBar(content: Text(message)));
      if (!mounted) return;
      setState(() {
        _wardrobe = byId;
        _busy = false;
      });
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Salva la proposta nei look (origine «stylist»). Non si può se un capo è stato eliminato.
  Future<void> _saveLook() async {
    final proposal = _proposal;
    if (proposal == null || _busy || _lookSaved || hasDeletedItems(proposal)) return;
    final looks = ServicesScope.of(context).looks;
    final messenger = ScaffoldMessenger.of(context);
    final now = DateTime.now();
    final day = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
    setState(() => _busy = true);
    try {
      await looks.createLook(
        title: 'Look dello stylist del $day',
        itemIds: [for (final item in proposal.items) item.itemId!],
        source: lookSourceStylist,
      );
      messenger.showSnackBar(const SnackBar(content: Text('Look salvato nella scheda Look.')));
      if (mounted) setState(() => _lookSaved = true);
    } on LookException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final proposal = _proposal;
    final Widget body;
    if (_loading) {
      body = const LookLoadingSkeleton();
    } else if (_error != null) {
      body = Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)));
    } else if (proposal == null) {
      body = const Padding(padding: EdgeInsets.all(16), child: Text('Proposta non trovata.'));
    } else {
      final problems = proposalProblems(proposal, _wardrobe);
      final wearable = canWear(proposal, _wardrobe);
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(shortDayLabel(proposal.proposedOn), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          Text(proposalWeatherText(proposal), style: TextStyle(color: muted)),
          const SizedBox(height: 12),
          for (final item in proposal.items) _ProposalItemRow(item: item, garment: _wardrobe[item.itemId]),
          if (problems.isNotEmpty) ...[
            const SizedBox(height: 4),
            Semantics(
              liveRegion: true,
              child: Text('Non si può segnare come indossata: ${problems.join('; ')}.', style: TextStyle(color: muted)),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: wearable && !_busy ? _wearToday : null,
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('L\'ho indossata oggi'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy || _lookSaved || hasDeletedItems(proposal) ? null : _saveLook,
            icon: Icon(_lookSaved ? Icons.check : Icons.bookmark_add_outlined),
            label: Text(_lookSaved ? 'Look salvato' : 'Salva come look'),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Proposta dello stylist')),
      body: SafeArea(child: body),
    );
  }
}

/// Un capo della proposta: foto, nome e categoria; se il capo è stato eliminato, «Capo eliminato: nome».
class _ProposalItemRow extends StatelessWidget {
  const _ProposalItemRow({required this.item, required this.garment});
  final ProposalItem item;
  final Item? garment;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final current = garment;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        SizedBox(
          width: 72,
          height: 72,
          child: current == null
              ? Center(child: Icon(Icons.hide_image_outlined, color: muted))
              : ItemImage(url: current.imageUrl, label: itemPhotoDescription(current), dominantColor: current.dominantColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: current == null
              ? Text('Capo eliminato: ${item.name}', style: TextStyle(color: muted, fontStyle: FontStyle.italic))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
                  Text(categoryLabel(current.category), style: TextStyle(fontSize: 12, color: muted)),
                ]),
        ),
      ]),
    );
  }
}
