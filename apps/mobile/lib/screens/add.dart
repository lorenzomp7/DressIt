import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import 'item.dart';

enum _Status { queued, analyzing, done, error }

class _Upload {
  _Upload(this.key, this.bytes);
  final int key;
  final Uint8List bytes;
  _Status status = _Status.queued;
  Item? item;
  String? error;
}

/// Scegli le foto da caricare: la fotocamera o la galleria. Nei test si sostituisce.
typedef PhotoSource = Future<List<Uint8List>> Function({required bool camera});

/// Foto ridotte a 1600 px e JPEG 85 % come nella versione web: caricamenti veloci anche con i dati mobili.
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
  int _next = 0;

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
    final added = [for (final b in photos) _Upload(_next++, b)];
    setState(() => _uploads.insertAll(0, added));
    _queue.addAll(added);
    _drain();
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
          ..item = item
          ..status = _Status.done;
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
                child: Image.memory(u.bytes, width: 80, height: 80, fit: BoxFit.cover),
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
