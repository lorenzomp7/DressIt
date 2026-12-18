import 'package:flutter/material.dart';

import 'add_upload.dart';
import 'done_list.dart';

/// Il passo «Foto»: cosa fare e, finché l'armadio ha meno di 10 capi, i consigli per una buona foto. Figli separati
/// di una lista: restano una funzione, non un unico widget.
List<Widget> addPhotoBody(ThemeData theme, {required int? wardrobeCount}) {
  final muted = theme.colorScheme.onSurfaceVariant;
  return [
    Text(
      'Fotografa un capo alla volta su uno sfondo semplice. '
      'Poi compili i dati del capo prima di finire.',
      style: TextStyle(color: muted),
    ),
    if ((wardrobeCount ?? 0) < 10) ...[
      const SizedBox(height: 12),
      Card(
        margin: EdgeInsets.zero,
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
    const SizedBox(height: 16),
    Container(
      height: 200,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Center(child: Icon(Icons.checkroom_outlined, size: 56, color: muted)),
    ),
  ];
}

/// Il passo «Fatto»: quanti capi sono entrati nell'armadio e l'elenco, un tocco apre la scheda del capo e
/// «Abbinalo ora» apre lo stylist con quel capo.
List<Widget> addDoneBody(
  ThemeData theme,
  List<AddUpload> done,
  void Function(AddUpload) onOpen,
  void Function(AddUpload) onMatch,
) {
  final n = done.length;
  return [
    const SizedBox(height: 8),
    Icon(Icons.check_circle, size: 56, color: theme.colorScheme.primary),
    const SizedBox(height: 8),
    Text(
      'Fatto!',
      textAlign: TextAlign.center,
      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
    ),
    const SizedBox(height: 4),
    Text(
      n == 1 ? '1 capo aggiunto all\'armadio' : '$n capi aggiunti all\'armadio',
      textAlign: TextAlign.center,
      style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
    ),
    const SizedBox(height: 16),
    AddDoneList(uploads: done, onOpen: onOpen, onMatch: onMatch),
  ];
}
