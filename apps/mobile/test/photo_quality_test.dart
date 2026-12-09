import 'package:dressit/photo_quality.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const config = PhotoQualityConfig(
    minWidth: 640,
    minHeight: 640,
    minSharpness: 45,
    minBrightness: 45,
    maxBrightness: 220,
  );

  PhotoQualityResult analyzeGrid(List<double> pixels, {int width = 1200, int height = 1600}) =>
      assessPhotoLuminance(
        width: width,
        height: height,
        luminance: pixels,
        gridWidth: 5,
        gridHeight: 5,
        config: config,
      );

  test('una foto uniforme e sfocata scende sotto la soglia di nitidezza', () {
    final result = analyzeGrid(List<double>.filled(25, 150));
    expect(result.sharpness, 0);
    expect(result.issues, contains('Foto mossa'));
  });

  test('un bordo nitido supera la soglia di nitidezza', () {
    final pixels = List<double>.filled(25, 150);
    for (var y = 0; y < 5; y++) {
      for (var x = 2; x < 5; x++) {
        pixels[y * 5 + x] = 240;
      }
    }
    final result = analyzeGrid(pixels);
    expect(result.sharpness, greaterThan(config.minSharpness));
    expect(result.issues, isNot(contains('Foto mossa')));
  });

  test('segnala foto troppo scura, troppo chiara e con risoluzione insufficiente', () {
    final dark = analyzeGrid(List<double>.filled(25, 20));
    expect(dark.issues, contains('Foto troppo scura'));

    final bright = analyzeGrid(List<double>.filled(25, 245));
    expect(bright.issues, contains('Foto troppo chiara'));

    final small = analyzeGrid(List<double>.filled(25, 150), width: 320, height: 480);
    expect(small.issues, contains('Risoluzione bassa'));
  });

  test('le soglie si possono configurare senza cambiare l’algoritmo', () {
    const relaxed = PhotoQualityConfig(
      minWidth: 100,
      minHeight: 100,
      minSharpness: 0,
      minBrightness: 0,
      maxBrightness: 255,
    );
    final result = assessPhotoLuminance(
      width: 320,
      height: 480,
      luminance: List<double>.filled(25, 150),
      gridWidth: 5,
      gridHeight: 5,
      config: relaxed,
    );
    expect(result.isGood, isTrue);
  });

  test('il colore segnaposto passa invariato nel risultato', () {
    final withColor = assessPhotoLuminance(
      width: 1200,
      height: 1600,
      luminance: List<double>.filled(25, 150),
      gridWidth: 5,
      gridHeight: 5,
      config: config,
      dominantColor: 0xFF336699,
    );
    expect(withColor.dominantColor, 0xFF336699);
    expect(analyzeGrid(List<double>.filled(25, 150)).dominantColor, isNull);
  });
}
