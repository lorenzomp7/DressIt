import 'package:flutter/material.dart';

import '../../item_description.dart';
import '../../models.dart';
import '../../widgets/item_card.dart';

/// Un capo della proposta: foto, nome e categoria.
class StylistOutfitRow extends StatelessWidget {
  const StylistOutfitRow({super.key, required this.item});
  final Item item;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        SizedBox(
          width: 72,
          height: 72,
          child: ItemImage(url: item.imageUrl, label: itemPhotoDescription(item), dominantColor: item.dominantColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
            Text(categoryLabel(item.category), style: TextStyle(fontSize: 12, color: muted)),
          ]),
        ),
      ]),
    );
  }
}
