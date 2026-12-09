import sharp from "sharp";

export interface NormalizedImage {
  buffer: Buffer;
  mediaType: "image/jpeg";
}

/**
 * Auto-rotates (EXIF), strips metadata (GPS from phone cameras) and downsizes to a
 * size that is plenty for both display and Gemini vision while keeping tokens low.
 */
export async function normalizeImage(input: Buffer): Promise<NormalizedImage> {
  const buffer = await sharp(input, { failOn: "error" })
    .rotate()
    .resize({ width: 1024, height: 1024, fit: "inside", withoutEnlargement: true })
    .jpeg({ quality: 82, mozjpeg: true })
    .toBuffer();
  return { buffer, mediaType: "image/jpeg" };
}

/** Calculate a vivid CSS hex placeholder from sharp's dominant pixel color. */
export async function dominantSaturatedColor(input: Buffer): Promise<string> {
  const { dominant } = await sharp(input, { failOn: "error" }).resize(64, 64, { fit: "inside" }).stats();
  let r = dominant.r / 255;
  let g = dominant.g / 255;
  let b = dominant.b / 255;
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const delta = max - min;
  let h = 0;
  let s = max === 0 ? 0 : delta / max;
  let l = (max + min) / 2;

  if (delta !== 0) {
    if (max === r) h = ((g - b) / delta) % 6;
    else if (max === g) h = (b - r) / delta + 2;
    else h = (r - g) / delta + 4;
    h /= 6;
    if (h < 0) h += 1;
  }
  // Avoid washed-out/near-black placeholders while retaining the dominant hue.
  s = Math.max(0.42, Math.min(0.82, s));
  l = Math.max(0.30, Math.min(0.68, l));
  const c = (1 - Math.abs(2 * l - 1)) * s;
  const x = c * (1 - Math.abs(((h * 6) % 2) - 1));
  const m = l - c / 2;
  let rgb: [number, number, number];
  if (h < 1 / 6) rgb = [c, x, 0];
  else if (h < 2 / 6) rgb = [x, c, 0];
  else if (h < 3 / 6) rgb = [0, c, x];
  else if (h < 4 / 6) rgb = [0, x, c];
  else if (h < 5 / 6) rgb = [x, 0, c];
  else rgb = [c, 0, x];
  return `#${rgb.map((v) => Math.round((v + m) * 255).toString(16).padStart(2, "0")).join("")}`;
}
