import 'package:flutter/material.dart';

import '../app.dart';
import '../feedback.dart';
import '../item_description.dart';
import '../models.dart';
import '../reduced_motion.dart';
import '../storage/local_looks_repository.dart';
import '../storage/local_style_votes_repository.dart';
import '../weekly_dislikes.dart';
import '../widgets/item_card.dart';
import '../widgets/loading_skeleton.dart';
import '../widgets/style_vote.dart';

/// Chiede il titolo di un look (nuovo o da rinominare). null se l'utente annulla.
Future<String?> askLookTitle(
  BuildContext context, {
  required String heading,
  required String confirmLabel,
  String initial = '',
}) =>
    showDialog<String>(
      context: context,
      animationStyle: reducedMotionStyle(context),
      builder: (_) => _TitleDialog(heading: heading, confirmLabel: confirmLabel, initial: initial),
    );

class _TitleDialog extends StatefulWidget {
  const _TitleDialog({required this.heading, required this.confirmLabel, required this.initial});
  final String heading;
  final String confirmLabel;
  final String initial;

  @override
  State<_TitleDialog> createState() => _TitleDialogState();
}

class _TitleDialogState extends State<_TitleDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _valid {
    final length = _controller.text.trim().runes.length;
    return length >= 1 && length <= LocalLooksRepository.maxTitleLength;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.heading),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: LocalLooksRepository.maxTitleLength,
        decoration: const InputDecoration(labelText: 'Titolo del look'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) {
          if (_valid) Navigator.pop(context, _controller.text.trim());
        },
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(
          onPressed: _valid ? () => Navigator.pop(context, _controller.text.trim()) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Un look: titolo, preferito, capi in ordine. Si può rinominare, scegliere i capi dall'armadio e cancellare.
/// Un capo cancellato dall'armadio resta nel look come «Capo eliminato: nome».
class LookScreen extends StatefulWidget {
  const LookScreen({super.key, required this.lookId});
  final String lookId;

  @override
  State<LookScreen> createState() => _LookScreenState();
}

/// Gli id dei capi del look che stanno ancora nell'armadio.
List<String> _votableIds(Look look) => [for (final item in look.items) if (item.itemId != null) item.itemId!];

bool _sameItems(List<String> a, List<String> b) => a.length == b.length && a.toSet().containsAll(b);

/// Oggi come YYYY-MM-DD, nell'ora del telefono (come lo scrive il repository dei voti).
String _today() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
}

class _LookScreenState extends State<LookScreen> {
  late LocalLooksRepository _looks;
  late LocalStyleVotesRepository _votes;
  bool _started = false;

  Look? _look;

  /// L'ultimo voto di stile dato a questo look, null se non ce n'è (o non si è potuto leggere).
  StyleVote? _vote;

