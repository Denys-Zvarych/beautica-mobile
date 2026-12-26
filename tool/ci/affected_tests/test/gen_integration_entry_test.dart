import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../bin/gen_integration_entry.dart' as gen;

/// Phase 401 / 603 / 692: the integration aggregator generator.
void main() {
  final pkg = Directory.current.path;
  final appRoot = p.normalize(p.join(pkg, '..', '..', '..'));
  final haveApp = File(
    p.join(appRoot, 'integration_test', 'all_tests.dart'),
  ).existsSync();
  String ip(String n) => 'integration_test/$n';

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
  });

  group('--shard: dealt by testWidgets (phase 692 D4, R18)', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('gen_ie_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    File entry() =>
        File(p.join(tmp.path, 'integration_test', 'ci_shard_tests.dart'));

    /// [flows]: group name -> number of testWidgets.
    void repo(Map<String, int> flows) {
      final b = StringBuffer();
      for (final e in flows.entries) {
        b.writeln("import '${e.key}_test.dart' as ${e.key};");
        File(p.join(tmp.path, 'integration_test', '${e.key}_test.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync("testWidgets('t', (t) async {});\n" * e.value);
      }
      File(p.join(tmp.path, gen.allTestsFile)).writeAsStringSync('$b');
    }

    ProcessResult runGen(List<String> args) =>
        Process.runSync(Platform.resolvedExecutable, [
          p.join(pkg, 'bin', 'gen_integration_entry.dart'),
          '--repo',
          tmp.path,
          ...args,
        ]);

    List<String> groupsOf(String src) => [
      for (final m in RegExp(
        r"^  group\('([a-z0-9_]+)'",
        multiLine: true,
      ).allMatches(src))
        m.group(1)!,
    ];

    test('the flow with the most testWidgets leads; file size is ignored', () {
      repo({'a': 9, 'b': 3, 'c': 3, 'd': 2, 'e': 1});
      // A big file with one test weighs 1.
      File(
        p.join(tmp.path, 'integration_test', 'e_test.dart'),
      ).writeAsStringSync('//${'x' * 5000}\n', mode: FileMode.append);
      final shards = <List<String>>[];
      for (var k = 1; k <= 2; k++) {
        final g = runGen(['--shard', '$k/2']);
        expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
        shards.add(groupsOf(entry().readAsStringSync()));
      }
      expect(shards, [
        ['a'],
        ['b', 'c', 'd', 'e'],
      ]);
      expect(entry().readAsStringSync(), contains('balanced by testWidgets'));
    });

    test('the shard count is the N it is given (12 shards of 12 flows)', () {
      repo({for (var i = 0; i < 12; i++) 'f$i': 1 + i});
      final seen = <String>[];
      for (var k = 1; k <= 12; k++) {
        final g = runGen(['--shard', '$k/12']);
        expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
        seen.addAll(groupsOf(entry().readAsStringSync()));
      }
      expect(seen.toSet(), hasLength(12));
      expect(seen, hasLength(12));
    });

    test('a timings file is ignored (no timings, no cache)', () {
      repo({'a': 9, 'b': 1});
      File(p.join(tmp.path, 'tool', 'ci', 'affected_tests', 'it_timings.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync('{not json');
      expect(runGen(['--shard', '1/2']).exitCode, 0);
      expect(groupsOf(entry().readAsStringSync()), ['a']);
    });

    test('--include takes a list of bare names (ci_shards emu-flows.txt)', () {
      repo({'a': 1, 'b': 1, 'c': 1});
      final list = File(p.join(tmp.path, 'emu-flows.txt'))
        ..writeAsStringSync('a_test.dart\nc_test.dart\n');
      final g = runGen(['--shard', '1/1', '--include', list.path]);
      expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
      expect(groupsOf(entry().readAsStringSync()), ['a', 'c']);
    });

    test('S1: a symlink at the entry is replaced, never written through', () {
      repo({'a': 1});
      final outside = File(p.join(tmp.path, 'outside', 'precious.txt'))
        ..createSync(recursive: true)
        ..writeAsStringSync('precious');
      Link(entry().path).createSync(outside.path);
      expect(runGen(['--shard', '1/1']).exitCode, 0);
      expect(outside.readAsStringSync(), 'precious');
      expect(
        FileSystemEntity.typeSync(entry().path, followLinks: false),
        FileSystemEntityType.file,
      );
    });

    test('S1: a DIRECTORY at the entry path is replaced', () {
      repo({'a': 1});
      Directory(entry().path).createSync(recursive: true);
      expect(runGen(['--shard', '1/1']).exitCode, 0);
      expect(entry().existsSync(), isTrue);
    });

    test('a symlinked parent never receives the entry; a write failure is '
        'entry=error', () {
      repo({'a': 1});
      final real = Directory(p.join(tmp.path, 'real_it'))..createSync();
      Link(p.join(tmp.path, 'linkdir')).createSync(real.path);
      for (final out in ['linkdir/x.dart', 'no/such/dir/x.dart']) {
        final g = runGen(['--shard', '1/1', '--out', p.join(tmp.path, out)]);
        expect(g.exitCode, 1, reason: out);
        expect('${g.stdout}'.trim(), 'entry=error', reason: out);
      }
      expect(real.listSync(), isEmpty);
    });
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
      // `--include` without --shard / --only is a usage error (never a smaller run).
      final u = run(['--include', ok('a_flow_test.dart\n').path]);
      expect('${u.stdout}', contains('entry=error'));
    });

    test('--only writes just that flow (ignores --exclude); --binding fake '
        'without --shard / --only is a usage error', () {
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
      expect('${u.stdout}', contains('entry=error'));
    });

    test(
      'REAL tree: host shards 1..2 + host_exclude_flows.txt = every flow of '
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
        // The count CI uses comes from ci_shards.sh; any N must partition.
        const hostShards = 2;
        for (var k = 1; k <= hostShards; k++) {
          final out = p.join(tmp.path, 'host_shard_${k}_test.dart');
          final g = Process.runSync(Platform.resolvedExecutable, [
            p.join(pkg, 'bin', 'gen_integration_entry.dart'),
            '--shard',
            '$k/$hostShards',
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
