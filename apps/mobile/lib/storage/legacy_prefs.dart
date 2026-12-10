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

/// Cancella il vecchio `shared_prefs/FlutterSharedPreferences.xml` lasciato dalla 1.x (sessione e preferenze
/// dell'account, ormai inutili). Tocca SOLO quel file esatto, e solo se è un file vero: niente link, cartelle
/// o altri file di `shared_prefs`; anche `shared_prefs` deve essere una cartella vera (se è un link o un file
/// non si fa nulla). Se non c'è non fa nulla, quindi si può richiamare a ogni avvio.
/// Non lancia mai. [dataDirectory] di norma è la cartella dati privata dell'app; i test passano una cartella temporanea.
Future<void> cleanLegacyPrefsFile({Future<String> Function()? dataDirectory}) async {
  try {
    final data = await (dataDirectory ?? _defaultDataDirectory)();
    final prefsDir = p.join(data, 'shared_prefs');
    if (await FileSystemEntity.type(prefsDir, followLinks: false) != FileSystemEntityType.directory) return;
    final path = p.join(prefsDir, 'FlutterSharedPreferences.xml');
    if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.file) return;
    await File(path).delete();
  } catch (_) {
    // Cartella assente, file bloccato o plugin non disponibile: niente da pulire.
  }
}
