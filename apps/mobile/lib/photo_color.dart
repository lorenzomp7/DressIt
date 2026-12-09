// Colore segnaposto di una foto, calcolato sul telefono dai pixel della miniatura.
// Modulo puro (niente dart:ui): si prova con pixel costruiti a mano in test/photo_color_test.dart.

/// Sotto questa saturazione HSL (0–1) il colore è quasi neutro e diventa un grigio.
const neutralSaturation = 0.15;

/// Sotto questa differenza tra il canale più alto e il più basso (0–1) il colore è quasi neutro
/// anche se la saturazione HSL è alta: succede vicino al nero e al bianco (per esempio rgb(8, 0, 0)).
const neutralChroma = 0.08;

/// Limiti di luminosità HSL dei colori saturi: niente quasi-nero né quasi-bianco.
const minSaturatedLightness = 0.30;
const maxSaturatedLightness = 0.70;

/// Limiti di luminosità dei grigi: il bianco diventa grigio chiaro, il nero grigio scuro.
const minNeutralLightness = 0.20;
const maxNeutralLightness = 0.85;

/// Bit tenuti per canale per raggruppare i pixel simili: 3 bit = 8 livelli, 512 gruppi.
const _bucketBits = 3;

/// Margine escluso su ogni lato, in frazione del lato: resta il 60 % centrale in larghezza e altezza.
const _centerMargin = 0.2;

/// Sotto questo lato (in pixel) l'immagine è troppo piccola per ritagliare il centro: contano tutti i pixel.
const _minSideForCenter = 5;

/// Il colore segnaposto (ARGB opaco, come `Color.toARGB32()`) dell'immagine [width]×[height] con
/// pixel [rgba], 4 byte per pixel riga per riga nell'ordine R, G, B, A come `ui.ImageByteFormat.rawRgba`.
///
/// Contano solo i pixel della zona centrale (il 60 % interno in larghezza e altezza): con lo sfondo
/// semplice consigliato il capo sta al centro e il segnaposto prende il suo colore, non quello dello
/// sfondo. Con un lato sotto i 5 pixel, o se al centro non ci sono pixel opachi, contano tutti.
///
/// Raggruppa i pixel per colore simile, prende il gruppo più numeroso e ne fa la media; poi in HSL:
/// - quasi neutro (saturazione o croma bassa): un grigio della stessa luminosità, tra
///   [minNeutralLightness] e [maxNeutralLightness], mai una tinta inventata;
/// - saturo: stessa tinta e saturazione, luminosità tra [minSaturatedLightness] e [maxSaturatedLightness].
///
/// I pixel quasi trasparenti (alfa sotto 128) non contano. Restituisce null se non ci sono pixel
/// opachi o se [rgba] non ha esattamente `width * height * 4` valori.
int? placeholderColorFromRgba(List<int> rgba, {required int width, required int height}) {
  if (width <= 0 || height <= 0 || rgba.length != width * height * 4) return null;
  final small = width < _minSideForCenter || height < _minSideForCenter;
  final marginX = small ? 0 : (width * _centerMargin).floor();
  final marginY = small ? 0 : (height * _centerMargin).floor();
  final center = _dominantColor(rgba, width, marginX, width - marginX, marginY, height - marginY);
  if (center != null || small) return center;
  return _dominantColor(rgba, width, 0, width, 0, height);
}

