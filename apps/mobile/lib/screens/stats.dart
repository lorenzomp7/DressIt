import 'package:flutter/material.dart';

import '../app.dart';
import '../cost_per_wear.dart';
import '../models.dart';
import '../storage/wardrobe_repository.dart' show AiFieldCorrection;
import '../wardrobe_stats.dart';
import '../wear_day.dart';
import '../widgets/loading_skeleton.dart';

/// «Statistiche»: quanto si usa l'armadio, calcolato una volta all'apertura dai capi non archiviati.
class StatsScreen extends StatefulWidget {
  /// [now] serve ai test per fissare l'orologio.
  const StatsScreen({super.key, this.now});

  final DateTime Function()? now;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  static const _loadErrorText = 'Non riesco a leggere l\'armadio.';

  late final DateTime _opened = (widget.now ?? DateTime.now)();

  WardrobeStats? _stats;

  /// Le correzioni alle proposte dell'AI (vuoto se nessun capo ne ha una, o se non si leggono).
  List<AiFieldCorrection> _aiCorrections = const [];
  bool _loading = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stats == null && _error == null && !_loading) _load();
  }

  Future<void> _load() async {
    _loading = true;
    final repository = WardrobeScope.of(context);
    try {
      final items = await repository.listItems();
      final stats = WardrobeStats.compute(items, today: _opened);
      // Una riga in più: se non si legge, le statistiche si vedono lo stesso.
      var corrections = const <AiFieldCorrection>[];
      try {
        corrections = await repository.aiCorrections();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _aiCorrections = corrections;
          _stats = stats;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = _loadErrorText);
    } finally {
      _loading = false;
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stats = _stats;

    final Widget content;
    if (stats != null) {
      content = stats.totalItems == 0
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Non ci sono ancora capi: aggiungine uno per vedere le statistiche.',
                    textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
              ),
            )
          : _StatsList(stats: stats, now: _opened, aiCorrections: _aiCorrections);
    } else if (_error != null) {
      content = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            const SizedBox(height: 8),
            TextButton(onPressed: _retry, child: const Text('Riprova')),
          ],
        ),
      );
    } else {
      content = const StatsLoadingSkeleton();
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Statistiche')),
      body: SafeArea(child: content),
    );
  }
}

class _StatsList extends StatelessWidget {
  const _StatsList({required this.stats, required this.now, this.aiCorrections = const []});

  final WardrobeStats stats;
  final DateTime now;
  final List<AiFieldCorrection> aiCorrections;

  @override
  Widget build(BuildContext context) {
    final percent = stats.percentWornInRecentDays ?? 0;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _Section(
          title: 'Usati negli ultimi $statsRecentDays giorni: ${stats.wornInRecentDays} di ${stats.totalItems} ($percent%)',
          children: [
            _Bar(percent: percent),
          ],
        ),
        _Section(
          title: 'Più indossati',
          empty: 'Nessun capo è stato ancora indossato.',
          children: [
            for (final i in stats.mostWorn) _ItemRow(name: i.name, detail: wearCountLabel(i.wearCount)),
          ],
        ),
        _Section(
          title: 'Meno indossati',
          empty: 'Nessun capo da mostrare.',
          children: [
            for (final i in stats.leastWorn) _ItemRow(name: i.name, detail: wearCountLabel(i.wearCount)),
          ],
        ),
        _Section(
          title: 'Non indossati negli ultimi $statsIdleDays giorni',
          empty: 'Tutti i capi sono stati indossati di recente.',
          children: [
            for (final i in stats.notWornInIdleDays)
              _ItemRow(
                name: i.name,
                detail: i.lastWornAt == null
                    ? 'Mai indossato'
                    : 'Ultima volta ${lastWornLabel(i.lastWornAt, now) ?? i.lastWornAt}',
              ),
          ],
        ),
        _Section(
          title: 'Per categoria',
          empty: 'Nessuna categoria.',
          children: [for (final s in stats.byCategory) _ShareRow(share: s)],
        ),
        _Section(
          title: 'Per colore',
          empty: 'Nessun colore.',
          note: 'La percentuale è sul totale dei capi: un capo con più colori conta in ognuno, '
              'quindi la somma può superare 100.',
          children: [for (final s in stats.byColor) _ShareRow(share: s)],
        ),
        _Section(
          title: 'Costo per utilizzo',
          empty: 'Serve almeno un capo con un prezzo e indossato una volta.',
          children: [
            for (final c in stats.costPerWear) ..._costRows(c),
          ],
        ),
        // Solo lettura, dati del telefono: nascosta se nessun capo ha una proposta dalla foto.
        if (aiCorrections.isNotEmpty)
          _Section(
            title: 'Proposte dalla foto',
            note: 'Quante volte hai corretto quello che la foto aveva proposto in «Aggiungi». Restano sul telefono.',
            children: [for (final c in aiCorrections) _CorrectionRow(correction: c)],
          ),
      ],
    );
  }

  List<Widget> _costRows(CostPerWearExtremes c) {
    String money(Item i) => formatMoney(i.costPerWearCents!, i.currency);
    if (identical(c.best, c.worst)) {
      return [_ItemRow(name: c.best.name, detail: 'Costo per utilizzo: ${money(c.best)}')];
    }
    return [
      _ItemRow(name: c.best.name, detail: 'Più conveniente: ${money(c.best)}'),
      _ItemRow(name: c.worst.name, detail: 'Più caro: ${money(c.worst)}'),
    ];
  }
}

class _CorrectionRow extends StatelessWidget {
  const _CorrectionRow({required this.correction});

  final AiFieldCorrection correction;

  // Nome del campo e il participio concordato: «Categoria: corretta», «Tipo: corretto», «Colore: corretto».
  static const _names = {'category': 'Categoria', 'subcategory': 'Tipo', 'colour': 'Colore'};
  static const _corrected = {'category': 'corretta', 'subcategory': 'corretto', 'colour': 'corretto'};

  @override
  Widget build(BuildContext context) {
    final times = correction.corrected == 1 ? 'volta' : 'volte';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text('${_names[correction.field] ?? correction.field}: ${_corrected[correction.field] ?? 'corretto'} ${correction.corrected} $times '
          'su ${correction.proposed} (${correction.percent}%)'),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.empty, this.note});

  final String title;
  final List<Widget> children;

  /// La frase che sostituisce l'elenco quando [children] è vuoto.
  final String? empty;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 8),
          if (children.isEmpty)
            Text(empty ?? 'Niente da mostrare.', style: muted)
          else ...[
            ...children,
            if (note != null)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(note!, style: muted)),
          ],
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.name, required this.detail});

  final String name;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(detail, style: muted),
        ],
      ),
    );
  }
}

class _ShareRow extends StatelessWidget {
  const _ShareRow({required this.share});

  final StatsShare share;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${share.label}: ${share.count} (${share.percent}%)'),
          const SizedBox(height: 4),
          _Bar(percent: share.percent),
        ],
      ),
    );
  }
}

/// La barra è solo decorativa: il testo accanto dice già i numeri.
class _Bar extends StatelessWidget {
  const _Bar({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: LinearProgressIndicator(value: percent.clamp(0, 100) / 100, minHeight: 8),
    );
  }
}
