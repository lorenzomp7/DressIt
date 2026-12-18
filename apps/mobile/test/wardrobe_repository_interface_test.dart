// L'armadio arriva alle schermate come interfaccia (WardrobeRepository), non come classe SQLite:
// le schermate non conoscono il database.
import 'dart:io';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart' show DeletedItem, LocalWardrobeRepository;
import 'package:dressit/storage/wardrobe_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_wardrobe.dart';

/// Solo l'interfaccia: tutto quello che non è `listItems` lancia (noSuchMethod).
class _OnlyInterface implements WardrobeRepository {
  @override
  Future<List<Item>> listItems() async => [
        const Item(
          id: 'capo-1',
          imageUrl: '',
          name: 'Maglione di prova',
          category: 'top',
          subcategory: 'maglione',
          colors: [],
          pattern: '',
          material: '',
          seasons: [],
          formality: 'casual',
          warmth: 4,
          tags: [],
          description: '',
          lastWornAt: null,
          createdAt: '2026-11-09T10:00:00Z',
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

void main() {
  testWidgets('WardrobeScope dà alle schermate il WardrobeRepository ricevuto, anche se non è quello SQLite',
      (tester) async {
    final fake = _OnlyInterface();
    WardrobeRepository? seen;
    await tester.pumpWidget(WardrobeScope.scope(
      fake,
      child: Builder(builder: (context) {
        seen = WardrobeScope.of(context);
        return const SizedBox();
      }),
    ));
    expect(seen, same(fake));
    expect((await seen!.listItems()).single.name, 'Maglione di prova');
    expect(seen, isNot(isA<LocalWardrobeRepository>()));
  });

  test('LocalWardrobeRepository e MemoryWardrobe sono WardrobeRepository', () {
    expect(MemoryWardrobe(), isA<WardrobeRepository>());
    // Il tipo statico: se LocalWardrobeRepository non implementasse l'interfaccia questo non compilerebbe.
    WardrobeRepository asInterface(LocalWardrobeRepository r) => r;
    expect(asInterface, isNotNull);
  });

  test('DeletedItem si importa anche da local_wardrobe_repository.dart (riesportata)', () {
    final deleted = DeletedItem(row: const {'id': 'a', 'name': 'x'});
    expect(deleted.id, 'a');
  });

  test('le schermate e i widget non usano il database né la classe SQLite', () {
    final files = [
      for (final folder in ['lib/screens', 'lib/widgets'])
        if (Directory(folder).existsSync())
          ...Directory(folder).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')),
    ];
    expect(files, isNotEmpty);
    final offenders = <String>[];
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trimLeft();
        if (code.startsWith('//')) continue;
        if (code.contains('package:sqflite') ||
            code.contains('local_database.dart') ||
            code.contains('LocalWardrobeRepository') ||
            code.contains('local_wardrobe_repository.dart')) {
          offenders.add('${file.path}:${i + 1}: $code');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
