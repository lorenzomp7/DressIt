// Controlli statici del passo 7: permessi dichiarati da tool/prepara_android.sh e coerenza con la pagina
// privacy. Il manifest vero non c'è nella repo (android/ si genera): qui si legge lo script.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final script = File('tool/prepara_android.sh').readAsStringSync();
  final privacy = File('../../site/privacy/index.html').readAsStringSync();

  test('lo script scrive solo INTERNET e ACCESS_COARSE_LOCATION, e toglie ACCESS_FINE_LOCATION', () {
    final declared = RegExp(r'<uses-permission android:name="android\.permission\.([A-Z_]+)"([^>]*)/>')
        .allMatches(script)
        .map((m) => '${m.group(1)}${m.group(2)}')
        .toSet();
    expect(declared, {
      'INTERNET',
      'ACCESS_COARSE_LOCATION',
      'ACCESS_FINE_LOCATION tools:node="remove"',
    });
    expect(script, isNot(contains('ACCESS_BACKGROUND_LOCATION')));
    expect(script, isNot(contains('READ_MEDIA')));
    expect(script, isNot(contains('READ_EXTERNAL_STORAGE')));
  });

  test('lo script controlla di aver scritto xmlns:tools, COARSE e la rimozione di FINE', () {
    expect(script, contains("grep -q 'xmlns:tools=\"http://schemas.android.com/tools\"'"));
    expect(script, contains('ACCESS_COARSE_LOCATION"/>\' android/app/src/main/AndroidManifest.xml'));
    expect(script, contains('ACCESS_FINE_LOCATION" tools:node="remove"/>\' android/app/src/main/AndroidManifest.xml'));
  });

  test('il pubspec dichiara geolocator ma non shared_preferences né servizi di terzi', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('geolocator:'));
    expect(pubspec, isNot(contains('shared_preferences')));
    expect(pubspec, isNot(contains('google_mobile_ads')));
    expect(pubspec, isNot(contains('firebase')));
    // L'app non apre link esterni né legge la versione da un plugin: gli indirizzi si copiano soltanto.
    expect(pubspec, isNot(contains('url_launcher:')));
    expect(pubspec, isNot(contains('package_info_plus:')));
  });

  test('il codice non usa shared_preferences né UPSERT', () {
    for (final entity in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!entity.path.endsWith('.dart')) continue;
      final text = entity.readAsStringSync();
      // Senza i commenti: quello di local_database.dart spiega proprio perché l'UPSERT non si usa.
      final code = text.split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
      expect(text, isNot(contains('shared_preferences')), reason: entity.path);
      expect(code.toUpperCase(), isNot(contains('ON CONFLICT')), reason: entity.path);
      expect(text, isNot(contains('ConflictAlgorithm.replace')), reason: entity.path);
    }
  });

  test('la posizione si legge solo in location.dart, con precisione bassa', () {
    final users = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && f.readAsStringSync().contains('package:geolocator')) f.path,
    ];
    expect(users, ['lib/weather/location.dart']);
    final location = File('lib/weather/location.dart').readAsStringSync();
    expect(location, contains('LocationAccuracy.low'));
    expect(location, isNot(contains('LocationAccuracy.high')));
    expect(location, isNot(contains('LocationAccuracy.best')));
    expect(location, isNot(contains('getPositionStream')));
  });

  test('la pagina privacy dice, in italiano e in inglese, posizione approssimativa e città scelta', () {
    expect(privacy, contains('posizione approssimativa'));
    expect(privacy, contains('approximate location'));
    expect(privacy, contains('«Scegli una città»'));
    expect(privacy, contains('Choose a city'));
    expect(privacy, contains('due decimali'));
    expect(privacy, contains('two decimals'));
    expect(privacy, contains('mai all\'avvio'));
    expect(privacy, contains('never at app start'));
    expect(privacy, isNot(contains('posizione precisa')));
  });

  test('la pagina privacy elenca, in italiano e in inglese, sensibilità e meteo a mano tra le impostazioni', () {
    expect(privacy, contains('la sensibilità al freddo o al caldo e i meteo impostati a mano che salvi'));
    expect(privacy, contains('your sensitivity to cold or heat and the manual weather settings you save'));
  });

  test('la pagina privacy elenca, in italiano e in inglese, i giorni indossati tra i dati sul telefono', () {
    expect(privacy, contains('i giorni in cui segni di aver indossato un capo'));
    expect(privacy, contains('the days on which you mark a garment as worn'));
  });

  test('finché pubspec.yaml e tool/prepara_android.sh non hanno ML Kit, Google Sign-In e Drive, backup e AI sono «in arrivo» nell\'informativa', () {
    final sources = [
      File('pubspec.yaml').readAsStringSync(),
      if (File('tool/prepara_android.sh').existsSync()) File('tool/prepara_android.sh').readAsStringSync(),
    ].map((s) => s.toLowerCase());
    final markers = ['google_mlkit', 'mlkit', 'google_sign_in', 'googleapis', 'play-services-auth', 'genai'];
    final shipped = sources.any((s) => markers.any(s.contains));
    if (shipped) {
      fail('Una di queste librerie è arrivata: togli «(in arrivo)» / «(coming)» dall\'informativa e da questo test.');
    }
    String heading(String id) {
      final m = RegExp('<h[23] id="$id">([^<]*)</h[23]>').firstMatch(privacy);
      expect(m, isNotNull, reason: 'titolo $id mancante');
      return m!.group(1)!;
    }

    for (final id in ['it-backup', 'it-ai']) {
      expect(heading(id), contains('(in arrivo)'), reason: id);
    }
    // Il titolo di Drive è «(facoltativo, in arrivo)».
    expect(heading('it-drive'), contains('in arrivo)'));
    // Gli h3 inglesi del backup (con Drive) e dell'AI.
    for (final id in ['en-backup', 'en-ai']) {
      expect(heading(id), contains('(coming)'), reason: id);
    }
    // Internet oggi solo per il meteo.
    expect(privacy, contains('oggi solo per il meteo'));
    expect(privacy, contains('today only for the weather'));
  });
}
