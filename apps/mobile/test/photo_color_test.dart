import 'package:dressit/photo_color.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pixel RGBA opachi: [count] volte lo stesso colore.
List<int> pixels(int r, int g, int b, {int count = 16, int alpha = 255}) =>
    [for (var i = 0; i < count; i++) ...[r, g, b, alpha]];

int red(int argb) => (argb >> 16) & 0xFF;
int green(int argb) => (argb >> 8) & 0xFF;
int blue(int argb) => argb & 0xFF;

/// Luminosità HSL (0–1) di un colore ARGB.
double lightnessOf(int argb) =>
    rgbToHsl(red(argb).toDouble(), green(argb).toDouble(), blue(argb).toDouble()).lightness;

/// Tinta HSL (gradi) di un colore ARGB.
double hueOf(int argb) => rgbToHsl(red(argb).toDouble(), green(argb).toDouble(), blue(argb).toDouble()).hue;

/// Un grigio: i tre canali uguali, nessuna tinta.
Matcher isGrey() => predicate<int>((argb) => red(argb) == green(argb) && green(argb) == blue(argb), 'un grigio');

void main() {
  test('un rosso saturo resta rosso, opaco e con luminosità nei limiti', () {
    final color = placeholderColorFromRgba(pixels(255, 0, 0))!;
    expect(color, 0xFFFF0000);
    expect(lightnessOf(color), inInclusiveRange(minSaturatedLightness, maxSaturatedLightness));
  });

  test('un rosso molto scuro schiarisce fino al limite senza cambiare tinta', () {
    final color = placeholderColorFromRgba(pixels(90, 0, 0))!;
    expect(color >> 24, 0xFF);
    expect(hueOf(color), 0);
    expect(lightnessOf(color), closeTo(minSaturatedLightness, 0.01));
  });

  test('un azzurro molto chiaro si scurisce fino al limite senza cambiare tinta', () {
    final color = placeholderColorFromRgba(pixels(200, 230, 255))!;
    expect(hueOf(color), closeTo(hueOf(0xFFC8E6FF), 1));
    expect(lightnessOf(color), closeTo(maxSaturatedLightness, 0.01));
  });

  test('bianco, grigio e nero diventano grigi, mai una tinta', () {
    final white = placeholderColorFromRgba(pixels(255, 255, 255))!;
    final grey = placeholderColorFromRgba(pixels(128, 128, 128))!;
    final black = placeholderColorFromRgba(pixels(0, 0, 0))!;
    for (final color in [white, grey, black]) {
      expect(color, isGrey());
      expect(color >> 24, 0xFF);
    }
    expect(lightnessOf(white), closeTo(maxNeutralLightness, 0.01));
    expect(grey, 0xFF808080);
    expect(lightnessOf(black), closeTo(minNeutralLightness, 0.01));
    expect(red(white), greaterThan(red(grey)));
    expect(red(grey), greaterThan(red(black)));
  });

  test('i quasi neutri restano grigi anche quando la saturazione HSL è alta', () {
    // rgb(8, 0, 0): saturazione HSL 1 ma quasi nero. rgb(250, 248, 245): bianco caldo.
    expect(placeholderColorFromRgba(pixels(8, 0, 0)), isGrey());
    expect(placeholderColorFromRgba(pixels(250, 248, 245)), isGrey());
    expect(placeholderColorFromRgba(pixels(120, 125, 130)), isGrey());
  });

  test('in un mix vince il colore più frequente, non la media', () {
    // Tre quarti blu e un quarto bianco: la media sarebbe un azzurro slavato.
    final mix = [...pixels(20, 60, 200, count: 12), ...pixels(255, 255, 255, count: 4)];
    final color = placeholderColorFromRgba(mix)!;
    expect(color, placeholderColorFromRgb(20, 60, 200));
    expect(hueOf(color), closeTo(hueOf(0xFF143CC8), 1));

    // Sfondo bianco più esteso del capo rosso: il segnaposto è il grigio chiaro dello sfondo.
    final background = [...pixels(250, 250, 250, count: 10), ...pixels(220, 20, 30, count: 6)];
    expect(placeholderColorFromRgba(background), isGrey());
  });

  test('a parità il risultato non dipende dall\'ordine dei pixel', () {
    final a = [...pixels(220, 20, 30, count: 8), ...pixels(20, 60, 200, count: 8)];
    final b = [...pixels(20, 60, 200, count: 8), ...pixels(220, 20, 30, count: 8)];
    expect(placeholderColorFromRgba(a), placeholderColorFromRgba(b));
  });

  test('i pixel trasparenti non contano; senza pixel opachi o con dati incompleti non c\'è colore', () {
    final withTransparent = [...pixels(0, 0, 0, count: 30, alpha: 0), ...pixels(255, 0, 0, count: 2)];
    expect(placeholderColorFromRgba(withTransparent), 0xFFFF0000);
    expect(placeholderColorFromRgba(pixels(255, 0, 0, alpha: 10)), isNull);
    expect(placeholderColorFromRgba(const []), isNull);
    expect(placeholderColorFromRgba(const [255, 0, 0]), isNull);
  });

  test('HSL e RGB vanno e tornano', () {
    for (final argb in [0xFFFF0000, 0xFF00FF00, 0xFF0000FF, 0xFF336699, 0xFFCC8844, 0xFF808080]) {
      final hsl = rgbToHsl(red(argb).toDouble(), green(argb).toDouble(), blue(argb).toDouble());
      expect(hslToArgb(hsl.hue, hsl.saturation, hsl.lightness), argb);
    }
  });
}