/// Il colore segnaposto dei pixel nel rettangolo [x0, x1) × [y0, y1); null senza pixel opachi.
int? _dominantColor(List<int> rgba, int width, int x0, int x1, int y0, int y1) {
  const shift = 8 - _bucketBits;
  final counts = <int, int>{};
  final sums = <int, List<int>>{};
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final i = (y * width + x) * 4;
      if (rgba[i + 3] < 128) continue;
      final r = rgba[i] & 0xFF;
      final g = rgba[i + 1] & 0xFF;
      final b = rgba[i + 2] & 0xFF;
      final key = ((r >> shift) << (2 * _bucketBits)) | ((g >> shift) << _bucketBits) | (b >> shift);
      counts[key] = (counts[key] ?? 0) + 1;
      final sum = sums.putIfAbsent(key, () => [0, 0, 0]);
      sum[0] += r;
      sum[1] += g;
      sum[2] += b;
    }
  }
  if (counts.isEmpty) return null;

  // Il gruppo più numeroso; a parità quello con la chiave più bassa, così il risultato non dipende
  // dall'ordine dei pixel.
  var bestKey = -1;
  var bestCount = 0;
  for (final entry in counts.entries) {
    if (entry.value > bestCount || (entry.value == bestCount && entry.key < bestKey)) {
      bestKey = entry.key;
      bestCount = entry.value;
    }
  }
  final sum = sums[bestKey]!;
  return placeholderColorFromRgb(sum[0] / bestCount, sum[1] / bestCount, sum[2] / bestCount);
}

/// Il colore segnaposto (ARGB opaco) di un solo colore RGB con canali 0–255: le regole di
/// [placeholderColorFromRgba] senza il raggruppamento dei pixel.
int placeholderColorFromRgb(double red, double green, double blue) {
  final hsl = rgbToHsl(red, green, blue);
  final chroma = (_max3(red, green, blue) - _min3(red, green, blue)) / 255;
  if (hsl.saturation < neutralSaturation || chroma < neutralChroma) {
    final lightness = _clamp(hsl.lightness, minNeutralLightness, maxNeutralLightness);
    return hslToArgb(0, 0, lightness);
  }
  final lightness = _clamp(hsl.lightness, minSaturatedLightness, maxSaturatedLightness);
  return hslToArgb(hsl.hue, hsl.saturation, lightness);
}

/// RGB (0–255) in HSL: tinta in gradi 0–360, saturazione e luminosità 0–1.
({double hue, double saturation, double lightness}) rgbToHsl(double red, double green, double blue) {
  final r = red / 255;
  final g = green / 255;
  final b = blue / 255;
  final max = _max3(r, g, b);
  final min = _min3(r, g, b);
  final lightness = (max + min) / 2;
  final delta = max - min;
  if (delta == 0) return (hue: 0.0, saturation: 0.0, lightness: lightness);
  final saturation = delta / (1 - (2 * lightness - 1).abs());
  double hue;
  if (max == r) {
    hue = 60 * (((g - b) / delta) % 6);
  } else if (max == g) {
    hue = 60 * ((b - r) / delta + 2);
  } else {
    hue = 60 * ((r - g) / delta + 4);
  }
  if (hue < 0) hue += 360;
  return (hue: hue, saturation: _clamp(saturation, 0, 1), lightness: lightness);
}

/// HSL (tinta in gradi, saturazione e luminosità 0–1) in ARGB opaco.
int hslToArgb(double hue, double saturation, double lightness) {
  final c = (1 - (2 * lightness - 1).abs()) * saturation;
  final h = (hue % 360) / 60;
  final x = c * (1 - (h % 2 - 1).abs());
  final m = lightness - c / 2;
  final (r, g, b) = switch (h) {
    < 1 => (c, x, 0.0),
    < 2 => (x, c, 0.0),
    < 3 => (0.0, c, x),
    < 4 => (0.0, x, c),
    < 5 => (x, 0.0, c),
    _ => (c, 0.0, x),
  };
  int channel(double v) {
    final value = ((v + m) * 255).round();
    return value < 0 ? 0 : (value > 255 ? 255 : value);
  }

  return 0xFF000000 | (channel(r) << 16) | (channel(g) << 8) | channel(b);
}

double _clamp(double value, double min, double max) => value < min ? min : (value > max ? max : value);

double _max3(double a, double b, double c) => a > b ? (a > c ? a : c) : (b > c ? b : c);

double _min3(double a, double b, double c) => a < b ? (a < c ? a : c) : (b < c ? b : c);
