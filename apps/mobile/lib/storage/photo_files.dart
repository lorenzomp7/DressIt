import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../photo_metadata.dart';
import 'local_wardrobe_repository.dart';

final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', caseSensitive: false);
final _pluginDirectory = RegExp('${_uuid.pattern}\$', caseSensitive: false);
final _pluginJpeg = RegExp('${_uuid.pattern}.*\\.jpg\$', caseSensitive: false);

/// Cancella dalla cache temporanea i file che image_picker_android lascia con EXIF e GPS: gli originali
/// (la galleria li copia in `<uuid>/<nome>`, la fotocamera scatta in `<uuid>.jpg`) e le copie `scaled_<nome>`.
/// Tocca SOLO quella forma (cartelle con nome UUID e il loro contenuto, file `<uuid>*.jpg`, file `scaled_*`):
/// tutto il resto della cache resta. Non lancia mai: la pulizia non deve bloccare l'app.
/// [directory] di norma è la cartella temporanea dell'app; i test passano una cartella propria.
Future<void> cleanPickerCache({Directory? directory}) async {
  try {
    final dir = directory ?? await getTemporaryDirectory();
    if (!await dir.exists()) return;
    await for (final entity in dir.list(followLinks: false)) {
      final name = p.basename(entity.path);
      try {
        if (entity is Directory && _pluginDirectory.hasMatch(name)) {
          await entity.delete(recursive: true);
        } else if (entity is File && (name.startsWith('scaled_') || _pluginJpeg.hasMatch(name))) {
          await entity.delete();
        }
      } catch (_) {
        // Un file già sparito o bloccato non ferma la pulizia degli altri.
      }
    }
  } catch (_) {
    // Cartella non leggibile o plugin non disponibile: niente da pulire.
  }
}

/// Cancella i `<id>.jpg.tmp` rimasti nella cartella delle foto dopo una scrittura interrotta ([savePhoto]).
/// Tocca SOLO i file il cui nome finisce esattamente con `.jpg.tmp`: niente cartelle, link o altri file,
/// niente sottocartelle. Cancella solo i file modificati più di [minAge] fa (10 minuti): uno più recente
/// può essere una scrittura ancora in corso. Non lancia mai. [photosDirectory] di norma è
/// [LocalWardrobeRepository.defaultPhotosDirectory]; i test passano una cartella temporanea e, se serve,
/// [now] per fissare l'ora.
Future<void> cleanPhotoTempFiles({
  Future<String> Function()? photosDirectory,
  DateTime Function()? now,
  Duration minAge = const Duration(minutes: 10),
}) async {
  try {
    final path = await (photosDirectory ?? LocalWardrobeRepository.defaultPhotosDirectory)();
    final dir = Directory(path);
    if (!await dir.exists()) return;
    final limit = (now ?? DateTime.now)().subtract(minAge);
    await for (final entity in dir.list(recursive: false, followLinks: false)) {
      try {
        if (entity is File && p.basename(entity.path).endsWith('.jpg.tmp')) {
          if ((await entity.lastModified()).isAfter(limit)) continue;
          await entity.delete();
        }
      } catch (_) {
        // Un file già sparito o bloccato non ferma la pulizia degli altri.
      }
    }
  } catch (_) {
    // Cartella non leggibile o plugin non disponibile: niente da pulire.
  }
}

int _tempCounter = 0;

/// Suffisso unico per il file temporaneo di una scrittura: contatore, microsecondi e un numero casuale.
String _uniqueSuffix() {
  _tempCounter++;
  final random = Random.secure().nextInt(1 << 32).toRadixString(16);
  return '${_tempCounter.toRadixString(16)}${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}$random';
}

/// Scrive la foto già ripulita ([cleanPhoto]) in `<cartella>/<id>.jpg` e restituisce il percorso assoluto.
/// Rifiuta byte con metadati (EXIF, XMP, commenti...) e id che uscirebbero dalla cartella delle foto.
/// Il nome temporaneo aggiunge circa 22 caratteri, quindi l'id massimo è circa 224 caratteri (gli id reali
/// sono 32 cifre esadecimali).
/// [photosDirectory] di norma è [LocalWardrobeRepository.defaultPhotosDirectory]; i test passano una cartella temporanea.
Future<String> savePhoto(
  Uint8List jpeg, {
  required String id,
  Future<String> Function()? photosDirectory,
}) async {
  if (id.isEmpty || id.contains('/') || id.contains(r'\') || id.contains('..') ||
      id.contains(':') || id.contains('\u0000')) {
    throw ArgumentError.value(id, 'id', 'Identificativo non valido per un file');
  }
  if (hasPhotoMetadata(jpeg)) {
    throw ArgumentError('La foto contiene metadati: va ripulita con cleanPhoto prima di salvarla.');
  }
  final directory = await (photosDirectory ?? LocalWardrobeRepository.defaultPhotosDirectory)();
  await Directory(directory).create(recursive: true);
  final path = p.absolute(p.join(directory, '$id.jpg'));
  // Si scrive in un file temporaneo e poi lo si rinomina: una scrittura interrotta non lascia mai
  // un <id>.jpg troncato, e il .tmp si rimuove anche in caso di errore. Il nome temporaneo è unico per
  // ogni scrittura (due salvataggi con lo stesso id non condividono il file) e finisce sempre in .jpg.tmp,
  // così cleanPhotoTempFiles lo trova se la scrittura viene interrotta.
  final temporary = File(p.absolute(p.join(directory, '$id.${_uniqueSuffix()}.jpg.tmp')));
  try {
    await temporary.writeAsBytes(jpeg, flush: true);
    await temporary.rename(path);
  } catch (_) {
    try {
      if (await temporary.exists()) await temporary.delete();
    } catch (_) {
      // Niente altro da fare: l'errore originale è quello che conta.
    }
    rethrow;
  }
  return path;
}
