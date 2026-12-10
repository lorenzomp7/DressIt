import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'storage/local_database.dart';
import 'storage/local_wardrobe_repository.dart';
import 'storage/photo_files.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Cancella dalla cache gli originali con GPS lasciati dal selettore: non si aspetta, l'app parte subito.
  unawaited(cleanPickerCache());
  runApp(DressItApp(wardrobe: LocalWardrobeRepository(LocalDatabase())));
}
