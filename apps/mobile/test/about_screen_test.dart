import 'dart:io';

import 'package:dressit/app_info.dart';
import 'package:dressit/screens/about.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

String canonicalOf(String path) {
  final html = File(path).readAsStringSync();
  return RegExp(r'<link rel="canonical" href="([^"]+)"').firstMatch(html)!.group(1)!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('mostra versione, crediti, indirizzi e contatto', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AboutScreen()));
    expect(find.text('Informazioni'), findsOneWidget);
    expect(find.text('DressIt'), findsOneWidget);
    expect(find.text('Versione $appVersion'), findsOneWidget);
    expect(find.text('Tutto resta sul tuo telefono: niente account, niente server.'), findsOneWidget);
    expect(find.text(weatherCredits), findsOneWidget);
    expect(find.text('https://open-meteo.com/'), findsOneWidget);
    expect(find.text(siteUrl), findsOneWidget);
    expect(find.text(privacyUrl), findsOneWidget);
    expect(find.text(contactEmail), findsOneWidget);
  });

  testWidgets('«Copia» mette l\'indirizzo negli appunti e mostra «Copiato»', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final handle = tester.ensureSemantics();
    await tester.pumpWidget(const MaterialApp(home: AboutScreen()));
    expect(find.text('Copia'), findsNWidgets(4));

    final expected = {
      'Copia Sito': siteUrl,
      'Copia Informativa privacy': privacyUrl,
      'Copia Contatto': contactEmail,
      'Copia $weatherCredits': weatherCreditsUrl,
    };
    for (final label in expected.keys) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }

    await tester.tap(find.bySemanticsLabel('Copia Contatto'));
    await tester.pump();
    expect(copied, [contactEmail]);
    expect(find.text('Copiato'), findsOneWidget);

    // Un secondo tocco sostituisce il messaggio invece di accodarlo.
    await tester.tap(find.bySemanticsLabel('Copia Informativa privacy'));
    await tester.pump();
    expect(copied, [contactEmail, privacyUrl]);
    expect(find.text('Copiato'), findsOneWidget);

    for (final e in expected.entries) {
      await tester.tap(find.bySemanticsLabel(e.key));
      await tester.pump();
      expect(copied.last, e.value, reason: e.key);
    }
    handle.dispose();
  });

  test('costanti coerenti con pubspec e sito', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec)!.group(1)!;
    expect(appVersion, version.split('+').first);
    expect(privacyUrl, canonicalOf('../../site/privacy/index.html'));
    expect(siteUrl, canonicalOf('../../site/index.html'));
    expect(File('../../site/privacy/index.html').readAsStringSync(), contains('mailto:$contactEmail'));
  });
}
