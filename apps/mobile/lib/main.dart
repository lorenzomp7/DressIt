import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'storage/legacy_prefs.dart';
import 'storage/local_database.dart';
import 'storage/local_wardrobe_repository.dart';
import 'storage/photo_files.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Cancella dalla cache gli originali con GPS lasciati dal selettore: non si aspetta, l'app parte subito.
  unawaited(cleanPickerCache());
  // Toglie i .jpg.tmp (più vecchi di 10 minuti) lasciati da un salvataggio foto interrotto.
  unawaited(cleanPhotoTempFiles());
  // Toglie il file delle preferenze della 1.x (sessione dell'account), se c'è ancora.
  unawaited(cleanLegacyPrefsFile());
  final database = LocalDatabase();
  final wardrobe = LocalWardrobeRepository(database);
  // Svuota il cestino delle foto dei capi eliminati (quelle che non si potevano più annullare).
  unawaited(wardrobe.emptyPhotoTrash());
  // Toglie il meteo dei giorni che non hanno più nessun capo indossato.
  unawaited(wardrobe.purgeOrphanWearWeather());
  final services = AppServices.onThisPhone(wardrobe);
  // Legge «Animazioni e vibrazione»: finché non arriva vale acceso.
  unawaited(services.start());
  runApp(DressItApp(wardrobe: wardrobe, services: services, databaseReady: database.instance));
}
