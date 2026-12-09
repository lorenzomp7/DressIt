import 'package:dressit/photo_color.dart';
import 'package:flutter_test/flutter_test.dart';

/// Un colore RGBA.
typedef Rgba = (int r, int g, int b, int a);

/// Pixel RGBA di un'immagine [width]×[height], riga per riga: [colorAt] dà il colore di ogni pixel.
List<int> image(int width, int height, Rgba Function(int x, int y) colorAt) => [
      for (var y = 0; y < height; y++)
        for (var x = 0; x < width; x++) ...[colorAt(x, y).$1, colorAt(x, y).$2, colorAt(x, y).$3, colorAt(x, y).$4],
    ];

/// Immagine 4×4 (sotto i 5 pixel per lato: contano tutti) di un solo colore.
List<int> uniform(int r, int g, int b, {int alpha = 255}) => image(4, 4, (_, _) => (r, g, b, alpha));

/// Il colore segnaposto di un'immagine 4×4.
int? color4(List<int> rgba) => placeholderColorFromRgba(rgba, width: 4, height: 4);

/// Immagine [size]×[size] con un riquadro centrale (da [from] a [to] escluso, sui due assi) di colore
/// [inside] e il resto di colore [outside].
List<int> framed(int size, int from, int to, Rgba inside, Rgba outside) => image(
      size,
      size,
      (x, y) => x >= from && x < to && y >= from && y < to ? inside : outside,
    );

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
    final color = color4(uniform(255, 0, 0))!;
    expect(color, 0xFFFF0000);
    expect(lightnessOf(color), inInclusiveRange(minSaturatedLightness, maxSaturatedLightness));
  });

  test('un rosso molto scuro schiarisce fino al limite senza cambiare tinta', () {
    final color = color4(uniform(90, 0, 0))!;
    expect(color, 0xFF990000);
    expect(hueOf(color), 0);
    expect(lightnessOf(color), closeTo(minSaturatedLightness, 0.01));
  });

  test('un azzurro molto chiaro si scurisce fino al limite senza cambiare tinta', () {
    final color = color4(uniform(200, 230, 255))!;
    expect(color, 0xFF66B9FF);
    expect(hueOf(color), closeTo(hueOf(0xFFC8E6FF), 1));
    expect(lightnessOf(color), closeTo(maxSaturatedLightness, 0.01));
  });

  test('bianco, grigio e nero diventano grigi, mai una tinta', () {
    final white = color4(uniform(255, 255, 255))!;
    final grey = color4(uniform(128, 128, 128))!;
    final black = color4(uniform(0, 0, 0))!;
    for (final color in [white, grey, black]) {
      expect(color, isGrey());
      expect(color >> 24, 0xFF);
    }
    expect(white, 0xFFD9D9D9);
    expect(grey, 0xFF808080);
    expect(black, 0xFF333333);
    expect(lightnessOf(white), closeTo(maxNeutralLightness, 0.01));
    expect(lightnessOf(black), closeTo(minNeutralLightness, 0.01));
  });

  test('i quasi neutri restano grigi anche quando la saturazione HSL è alta', () {
    // rgb(8, 0, 0): saturazione HSL 1 ma quasi nero. rgb(250, 248, 245): bianco caldo.
    expect(color4(uniform(8, 0, 0)), isGrey());
    expect(color4(uniform(250, 248, 245)), isGrey());
    expect(color4(uniform(120, 125, 130)), isGrey());
  });

  test('in un mix vince il colore più frequente, non la media', () {
    // Tre quarti blu e un quarto bianco: la media sarebbe un azzurro slavato.
    final mix = image(4, 4, (x, y) => y == 0 ? (255, 255, 255, 255) : (20, 60, 200, 255));
    final color = color4(mix)!;
    expect(color, placeholderColorFromRgb(20, 60, 200));
    expect(color, 0xFF143CC8);
  });

  test('conta solo il centro: il capo su sfondo chiaro dà il colore del capo', () {
    // 10×10: il centro (60 % = pixel da 2 a 7) è rosso, la cornice bianca ha più pixel (64 contro 36).
    final garment = framed(10, 2, 8, (220, 20, 30, 255), (250, 250, 250, 255));
    final color = placeholderColorFromRgba(garment, width: 10, height: 10)!;
    expect(color, 0xFFDC141E);
    expect(color, placeholderColorFromRgb(220, 20, 30));
  });

  test('la cornice fuori dal centro non conta, anche se è più estesa', () {
    // 10×10: centro blu (36 pixel), cornice rossa (64 pixel).
    final framedBlue = framed(10, 2, 8, (20, 60, 200, 255), (220, 20, 30, 255));
    expect(placeholderColorFromRgba(framedBlue, width: 10, height: 10), 0xFF143CC8);
    // Nelle immagini piccole (lato sotto i 5 pixel) contano tutti: 4×4 con centro 2×2 blu, cornice rossa.
    final small = framed(4, 1, 3, (20, 60, 200, 255), (220, 20, 30, 255));
    expect(color4(small), 0xFFDC141E);
  });

  test('con il centro tutto trasparente contano tutti i pixel', () {
    final hole = framed(10, 2, 8, (0, 0, 0, 0), (30, 160, 60, 255));
    expect(placeholderColorFromRgba(hole, width: 10, height: 10), 0xFF1EA03C);
  });

  test('a parità il risultato non dipende dall\'ordine dei pixel', () {
    final a = image(4, 4, (x, y) => y < 2 ? (220, 20, 30, 255) : (20, 60, 200, 255));
    final b = image(4, 4, (x, y) => y < 2 ? (20, 60, 200, 255) : (220, 20, 30, 255));
    expect(color4(a), color4(b));
    expect(color4(a), 0xFF143CC8);
  });

  test('i pixel trasparenti non contano; senza pixel opachi o con dati incompleti non c\'è colore', () {
    final withTransparent = image(4, 4, (x, y) => y == 0 && x < 2 ? (255, 0, 0, 255) : (0, 0, 0, 0));
    expect(color4(withTransparent), 0xFFFF0000);
    expect(color4(uniform(255, 0, 0, alpha: 10)), isNull);
    expect(placeholderColorFromRgba(const [], width: 0, height: 0), isNull);
    expect(placeholderColorFromRgba(const [255, 0, 0], width: 1, height: 1), isNull);
    expect(placeholderColorFromRgba(uniform(255, 0, 0), width: 5, height: 4), isNull);
  });

  test('HSL e RGB vanno e tornano', () {
    for (final argb in [0xFFFF0000, 0xFF00FF00, 0xFF0000FF, 0xFF336699, 0xFFCC8844, 0xFF808080]) {
      final hsl = rgbToHsl(red(argb).toDouble(), green(argb).toDouble(), blue(argb).toDouble());
      expect(hslToArgb(hsl.hue, hsl.saturation, hsl.lightness), argb);
    }
  });
}
