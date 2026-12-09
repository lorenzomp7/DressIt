import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../photo_quality.dart';
import 'item.dart';

enum _Status { queued, analyzing, done, error }
enum _PhotoDecision { retry, discard, useAnyway }

/// Una foto scelta e il suo colore segnaposto calcolato sul telefono (null se non decodificabile).
typedef _Photo = ({Uint8List bytes, int? dominantColor});

class _Upload {
  _Upload(this.key, this.bytes, this.dominantColor);
  final int key;
  final Uint8List bytes;

  /// Resta sul telefono: non va al server, passa all'Item mostrato dopo il caricamento.
  final int? dominantColor;
  _Status status = _Status.queued;
  Item? item;
  String? error;
}

/// Scegli le foto da caricare: la fotocamera o la galleria. Nei test si sostituisce.
typedef PhotoSource = Future<List<Uint8List>> Function({required bool camera});

/// Foto ridotte a 1600 px e JPEG 85 % come nella versione web.
Future<List<Uint8List>> pickPhotos({required bool camera}) async {
  final picker = ImagePicker();
  if (camera) {
    final f = await picker.pickImage(
        source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
    return f == null ? const [] : [await f.readAsBytes()];
  }
  final files = await picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
  return [for (final f in files) await f.readAsBytes()];
}

class AddScreen extends StatefulWidget {
  const AddScreen({super.key, this.photos = pickPhotos});
  final PhotoSource photos;

  @override
  State<AddScreen> createState() => _AddScreenState();
}

class _AddScreenState extends State<AddScreen> {
  final List<_Upload> _uploads = [];
  final List<_Upload> _queue = [];
  bool _running = false;
  bool _loadingWardrobeCount = false;
  int? _wardrobeCount;
  int _next = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadingWardrobeCount && _wardrobeCount == null) {
      _loadingWardrobeCount = true;
      _loadWardrobeCount();
    }
  }

  Future<void> _loadWardrobeCount() async {
    try {
      final items = await Session.of(context).api.listItems();
      if (mounted) setState(() => _wardrobeCount = items.length);
    } catch (_) {
      // Mantieni visibili i consigli se il conteggio non è disponibile.
    }
  }

  Future<void> _pick({required bool camera}) async {
    List<Uint8List> photos;
    try {
      photos = await widget.photos(camera: camera);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(camera ? 'Fotocamera non disponibile.' : 'Galleria non disponibile.')));
      return;
    }
    if (photos.isEmpty || !mounted) return;

    final accepted = <_Photo>[];
    for (final photo in photos) {
      final reviewed = await _reviewPhoto(photo, camera: camera);
      if (reviewed != null) accepted.add(reviewed);
      if (!mounted) return;
    }
    if (accepted.isEmpty) return;
    final added = [for (final p in accepted) _Upload(_next++, p.bytes, p.dominantColor)];
    setState(() => _uploads.insertAll(0, added));
    _queue.addAll(added);
    _drain();
  }

  /// Le foto sotto soglia non vengono caricate senza una scelta esplicita dell'utente.
  /// Restituisce anche il colore segnaposto, calcolato dagli stessi pixel del controllo.
  Future<_Photo?> _reviewPhoto(Uint8List initial, {required bool camera}) async {
    var photo = initial;
    while (mounted) {
      PhotoQualityResult quality;
      try {
        quality = await analyzePhotoQuality(photo);
      } catch (_) {
        // Un formato non decodificabile viene lasciato all'API, che restituisce l'errore comprensibile.
        return (bytes: photo, dominantColor: null);
      }
      // L'analisi è asincrona: la schermata può essere stata chiusa nel frattempo.
      if (!mounted) return null;
      if (quality.isGood) return (bytes: photo, dominantColor: quality.dominantColor);
      final decision = await showDialog<_PhotoDecision>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Foto da migliorare'),
          content: Text('${quality.issues.join(', ')}: rifarla?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, _PhotoDecision.discard),
              child: const Text('Scarta foto'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, _PhotoDecision.retry),
              child: const Text('Rifai'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, _PhotoDecision.useAnyway),
              child: const Text('Usa comunque'),
            ),
          ],
        ),
      );
      switch (decision) {
        case _PhotoDecision.useAnyway:
          return (bytes: photo, dominantColor: quality.dominantColor);
        case _PhotoDecision.retry:
          try {
            final replacements = await widget.photos(camera: camera);
            if (replacements.isEmpty) return null;
            photo = replacements.first;
          } catch (_) {
            if (!mounted) return null;
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(camera ? 'Fotocamera non disponibile.' : 'Galleria non disponibile.')));
            return null;
          }
        case _PhotoDecision.discard:
        case null:
          return null;
      }
    }
    return null;
  }

  /// Una foto alla volta: il riconoscimento dell'AI richiede qualche secondo per capo.
  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    final api = Session.of(context).api;
    while (_queue.isNotEmpty) {
      final u = _queue.removeAt(0);
      if (mounted) setState(() => u.status = _Status.analyzing);
      try {
        final item = await api.uploadItem(u.bytes);
        u
          ..item = item.copyWith(dominantColor: u.dominantColor)
          ..status = _Status.done;
        _wardrobeCount = (_wardrobeCount ?? 0) + 1;
      } on ApiError catch (e) {
        u
          ..error = e.message
          ..status = _Status.error;
      } catch (_) {
        u
          ..error = 'Caricamento non riuscito'
          ..status = _Status.error;
      }
      if (mounted) setState(() {});
    }
    _running = false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Aggiungi capi', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
            'Fotografa un capo alla volta su uno sfondo semplice: l\'AI riconosce tipo, colori, materiale e stile.',
            style: TextStyle(color: muted),
          ),
          if ((_wardrobeCount ?? 0) < 10) ...[
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.surfaceContainerHighest,
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Consigli per una buona foto', style: TextStyle(fontWeight: FontWeight.w600)),
                  SizedBox(height: 4),
                  Text('Usa luce naturale, tieni il capo a fuoco e ben visibile, riempi buona parte dell\'inquadratura e scegli uno sfondo semplice.'),
                ]),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _BigButton(
                  icon: Icons.photo_camera,
                  label: 'Scatta foto',
                  filled: true,
                  onTap: () => _pick(camera: true),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _BigButton(
                  icon: Icons.add_photo_alternate_outlined,
                  label: 'Dalla galleria',
                  filled: false,
                  onTap: () => _pick(camera: false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          for (final u in _uploads) _UploadTile(u: u),
        ],
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({required this.icon, required this.label, required this.filled, required this.onTap});
  final IconData icon;
  final String label;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = filled ? scheme.onPrimary : scheme.onSurface;
    return Material(
      color: filled ? scheme.primary : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: filled ? BorderSide.none : BorderSide(color: scheme.outline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              Icon(icon, size: 32, color: fg),
              const SizedBox(height: 8),
              Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _UploadTile extends StatelessWidget {
  const _UploadTile({required this.u});
  final _Upload u;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final item = u.item;
    Widget body;
    switch (u.status) {
      case _Status.queued:
        body = Text('In coda…', style: TextStyle(color: muted));
      case _Status.analyzing:
        body = const Row(children: [
          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 8),
          Flexible(child: Text('L\'AI sta analizzando il capo…')),
        ]);
      case _Status.done:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.check_circle, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(item!.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
              ),
            ]),
            Text('${categoryLabel(item.category)} · ${item.colors.join(', ')}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: muted)),
            const SizedBox(height: 4),
            Wrap(spacing: 4, runSpacing: 4, children: [
              for (final t in item.tags.take(4))
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(t, style: const TextStyle(fontSize: 11)),
                ),
            ]),
          ],
        );
      case _Status.error:
        body = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.error_outline, size: 16, color: theme.colorScheme.error),
          const SizedBox(width: 6),
          Flexible(child: Text(u.error ?? '', style: TextStyle(color: theme.colorScheme.error))),
        ]);
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: item == null
            ? null
            : () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => ItemScreen(itemId: item.id))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: u.dominantColor == null
                      ? theme.colorScheme.surfaceContainerHighest
                      : Color(u.dominantColor!),
                  child: Image.memory(
                    u.bytes,
                    width: 80,
                    height: 80,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(
                      width: 80,
                      height: 80,
                      child: Icon(Icons.broken_image_outlined),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}
