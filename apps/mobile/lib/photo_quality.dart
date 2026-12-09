import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'photo_color.dart';

/// Soglie locali per il controllo delle foto, senza invio di dati a un servizio esterno.
/// Valori tarabili e coperti da test in `test/photo_quality_test.dart`.
class PhotoQualityConfig {
  const PhotoQualityConfig({
    this.minWidth = 640,
    this.minHeight = 640,
    this.minSharpness = 45,
    this.minBrightness = 45,
    this.maxBrightness = 220,
  });

  final int minWidth;
  final int minHeight;
  final double minSharpness;
  final double minBrightness;
  final double maxBrightness;
}

const defaultPhotoQualityConfig = PhotoQualityConfig();

class PhotoQualityResult {
  const PhotoQualityResult({
    required this.width,
    required this.height,
    required this.brightness,
    required this.sharpness,
    required this.issues,
    this.dominantColor,
  });

  final int width;
  final int height;
  /// Luminosità media in scala 0–255.
  final double brightness;
  /// Varianza del Laplaciano: valori bassi indicano pochi dettagli/nitidezza.
  final double sharpness;
  final List<String> issues;

  /// Colore segnaposto della foto (ARGB opaco), da mostrare mentre la foto carica; null se non
  /// calcolato. Vedi placeholderColorFromRgba in photo_color.dart.
  final int? dominantColor;

  bool get isGood => issues.isEmpty;
}

/// Decodifica e riduce l'immagine in memoria; il calcolo avviene sul dispositivo.
Future<PhotoQualityResult> analyzePhotoQuality(
  Uint8List bytes, {
  PhotoQualityConfig config = defaultPhotoQualityConfig,
}) async {
  final originalCodec = await ui.instantiateImageCodec(bytes);
  final originalFrame = await originalCodec.getNextFrame();
  final width = originalFrame.image.width;
  final height = originalFrame.image.height;
  originalFrame.image.dispose();
  originalCodec.dispose();

  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 128);
  final frame = await codec.getNextFrame();
  try {
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) {
      throw const FormatException('Impossibile leggere i pixel della foto');
    }
    final imageWidth = frame.image.width;
    final imageHeight = frame.image.height;
    final luminance = Float64List(imageWidth * imageHeight);
    for (var i = 0; i < luminance.length; i++) {
      final offset = i * 4;
      final r = data.getUint8(offset);
      final g = data.getUint8(offset + 1);
      final b = data.getUint8(offset + 2);
      luminance[i] = 0.299 * r + 0.587 * g + 0.114 * b;
    }
    return assessPhotoLuminance(
      width: width,
      height: height,
      luminance: luminance,
      gridWidth: imageWidth,
      gridHeight: imageHeight,
      config: config,
      dominantColor: placeholderColorFromRgba(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        width: imageWidth,
        height: imageHeight,
      ),
    );
  } finally {
    frame.image.dispose();
    codec.dispose();
  }
}

/// Valuta luminanza già calcolata: separata dal decoder per rendere verificabili le soglie.
/// [dominantColor] passa invariato nel risultato (il decoder lo calcola dagli stessi pixel).
PhotoQualityResult assessPhotoLuminance({
  required int width,
  required int height,
  required List<double> luminance,
  required int gridWidth,
  required int gridHeight,
  PhotoQualityConfig config = defaultPhotoQualityConfig,
  int? dominantColor,
}) {
  if (gridWidth < 3 || gridHeight < 3 || luminance.length != gridWidth * gridHeight) {
    throw ArgumentError('La griglia di luminanza deve contenere almeno 3×3 pixel');
  }
  var sum = 0.0;
  for (final value in luminance) {
    sum += value;
  }
  final brightness = sum / luminance.length;
  var laplacianSum = 0.0;
  var laplacianSquaredSum = 0.0;
  var samples = 0;
  for (var y = 1; y < gridHeight - 1; y++) {
    for (var x = 1; x < gridWidth - 1; x++) {
      final i = y * gridWidth + x;
      final laplacian = 4 * luminance[i] -
          luminance[i - 1] -
          luminance[i + 1] -
          luminance[i - gridWidth] -
          luminance[i + gridWidth];
      laplacianSum += laplacian;
      laplacianSquaredSum += laplacian * laplacian;
      samples++;
    }
  }
  final mean = laplacianSum / samples;
  final sharpness = math.max(0, laplacianSquaredSum / samples - mean * mean).toDouble();
  final issues = <String>[];
  if (width < config.minWidth || height < config.minHeight) {
    issues.add('Risoluzione bassa');
  }
  if (sharpness < config.minSharpness) issues.add('Foto mossa');
  if (brightness < config.minBrightness) {
    issues.add('Foto troppo scura');
  } else if (brightness > config.maxBrightness) {
    issues.add('Foto troppo chiara');
  }
  return PhotoQualityResult(
    width: width,
    height: height,
    brightness: brightness,
    sharpness: sharpness,
    issues: List.unmodifiable(issues),
    dominantColor: dominantColor,
  );
}
