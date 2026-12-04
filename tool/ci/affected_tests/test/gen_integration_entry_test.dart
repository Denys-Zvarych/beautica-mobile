import 'dart:convert';
import 'dart:io';

import 'package:affected_tests/cli.dart' as selector;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../bin/gen_integration_entry.dart' as gen;

/// Phase 401: selection.json -> integration_test/ci_selected_tests.dart.
void main() {
  final pkg = Directory.current.path;
  final appRoot = p.normalize(p.join(pkg, '..', '..', '..'));
  final haveApp = File(
    p.join(appRoot, 'integration_test', 'all_tests_part1.dart'),
  ).existsSync();

  String sel(List<String> flows, {String mode = 'selective'}) =>
      jsonEncode({'mode': mode, 'integration': flows});
  String ip(String n) => 'integration_test/$n';

  // A fake repo with two small part files (4 flows each) for the D3 rule.
  String partSrc(List<String> names) => [
    "import 'package:flutter_test/flutter_test.dart';",
    "import 'package:integration_test/integration_test.dart';",
    for (final n in names) "import '${n}_test.dart' as $n;",
  ].join('\n');
  final p1 = partSrc(['a1', 'a2', 'a3', 'a4']);
  final p2 = partSrc(['b1', 'b2', 'b3', 'b4']);

  group('renderEntry', () {
    test('2 flows are byte-identical to the golden fixture', () {
      final out = gen.renderEntry([
        ip('client_favorites_flow_test.dart'),
        ip('auth_login_flow_test.dart'),
      ]);
      final golden = File(
        p.join(pkg, 'test', 'fixtures', 'integration_entry_2flows.dart.txt'),
      ).readAsStringSync();
      expect(out, golden);
    });

    test('aliases stay unique when basenames clash after _flow stripping', () {
      final flows = [
        ip('foo_flow_test.dart'),
        ip('foo_test.dart'),
        ip('foo_2_test.dart'),
      ];
      final aliases = gen.aliasesFor(flows).values.toList();
      expect(aliases.toSet(), hasLength(3), reason: '$aliases');
      final out = gen.renderEntry(flows);
      expect(RegExp(r' as foo\w*;').allMatches(out), hasLength(3));
      expect(
        RegExp(r'^  group\(', multiLine: true).allMatches(out),
        hasLength(3),
      );
    });

    test('audit 4: no in-band sentinel — no nonce define, no extra group, '
        'only the flow groups', () {
      final out = gen.renderEntry([ip('a_flow_test.dart'), ip('b_test.dart')]);
      expect(out, isNot(contains('CI_SENTINEL_NONCE')));
      expect(out, isNot(contains('fromEnvironment')));
      expect(out, isNot(contains('__ci_done')));
      final groups = RegExp(
        r"^  group\('(\w+)'",
        multiLine: true,
      ).allMatches(out).map((m) => m.group(1)).toList();
      expect(groups, ['a_flow', 'b']);
      expect(
        RegExp(r'^import \x27[a-z_]+_test', multiLine: true).allMatches(out),
        hasLength(2),
      );
    });

    test('the cap counts flows — maxSelectedFlows flows still select', () {
      final flows = [
        for (var i = 0; i < gen.maxSelectedFlows; i++)
          ip(
            'f${String.fromCharCode(97 + i ~/ 26)}${String.fromCharCode(97 + i % 26)}_flow_test.dart',
          ),
      ];
      final d = gen.decide(
        selectionJson: jsonEncode({'mode': 'selective', 'integration': flows}),
        partSources: [p1, p2],
      );
      expect(d.entry, 'selected', reason: d.why);
      expect(d.count, gen.maxSelectedFlows);
    });

    test('S6: aliases never collide with reserved words or the names the '
        'generated main / test framework use', () {
      final flows = [
        for (final n in [
          'group_flow',
          'test_flow',
          'expect_flow',
          'main_flow',
          'class_flow',
          'if_flow',
          'async_flow',
          'import_flow',
        ])
          ip('${n}_test.dart'),
      ];
      final a = gen.aliasesFor(flows).values.toList();
      expect(a.toSet(), hasLength(flows.length));
      for (final bad in [
        'group',
        'test',
        'expect',
        'main',
        'class',
        'if',
        'async',
        'import',
      ]) {
        expect(a, isNot(contains(bad)), reason: '$a');
      }
      expect(a, containsAll(['group_2', 'test_2', 'class_2', 'if_2']));
      final out = gen.renderEntry(flows);
      expect(out, contains("group('group_flow', group_2.main);"));
    });

    test('duplicates collapse to one import and one group', () {
      final out = gen.renderEntry([ip('x_test.dart'), ip('x_test.dart')]);
      expect(
        RegExp(r'^import \x27x_test', multiLine: true).allMatches(out),
        hasLength(1),
      );
    });
  });

  group('partFlows (Q3)', () {
    test('single- AND double-quoted imports are both read', () {
      expect(
        gen.partFlows(
          "import 'a_test.dart' as a;\n"
          'import "b_test.dart" as b;\n'
          'import "c_test.dart\' as c;\n' // mismatched quotes: ignored
          "import 'package:x/d_test.dart' as d;\n",
        ),
        {'a_test.dart', 'b_test.dart'},
      );
    });

    test('a double-quoted part still drives D3', () {
      final dq = [
        for (final n in ['a1', 'a2', 'a3', 'a4'])
          'import "${n}_test.dart" as $n;',
      ].join('\n');
      expect(
        gen
            .decide(
              selectionJson: sel([
                for (final n in ['a1', 'a2', 'a3']) ip('${n}_test.dart'),
              ]),
              partSources: [dq, p2],
            )
            .entry,
        'parts',
      );
    });
  });

  group('decide (D3 + fail-safe)', () {
    test('S6: a selected path missing on disk -> parts (exists callback)', () {
      final d = gen.decide(
        selectionJson: sel([ip('a1_test.dart'), ip('gone_test.dart')]),
        partSources: [p1, p2],
        exists: (f) => f != ip('gone_test.dart'),
      );
      expect(d.entry, 'parts');
      expect(d.source, isNull);
    });

    test('P4: cap + 1 flows -> parts, cap -> selected, force bypasses the '
        'cap', () {
      const cap = gen.maxSelectedFlows;
      String many(int n) =>
          sel([for (var i = 0; i < n; i++) ip('z${i}_test.dart')]);
      final big = [p1, p2];
      expect(
        gen.decide(selectionJson: many(cap + 1), partSources: big).entry,
        'parts',
      );
      final ok = gen.decide(selectionJson: many(cap), partSources: big);
      expect(ok.entry, 'selected');
      expect(ok.count, cap);
      expect(
        gen
            .decide(
              selectionJson: many(cap + 1),
              partSources: big,
              forceSelected: true,
            )
            .entry,
        'selected',
      );
    });

    test('small selection -> selected', () {
      final d = gen.decide(
        selectionJson: sel([ip('a1_test.dart')]),
        partSources: [p1, p2],
      );
      expect(d.entry, 'selected');
      expect(d.source, contains("group('a1', a1.main);"));
    });

    test('>= 70% of ONE part -> parts (3/4 = 75%)', () {
      final d = gen.decide(
        selectionJson: sel([
          for (final n in ['a1', 'a2', 'a3']) ip('${n}_test.dart'),
        ]),
        partSources: [p1, p2],
      );
      expect(d.entry, 'parts');
      expect(d.source, isNull);
    });

    test('just under 70% (2/4 = 50%) -> selected', () {
      final d = gen.decide(
        selectionJson: sel([ip('a1_test.dart'), ip('a2_test.dart')]),
        partSources: [p1, p2],
      );
      expect(d.entry, 'selected');
    });

    test('every flow (hub change) -> parts', () {
      final all = [
        for (final n in ['a1', 'a2', 'a3', 'a4', 'b1', 'b2', 'b3', 'b4'])
          ip('${n}_test.dart'),
      ];
      expect(
        gen.decide(selectionJson: sel(all), partSources: [p1, p2]).entry,
        'parts',
      );
    });

    test('empty list -> none', () {
      expect(
        gen.decide(selectionJson: sel([]), partSources: [p1, p2]).entry,
        'none',
      );
    });

    for (final bad in <String, String>{
      'invalid json': '{nope',
      'mode full':
          '{"mode":"full","integration":["integration_test/a1_test.dart"]}',
      'mode none': '{"mode":"none","integration":[]}',
      'non-string': '{"mode":"selective","integration":[1]}',
      'nested path':
          '{"mode":"selective","integration":["integration_test/patrol/a_test.dart"]}',
      'traversal':
          '{"mode":"selective","integration":["integration_test/../x_test.dart"]}',
      'missing key': '{"mode":"selective"}',
    }.entries) {
      test('fail-safe: ${bad.key} -> parts', () {
        final d = gen.decide(selectionJson: bad.value, partSources: [p1, p2]);
        expect(d.entry, 'parts');
        expect(d.source, isNull);
      });
    }

    test('fail-safe: unreadable (empty) part files -> parts', () {
      expect(
        gen
            .decide(
              selectionJson: sel([ip('a1_test.dart')]),
              partSources: ['', ''],
            )
            .entry,
        'parts',
      );
    });
  });

  const maxFlows = gen.maxSelectedFlows;

  group('CLI', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('gen_ie_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    ProcessResult runGen(
      String selJson, {
      List<String> extra = const [],
      bool createFlows = true,
    }) {
      final sf = File(p.join(tmp.path, 'selection.json'))
        ..writeAsStringSync(selJson);
      if (createFlows) {
        for (final f in ((jsonDecode(selJson) as Map)['integration'] as List)) {
          File(p.join(tmp.path, f as String)).createSync(recursive: true);
        }
      }
      for (final e in {
        'all_tests_part1.dart': p1,
        'all_tests_part2.dart': p2,
      }.entries) {
        File(p.join(tmp.path, 'integration_test', e.key))
          ..createSync(recursive: true)
          ..writeAsStringSync(e.value);
      }
      return Process.runSync(Platform.resolvedExecutable, [
        p.join(pkg, 'bin', 'gen_integration_entry.dart'),
        '--selection',
        sf.path,
        '--repo',
        tmp.path,
        ...extra,
      ]);
    }

    File entry() =>
        File(p.join(tmp.path, 'integration_test', 'ci_selected_tests.dart'));

    test('selected: writes the file, prints entry=selected, exit 0', () {
      final r = runGen(sel([ip('a1_test.dart')]));
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect((r.stdout as String).trim().split('\n'), [
        'entry=selected',
        'count=1',
        'tests=0',
      ]);
      expect(entry().existsSync(), isTrue);
    });

    test('empty list: NO file, exit 0, entry=none', () {
      final r = runGen(sel([]));
      expect(r.exitCode, 0);
      expect((r.stdout as String).trim(), 'entry=none');
      expect(entry().existsSync(), isFalse);
    });

    test('a stale entry from an earlier run is removed on parts', () {
      entry()
        ..createSync(recursive: true)
        ..writeAsStringSync('stale');
      final r = runGen(
        sel([
          for (final n in ['a1', 'a2', 'a3']) ip('${n}_test.dart'),
        ]),
      );
      expect((r.stdout as String).trim(), 'entry=parts');
      expect(entry().existsSync(), isFalse);
    });

    test('S1: a PR-committed DANGLING symlink at the entry is replaced, never '
        'written through', () {
      final outside = p.join(tmp.path, 'outside', 'pwned.dart');
      Directory(p.dirname(outside)).createSync(recursive: true);
      Link(entry().path)
        ..parent.createSync(recursive: true)
        ..createSync(outside);
      final r = runGen(sel([ip('a1_test.dart')]));
      expect((r.stdout as String).split('\n').first, 'entry=selected');
      expect(File(outside).existsSync(), isFalse, reason: 'write-through');
      expect(
        FileSystemEntity.typeSync(entry().path, followLinks: false),
        FileSystemEntityType.file,
      );
      expect(entry().readAsStringSync(), contains("group('a1', a1.main);"));
    });

    test('S1: a symlink to an EXISTING file outside is left untouched', () {
      final outside = File(p.join(tmp.path, 'outside', 'precious.txt'))
        ..createSync(recursive: true)
        ..writeAsStringSync('precious');
      Link(entry().path)
        ..parent.createSync(recursive: true)
        ..createSync(outside.path);
      runGen(sel([ip('a1_test.dart')]));
      expect(outside.readAsStringSync(), 'precious');
      expect(
        FileSystemEntity.typeSync(entry().path, followLinks: false),
        FileSystemEntityType.file,
      );
    });

    test(
      'S1: a dangling symlink is also removed when the decision is parts',
      () {
        Link(entry().path)
          ..parent.createSync(recursive: true)
          ..createSync(p.join(tmp.path, 'outside', 'x.dart'));
        final r = runGen(
          sel([
            for (final n in ['a1', 'a2', 'a3']) ip('${n}_test.dart'),
          ]),
        );
        expect((r.stdout as String).trim(), 'entry=parts');
        expect(
          FileSystemEntity.typeSync(entry().path, followLinks: false),
          FileSystemEntityType.notFound,
        );
      },
    );

    test('S1: a DIRECTORY committed at the entry path is replaced', () {
      Directory(entry().path).createSync(recursive: true);
      File(p.join(entry().path, 'x')).writeAsStringSync('x');
      final r = runGen(sel([ip('a1_test.dart')]));
      expect((r.stdout as String).split('\n').first, 'entry=selected');
      expect(
        FileSystemEntity.typeSync(entry().path, followLinks: false),
        FileSystemEntityType.file,
      );
    });

    test(
      'S1: a symlinked PARENT directory never receives the entry -> parts',
      () {
        final real = Directory(p.join(tmp.path, 'real_it'))..createSync();
        Link(p.join(tmp.path, 'linkdir')).createSync(real.path);
        final r = runGen(
          sel([ip('a1_test.dart')]),
          extra: [
            '--out',
            p.join(tmp.path, 'linkdir', 'ci_selected_tests.dart'),
          ],
        );
        expect(r.exitCode, 0, reason: '${r.stderr}');
        expect((r.stdout as String).trim(), 'entry=parts');
        expect(real.listSync(), isEmpty);
      },
    );

    test('Q2: a write failure prints entry=parts, exit 0, no partial file', () {
      final r = runGen(
        sel([ip('a1_test.dart')]),
        extra: ['--out', p.join(tmp.path, 'no', 'such', 'dir', 'x.dart')],
      );
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect((r.stdout as String).trim(), 'entry=parts');
    });

    test('S6: a selected flow file that does not exist -> parts', () {
      final r = runGen(sel([ip('a1_test.dart')]), createFlows: false);
      expect((r.stdout as String).trim(), 'entry=parts');
      expect(entry().existsSync(), isFalse);
    });

    test('P4: more than $maxFlows flows -> parts, exactly $maxFlows -> '
        'selected, with count', () {
      final big = [
        for (var i = 0; i < maxFlows + 1; i++) ip('z${i}_test.dart'),
      ];
      var r = runGen(sel(big));
      expect((r.stdout as String).trim(), 'entry=parts');
      expect(entry().existsSync(), isFalse);
      r = runGen(sel(big.take(maxFlows).toList()));
      expect((r.stdout as String).trim().split('\n'), [
        'entry=selected',
        'count=$maxFlows',
        'tests=0',
      ]);
    });

    test('bad usage is fail-safe parts, exit 0', () {
      final r = Process.runSync(Platform.resolvedExecutable, [
        p.join(pkg, 'bin', 'gen_integration_entry.dart'),
        '--bogus',
      ]);
      expect(r.exitCode, 0);
      expect((r.stdout as String).trim(), 'entry=parts');
    });
  });

  // Phase 576: shard weights = measured seconds per flow (it_timings.json).
  group('phase 576 duration-balanced shards', () {
    String f(String n) => 'integration_test/${n}_test.dart';
    String timingsJson(Map<String, Object?> flows, {Object? version = 1}) =>
        jsonEncode({
          'version': version,
          'source_runs': [46145907843],
          'flows': flows,
        });

    // 10 flows: testWidgets count vs measured seconds deliberately disagree
    // (`slow` has 1 testWidgets but runs 600 s; `many` has 12 but runs 60 s).
    final counts = {
      f('slow'): 1, f('many'): 12, f('a'): 4, f('b'): 4, f('c'): 3, //
      f('d'): 3, f('e'): 2, f('g'): 2, f('h'): 1, f('new'): 5,
    };
    final seconds = {
      f('slow'): 600, f('many'): 60, f('a'): 200, f('b'): 180, f('c'): 150,
      f('d'): 90, f('e'): 100, f('g'): 40, f('h'): 30, // `new` untimed
    };

    group('shardWeights (D2)', () {
      test('timed flows weigh their seconds; an untimed one weighs count x '
          'median(seconds per testWidgets)', () {
        final w = gen.shardWeights(counts, seconds);
        for (final e in seconds.entries) {
          expect(w[e.key], e.value, reason: e.key);
        }
        // s/testWidgets: 600 5 50 45 50 30 50 20 30 -> median 45; 5 x 45.
        expect(w[f('new')], 225);
        expect(w.keys.toSet(), counts.keys.toSet());
      });

      test('no timings -> testWidgets counts (the behaviour before 576)', () {
        expect(gen.shardWeights(counts, null), counts);
      });

      test('stale keys are ignored with a warning; all stale = count-only', () {
        final warnings = <String>[];
        final w = gen.shardWeights(counts, {
          f('renamed_away'): 300,
        }, warn: warnings.add);
        expect(w, counts);
        expect(warnings, [contains('integration_test/renamed_away_test.dart')]);
        warnings.clear();
        gen.shardWeights(counts, {
          ...seconds,
          f('gone'): 5,
        }, warn: warnings.add);
        expect(warnings.where((m) => m.startsWith('timing for')), hasLength(1));
      });

      test('warningLine: ::warning:: prefix only on GitHub Actions', () {
        expect(
          gen.warningLine('x', ci: true),
          '::warning::gen_integration_entry: warning: x',
        );
        expect(
          gen.warningLine('x', ci: false),
          'gen_integration_entry: warning: x',
        );
      });

      group('untimed share warning (phase 592 R3)', () {
        // One timed flow fixes the rate (s per testWidgets); `x` is untimed.
        List<String> run(int timedCount, int timedSeconds, int xCount) {
          final warnings = <String>[];
          gen.shardWeights(
            {f('a'): timedCount, f('x'): xCount},
            {f('a'): timedSeconds},
            warn: warnings.add,
          );
          return warnings;
        }

        test('4 % untimed -> no warning', () {
          expect(run(24, 96, 1), isEmpty); // rate 4: 4 s of 100 s
        });

        test('exactly 5 % untimed -> no warning (> not >=)', () {
          expect(run(19, 95, 1), isEmpty); // rate 5: 5 s of 100 s
        });

        test('6 % untimed -> exactly one warning with the exact text', () {
          expect(run(47, 94, 3), [
            'IT timings stale: 1/2 flows untimed (6 s of 100 s, 6.0 %) - '
                'refresh tool/ci/affected_tests/it_timings.json '
                '(docs/ci/emulator-integration.md#integration-shards-timings-refresh)',
          ]);
        });

        test('all flows timed -> no warning', () {
          final warnings = <String>[];
          gen.shardWeights(
            {f('a'): 2, f('b'): 3},
            {f('a'): 10, f('b'): 20},
            warn: warnings.add,
          );
          expect(warnings, isEmpty);
        });
      });

      test('even number of rates: median = mean of the two middle', () {
        final w = gen.shardWeights(
          {f('x'): 1, f('y'): 1, f('z'): 2},
          {f('x'): 10, f('y'): 21},
        );
        expect(w[f('z')], 31); // 2 x 15.5
      });
    });

    test('golden partition of the 10-flow fixture: LPT by SECONDS into 8 '
        'shards', () {
      final bins = gen.partitionShards(gen.shardWeights(counts, seconds), 8);
      expect(bins, [
        [f('slow')],
        [f('new')],
        [f('a')],
        [f('b')],
        [f('c')],
        [f('e')],
        [f('d'), f('h')],
        [f('g'), f('many')],
      ]);
    });

    test('determinism: the partition does not depend on map insertion order, '
        'ties included, and the same input twice is the same partition', () {
      // Every weight tied in pairs, so only the name tie-break orders them.
      final tied = {
        for (final n in ['k', 'b', 'q', 'a', 'z', 'm', 'c', 'y', 'd', 'x'])
          f(n): n.compareTo('m') < 0 ? 7 : 3,
      };
      final reversed = Map.fromEntries(tied.entries.toList().reversed);
      final once = gen.partitionShards(tied, 8);
      expect(gen.partitionShards(tied, 8), once);
      expect(gen.partitionShards(reversed, 8), once);
      expect(once, [
        [f('a')],
        [f('b')],
        [f('c')],
        [f('d')],
        [f('k')],
        [f('m'), f('y')],
        [f('q'), f('z')],
        [f('x')],
      ]);
    });

    test('golden partition with NO timings is the count partition (today)', () {
      final bins = gen.partitionShards(gen.shardWeights(counts, null), 8);
      expect(bins, [
        [f('many')],
        [f('new')],
        [f('a')],
        [f('b')],
        [f('c')],
        [f('d')],
        [f('e'), f('h')],
        [f('g'), f('slow')],
      ]);
    });

    group('parseTimings (D1/D3)', () {
      test('a valid file parses to path -> seconds', () {
        expect(gen.parseTimings(timingsJson({f('a'): 3})), {f('a'): 3});
        expect(gen.parseTimings(timingsJson({})), isEmpty);
      });
      final bad = <String, String>{
        'bad JSON': '{"version": 1,',
        'not an object': '[]',
        'wrong version': timingsJson({f('a'): 3}, version: 2),
        'version as string': timingsJson({f('a'): 3}, version: '1'),
        'zero seconds': timingsJson({f('a'): 0}),
        'negative seconds': timingsJson({f('a'): -4}),
        'fractional seconds': timingsJson({f('a'): 1.5}),
        'string seconds': timingsJson({f('a'): '3'}),
        'nested path key': timingsJson({'integration_test/x/a_test.dart': 3}),
        'non-flow key': timingsJson({'lib/a.dart': 3}),
        'flows not a map': jsonEncode({
          'version': 1,
          'source_runs': <int>[],
          'flows': <int>[],
        }),
        'missing source_runs': jsonEncode({
          'version': 1,
          'flows': <String, int>{},
        }),
        'unknown key': jsonEncode({
          'version': 1,
          'source_runs': <int>[],
          'flows': <String, int>{},
          'extra': 1,
        }),
      };
      for (final e in bad.entries) {
        test('malformed: ${e.key} -> FormatException', () {
          expect(() => gen.parseTimings(e.value), throwsFormatException);
        });
      }
    });

    group('CLI --shard K/8', () {
      late Directory r;
      setUp(() {
        r = Directory.systemTemp.createTempSync('gen_576_');
        final b = StringBuffer();
        for (final path in counts.keys) {
          final n = p.basenameWithoutExtension(path);
          b.writeln("import '$n.dart' as ${n.replaceFirst('_test', '')};");
          File(p.join(r.path, path))
            ..createSync(recursive: true)
            ..writeAsStringSync(
              "void main() {\n${"  testWidgets('t', (t) async {});\n" * counts[path]!}}\n",
            );
        }
        File(p.join(r.path, gen.allTestsFile)).writeAsStringSync('$b');
      });
      tearDown(() => r.deleteSync(recursive: true));

      File timings() => File(p.join(r.path, gen.timingsFile));
      File out() =>
          File(p.join(r.path, 'integration_test', 'ci_shard_tests.dart'));

      ProcessResult shard(int k) =>
          Process.runSync(Platform.resolvedExecutable, [
            p.join(pkg, 'bin', 'gen_integration_entry.dart'),
            '--shard',
            '$k/8',
            '--repo',
            r.path,
          ]);

      List<String> groupsOf(String src) => [
        for (final m in RegExp(r"group\('([a-z0-9_]+)'").allMatches(src))
          'integration_test/${m.group(1)}_test.dart',
      ];

      /// Runs all 8 shards; each must succeed. Returns the shards' flows.
      List<List<String>> all() => [
        for (var k = 1; k <= 8; k++)
          () {
            final g = shard(k);
            expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
            expect('${g.stdout}'.split('\n').first, 'entry=shard');
            return groupsOf(out().readAsStringSync());
          }(),
      ];

      test('timings present: the 8 shards are the seconds golden, every flow '
          'exactly once; header + stderr name the seconds', () {
        timings()
          ..createSync(recursive: true)
          ..writeAsStringSync(timingsJson(seconds));
        final bins = all();
        final flat = [for (final b in bins) ...b];
        expect(flat.length, counts.length, reason: 'a flow twice or missing');
        expect(flat.toSet(), counts.keys.toSet());
        expect(bins, gen.partitionShards(gen.shardWeights(counts, seconds), 8));
        expect(bins.first, [f('slow')]);
        expect(
          out().readAsStringSync(),
          contains('balanced by measured seconds (9/10 flows timed)'),
        );
        final g = shard(1);
        expect('${g.stderr}', contains('seconds per shard: 600 225 200 180'));
        expect('${g.stdout}', contains('tests=1'));
      });

      test('no timings file: the count partition, header unchanged', () {
        final bins = all();
        expect(bins, gen.partitionShards(counts, 8));
        expect(
          out().readAsStringSync(),
          contains('balanced by testWidgets count'),
        );
      });

      test('a stale timing key: exit 0 with a stderr warning', () {
        timings()
          ..createSync(recursive: true)
          ..writeAsStringSync(timingsJson({...seconds, f('renamed'): 70}));
        final g = shard(1);
        expect(g.exitCode, 0, reason: '${g.stderr}');
        expect(
          '${g.stderr}',
          contains('warning: timing for integration_test/renamed_test.dart'),
        );
      });

      final malformed = {
        'bad JSON': 'not json',
        'wrong version': timingsJson(seconds, version: 2),
        'a 0 value': timingsJson({...seconds, f('a'): 0}),
      };
      for (final e in malformed.entries) {
        test('malformed timings (${e.key}): entry=error, exit 1, no entry '
            'file, even over a stale one', () {
          timings()
            ..createSync(recursive: true)
            ..writeAsStringSync(e.value);
          out().writeAsStringSync('stale');
          final g = shard(3);
          expect(g.exitCode, 1);
          expect('${g.stdout}'.trim(), 'entry=error');
          expect('${g.stderr}', contains('it_timings.json is malformed'));
          expect(out().existsSync(), isFalse);
        });
      }

      test('a directory at the timings path fails closed too', () {
        Directory(timings().path).createSync(recursive: true);
        final g = shard(1);
        expect(g.exitCode, 1);
        expect('${g.stdout}'.trim(), 'entry=error');
      });
    });

    // Acceptance (576): replay the committed timings over the REAL flows.
    test('offline replay: committed it_timings.json predicts a max-min shard '
        'spread <= 4 min', () {
      final timingsPath = p.join(appRoot, gen.timingsFile);
      if (!File(timingsPath).existsSync()) {
        markTestSkipped('$timingsPath not committed yet');
        return;
      }
      final real = <String, int>{
        for (final n in gen.partFlows(
          File(p.join(appRoot, gen.allTestsFile)).readAsStringSync(),
        ))
          'integration_test/$n': gen.testWidgetsCount(
            File(p.join(appRoot, 'integration_test', n)).readAsStringSync(),
          ),
      };
      final w = gen.shardWeights(real, gen.loadTimings(appRoot));
      final loads = [
        for (final b in gen.partitionShards(w, gen.integrationShards))
          b.fold<int>(0, (s, x) => s + w[x]!),
      ]..sort();
      expect(
        loads.last - loads.first,
        lessThanOrEqualTo(240),
        reason: 'seconds per shard: $loads',
      );
    }, skip: haveApp ? false : 'not inside the beautica-mobile tree');

    test('REAL all_tests.dart + a timings file naming EVERY flow: the 8 CLI '
        'shards hold every flow exactly once, by seconds, and a second run '
        'writes byte-identical entries', () {
      // A copy of the real flow set (the CLI reads <repo>/all_tests.dart, the
      // flow files and <repo>/it_timings.json; symlinks are refused).
      final r = Directory.systemTemp.createTempSync('gen_576_real_');
      addTearDown(() => r.deleteSync(recursive: true));
      final allSrc = File(p.join(appRoot, gen.allTestsFile)).readAsStringSync();
      final names = gen.partFlows(allSrc).toList()..sort();
      expect(names.length, greaterThan(gen.integrationShards * 10));
      File(p.join(r.path, gen.allTestsFile))
        ..createSync(recursive: true)
        ..writeAsStringSync(allSrc);
      final counts = <String, int>{};
      for (final n in names) {
        final src = File(
          p.join(appRoot, 'integration_test', n),
        ).readAsStringSync();
        File(p.join(r.path, 'integration_test', n)).writeAsStringSync(src);
        counts['integration_test/$n'] = gen.testWidgetsCount(src);
      }
      // Deterministic, varied, tie-heavy seconds unrelated to the counts.
      final seconds = {
        for (final (i, n) in names.indexed)
          'integration_test/$n': 20 + (i * 37) % 300,
      };
      File(p.join(r.path, gen.timingsFile))
        ..createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            'version': 1,
            'source_runs': [1],
            'flows': seconds,
          }),
        );
      final out = File(
        p.join(r.path, 'integration_test', 'ci_shard_tests.dart'),
      );
      List<String> pass() => [
        for (var k = 1; k <= gen.integrationShards; k++)
          () {
            final g = Process.runSync(Platform.resolvedExecutable, [
              p.join(pkg, 'bin', 'gen_integration_entry.dart'),
              '--shard',
              '$k/${gen.integrationShards}',
              '--repo',
              r.path,
            ]);
            expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
            expect('${g.stderr}', isNot(contains('warning')));
            return out.readAsStringSync();
          }(),
      ];
      final first = pass();
      final bins = [
        for (final src in first)
          [
            for (final m in RegExp(r"group\('([A-Za-z0-9_]+)'").allMatches(src))
              'integration_test/${m.group(1)}_test.dart',
          ],
      ];
      final flat = [for (final b in bins) ...b];
      expect(flat.length, names.length, reason: 'a flow twice or missing');
      expect(flat.toSet(), counts.keys.toSet());
      expect(bins.every((b) => b.isNotEmpty), isTrue);
      for (final src in first) {
        expect(
          src,
          contains(
            'balanced by measured seconds '
            '(${names.length}/${names.length} flows timed)',
          ),
        );
      }
      expect(bins, gen.partitionShards(seconds, gen.integrationShards));
      final loads = [
        for (final b in bins) b.fold<int>(0, (s, x) => s + seconds[x]!),
      ]..sort();
      // LPT bound: the spread never exceeds the heaviest single flow.
      expect(
        loads.last - loads.first,
        lessThanOrEqualTo(seconds.values.reduce((a, b) => a > b ? a : b)),
        reason: 'seconds per shard: $loads',
      );
      expect(pass(), first, reason: 'same input -> same entries');
    }, skip: haveApp ? false : 'not inside the beautica-mobile tree');
  });

  // Phase 592: the COMMITTED it_timings.json against the REAL flow set.
  group('committed it_timings.json (phase 592)', () {
    late Map<String, int> real;
    late Map<String, int> committed;
    // Fully timed set for the CLI cases: real seconds where present, a fixed
    // 60 s for a flow missing from the file, so only the first test reports a
    // stale committed file.
    late Map<String, int> base;

    setUp(() {
      real = <String, int>{
        for (final n in gen.partFlows(
          File(p.join(appRoot, gen.allTestsFile)).readAsStringSync(),
        ))
          'integration_test/$n': gen.testWidgetsCount(
            File(p.join(appRoot, 'integration_test', n)).readAsStringSync(),
          ),
      };
      committed = gen.loadTimings(appRoot) ?? {};
      // The 60 s fill also feeds the median rate of untimed weights; harmless:
      // a missing key only occurs when test 1 is already red, and tests 2-3
      // assert counts and warnings, not weights.
      base = {for (final f in real.keys) f: committed[f] ?? 60};
    });

    test('every collected flow is timed (no stale warning, no orphan key) '
        'and the real max shard is <= 1049 s', () {
      final warnings = <String>[];
      final w = gen.shardWeights(real, committed, warn: warnings.add);
      final loads = [
        for (final b in gen.partitionShards(w, gen.integrationShards))
          b.fold<int>(0, (s, x) => s + w[x]!),
      ];
      expect(committed, isNotEmpty, reason: 'it_timings.json not committed');
      expect(
        real.keys.where((f) => !committed.containsKey(f)).toList()..sort(),
        isEmpty,
        reason: 'flow(s) with no timing: refresh it_timings.json',
      );
      expect(warnings, isEmpty);
      expect(
        loads.reduce((a, b) => a > b ? a : b),
        lessThanOrEqualTo(1049),
        reason: 'seconds per shard: $loads',
      );
    }, skip: haveApp ? false : 'not inside the beautica-mobile tree');

    group('CLI on a temp copy', () {
      late Directory r;

      setUp(() {
        r = Directory.systemTemp.createTempSync('gen_592_');
        File(p.join(r.path, gen.allTestsFile))
          ..createSync(recursive: true)
          ..writeAsStringSync(
            File(p.join(appRoot, gen.allTestsFile)).readAsStringSync(),
          );
        for (final f in real.keys) {
          File(p.join(r.path, f))
            ..createSync(recursive: true)
            ..writeAsStringSync(File(p.join(appRoot, f)).readAsStringSync());
        }
      });
      tearDown(() => r.deleteSync(recursive: true));

      ProcessResult shard1(Map<String, int> timings) {
        File(p.join(r.path, gen.timingsFile))
          ..createSync(recursive: true)
          ..writeAsStringSync(
            jsonEncode({
              'version': 1,
              'source_runs': [1],
              'flows': timings,
            }),
          );
        return Process.runSync(Platform.resolvedExecutable, [
          p.join(pkg, 'bin', 'gen_integration_entry.dart'),
          '--shard',
          '1/${gen.integrationShards}',
          '--repo',
          r.path,
        ]);
      }

      test(
        'deleting one flow key yields N-1/N timed and no stale warning',
        () {
          final n = real.length;
          final smallest =
              (base.keys.toList()..sort((a, b) => base[a]!.compareTo(base[b]!)))
                  .first;
          final g = shard1({...base}..remove(smallest));
          expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
          expect('${g.stderr}', contains('(${n - 1}/$n flows timed)'));
          expect('${g.stderr}', isNot(contains('IT timings stale')));
        },
        skip: haveApp ? false : 'not inside the beautica-mobile tree',
      );

      test('deleting enough keys to pass 5 % of the weight yields exactly one '
          'stale warning', () {
        // Untimed flows weigh count x median rate: cut the biggest counts
        // until the generator itself would warn.
        final byCount = real.keys.toList()
          ..sort((a, b) => real[b]!.compareTo(real[a]!));
        final cut = <String>[];
        List<String> warns() {
          final w = <String>[];
          gen.shardWeights(
            real,
            {...base}..removeWhere((k, _) => cut.contains(k)),
            warn: w.add,
          );
          return w;
        }

        while (warns().isEmpty) {
          if (cut.length == byCount.length) {
            fail(
              'generator never emitted the stale warning — untimedWarnShare '
              'too high?',
            );
          }
          cut.add(byCount[cut.length]);
        }
        // Pin the threshold independently of the generator's constant: the
        // loop above adapts to it, so assert the untimed share it stopped at.
        final cw = gen.shardWeights(
          real,
          {...base}..removeWhere((k, _) => cut.contains(k)),
        );
        final share =
            cut.fold<int>(0, (a, f) => a + cw[f]!) /
            cw.values.fold<int>(0, (a, b) => a + b);
        expect(share, greaterThan(0.05), reason: 'cut share $share');
        expect(share, lessThan(0.2), reason: 'cut share $share');
        final g = shard1({...base}..removeWhere((k, _) => cut.contains(k)));
        expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
        expect(
          RegExp('IT timings stale').allMatches('${g.stderr}'),
          hasLength(1),
        );
        expect('${g.stderr}', contains('${cut.length}/${real.length} flows'));
      }, skip: haveApp ? false : 'not inside the beautica-mobile tree');
    });
  });

  group('ledger guard', () {
    test(
      '--all entry == flows of all_tests_part1 U all_tests_part2',
      () {
        final out = p.join(
          Directory.systemTemp.createTempSync('gen_ledger_').path,
          'selection.json',
        );
        addTearDown(
          () => Directory(p.dirname(out)).deleteSync(recursive: true),
        );
        expect(
          selector.run([
            '--all',
            '--repo',
            appRoot,
            '--rules',
            p.join(pkg, 'rules.yaml'),
            '--out',
            out,
          ]),
          0,
        );
        final d = gen.decide(
          selectionJson: File(out)
              .readAsStringSync()
              .replaceFirst('"mode": "full"', '"mode": "selective"')
              .replaceFirst('"mode":"full"', '"mode":"selective"'),
          partSources: [
            for (final f in gen.partFiles)
              File(p.join(appRoot, f)).readAsStringSync(),
          ],
          forceSelected: true,
        );
        expect(d.entry, 'selected');
        expect(d.source, isNot(contains('__ci_done')));
        final generated = RegExp(
          r"^import '([A-Za-z0-9_]+_test\.dart)'",
          multiLine: true,
        ).allMatches(d.source!).map((m) => m.group(1)!).toSet();
        final inParts = <String>{
          for (final f in gen.partFiles)
            ...gen.partFlows(File(p.join(appRoot, f)).readAsStringSync()),
        };
        expect(
          generated.difference(inParts),
          isEmpty,
          reason:
              'flow(s) on disk but in NEITHER all_tests_part1 nor part2: '
              '${(generated.difference(inParts).toList()..sort()).join(', ')}',
        );
        expect(
          inParts.difference(generated),
          isEmpty,
          reason: 'part imports with no flow file on disk',
        );
      },
      skip: haveApp ? false : 'not inside the beautica-mobile tree',
    );
  });

  // Phase 603 WP6: the host tier flags (--binding fake / --exclude / --only).
  group('603 WP6 host tier flags', () {
    late Directory r;
    const flows = [
      'a_flow',
      'b_flow',
      'c_test',
      'd_flow',
      'e_flow',
      'f_flow',
      'g_flow',
    ];
    setUp(() {
      r = Directory.systemTemp.createTempSync('gen_603_');
      final b = StringBuffer();
      for (final n in flows) {
        final base = n.endsWith('_test') ? n : '${n}_test';
        b.writeln("import '$base.dart' as $n;");
        File(p.join(r.path, 'integration_test', '$base.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync(
            "void main() {\n  testWidgets('t', (t) async {});\n}\n",
          );
      }
      File(p.join(r.path, gen.allTestsFile)).writeAsStringSync('$b');
    });
    tearDown(() => r.deleteSync(recursive: true));

    String path(String n) =>
        'integration_test/${n.endsWith('_test') ? n : '${n}_test'}.dart';
    String flowFile(String n) => p.basename(path(n));
    File host(String name) => File(p.join(r.path, 'test_host', name));
    File excludeList(String body) =>
        File(p.join(r.path, 'exclude.txt'))..writeAsStringSync(body);

    ProcessResult run(List<String> args) =>
        Process.runSync(Platform.resolvedExecutable, [
          p.join(pkg, 'bin', 'gen_integration_entry.dart'),
          '--repo',
          r.path,
          ...args,
        ]);

    List<String> groupsOf(String src) => [
      for (final m in RegExp(
        r"^  group\('([a-z0-9_]+)'",
        multiLine: true,
      ).allMatches(src))
        m.group(1)!,
    ];

    test('parseExcludeList: names or paths, comments and blanks skipped, bad '
        'or duplicate entries refused', () {
      expect(
        gen.parseExcludeList(
          '# why: x\n\na_flow_test.dart  # trailing\nintegration_test/b_flow_test.dart\n',
        ),
        [
          'integration_test/a_flow_test.dart',
          'integration_test/b_flow_test.dart',
        ],
      );
      for (final bad in [
        'nope.dart',
        'a/b_test.dart',
        'a_test.dart\na_test.dart',
      ]) {
        expect(
          () => gen.parseExcludeList(bad),
          throwsFormatException,
          reason: bad,
        );
      }
    });

    test('the fake aggregator: ../integration_test imports, ensureE2eBinding '
        'first, fails closed on the live binding, no direct live init', () {
      final out = gen.renderEntry([path('a_flow'), path('b_flow')], fake: true);
      expect(
        out,
        contains("import '../integration_test/a_flow_test.dart' as a;"),
      );
      expect(
        out,
        contains(
          "import '../integration_test/support/app_harness.dart' show ensureE2eBinding;",
        ),
      );
      expect(out, contains('  ensureE2eBinding();'));
      expect(out, contains('is IntegrationTestWidgetsFlutterBinding'));
      expect(out, contains('throw StateError('));
      expect(
        out,
        isNot(
          contains('IntegrationTestWidgetsFlutterBinding.ensureInitialized'),
        ),
      );
      expect(
        out.indexOf('ensureE2eBinding();'),
        lessThan(out.indexOf("group('a_flow'")),
      );
      // The default stays the live aggregator.
      final live = gen.renderEntry([path('a_flow')]);
      expect(
        live,
        contains('IntegrationTestWidgetsFlutterBinding.ensureInitialized();'),
      );
      expect(live, isNot(contains('ensureE2eBinding')));
    });

    test(
      '--shard K/N without the new flags is the unchanged live aggregator',
      () {
        final g = run(['--shard', '1/2']);
        expect(g.exitCode, 0, reason: '${g.stderr}');
        final src = File(
          p.join(r.path, 'integration_test', 'ci_shard_tests.dart'),
        ).readAsStringSync();
        expect(
          src,
          contains('IntegrationTestWidgetsFlutterBinding.ensureInitialized();'),
        );
        expect(src, isNot(contains('ensureE2eBinding')));
        expect(host('host_shard_1_test.dart').existsSync(), isFalse);
      },
    );

    test(
      '--binding fake --exclude: shards go to test_host/, the exclude list '
      'drops exactly its files, K/N shards + excluded = every flow, once',
      () {
        final ex = excludeList(
          '# why: fixture\nb_flow_test.dart\nc_test.dart\n',
        );
        final seen = <String>[];
        for (var k = 1; k <= 3; k++) {
          final g = run([
            '--shard',
            '$k/3',
            '--binding',
            'fake',
            '--exclude',
            ex.path,
          ]);
          expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
          expect('${g.stdout}'.split('\n').first, 'entry=shard');
          seen.addAll(
            groupsOf(host('host_shard_${k}_test.dart').readAsStringSync()),
          );
        }
        expect(seen..sort(), [
          'a_flow',
          'd_flow',
          'e_flow',
          'f_flow',
          'g_flow',
        ]);
        expect(seen.toSet(), hasLength(seen.length));
        expect({
          ...seen.map((g) => '${g}_test.dart'),
          'b_flow_test.dart',
          'c_test.dart',
        }, flows.map(flowFile).toSet());
      },
    );

    test(
      '--exclude refusals: a stale name, a malformed or duplicated entry, '
      'and --exclude / --only without --binding fake all exit 1 with entry=error',
      () {
        for (final body in [
          'gone_flow_test.dart\n',
          'bogus\n',
          'a_flow_test.dart\na_flow_test.dart\n',
        ]) {
          final g = run([
            '--shard',
            '1/2',
            '--binding',
            'fake',
            '--exclude',
            excludeList(body).path,
          ]);
          expect(g.exitCode, 1, reason: body);
          expect('${g.stdout}', contains('entry=error'));
          expect(
            host('host_shard_1_test.dart').existsSync(),
            isFalse,
            reason: body,
          );
        }
        final ex = excludeList('b_flow_test.dart\n');
        expect(run(['--shard', '1/2', '--exclude', ex.path]).exitCode, 1);
        expect(run(['--only', 'a_flow_test.dart']).exitCode, 1);
        expect(
          run([
            '--shard',
            '1/2',
            '--only',
            'a_flow_test.dart',
            '--binding',
            'fake',
          ]).exitCode,
          1,
        );
        expect(
          run(['--only', 'nope_test.dart', '--binding', 'fake']).exitCode,
          1,
        );
      },
    );

    // 603 WP10: the emulator lane of a required-host-tier PR (live binding, smoke + exclude lists).
    test('--include (live binding): K/N shards of the UNION of the lists, '
        'nothing else, each flow once', () {
      final smoke = File(p.join(r.path, 'smoke.txt'))
        ..writeAsStringSync('# why: fixture\nb_flow_test.dart\nc_test.dart\n');
      final ex = excludeList('c_test.dart\nf_flow_test.dart\n');
      final seen = <String>[];
      for (var k = 1; k <= 2; k++) {
        final g = run([
          '--shard',
          '$k/2',
          '--include',
          smoke.path,
          '--include',
          ex.path,
        ]);
        expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
        expect('${g.stdout}'.split('\n').first, 'entry=shard');
        final src = File(
          p.join(r.path, 'integration_test', 'ci_shard_tests.dart'),
        ).readAsStringSync();
        expect(src, contains('NARROWED'));
        seen.addAll(groupsOf(src));
      }
      expect(seen..sort(), ['b_flow', 'c', 'f_flow']);
      // No --include: the FULL suite, byte-identical header as before.
      final full = run(['--shard', '1/2']);
      expect(full.exitCode, 0);
      final fsrc = File(
        p.join(r.path, 'integration_test', 'ci_shard_tests.dart'),
      ).readAsStringSync();
      expect(fsrc, isNot(contains('NARROWED')));
      expect(fsrc, contains('FULL integration suite'));
    });

    test('--include refusals fail closed (exit 1, entry=error, no stale '
        'entry): unreadable / malformed / unknown-flow / empty list, '
        '--only together, no --shard', () {
      final entry = File(
        p.join(r.path, 'integration_test', 'ci_shard_tests.dart'),
      );
      var n = 0;
      File ok(String body) =>
          File(p.join(r.path, 'inc${n++}.txt'))..writeAsStringSync(body);
      for (final args in <List<String>>[
        ['--include', p.join(r.path, 'missing.txt')],
        ['--include', ok('bogus\n').path],
        ['--include', ok('gone_flow_test.dart\n').path],
        ['--include', ok('# nothing\n').path],
        [
          '--include',
          ok('a_flow_test.dart\n').path,
          '--only',
          'a_flow_test.dart',
        ],
      ]) {
        entry.writeAsStringSync("group('stale', s.main);");
        final g = run([
          if (!args.contains('--only')) ...['--shard', '1/2'],
          ...args,
          if (args.contains('--only')) ...['--binding', 'fake'],
        ]);
        expect(g.exitCode, 1, reason: '$args ${g.stdout}');
        expect('${g.stdout}', contains('entry=error'));
        // --only writes test_host/host_flow_test.dart, never the live shard entry.
        if (!args.contains('--only')) {
          expect(entry.existsSync(), isFalse, reason: '$args');
        }
      }
      // `--include` without --shard / --only is the fail-safe usage error (never a smaller run).
      final u = run(['--include', ok('a_flow_test.dart\n').path]);
      expect('${u.stdout}', contains('entry=parts'));
    });

    test('--only writes just that flow (ignores --exclude); --binding fake '
        'without --shard / --only is the fail-safe usage error', () {
      final ex = excludeList('a_flow_test.dart\n');
      final g = run([
        '--only',
        'a_flow_test.dart',
        '--binding',
        'fake',
        '--exclude',
        ex.path,
      ]);
      expect(g.exitCode, 0, reason: '${g.stderr}');
      expect('${g.stdout}', contains('count=1'));
      expect(groupsOf(host('host_flow_test.dart').readAsStringSync()), [
        'a_flow',
      ]);
      final u = run(['--binding', 'fake']);
      expect('${u.stdout}', contains('entry=parts'));
    });

    test(
      'REAL tree: host shards 1..4 + host_exclude_flows.txt = every flow of '
      'all_tests.dart exactly once; every listed file exists and says why',
      () {
        final exList = File(
          p.join(appRoot, 'tool', 'ci', 'host_exclude_flows.txt'),
        );
        final smoke = File(
          p.join(appRoot, 'tool', 'ci', 'device_smoke_flows.txt'),
        );
        final all = gen.partFlows(
          File(p.join(appRoot, gen.allTestsFile)).readAsStringSync(),
        );
        final excluded = gen
            .parseExcludeList(exList.readAsStringSync())
            .map(p.basename)
            .toSet();
        final tmp = Directory.systemTemp.createTempSync('gen_603_real_');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final seen = <String>[];
        for (var k = 1; k <= 4; k++) {
          final out = p.join(tmp.path, 'host_shard_${k}_test.dart');
          final g = Process.runSync(Platform.resolvedExecutable, [
            p.join(pkg, 'bin', 'gen_integration_entry.dart'),
            '--shard',
            '$k/4',
            '--binding',
            'fake',
            '--exclude',
            exList.path,
            '--repo',
            appRoot,
            '--out',
            out,
          ]);
          expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
          seen.addAll(
            groupsOf(File(out).readAsStringSync()).map((n) => '${n}_test.dart'),
          );
        }
        expect(
          seen.toSet(),
          hasLength(seen.length),
          reason: 'a flow in two shards',
        );
        expect(
          {...seen, ...excluded},
          all,
          reason: 'a flow in no shard and not excluded',
        );
        expect(excluded, isNotEmpty);
        expect(excluded.every(all.contains), isTrue);
        for (final f in [exList, smoke]) {
          final lines = f.readAsLinesSync();
          expect(
            lines.any((l) => l.startsWith('# why:')),
            isTrue,
            reason: f.path,
          );
          final names = gen
              .parseExcludeList(f.readAsStringSync())
              .map(p.basename);
          expect(names.every(all.contains), isTrue, reason: f.path);
        }
        expect(
          excluded,
          contains('owner_master_client_visibility_flow_test.dart'),
        );
      },
      skip: haveApp ? false : 'not inside the beautica-mobile tree',
    );
  });
}
