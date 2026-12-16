import 'dart:io';

import 'package:flutter/material.dart';

import '../item_description.dart';
import '../models.dart';

/// Foto del capo con nome e colori, come ItemCard della versione web.
class ItemCard extends StatelessWidget {
  const ItemCard({super.key, required this.item, required this.onTap, this.usageNote});
  final Item item;
  final VoidCallback onTap;

  /// Una riga sull'utilizzo («Mai indossato», «Non indossato da 60 giorni»); null = nessuna.
  final String? usageNote;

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
            Expanded(child: ItemImage(url: item.imageUrl, label: itemPhotoDescription(item), dominantColor: item.dominantColor)),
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
                  if (item.status != itemStatusDisponibile)
                    // Il testo è già letto da TalkBack insieme al resto della card.
                    Text(itemStatusLabels[item.status] ?? item.status,
                        key: const ValueKey('stato-capo'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600, color: theme.colorScheme.primary)),
                  if (usageNote != null)
                    // Anche questo testo è letto da TalkBack insieme al resto della card.
                    Text(usageNote!,
                        key: const ValueKey('utilizzo-griglia'),
                        maxLines: 2,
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

/// Immagine di un capo: un file sul telefono ([url] è un percorso assoluto, un URI `file:` o un nome
/// di file già risolto) oppure, per gli indirizzi http/https, dalla rete. Finché la foto non ha il primo
/// fotogramma lo sfondo ha il colore segnaposto del capo ([dominantColor], ARGB) o, senza, il colore
/// neutro del tema; se la foto non si carica resta lo sfondo con un'icona: mai un'area vuota e invisibile.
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
    if (url.isEmpty) {
      return Semantics(
        label: label,
        image: true,
        child: ColoredBox(color: background, child: icon(Icons.checkroom_outlined)),
      );
    }
    // Fino al primo fotogramma si vede solo lo sfondo; senza colore segnaposto anche l'icona.
    Widget frames(BuildContext context, Widget child, int? frame, bool wasSynchronouslyLoaded) {
      if (wasSynchronouslyLoaded || frame != null) return child;
      return argb == null ? icon(Icons.checkroom_outlined) : const Center();
    }

    Widget failed(BuildContext context, Object error, StackTrace? stackTrace) => icon(Icons.broken_image_outlined);
    final path = _localPath(url);
    return Semantics(
      label: label,
      image: true,
      child: ColoredBox(
        color: background,
        child: path == null
            ? Image.network(url, fit: fit, frameBuilder: frames, errorBuilder: failed)
            : Image.file(File(path), fit: fit, frameBuilder: frames, errorBuilder: failed),
      ),
    );
  }

  /// Il percorso del file per le foto sul telefono; null per gli indirizzi http/https.
  static String? _localPath(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null && (uri.isScheme('http') || uri.isScheme('https'))) return null;
    if (uri != null && uri.isScheme('file')) {
      try {
        return uri.toFilePath();
      } catch (_) {
        // URI file: senza un percorso valido: la foto non si carica e resta l'icona.
        return url;
      }
    }
    return url;
  }
}
