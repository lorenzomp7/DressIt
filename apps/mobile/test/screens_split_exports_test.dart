// Dopo la divisione di add.dart e stylist.dart i nomi pubblici restano raggiungibili dallo stesso import.
// Se un export sparisce questo file non compila.
import 'dart:typed_data';

import 'package:dressit/screens/add.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('add.dart esporta i tipi e le funzioni pubbliche di prima', () {
    PhotoSource? source;
    PhotoQualityCheck? quality;
    PhotoSaver? saver;
    final Future<List<Uint8List>> Function({required bool camera}) picker = pickPhotos;
    final void Function() enable = enableAndroidPhotoPicker;
    final Function clean = cleanPickedFiles;
    expect([source, quality, saver], everyElement(isNull));
    expect(picker, isNotNull);
    expect(enable, isNotNull);
    expect(clean, isNotNull);
    expect(const AddFlowProgress(step: 0), isA<AddFlowProgress>());
    expect(AddScreen, isNotNull);
  });

  test('stylist.dart esporta CityPicker, StylistScreen e il suo State', () {
    expect(CityPicker, isNotNull);
    expect(StylistScreen, isNotNull);
    expect(StylistScreenState, isNotNull);
  });
}
