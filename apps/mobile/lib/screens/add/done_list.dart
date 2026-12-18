import 'package:flutter/material.dart';

import '../../item_description.dart';
import '../../models.dart';
import 'add_upload.dart';

/// I capi tenuti in questo giro; un tocco apre la scheda del capo, «Abbinalo ora» apre lo stylist con quel capo.
class AddDoneList extends StatelessWidget {
  const AddDoneList({required this.uploads, required this.onOpen, required this.onMatch});
  final List<AddUpload> uploads;
  final void Function(AddUpload) onOpen;
  final void Function(AddUpload) onMatch;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final u in uploads) AddUploadTile(u: u, onOpen: onOpen, onMatch: onMatch)],
      );
}

class AddUploadTile extends StatelessWidget {
  const AddUploadTile({required this.u, required this.onOpen, required this.onMatch});
  final AddUpload u;
  final void Function(AddUpload) onOpen;
  final void Function(AddUpload) onMatch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final item = u.item;
    // Il colore segnaposto del capo (rimesso dopo ogni salvataggio); prima del caricamento quello della foto.
    final argb = item != null ? item.dominantColor : u.dominantColor;
    Widget body;
    switch (u.status) {
      case UploadStatus.queued:
        body = Text('In coda…', style: TextStyle(color: muted));
      case UploadStatus.analyzing:
        body = const Row(children: [
          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 8),
          Flexible(child: Text('Sto preparando la foto…')),
        ]);
      case UploadStatus.done:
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
            if (u.removed)
              Text('Eliminato dall\'armadio',
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: muted))
            else
              Text('${categoryLabel(item.category)} · ${item.colors.join(', ')}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: muted)),
            const SizedBox(height: 4),
            Wrap(spacing: 4, runSpacing: 4, children: [
              for (final t in u.removed ? const <String>[] : item.tags.take(4))
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(t, style: const TextStyle(fontSize: 11)),
                ),
            ]),
            if (!u.removed)
              Semantics(
                button: true,
                label: 'Abbinalo ora: ${item.name}',
                excludeSemantics: true,
                onTap: () => onMatch(u),
                child: TextButton.icon(
                  onPressed: () => onMatch(u),
                  icon: const Icon(Icons.checkroom_outlined),
                  label: const Text('Abbinalo ora'),
                ),
              ),
          ],
        );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: item == null || u.removed ? null : () => onOpen(u),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: argb == null ? theme.colorScheme.surfaceContainerHighest : Color(argb),
                  child: Image.memory(
                    u.bytes,
                    width: 80,
                    height: 80,
                    fit: BoxFit.cover,
                    semanticLabel: item == null ? 'Foto del capo' : 'Foto: ${itemPhotoDescription(item)}',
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
