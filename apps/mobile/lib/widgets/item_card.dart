import 'package:flutter/material.dart';

import '../models.dart';

/// Foto del capo con nome e colori, come ItemCard della versione web.
class ItemCard extends StatelessWidget {
  const ItemCard({super.key, required this.item, required this.onTap});
  final Item item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: ItemImage(url: item.imageUrl, label: item.name)),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w500)),
                  Text(item.colors.take(2).join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Immagine di un capo dall'API, con un segnaposto mentre arriva o se non si carica.
class ItemImage extends StatelessWidget {
  const ItemImage({super.key, required this.url, this.label, this.fit = BoxFit.cover});
  final String url;
  final String? label;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surfaceContainerHighest;
    final placeholder = Container(color: bg, child: const Center(child: Icon(Icons.checkroom_outlined)));
    if (url.isEmpty) return placeholder;
    return Semantics(
      label: label,
      image: true,
      child: Container(
        color: bg,
        child: Image.network(
          url,
          fit: fit,
          errorBuilder: (_, _, _) => placeholder,
          loadingBuilder: (context, child, progress) => progress == null ? child : placeholder,
        ),
      ),
    );
  }
}
