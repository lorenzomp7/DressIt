import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import '../../photo_metadata.dart';
import '../../photo_quality.dart';
import '../../storage/photo_files.dart' as photo_files;

/// Scegli le foto da caricare: la fotocamera o la galleria. Nei test si sostituisce.
typedef PhotoSource = Future<List<Uint8List>> Function({required bool camera});

/// Controllo della qualità di una foto sul telefono. Nei test si sostituisce.
typedef PhotoQualityCheck = Future<PhotoQualityResult> Function(Uint8List bytes);

/// Scrive la foto già ripulita nella cartella delle foto e restituisce il percorso. Nei test si sostituisce.
typedef PhotoSaver = Future<String> Function(Uint8List jpeg, {required String id});

/// Il messaggio per una foto che non si riesce a leggere.
const unreadablePhotoText = 'Foto non leggibile: scegline un\'altra.';

/// Su Android usa il selettore di foto di sistema (photo picker), che non chiede permessi di accesso ai file.
/// Si imposta una volta sola, e solo se il plugin attivo è quello Android.
void enableAndroidPhotoPicker() {
  final platform = ImagePickerPlatform.instance;
  if (platform is ImagePickerAndroid && !platform.useAndroidPhotoPicker) {
    platform.useAndroidPhotoPicker = true;
  }
}

/// Foto ripulite sul telefono ([cleanPhoto]): rotazione applicata, niente EXIF né posizione, lato lungo
/// al massimo 1600 px, JPEG 85 %. Il plugin non ridimensiona (imageQuality 95); il file temporaneo di
/// image_picker si cancella dopo la lettura. Una foto non leggibile lancia [PhotoFormatException].
Future<List<Uint8List>> pickPhotos({required bool camera}) async {
  enableAndroidPhotoPicker();
  final picker = ImagePicker();
  try {
    final List<XFile> files;
    if (camera) {
      final f = await picker.pickImage(source: ImageSource.camera, imageQuality: 95);
      files = f == null ? const [] : [f];
    } else {
      files = await picker.pickMultiImage(imageQuality: 95);
    }
    return await cleanPickedFiles(files);
  } finally {
    // Il plugin lascia in cache anche gli originali con EXIF e GPS: si cancellano sempre, errori compresi.
    await photo_files.cleanPickerCache();
  }
}

/// Ripulisce le foto scelte e cancella SEMPRE tutti i file temporanei della selezione (contengono il GPS),
/// anche se una foto non è leggibile e [PhotoFormatException] interrompe il ciclo.
Future<List<Uint8List>> cleanPickedFiles(List<XFile> files) async {
  final photos = <Uint8List>[];
  try {
    for (final f in files) {
      photos.add(await cleanPhotoInBackground(await f.readAsBytes()));
    }
  } finally {
    for (final f in files) {
      try {
        await File(f.path).delete();
      } catch (_) {
        // Il file temporaneo può essere già stato rimosso: nessun problema.
      }
    }
  }
  return photos;
}
