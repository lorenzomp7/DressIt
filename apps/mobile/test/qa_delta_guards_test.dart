import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guardie sul delta del giro 2: il passo «Dimensione dell'APK» resta informativo e le due
/// decodifiche/lavori del plugin Kotlin prendono anche gli errori di memoria (Throwable).
void main() {
  test('il passo «Dimensione dell\'APK nel riepilogo» è informativo: continue-on-error', () {
    final yml = File('../../.github/workflows/mobile.yml').readAsStringSync();
    final i = yml.indexOf("- name: Dimensione dell'APK nel riepilogo");
    expect(i, greaterThanOrEqualTo(0));
    final next = yml.indexOf('\n      - name:', i + 1);
    final step = yml.substring(i, next < 0 ? yml.length : next);
    expect(step, contains('continue-on-error: true'));
    // Solo quel passo: i controlli veri non devono poter fallire in silenzio.
    final others = yml.replaceFirst(step, '');
    expect(others, isNot(contains('continue-on-error')));
  });

  test('Kotlin: la richiesta al riconoscitore e la decodifica su thread di lavoro prendono Throwable', () {
    final kt = File('packages/dressit_ai/android/src/main/kotlin/it/lorenzomp7/dressit/ai/DressItAiPlugin.kt')
        .readAsStringSync();
    expect('catch (error: Throwable)'.allMatches(kt).length, greaterThanOrEqualTo(2));
  });
}
