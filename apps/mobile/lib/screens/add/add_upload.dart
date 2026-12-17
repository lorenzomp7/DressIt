import 'dart:typed_data';

import '../../ids.dart';
import '../../models.dart';

/// I tre passi di «Aggiungi capi»: scegli le foto, compila i dati, fatto.
enum AddStep { photo, review, done }

enum UploadStatus { queued, analyzing, done }

List<String> splitList(String v) => v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

/// Il capo vuoto da compilare, solo in memoria: finisce nel database quando l'utente preme «Salva».
Item blankItem({int? dominantColor}) => Item(
      id: newId(),
      imageUrl: '',
      name: '',
      category: 'top',
      subcategory: '',
      colors: const [],
      pattern: '',
      material: '',
      seasons: const [],
      formality: 'casual',
      warmth: 3,
      tags: const [],
      description: '',
      lastWornAt: null,
      createdAt: DateTime.now().toUtc().toIso8601String(),
      dominantColor: dominantColor,
    );

class AddUpload {
  AddUpload(this.key, this.bytes, this.dominantColor);
  final int key;
  final Uint8List bytes;

  /// Il colore segnaposto della foto: passa al capo.
  final int? dominantColor;
  UploadStatus status = UploadStatus.queued;
  Item? item;

  /// Il capo è stato salvato nell'armadio.
  bool confirmed = false;

  /// Foto scartata dall'utente: non si scrive nulla.
  bool discarded = false;

  /// Il capo non c'è più nell'armadio (eliminato dalla sua scheda): la riga resta, ma non si apre.
  bool removed = false;
}
