// Filtri colore, stile, «non indossati da» e ordine per ultimo utilizzo. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/wardrobe_filter.dart';
import 'package:dressit/wardrobe_stats.dart';
import 'package:dressit/wear_day.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

final _now = DateTime(2026, 12, 11, 9, 30);

Item _item(String id, {List<String>? colors, String? formality, String? status, String? last, int? wears, String? name}) =>
    Item.fromJson({
      ...itemJson(id, status: status, name: name ?? 'Capo $id'),
      if (colors != null) 'colors': colors,
      if (formality != null) 'formality': formality,
      'lastWornAt': last,
      'wearCount': wears ?? (last == null ? 0 : 1),
    });

List<String> _ids(Iterable<Item> items) => [for (final i in items) i.id];

void main() {
  group('normalizeColorName', () {
    test('trim, minuscole, spazi ridotti', () {
      expect(normalizeColorName('  Blu  Notte '), 'blu notte');
      expect(normalizeColorName('ROSSO'), 'rosso');
      expect(normalizeColorName('   '), '');
    });
  });

  group('filtro colore', () {
    final items = [
      _item('1', colors: ['Blu', 'bianco']),
      _item('2', colors: ['  ROSSO ']),
      _item('3', colors: ['verde']),
      _item('4', colors: const []),
      _item('5', colors: ['blu'], status: itemStatusArchiviato),
    ];

    test('OR tra i colori scelti, maiuscole e spazi ignorati', () {
      final f = const WardrobeFilter().copyWith(colors: {'blu', 'rosso'});
      expect(_ids(filterWardrobe(items, f, now: _now)), ['1', '2']);
    });

    test('un capo senza colori non passa; l\'archiviato è escluso fuori da Archiviati', () {
      final f = const WardrobeFilter().copyWith(colors: {'blu'});
      expect(_ids(filterWardrobe(items, f, now: _now)), ['1']);
    });

    test('in vista Archiviati il colore vale ancora', () {
      final f = const WardrobeFilter().copyWith(category: wardrobeFilterArchived, colors: {'blu'});
      expect(_ids(filterWardrobe(items, f, now: _now)), ['5']);
      final g = const WardrobeFilter().copyWith(category: wardrobeFilterArchived, colors: {'verde'});
      expect(filterWardrobe(items, g, now: _now), isEmpty);
    });

    test('senza colori scelti non filtra', () {
      expect(_ids(filterWardrobe(items, const WardrobeFilter(), now: _now)), ['1', '2', '3', '4']);
    });
  });

  group('filtro stile', () {
    final items = [
      _item('1', formality: 'casual'),
      _item('2', formality: 'formal'),
      _item('3', formality: 'sport'),
      _item('4', formality: 'strano'),
    ];

    test('solo le formalità scelte; una sconosciuta è esclusa', () {
      final f = const WardrobeFilter().copyWith(formalities: {'casual', 'formal'});
      expect(_ids(filterWardrobe(items, f)), ['1', '2']);
    });

    test('colore e stile valgono insieme', () {
      final both = [
        _item('1', colors: ['blu'], formality: 'casual'),
        _item('2', colors: ['blu'], formality: 'formal'),
        _item('3', colors: ['rosso'], formality: 'casual'),
      ];
      final f = const WardrobeFilter().copyWith(colors: {'blu'}, formalities: {'casual'});
      expect(_ids(filterWardrobe(both, f)), ['1']);
    });
  });

  group('filtro non indossati da', () {
    // Oggi 2026-12-11: oggi−30 = 2026-11-11, oggi−60 = 2026-10-12, oggi−90 = 2026-09-12.
    String back(int n) => dayAfter(_now, -n);

    for (final n in wardrobeIdleDaysOptions) {
      test('N=$n: confine oggi−N incluso, oggi−(N−1) escluso', () {
        final items = [
          _item('a', last: back(n)),
          _item('b', last: back(n - 1)),
          _item('c', last: back(n + 40)),
        ];
        final f = const WardrobeFilter().withIdleDays(n);
        expect(_ids(filterWardrobe(items, f, now: _now)), ['a', 'c']);
      });
    }

    test('mai indossato passa, anche con lastWornAt valorizzato ma wearCount 0', () {
      final items = [_item('a'), _item('b', last: '2026-12-10', wears: 0), _item('c', last: '2026-12-10')];
      final f = const WardrobeFilter().withIdleDays(30);
      expect(_ids(filterWardrobe(items, f, now: _now)), ['a', 'b']);
    });

    test('malformato e futuro esclusi; archiviato escluso', () {
      final items = [
        _item('a', last: 'ieri'),
        _item('b', last: '2027-01-05'),
        _item('c', last: '2026-01-01', status: itemStatusArchiviato),
        _item('d', last: '2026-01-01'),
      ];
      final f = const WardrobeFilter().withIdleDays(30);
      expect(_ids(filterWardrobe(items, f, now: _now)), ['d']);
    });

    test('in vista Archiviati il filtro non vale e non conta', () {
      final items = [_item('a', last: '2026-12-10', status: itemStatusArchiviato)];
      final f = const WardrobeFilter().copyWith(category: wardrobeFilterArchived).withIdleDays(30);
      expect(_ids(filterWardrobe(items, f, now: _now)), ['a']);
      expect(f.activeCount, 0);
    });

    test('idleDays senza now → ArgumentError', () {
      final f = const WardrobeFilter().withIdleDays(60);
      expect(() => filterWardrobe([_item('a')], f), throwsArgumentError);
      expect(filterWardrobe([_item('a')], const WardrobeFilter()), hasLength(1));
    });

    test('activeCount conta colori, stili e idleDays', () {
      expect(const WardrobeFilter().activeCount, 0);
      expect(const WardrobeFilter().copyWith(colors: {'blu', 'rosso'}).activeCount, 1);
      expect(const WardrobeFilter().copyWith(formalities: {'casual'}).activeCount, 1);
      expect(const WardrobeFilter().withIdleDays(90).activeCount, 1);
      final all = const WardrobeFilter().copyWith(colors: {'blu'}, formalities: {'casual'}, orphansOnly: true).withIdleDays(30);
      expect(all.activeCount, 4);
    });

    test('copyWith e withIdleDays conservano e azzerano', () {
      final f = const WardrobeFilter().withIdleDays(60).copyWith(colors: {'blu'}, query: 'x');
      expect(f.idleDays, 60);
      expect(f.colors, {'blu'});
      final g = f.withIdleDays(null);
      expect(g.idleDays, isNull);
      expect(g.colors, {'blu'});
      expect(g.query, 'x');
      expect(g.copyWith(colors: {}, formalities: {}).colors, isEmpty);
    });

    test('con N = statsIdleDays dà gli stessi capi di WardrobeStats.notWornInIdleDays (dati validi)', () {
      final items = [
        _item('a'),
        _item('b', last: back(89)),
        _item('c', last: back(90)),
        _item('d', last: back(200)),
        _item('e', last: back(0)),
        _item('f', last: back(91), status: itemStatusArchiviato),
      ];
      final stats = WardrobeStats.compute(items, today: _now);
      final f = const WardrobeFilter().withIdleDays(statsIdleDays);
      expect(_ids(filterWardrobe(items, f, now: _now).toList()..sort((x, y) => x.id.compareTo(y.id))),
          _ids(stats.notWornInIdleDays.toList()..sort((x, y) => x.id.compareTo(y.id))));
    });
  });

  group('ordine per ultimo utilizzo', () {
    test('mai indossati prima, poi dal più vecchio, malformati in fondo, parità = ordine ricevuto', () {
      final items = [
        _item('a', last: '2026-12-01'),
        _item('b', last: 'boh'),
        _item('c'),
        _item('d', last: '2026-10-01'),
        _item('e', last: '2026-12-01'),
        _item('f', last: '2026-12-10', wears: 0),
        _item('g', last: 'altro'),
      ];
      final before = _ids(items);
      final sorted = sortWardrobe(items, WardrobeSort.ultimoUtilizzo);
      expect(_ids(sorted), ['c', 'f', 'd', 'a', 'e', 'b', 'g']);
      expect(_ids(items), before);
    });
  });

  group('wardrobeColorOptions', () {
    final items = [
      _item('1', colors: ['Blu', ' bianco ']),
      _item('2', colors: ['blu  notte', 'BLU']),
      _item('3', colors: const []),
      _item('4', colors: ['verde'], status: itemStatusArchiviato),
      _item('5', colors: ['  ']),
    ];

    test('dalla vista corrente: normalizzati, senza doppioni, alfabetici', () {
      expect(wardrobeColorOptions(items, archived: false), ['bianco', 'blu', 'blu notte']);
    });

    test('in vista Archiviati solo i colori degli archiviati', () {
      expect(wardrobeColorOptions(items, archived: true), ['verde']);
    });

    test('i colori già scelti ma non più presenti restano, normalizzati', () {
      expect(wardrobeColorOptions(items, archived: false, selected: {'giallo', 'blu'}),
          ['bianco', 'blu', 'blu notte', 'giallo']);
    });
  });

  group('su un database SQLite vero', () {
    late LocalDatabase database;
    late Directory photos;
    late LocalWardrobeRepository repository;

    setUpAll(sqfliteFfiInit);

    setUp(() async {
      database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
      photos = await Directory.systemTemp.createTemp('armadio_test_');
      repository = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    });

    tearDown(() async {
      await database.close();
      await photos.delete(recursive: true);
    });

    test('markWorn reale + filtro «non indossati da» e ordine per ultimo utilizzo', () async {
      for (final id in ['a', 'b', 'c', 'd']) {
        await repository.saveItem(Item.fromJson(itemJson(id)));
      }
      await repository.markWorn('a', dayAfter(_now, -60));
      await repository.markWorn('a', dayAfter(_now, -100));
      await repository.markWorn('b', dayAfter(_now, -59));
      await repository.markWorn('c', dayAfter(_now, -200));
      // d: mai indossato.
      final items = await repository.listItems();

      final f60 = const WardrobeFilter().withIdleDays(60);
      expect(_ids(filterWardrobe(items, f60, now: _now)).toSet(), {'a', 'c', 'd'});
      final f30 = const WardrobeFilter().withIdleDays(30);
      expect(_ids(filterWardrobe(items, f30, now: _now)).toSet(), {'a', 'b', 'c', 'd'});

      expect(_ids(sortWardrobe(items, WardrobeSort.ultimoUtilizzo)), ['d', 'c', 'a', 'b']);
      final a = items.firstWhere((i) => i.id == 'a');
      expect(a.wearCount, 2);
      expect(wardrobeUsageBadge(a, _now), 'Non indossato da 60 giorni');
      expect(wardrobeUsageBadge(items.firstWhere((i) => i.id == 'd'), _now), 'Mai indossato');
      expect(wardrobeUsageBadge(items.firstWhere((i) => i.id == 'b'), _now), isNull);
    });

    test('lo schema non cambia: versione 14', () {
      expect(LocalDatabase.version, 14);
    });
  });
}