  /// true: subito dopo un voto negativo ci sono già 3 combinazioni con voto negativo questa settimana.
  bool _pairsHint = false;
  Map<String, Item> _wardrobe = const {};
  bool _loading = true;
  String? _error;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _looks = ServicesScope.of(context).looks;
    _votes = ServicesScope.of(context).votes;
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final wardrobe = WardrobeScope.of(context);
    try {
      final look = await _looks.getLook(widget.lookId);
      final items = await wardrobe.listItems();
      StyleVote? vote;
      try {
        vote = look == null ? null : await _votes.latestVoteForLook(look.id);
        // Un voto dato ai capi di prima non vale per il look cambiato: non si mostra.
        if (look != null && vote != null && !_sameItems(vote.itemIds, _votableIds(look))) vote = null;
      } catch (_) {
        // Voto non leggibile: il look si vede lo stesso, senza voto.
      }
      if (!mounted) return;
      setState(() {
        _vote = vote;
        _look = look;
        _wardrobe = {for (final item in items) item.id: item};
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Impossibile leggere il look.';
      });
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Una modifica alla volta; i messaggi di un look non valido arrivano dal repository.
  Future<void> _update({String? title, bool? favourite, List<String>? itemIds}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final found = await _looks.updateLook(widget.lookId, title: title, favourite: favourite, itemIds: itemIds);
      if (!mounted) return;
      if (!found) {
        _say('Questo look non esiste più.');
        Navigator.pop(context);
        return;
      }
      if (favourite == true) lightHaptic(context);
      await _load();
    } on LookException catch (e) {
      if (mounted) _say(e.message);
    } catch (_) {
      if (mounted) _say('Salvataggio non riuscito. Riprova.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Salva il voto del look: il primo lo crea, quelli dopo lo cambiano. Gli errori li mostra il widget del voto.
  /// Scelta prudente: il voto esistente si cambia solo se è dello stesso giorno e dato agli stessi capi del
  /// look com'è ora; altrimenti se ne crea uno nuovo e il vecchio resta com'era.
  Future<void> _voteLook(Look look, bool liked, List<StyleReason> reasons) async {
    final current = _vote;
    final reusable = current != null &&
        current.votedOn == _today() &&
        _sameItems(current.itemIds, _votableIds(look));
    StyleVote? saved;
    if (reusable && await _votes.updateVote(current.id, liked: liked, reasons: reasons)) {
      saved = await _votes.getVote(current.id);
    }
    saved ??= await _votes.recordVote(
      lookId: look.id,
      itemIds: _votableIds(look),
      liked: liked,
      reasons: reasons,
    );
    final hint = await pairsHintDue(_votes.weeklyDislikeCount, saved);
    if (!mounted) return;
    setState(() {
      _vote = saved;
      _pairsHint = hint;
    });
  }

  Future<void> _rename() async {
    final look = _look;
    if (look == null) return;
    final title = await askLookTitle(context, heading: 'Rinomina il look', confirmLabel: 'Salva', initial: look.title);
    if (title == null || !mounted) return;
    await _update(title: title);
  }

  Future<void> _pickItems() async {
    final look = _look;
    if (look == null) return;
    final current = [
      for (final item in look.items)
        if (item.itemId != null && _wardrobe.containsKey(item.itemId)) item.itemId!,
    ];
    final chosen = await Navigator.of(context).push<List<String>>(MaterialPageRoute(
      builder: (_) => _ItemPickerPage(items: _wardrobe.values.toList(), initial: current),
    ));
    if (chosen == null || !mounted) return;
    await _update(itemIds: chosen);
  }

  Future<void> _delete() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Il look esce dal database; «Annulla» (in chi apre questa schermata) lo rimette com'era.
      final deleted = await _looks.removeLook(widget.lookId);
      if (!mounted) return;
      if (deleted == null) {
        _say('Questo look non esiste più.');
        Navigator.pop(context);
        return;
      }
      Navigator.pop(context, deleted);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say('Eliminazione non riuscita. Riprova.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final look = _look;
    final Widget body;
    if (_loading) {
      body = const LookLoadingSkeleton();
    } else if (_error != null) {
      body = Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)));
    } else if (look == null) {
      body = const Padding(padding: EdgeInsets.all(16), child: Text('Look non trovato.'));
    } else {
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(look.source == lookSourceStylist ? 'Proposto dallo stylist' : 'Composto da te',
              style: TextStyle(color: muted)),
          const SizedBox(height: 12),
          if (look.items.isEmpty)
            Text('Questo look non ha ancora capi: scegline qualcuno dall\'armadio.', style: TextStyle(color: muted)),
          for (final item in look.items) _LookItemRow(item: item, wardrobeItem: _wardrobe[item.itemId]),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickItems,
            icon: const Icon(Icons.checkroom_outlined),
            label: const Text('Scegli i capi'),
          ),
          // Senza capi nell'armadio non c'è niente da votare.
          if (look.items.any((i) => !i.deleted)) ...[
            const SizedBox(height: 8),
            StyleVoteBar(
              vote: _vote,
              showPairsHint: _pairsHint && _vote != null && !_vote!.liked,
              onChanged: (liked, reasons) => _voteLook(look, liked, reasons),
            ),
          ],
          if (look.items.any((i) => i.deleted)) ...[
            const SizedBox(height: 8),
            Text('Se cambi i capi, quelli eliminati escono dal look.', style: TextStyle(fontSize: 12, color: muted)),
          ],
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(look?.title ?? 'Look', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: look == null
            ? null
            : [
                IconButton(
                  tooltip: look.favourite ? 'Togli dai preferiti' : 'Aggiungi ai preferiti',
                  icon: FavouriteStarIcon(on: look.favourite),
                  onPressed: _busy ? null : () => _update(favourite: !look.favourite),
                ),
                IconButton(
                  tooltip: 'Rinomina il look',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _busy ? null : _rename,
                ),
                IconButton(
                  tooltip: 'Elimina il look',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _busy ? null : _delete,
                ),
              ],
      ),
      body: SafeArea(child: body),
    );
  }
}

/// Un capo del look: foto, nome e categoria; se il capo è stato eliminato, «Capo eliminato: nome».
class _LookItemRow extends StatelessWidget {
  const _LookItemRow({required this.item, required this.wardrobeItem});
  final LookItem item;
  final Item? wardrobeItem;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final garment = wardrobeItem;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        SizedBox(
          width: 72,
          height: 72,
          child: garment == null
              ? Center(child: Icon(Icons.hide_image_outlined, color: muted))
              : ItemImage(url: garment.imageUrl, label: itemPhotoDescription(garment), dominantColor: garment.dominantColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: garment == null
              ? Text('Capo eliminato: ${item.name}', style: TextStyle(color: muted, fontStyle: FontStyle.italic))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
                  Text(categoryLabel(garment.category), style: TextStyle(fontSize: 12, color: muted)),
                ]),
        ),
      ]),
    );
  }
}

/// Scelta dei capi dall'armadio: l'ordine dei tocchi è l'ordine nel look.
class _ItemPickerPage extends StatefulWidget {
  const _ItemPickerPage({required this.items, required this.initial});
  final List<Item> items;
  final List<String> initial;

  @override
  State<_ItemPickerPage> createState() => _ItemPickerPageState();
}

class _ItemPickerPageState extends State<_ItemPickerPage> {
  late final List<String> _selected = [...widget.initial];

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scegli i capi'),
        actions: [TextButton(onPressed: () => Navigator.pop(context, _selected), child: const Text('Fatto'))],
      ),
      body: SafeArea(
        child: widget.items.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Il tuo armadio è vuoto: aggiungi prima qualche capo.', style: TextStyle(color: muted)),
              )
            : ListView(
                children: [
                  for (final item in widget.items)
                    CheckboxListTile(
                      value: _selected.contains(item.id),
                      onChanged: (on) => setState(() {
                        if (on == true) {
                          if (!_selected.contains(item.id)) _selected.add(item.id);
                        } else {
                          _selected.remove(item.id);
                        }
                      }),
                      secondary: SizedBox(
                        width: 48,
                        height: 48,
                        child: ItemImage(
                            url: item.imageUrl, label: itemPhotoDescription(item), dominantColor: item.dominantColor),
                      ),
                      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(categoryLabel(item.category)),
                    ),
                ],
              ),
      ),
    );
  }
}
