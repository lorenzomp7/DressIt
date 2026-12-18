// Il lato Dart del plugin locale `packages/dressit_ai` (Kotlin, solo Android): etichette ML Kit delle foto e
// Gemini Nano. Qui non c'è logica di vestiti, solo il canale; ogni errore diventa «nessun risultato», così
// l'app funziona come prima (a mano e con le regole) anche senza il plugin o senza il servizio.
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Un'etichetta riconosciuta da ML Kit sulla foto, con la sua confidenza (0-1).
class ImageLabel {
  const ImageLabel(this.text, this.confidence);
  final String text;
  final double confidence;
}

/// Chi riconosce le immagini (ML Kit sul telefono; nei test una finta).
abstract interface class ImageLabelSource {
  /// Le etichette della foto [jpeg]. Lista vuota se non si riesce.
  Future<List<ImageLabel>> labels(Uint8List jpeg);
}

/// Chi scrive testi (Gemini Nano sul telefono; nei test una finta).
abstract interface class NanoTextSource {
  /// 0 non disponibile, 1 scaricabile, 2 in scaricamento, 3 disponibile; -1 se non si sa.
  Future<int> status();

  /// Il testo scritto per [prompt]; null se non si riesce. Da chiamare solo con stato 3.
  Future<String?> generate(String prompt);
}

/// Lo stato di Gemini Nano in cui si può usare (AVAILABLE).
const nanoAvailable = 3;

class MlKitChannel implements ImageLabelSource, NanoTextSource {
  MlKitChannel([MethodChannel? channel]) : _channel = channel ?? const MethodChannel('it.lorenzomp7.dressit/ai');
  final MethodChannel _channel;

  @override
  Future<List<ImageLabel>> labels(Uint8List jpeg) async {
    try {
      final raw = await _channel.invokeMethod<Object?>('labelImage', {'bytes': jpeg});
      if (raw is! List) return const [];
      final labels = <ImageLabel>[];
      for (final entry in raw) {
        if (entry is! Map) continue;
        final text = entry['label'];
        final confidence = entry['confidence'];
        if (text is! String || text.isEmpty || confidence is! num || !confidence.isFinite) continue;
        labels.add(ImageLabel(text, confidence.toDouble()));
      }
      return labels;
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<int> status() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('nanoStatus');
      return raw is int && raw >= 0 && raw <= 3 ? raw : -1;
    } on PlatformException {
      return -1;
    } on MissingPluginException {
      return -1;
    }
  }

  @override
  Future<String?> generate(String prompt) async {
    try {
      final raw = await _channel.invokeMethod<Object?>('nanoGenerate', {'prompt': prompt});
      return raw is String ? raw : null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
