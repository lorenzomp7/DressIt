import 'package:flutter/material.dart';

import '../app.dart';
import '../widgets/loading_skeleton.dart';
import '../wishlist.dart';

/// «Lista dei desideri»: le categorie di capo che lo stylist ha detto mancare, dalla più suggerita. «Togli»
/// cancella la voce; «Comprato» la cancella e chiude la pagina con `true`, così la home apre «Aggiungi».
class WishlistScreen extends StatefulWidget {
  /// [now] serve ai test per fissare l'orologio.
  const WishlistScreen({super.key, this.now});

  final DateTime Function()? now;

  @override
  State<WishlistScreen> createState() => _WishlistScreenState();
}

class _WishlistScreenState extends State<WishlistScreen> {
  static const _readErrorText = 'Impossibile leggere la lista dei desideri.';

  List<WishlistEntry>? _entries;
  String? _error;
  bool _started = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final wishlist = ServicesScope.of(context).wishlist;
    try {
      final entries = await wishlist.list();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = _readErrorText);
    }
  }

  Future<void> _take(WishlistEntry entry) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final wishlist = ServicesScope.of(context).wishlist;
    setState(() => _busy = true);
    try {
      await wishlist.remove(entry.category);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Non riuscito. Riprova.')));
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _entries = _entries?.where((e) => e.category != entry.category).toList();
    });
    messenger.showSnackBar(const SnackBar(content: Text('Tolto dalla lista dei desideri.')));
  }

  Future<void> _bought(WishlistEntry entry) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final wishlist = ServicesScope.of(context).wishlist;
    setState(() => _busy = true);
    try {
      await wishlist.remove(entry.category);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Non riuscito. Riprova.')));
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (!mounted) return;
    navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final entries = _entries;
    final Widget content;
    if (entries != null) {
      content = entries.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Quando lo stylist ti dice che manca un capo, lo trovi qui.',
                    textAlign: TextAlign.center, style: TextStyle(color: muted)),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final entry in entries) _card(theme, entry),
              ],
            );
    } else if (_error != null) {
      content = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Semantics(
            liveRegion: true,
            child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.error)),
          ),
        ),
      );
    } else {
      content = const WishlistLoadingSkeleton();
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Lista dei desideri')),
      body: SafeArea(child: content),
    );
  }

  Widget _card(ThemeData theme, WishlistEntry entry) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final now = (widget.now ?? DateTime.now)();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(wishlistTitle(entry.category),
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 4),
            Text('Per esempio: ${wishlistHint(entry.category)}', style: TextStyle(color: muted)),
            Text(wishlistLine(entry, now), style: TextStyle(color: muted)),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    label: 'Togli ${wishlistTitle(entry.category)}',
                    excludeSemantics: true,
                    button: true,
                    enabled: !_busy,
                    onTap: _busy ? null : () => _take(entry),
                    child: TextButton(
                      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                      onPressed: _busy ? null : () => _take(entry),
                      child: const Text('Togli'),
                    ),
                  ),
                  Semantics(
                    label: 'Comprato ${wishlistTitle(entry.category)}',
                    excludeSemantics: true,
                    button: true,
                    enabled: !_busy,
                    onTap: _busy ? null : () => _bought(entry),
                    child: FilledButton.tonal(
                      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                      onPressed: _busy ? null : () => _bought(entry),
                      child: const Text('Comprato'),
                    ),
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
