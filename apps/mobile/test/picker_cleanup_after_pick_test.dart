// Dopo ogni selezione (anche fallita) pickPhotos cancella dalla cache gli originali con GPS lasciati
// dal selettore: la pulizia non dipende dal riavvio dell'app. Piattaforme finte, nessun dato reale.
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'dart:typed_data';

import 'package:dressit/photo_metadata.dart';
import 'package:dressit/screens/add.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePicker extends ImagePickerPlatform with MockPlatformInterfaceMixin {
  _FakePicker(this.files, {this.error});
  final List<XFile> files;
  final Object? error;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    if (error != null) throw error!;
    return files.isEmpty ? null : files.first;
  }

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async {
    if (error != null) throw error!;
    return files;
  }
}

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.temporary);
  final String temporary;

  @override
  Future<String?> getTemporaryPath() async => temporary;
}

void main() {
  late Directory cache;
  late ImagePickerPlatform previousPicker;
  late PathProviderPlatform previousPaths;

  setUp(() {
    cache = Directory.systemTemp.createTempSync('dressit_cache_');
    previousPicker = ImagePickerPlatform.instance;
    previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePaths(cache.path);
  });

  tearDown(() {
    ImagePickerPlatform.instance = previousPicker;
    PathProviderPlatform.instance = previousPaths;
    cache.deleteSync(recursive: true);
  });

  const uuid = '123e4567-e89b-12d3-a456-426614174000';

  /// Imita la galleria: `<uuid>/<nome>.jpg` più la copia `scaled_<nome>.jpg`, e un file estraneo.
  XFile gallery(Uint8List bytes) {
    final folder = Directory('${cache.path}/$uuid')..createSync();
    final original = File('${folder.path}/foto.jpg')..writeAsBytesSync(bytes);
    File('${cache.path}/scaled_foto.jpg').writeAsBytesSync(bytes);
    File('${cache.path}/altro.txt').writeAsStringSync('resta');
    return XFile(original.path);
  }

  List<String> names() => cache.listSync().map((e) => e.path.split('/').last).toList()..sort();

  test('selezione riuscita: la foto torna pulita e in cache resta solo ciò che non è del selettore', () async {
    final jpeg = Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 8)));
    ImagePickerPlatform.instance = _FakePicker([gallery(jpeg)]);
    final photos = await pickPhotos(camera: false);
    expect(photos, hasLength(1));
    expect(hasPhotoMetadata(photos.single), isFalse);
    expect(names(), ['altro.txt']);
  });

  test('foto non leggibile: errore PhotoFormatException ma la cache del selettore è comunque pulita', () async {
    ImagePickerPlatform.instance = _FakePicker([gallery(Uint8List.fromList([1, 2, 3]))]);
    await expectLater(pickPhotos(camera: false), throwsA(isA<PhotoFormatException>()));
    expect(names(), ['altro.txt']);
  });

  test('il selettore lancia dopo aver lasciato file: l\'errore arriva e la cache viene pulita', () async {
    gallery(Uint8List.fromList([1, 2, 3]));
    ImagePickerPlatform.instance = _FakePicker(const [], error: StateError('permesso negato'));
    await expectLater(pickPhotos(camera: true), throwsA(isA<StateError>()));
    expect(names(), ['altro.txt']);
  });

  test('selezione annullata (nessuna foto): lista vuota e cache pulita', () async {
    gallery(Uint8List.fromList([1, 2, 3]));
    ImagePickerPlatform.instance = _FakePicker(const []);
    expect(await pickPhotos(camera: false), isEmpty);
    expect(names(), ['altro.txt']);
  });
}
