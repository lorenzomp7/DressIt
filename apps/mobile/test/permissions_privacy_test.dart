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

  test('la vibrazione non richiede permessi e la privacy cita animazioni e vibrazione, in italiano e in inglese', () {
    expect(script, isNot(contains('VIBRATE')));
    expect(privacy, contains('se animazioni e vibrazione sono attive'));
    expect(privacy, contains('whether animations and vibration are on'));
  });

  test('la pagina privacy dice che nei giorni indossati si salva il meteo, ma mai la posizione', () {
    expect(privacy, isNot(contains('né i dati meteo')));
    expect(privacy, contains('i giorni in cui segni di aver indossato un capo, con il meteo di quel giorno se l\'app lo aveva già letto'));
    expect(privacy, contains('(temperature percepita, minima e massima e se pioveva)'));
    expect(privacy, contains('L\'app non salva la tua posizione.</li>'));
    expect(privacy, isNot(contains('L\'app non salva la tua posizione; nei giorni')));
    // Sezione Meteo: le vecchie frasi contraddicevano la lista dei dati sul telefono.
    expect(privacy, isNot(contains('né le previsioni: sul telefono resta soltanto la tua scelta')));
    expect(privacy, isNot(contains('or the forecasts: only your choice stays on the phone')));
    expect(privacy, contains('Non salva la tua posizione né le previsioni; nei giorni in cui segni cosa hai indossato conserva solo percepita, minima, massima e pioggia di quel giorno (vedi Dati sul telefono)'));
    expect(privacy, contains('does not store your location or the forecasts; on the days you mark what you wore it keeps only that day\'s felt, minimum and maximum temperature and rain (see Data stored on your phone)'));
    expect(privacy, contains('with that day\'s weather (felt, minimum and maximum temperature and whether it rained)'));
  });

  test('la pagina privacy elenca, in italiano e in inglese, i giorni indossati tra i dati sul telefono', () {
    expect(privacy, contains('i giorni in cui segni di aver indossato un capo'));
    expect(privacy, contains('the days on which you mark a garment as worn'));
  });

  test('la pagina privacy elenca, in italiano e in inglese, le ultime 20 proposte dello stylist con il meteo, mai il luogo', () {
    expect(privacy, contains('le ultime 20 proposte dello stylist, con il meteo usato (solo temperature e pioggia, mai il luogo)'));
    expect(privacy, contains('the last 20 proposals of the stylist, with the weather used (only temperatures and rain, never the place)'));
  });

  test('la pagina privacy elenca, in italiano e in inglese, la lista dei desideri senza luogo né meteo', () {
    expect(privacy, contains('la lista dei desideri: i tipi di capo che lo stylist ti ha detto mancare, quante volte e la prima e l\'ultima volta (mai il luogo né il meteo)'));
    expect(privacy, contains('your wish list (the kinds of garment the stylist said you are missing, how many times and the first and last time, never the place or the weather)'));
  });

  test('la pagina privacy dice, in italiano e in inglese, che un elemento della lista dei desideri si toglie', () {
    expect(privacy, contains('togliere un elemento dalla lista dei desideri con «Togli» o «Comprato»'));
    expect(privacy, contains('remove an item from your wish list with «Togli» or «Comprato»'));
  });

  test('la pagina privacy elenca, in italiano e in inglese, capsule e viaggi senza posizione né previsioni', () {
    expect(privacy, contains('le capsule (gruppi di capi con un nome e, se vuoi, un periodo) e i viaggi della valigia'));
    expect(privacy, contains('non salvano la tua posizione né le previsioni'));
    expect(privacy, contains('la capsula scelta per lo stylist'));
    expect(privacy, contains('your capsules (groups of garments with a name and, if you want, a period) and your packing trips'));
    expect(privacy, contains('which do not store your location or the forecasts'));
    expect(privacy, contains('the capsule chosen for the stylist'));
  });

  test('la pagina privacy dice, in italiano e in inglese, che la valigia chiede il meteo per una città dell\'elenco, non con la posizione', () {
    expect(privacy, contains('Nella «Valigia» il meteo si chiede per la città che scegli dall\'elenco dell\'app (mai con la posizione del telefono)'));
    expect(privacy, contains('In "Valigia" (packing) the weather is requested for the city you pick from the list built into the app (never with the phone location)'));
  });

  test('la pagina privacy dice, in italiano e in inglese, quando la valigia chiede il meteo e che «Senza meteo» vale anche lì', () {
    expect(privacy, contains('una richiesta quando prepari il viaggio e ogni volta che lo apri, per i giorni ancora da venire'));
    expect(privacy, contains('Se hai scelto «Senza meteo» la Valigia non chiede nessun meteo'));
    expect(privacy, contains('one request when you prepare the trip and every time you open it, for the days still to come'));
    expect(privacy, contains('If you chose "No weather" the Valigia requests no weather at all'));
    expect(privacy, isNot(contains('una sola richiesta')));
    expect(privacy, isNot(contains('a single request')));
  });

  test('la pagina privacy dice, in italiano e in inglese, che capsule e viaggi si cancellano', () {
    expect(privacy, contains('Puoi cancellare i singoli capi, i look, le capsule e i viaggi nell\'app'));
    expect(privacy, contains('You can delete individual clothes, looks, capsules and trips in the app'));
  });

  test('la valigia legge la scelta «Senza meteo» prima di chiedere il meteo', () {
    final trip = File('lib/screens/trip.dart').readAsStringSync();
    expect(trip, contains('WeatherSource.nessuna'));
  });

  test('capsule e valigia non aggiungono permessi né servizi: la città viene solo dall\'elenco interno', () {
    final trip = File('lib/screens/trip.dart').readAsStringSync();
    expect(trip, isNot(contains('locate(')));
    expect(trip, isNot(contains('geolocator')));
    expect(script, isNot(contains('POST_NOTIFICATIONS')));
    expect(script, isNot(contains('WRITE_EXTERNAL_STORAGE')));
  });

  test('finché pubspec.yaml e tool/prepara_android.sh non hanno Google Sign-In e Drive, backup e Drive sono «in arrivo» nell\'informativa; l\'AI è arrivata e non lo è più', () {
    final sources = [
      File('pubspec.yaml').readAsStringSync(),
      File('packages/dressit_ai/android/build.gradle.kts').readAsStringSync(),
      if (File('tool/prepara_android.sh').existsSync()) File('tool/prepara_android.sh').readAsStringSync(),
    ].map((s) => s.toLowerCase());
    final markers = ['google_sign_in', 'googleapis', 'play-services-auth'];
    final shipped = sources.any((s) => markers.any(s.contains));
    if (shipped) {
      fail('Una di queste librerie è arrivata: togli «(in arrivo)» / «(coming)» del backup dall\'informativa e da questo test.');
    }
    String heading(String id) {
      final m = RegExp('<h[23] id="$id">([^<]*)</h[23]>').firstMatch(privacy);
      expect(m, isNotNull, reason: 'titolo $id mancante');
      return m!.group(1)!;
    }

    expect(heading('it-backup'), contains('(in arrivo)'));
    // Il titolo di Drive è «(facoltativo, in arrivo)».
    expect(heading('it-drive'), contains('in arrivo)'));
    expect(heading('en-backup'), contains('(coming)'));
    // ML Kit e Gemini Nano sono nell'app (plugin locale dressit_ai): niente più «in arrivo» per l'AI.
    for (final id in ['it-ai', 'en-ai']) {
      expect(heading(id), isNot(contains('in arrivo')), reason: id);
      expect(heading(id), isNot(contains('coming')), reason: id);
    }
    expect(heading('it-ai'), 'Intelligenza artificiale sul telefono');
    expect(privacy, isNot(contains('In arrivo: ML Kit')));
    expect(privacy, isNot(contains('Coming: ML Kit')));
    expect(privacy, isNot(contains('non ci sono ancora')));
    expect(privacy, isNot(contains('Quando l\'app analizza una foto o prepara un suggerimento (in arrivo)')));
    expect(privacy, isNot(contains('(coming): technical diagnostics')));
    // Internet: il backup su Drive resta futuro; il meteo e la diagnostica di ML Kit sono di oggi.
    expect(privacy, contains('oggi solo per il meteo e per i dati tecnici di diagnostica di ML Kit'));
    expect(privacy, contains('today only for the weather and for the ML Kit technical diagnostics'));
  });

  test('l\'informativa nomina, in italiano e in inglese, i permessi di ML Kit e AICore, i nuovi dati e la copia di sicurezza', () {
    expect(privacy, contains('<strong>Stato della rete</strong>: per la diagnostica di ML Kit.'));
    expect(privacy, contains('<strong>Collegamento ad AICore</strong>: per usare Gemini Nano'));
    expect(privacy, contains('network state, for ML Kit diagnostics; connection to AICore'));
    expect(privacy, contains('marca, taglia, note e cura del capo'));
    expect(privacy, contains('la proposta fatta dalla foto quando aggiungi un capo (categoria, tipo, colore ed etichette dei capi riconosciute) e quali di questi campi hai poi corretto'));
    expect(privacy, contains('brand, size, notes and care'));
    expect(privacy, contains('and which of those fields you then corrected'));
    expect(privacy, contains('resta solo l\'ultima. La copia si cancella insieme agli altri dati dell\'app.'));
    expect(privacy, contains('only the latest one is kept. The copy is deleted together with the rest of the app data.'));
    // La frase «niente statistiche» rimanda alla diagnostica di ML Kit, così non si contraddice.
    expect(privacy, contains('fa eccezione la diagnostica tecnica che ML Kit può inviare a Google'));
    expect(privacy, contains('the exception is the technical diagnostics ML Kit may send to Google'));
    expect(privacy, contains('non avvia mai il download'));
    expect(privacy, contains('never starts the model download'));
  });

  test('i permessi dell\'informativa sono quelli ammessi da tool/controlla_apk.py', () {
    final checker = File('tool/controlla_apk.py').readAsStringSync();
    expect(checker, contains("'android.permission.ACCESS_NETWORK_STATE'"));
    expect(checker, contains("'com.google.android.apps.aicore.service.BIND_SERVICE'"));
    expect(checker, isNot(contains('WAKE_LOCK')));
    expect(checker, isNot(contains('c2dm')));
    expect(checker, contains('iid|installations'));
  });

  test('il plugin locale dressit_ai ha solo le due dipendenze Gradle approvate, e nessun download del modello', () {
    final gradle = File('packages/dressit_ai/android/build.gradle.kts').readAsStringSync();
    final code = gradle.split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
    final deps = RegExp(r'^\s*(\w+)\("([^"]+)"\)\s*$', multiLine: true)
        .allMatches(code.substring(code.indexOf('dependencies {', code.indexOf('kotlin {'))))
        .map((m) => '${m.group(1)} ${m.group(2)}')
        .toSet();
    expect(deps, {
      'implementation com.google.mlkit:image-labeling:17.0.9',
      'implementation com.google.mlkit:genai-prompt:1.0.0',
    });
    for (final banned in ['firebase', 'image-labeling-custom', 'work-runtime', 'workmanager', 'play-services', 'crypto']) {
      expect(code, isNot(contains(banned)), reason: banned);
    }
    final kotlin = File('packages/dressit_ai/android/src/main/kotlin/it/lorenzomp7/dressit/ai/DressItAiPlugin.kt')
        .readAsStringSync();
    final kotlinCode = kotlin.split('\n').where((l) => !l.trimLeft().startsWith('*') && !l.trimLeft().startsWith('/*') && !l.trimLeft().startsWith('//')).join('\n');
    expect(kotlinCode, isNot(contains('.download(')));
    // Richiesta minima (meno rischio di compilazione): niente setter di temperatura o token; il tetto è in Dart.
    expect(kotlinCode, contains('GenerateContentRequest.Builder(TextPart(prompt)).build()'));
    expect(kotlinCode, isNot(contains('setTemperature')));
    expect(kotlinCode, isNot(contains('setMaxOutputTokens')));
    // Il modello di Gemini Nano si conserva e si chiude come il riconoscitore.
    expect(kotlinCode, contains('rawModel?.close()'));
    // Foto ridotta, bitmap liberato, errori anche di memoria, lavoro fuori dal thread principale.
    expect(kotlinCode, contains('inSampleSize'));
    expect(kotlinCode, contains('recycle()'));
    expect(kotlinCode, contains('catch (error: Throwable)'));
    expect(kotlinCode, contains('worker.execute'));
    expect(kotlinCode, isNot(contains('Log.')));
    final pubspec = File('packages/dressit_ai/pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('package: it.lorenzomp7.dressit.ai'));
    expect(pubspec, contains('pluginClass: DressItAiPlugin'));
    expect(File('packages/dressit_ai/android/src/main/AndroidManifest.xml').readAsStringSync(),
        isNot(contains('uses-permission')));
  });

  test('la home del sito non dice «in arrivo» per l\'AI già presente; restano in arrivo backup e regole «Non abbinare»', () {
    final home = File('../../site/index.html').readAsStringSync();
    expect(home, isNot(contains('In arrivo: il riconoscimento')));
    expect(home, isNot(contains('In arrivo: ML Kit')));
    expect(home, isNot(contains('In arrivo: il riconoscimento delle immagini')));
    expect(home, isNot(contains('Coming: automatic recognition')));
    expect(home, isNot(contains('Coming: image recognition')));
    expect(home, isNot(contains('(ML Kit, Gemini Nano) arrivano')));
    expect(home, isNot(contains('(ML Kit, Gemini Nano) arrive')));
    expect(home, contains('ML Kit di Google, che lavora sul telefono, riconosce il capo dalla foto'));
    expect(home, contains('Google ML Kit recognises the garment from the photo on the device'));
    expect(home, contains('Backup cifrato (in arrivo)'));
    expect(home, contains('In arrivo: le tue regole'));
    expect(home, contains('Coming: your own rules'));
  });

  test('il riepilogo della privacy rimanda, in italiano e in inglese, alla diagnostica di ML Kit', () {
    expect(privacy, contains('niente statistiche o tracciamento propri, nessuna vendita di dati; fa eccezione la diagnostica tecnica che ML Kit può inviare a Google'));
    expect(privacy, contains('no analytics or tracking of its own, no sale of data; the exception is the technical diagnostics ML Kit may send to Google'));
  });
}
