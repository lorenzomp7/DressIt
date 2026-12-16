import 'package:flutter/material.dart';

import '../models.dart';
import '../reduced_motion.dart';
import '../storage/local_style_votes_repository.dart';

/// Il voto di stile: pollice su («Mi piace») e pollice giù («Non mi piace»). Il pollice giù apre una scheda
/// con i motivi, facoltativi e al massimo [StyleVote.maxReasons].
///
/// Il widget non salva niente: chiama [onChanged] e, se lancia, mostra l'errore in una SnackBar e lascia il
/// voto com'era. Chi lo usa aggiorna [vote] solo quando il salvataggio è riuscito.
class StyleVoteBar extends StatefulWidget {
  const StyleVoteBar({super.key, required this.vote, required this.onChanged, this.showPairsHint = false});

  /// Il voto attuale, null se non c'è ancora.
  final StyleVote? vote;

  /// Salva il voto: [liked] true per il pollice su (senza motivi), false per il pollice giù (con i motivi scelti).
  final Future<void> Function(bool liked, List<StyleReason> reasons) onChanged;

  /// true: sotto i pulsanti c'è l'invito a controllare le coppie di capi che non si vogliono mai insieme
  /// (solo testo, senza link né pulsanti).
  final bool showPairsHint;

  @override
  State<StyleVoteBar> createState() => _StyleVoteBarState();
}

class _StyleVoteBarState extends State<StyleVoteBar> {
  /// Un voto è in corso (salvataggio o scheda dei motivi aperta): gli altri tocchi si ignorano, così un
  /// doppio tocco non crea due voti. I pulsanti restano attivi per lo screen reader.
  bool _saving = false;

  Future<void> _save(bool liked, List<StyleReason> reasons) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.onChanged(liked, reasons);
    } on StyleVoteException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Voto non salvato. Riprova.')));
    }
  }

  /// Esegue [action] solo se non c'è già un voto in corso.
  Future<void> _guarded(Future<void> Function() action) async {
    if (_saving) return;
    _saving = true;
    try {
      await action();
    } finally {
      if (mounted) _saving = false;
    }
  }

  Future<void> _dislike() async {
    final current = widget.vote;
    final chosen = await showModalBottomSheet<List<StyleReason>>(
      context: context,
      sheetAnimationStyle: reducedMotionStyle(context),
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ReasonsSheet(initial: current != null && !current.liked ? current.reasons : const {}),
    );
    if (chosen == null || !mounted) return;
    await _save(false, chosen);
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final current = widget.vote;
    final liked = current != null && current.liked;
    final disliked = current != null && !current.liked;
    // Wrap e non Row: con schermo stretto e testo molto grande l'etichetta e i due pulsanti vanno a capo,
    // senza overflow; i pulsanti restano di almeno 48x48.
    final buttons = Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
      Text('Ti piace?', style: TextStyle(color: muted)),
      IconButton(
        tooltip: 'Mi piace',
        isSelected: liked,
        icon: const Icon(Icons.thumb_up_outlined),
        selectedIcon: const Icon(Icons.thumb_up),
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        // Già selezionato: resta attivo (per lo screen reader è «selezionato», non «disabilitato») e non fa niente.
        onPressed: liked ? () {} : () => _guarded(() => _save(true, const [])),
      ),
      IconButton(
        tooltip: 'Non mi piace',
        isSelected: disliked,
        icon: const Icon(Icons.thumb_down_outlined),
        selectedIcon: const Icon(Icons.thumb_down),
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        onPressed: () => _guarded(_dislike),
      ),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      buttons,
      if (widget.showPairsHint)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Semantics(
            liveRegion: true,
            child: Text(
              'Questa settimana diversi abbinamenti non ti sono piaciuti: controlla se ci sono coppie di capi che non vuoi mai insieme.',
              key: const ValueKey('invito-coppie-vietate'),
              style: TextStyle(color: muted),
            ),
          ),
        ),
    ]);
  }
}

/// I motivi del pollice giù: sei scelte, al massimo tre. «Annulla» chiude senza cambiare il voto.
class _ReasonsSheet extends StatefulWidget {
  const _ReasonsSheet({required this.initial});
  final Set<StyleReason> initial;

  @override
  State<_ReasonsSheet> createState() => _ReasonsSheetState();
}

class _ReasonsSheetState extends State<_ReasonsSheet> {
  late final Set<StyleReason> _selected = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final full = _selected.length >= StyleVote.maxReasons;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text('Cosa non ti convince?', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text('Puoi anche salvare senza scegliere.', style: TextStyle(color: muted)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final reason in StyleReason.values)
                FilterChip(
                  label: Text(reason.label),
                  selected: _selected.contains(reason),
                  // Con tre motivi scelti gli altri si disattivano; quelli scelti si possono sempre togliere.
                  onSelected: !_selected.contains(reason) && full
                      ? null
                      : (on) => setState(() {
                            if (on) {
                              _selected.add(reason);
                            } else {
                              _selected.remove(reason);
                            }
                          }),
                ),
            ]),
            const SizedBox(height: 8),
            Text('Al massimo ${StyleVote.maxReasons}', style: TextStyle(fontSize: 12, color: muted)),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  // L'ordine è quello dell'elenco, non dei tocchi.
                  onPressed: () => Navigator.pop(context, [
                    for (final reason in StyleReason.values)
                      if (_selected.contains(reason)) reason,
                  ]),
                  child: const Text('Salva'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
