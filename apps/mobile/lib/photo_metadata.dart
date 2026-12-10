import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// La foto non si può decodificare (formato sconosciuto o file danneggiato).
class PhotoFormatException implements Exception {
  const PhotoFormatException([this.message = 'Foto non leggibile']);
  final String message;

  @override
  String toString() => 'PhotoFormatException: $message';
}

/// Prepara una foto per l'armadio: applica la rotazione EXIF ai pixel, toglie tutti i metadati (posizione
/// GPS, data, modello del telefono...), riduce il lato lungo a [maxSide] e ricodifica in JPEG.
/// Se la foto non si decodifica lancia [PhotoFormatException]: i byte originali non vengono mai restituiti,
/// perché potrebbero contenere metadati.
Uint8List cleanPhoto(Uint8List bytes, {int maxSide = 1600, int quality = 85}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null) throw const PhotoFormatException();

  var image = img.bakeOrientation(decoded);
  final longSide = image.width >= image.height ? image.width : image.height;
  if (longSide > maxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxSide, interpolation: img.Interpolation.average)
        : img.copyResize(image, height: maxSide, interpolation: img.Interpolation.average);
  }
  // Niente EXIF né profilo colore incorporato: l'encoder scrive solo i pixel.
  image.exif = img.ExifData();
  image.iccProfile = null;
  final jpeg = Uint8List.fromList(img.encodeJpg(image, quality: quality));
  if (hasPhotoMetadata(jpeg)) throw const PhotoFormatException('Metadati nella foto ripulita');
  return jpeg;
}

/// [cleanPhoto] su un isolate: la decodifica di una foto da 12 megapixel non deve bloccare la schermata.
Future<Uint8List> cleanPhotoInBackground(Uint8List bytes) => compute(cleanPhoto, bytes);

/// true se il JPEG contiene segmenti di metadati: APP1-APP15 (EXIF, XMP, ICC, ...) o commenti (COM).
/// APP0 (JFIF) non contiene dati personali. Si ferma all'inizio dei dati dell'immagine (SOS).
/// Byte che non sono un JPEG valido: true, per prudenza.
bool hasPhotoMetadata(Uint8List jpeg) {
  if (jpeg.length < 4 || jpeg[0] != 0xFF || jpeg[1] != 0xD8) return true;
  var i = 2;
  while (i + 1 < jpeg.length) {
    if (jpeg[i] != 0xFF) return true; // struttura non valida
    var marker = jpeg[i + 1];
    // Byte di riempimento 0xFF prima del marker.
    while (marker == 0xFF && i + 2 < jpeg.length) {
      i++;
      marker = jpeg[i + 1];
    }
    i += 2;
    if (marker == 0xD9) return false; // EOI
    // Marker senza lunghezza: TEM, RSTn, SOI.
    if (marker == 0x01 || marker == 0xD8 || (marker >= 0xD0 && marker <= 0xD7)) continue;
    if (marker >= 0xE1 && marker <= 0xEF) return true;
    if (marker == 0xFE) return true;
    if (marker == 0xDA) return false; // SOS: da qui solo dati dell'immagine
    if (i + 1 >= jpeg.length) return true;
    final length = (jpeg[i] << 8) | jpeg[i + 1];
    if (length < 2) return true;
    i += length;
  }
  return false;
}
