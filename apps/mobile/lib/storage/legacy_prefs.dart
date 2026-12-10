import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Cartella dati privata dell'app su Android, `<data>`. Le preferenze della 1.x stanno in
/// `<data>/shared_prefs`, mentre la cartella documenti di path_provider è `<data>/app_flutter`:
/// il genitore dei documenti è quindi la cartella dati.
Future<String> _defaultDataDirectory() async {
  final documents = await getApplicationDocumentsDirectory();
  return p.dirname(documents.path);
}

/// Nomi esatti dei file della 1.x da cancellare in `shared_prefs`: le preferenze e la loro copia `.bak`
/// che Android lascia durante la scrittura.
const _legacyPrefsFiles = ['FlutterSharedPreferences.xml', 'FlutterSharedPreferences.xml.bak'];

/// Cancella il vecchio `shared_prefs/FlutterSharedPreferences.xml` lasciato dalla 1.x (sessione e preferenze
/// dell'account, ormai inutili) e la sua copia `FlutterSharedPreferences.xml.bak`. Tocca SOLO quei due nomi
/// esatti, e solo se sono file veri: niente link, cartelle o altri file di `shared_prefs`; anche `shared_prefs`
/// deve essere una cartella vera (se è un link o un file non si fa nulla). Un errore su un file non impedisce
/// di cancellare l'altro. Se non ci sono non fa nulla, quindi si può richiamare a ogni avvio.
/// Non lancia mai. [dataDirectory] di norma è la cartella dati privata dell'app; i test passano una cartella temporanea.
Future<void> cleanLegacyPrefsFile({Future<String> Function()? dataDirectory}) async {
  try {
    final data = await (dataDirectory ?? _defaultDataDirectory)();
    final prefsDir = p.join(data, 'shared_prefs');
    if (await FileSystemEntity.type(prefsDir, followLinks: false) != FileSystemEntityType.directory) return;
    for (final name in _legacyPrefsFiles) {
      try {
        final path = p.join(prefsDir, name);
        if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.file) continue;
        await File(path).delete();
      } catch (_) {
        // File bloccato o già sparito: si prosegue con l'altro.
      }
    }
  } catch (_) {
    // Cartella assente o plugin non disponibile: niente da pulire.
  }
}
