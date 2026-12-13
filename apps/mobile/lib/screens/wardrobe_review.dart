import 'package:flutter/material.dart';

import '../app.dart';
import '../item_description.dart';
import '../models.dart';
import '../reduced_motion.dart';
import '../wardrobe_review.dart';
import '../wear_day.dart';
import '../widgets/item_card.dart';

/// Il riordino dell'armadio: una scheda per ogni capo che non si indossa da tempo, con tre scelte.
/// «Tienilo» non scrive nulla; «In magazzino» lo toglie dalle proposte fino a una data; «Dona o vendi» lo
/// archivia. Tutto resta sul telefono.
class WardrobeReviewScreen extends StatefulWidget {
  /// [items] sono i candidati ([reviewCandidates]); [now] serve ai test per fissare l'orologio.
  const WardrobeReviewScreen({super.key, required this.items, this.now});

  final List<Item> items;
  final DateTime Function()? now;

  @override
  State<WardrobeReviewScreen> createState() => _WardrobeReviewScreenState();
}

class _WardrobeReviewScreenState extends State<WardrobeReviewScreen> {
  final _controller = PageController();
  final Map<String, String> _outcome = {};
  bool _busy = false;
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  DateTime _now() => (widget.now ?? DateTime.now)();

  void _next() {
    if (_page < widget.items.length - 1) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.jumpToPage(_page + 1);
      } else {
        _controller.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    }
  }

  void _keep(Item item) {
    setState(() => _outcome[item.id] = 'Lo tieni nell\'armadio');
    _next();
  }

  /// Salva [changed] e, se riesce, ricorda l'esito e passa alla scheda dopo; altrimenti resta qui.
  Future<void> _apply(Item item, Item changed, String outcome) async {
    if (_busy) return;
    final repository = WardrobeScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await repository.saveItem(changed);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _outcome[item.id] = outcome;
      });
      _next();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Non riuscito. Riprova.')));
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _store(Item item) async {
    final now = _now();
    final months = await showModalBottomSheet<int>(
      context: context,
      sheetAnimationStyle: reducedMotionStyle(context),
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('In magazzino per quanto?',
                    style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('Lo stylist non lo propone; dopo la data rientra da solo.',
                    style: TextStyle(color: Theme.of(sheetContext).colorScheme.onSurfaceVariant)),
              ),
              for (final m in reviewStorageMonths)
                ListTile(
                  minVerticalPadding: 12,
                  title: Text(m == 1 ? '1 mese' : '$m mesi'),
                  subtitle: Text('fino al ${dayLabel(storageUntil(now, m))}'),
                  onTap: () => Navigator.of(sheetContext).pop(m),
                ),
            ],
          ),
        ),
      ),
    );
    if (months == null || !mounted) return;
    final until = storageUntil(now, months);
    await _apply(item, item.withStoredUntil(until), 'In magazzino fino al ${dayLabel(until)}');
  }

  Future<void> _donate(Item item) async {
    final ok = await showDialog<bool>(
      context: context,
      animationStyle: reducedMotionStyle(context),
      builder: (dialogContext) => AlertDialog(
        title: const Text('Dona o vendi'),
        content: const Text('Lo archivio: esce dall\'armadio e dalle proposte, ma lo ritrovi in «Archiviati».'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Archivia')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _apply(item, item.copyWith(status: itemStatusArchiviato).withStoredUntil(null), 'Archiviato');
  }

  Widget _card(BuildContext context, Item item, int index) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final last = lastWornLabel(item.lastWornAt, _now());
    final usage = item.lastWornAt == null
        ? 'Mai indossato'
        : (last == null ? 'Ultimo utilizzo sconosciuto' : 'Ultimo utilizzo: $last');
    final outcome = _outcome[item.id];
    final total = widget.items.length;
    return Semantics(
      container: true,
      label: 'Scheda ${index + 1} di $total',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.35,
                child: ItemImage(
                    url: item.imageUrl, label: itemPhotoDescription(item), fit: BoxFit.contain, dominantColor: item.dominantColor),
              ),
            ),
            const SizedBox(height: 12),
            Text(item.name, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            Text(usage, style: TextStyle(color: muted)),
            if (outcome != null) ...[
              const SizedBox(height: 8),
              Row(children: [
                Icon(Icons.check_circle_outline, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(outcome)),
              ]),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : () => _keep(item),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: const Text('Tienilo'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy ? null : () => _store(item),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: const Text('In magazzino'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy ? null : () => _donate(item),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: const Text('Dona o vendi'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return Scaffold(
      appBar: AppBar(title: const Text('Riordina l\'armadio')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: items.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) => _card(context, items[i], i),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Capo ${_page + 1} di ${items.length}',
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    child: const Text('Fatto'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
