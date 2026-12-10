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
            Expanded(child: ItemImage(url: item.imageUrl, label: item.name, dominantColor: item.dominantColor)),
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

/// Immagine di un capo dall'API. Finché la foto non ha il primo fotogramma lo sfondo ha il colore
/// segnaposto del capo ([dominantColor], ARGB) o, senza, il colore neutro del tema; se la foto non si
/// carica resta lo sfondo con un'icona: mai un'area vuota e invisibile.
class ItemImage extends StatelessWidget {
  const ItemImage({super.key, required this.url, this.label, this.fit = BoxFit.cover, this.dominantColor});
  final String url;
  final String? label;
  final BoxFit fit;
  final int? dominantColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final argb = dominantColor;
    final background = argb == null ? scheme.surfaceContainerHighest : Color(argb);
    final iconColor = argb == null
        ? scheme.onSurfaceVariant
        : ThemeData.estimateBrightnessForColor(background) == Brightness.dark
            ? Colors.white70
            : Colors.black54;
    Widget icon(IconData data) => Center(child: Icon(data, color: iconColor));
    if (url.isEmpty) return ColoredBox(color: background, child: icon(Icons.checkroom_outlined));
    return Semantics(
      label: label,
      image: true,
      child: ColoredBox(
        color: background,
        child: Image.network(
          url,
          fit: fit,
          // Fino al primo fotogramma si vede solo lo sfondo; senza colore segnaposto anche l'icona.
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            return argb == null ? icon(Icons.checkroom_outlined) : const Center();
          },
          errorBuilder: (_, _, _) => icon(Icons.broken_image_outlined),
        ),
      ),
    );
  }
}
