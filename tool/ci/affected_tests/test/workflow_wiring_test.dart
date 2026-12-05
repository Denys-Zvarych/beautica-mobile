import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import '../bin/gen_integration_entry.dart' as entrygen;

/// Phase 400 audit (P1/P3/S3) wiring pins on `.github/workflows/pr-validate.yml`.
///
/// - D8 (supersedes P1): no cache of any kind feeds the selector. The `plan`
///   job has no `actions/cache` step, and the selector's Dart setup + pub get
///   run only on a `selective` verdict, never gated on the event name.
/// - P3: `Set up Java 17` runs only in the `apk` job (phase 402 moved it).
/// - S3: tests-ran checks every selective event stream on its own (no
///   aggregate `cat` that lets one stream's passes mask an all-skipped one).
/// - Phase 402: the `validate` / `test` split (gates, unit shards, tz legs,
///   goldens, apk, coverage), the shared flutter-setup action, the shard
///   outputs, and tests-ran across shards.
void main() {
  _tc9();
  final wfFile = File(
    p.normalize(
      p.join(
        Directory.current.path,
        '..',
        '..',
        '..',
        '.github',
        'workflows',
        'pr-validate.yml',
      ),
    ),
  );
  final haveWf = wfFile.existsSync();
  final skip = haveWf ? false : 'not inside the beautica-mobile tree';

  late YamlMap wf;
  late YamlMap jobs;
  setUpAll(() {
    if (!haveWf) return;
    wf = loadYaml(wfFile.readAsStringSync()) as YamlMap;
    jobs = wf['jobs'] as YamlMap;
  });

  YamlMap step(String job, String name) {
    final steps = (jobs[job] as YamlMap)['steps'] as YamlList;
    final hits = [
      for (final s in steps.cast<YamlMap>())
        if (s['name'] == name) s,
    ];
    expect(hits, hasLength(1), reason: '$job: step "$name"');
    return hits.single;
  }

  String cond(YamlMap s) => (s['if'] ?? '').toString();

  group('D8 no cache feeds the selector', () {
    test('plan job has no actions/cache step (restore, save or plain)', () {
      final steps = (jobs['plan'] as YamlMap)['steps'] as YamlList;
      for (final s in steps.cast<YamlMap>()) {
        expect(
          (s['uses'] ?? '').toString(),
          isNot(startsWith('actions/cache')),
          reason: 'plan: ${s['name']}',
        );
      }
    });

    // Phase 402: a FULL run shards through the selector too (`--all`), so the
    // selector's Dart setup + pub get run on every plan: NO `if:` at all (the
    // old exact `== 'selective'` condition is gone; "never gated on the event
    // name" still holds because there is no condition to gate on).
    test('selector steps run on every plan (no if:), uncached, no PUB_*', () {
      for (final name in [
        'Set up Dart (selector)',
        'Selector pub get (base commit)',
      ]) {
        final s = step('plan', name);
        expect(s.containsKey('if'), isFalse, reason: name);
        // D10: tolerated ONLY in full mode; the exact expression is pinned in
        // the 'phase 402 audit cycle 1' group below.
        expect(s.containsKey('continue-on-error'), isTrue, reason: name);
        final env = (s['env'] as YamlMap?) ?? YamlMap();
        expect(
          env.keys.map((k) => k.toString()).where((k) => k.startsWith('PUB_')),
          isEmpty,
          reason: '$name: no PUB_* env override may redirect the pub cache',
        );
      }
    });

    test('selector pub get failure is a warning (D7), not a skip of the '
        'fetch', () {
      final run = step(
        'plan',
        'Selector pub get (base commit)',
      )['run'].toString();
      // Architect FIX NOW (2026-10-10): uncached (D8), so every archive is
      // downloaded and its lockfile sha256 actually checked.
      expect(run, contains('(cd "\$d" && dart pub get --enforce-lockfile)'));
      expect(run, contains('|| echo "::warning::selector pub get failed'));
      expect(_bareGet.hasMatch(run), isFalse, reason: 'every pub get pinned');
    });

    test('no PUB_CACHE / PUB_HOSTED_URL at workflow or plan-job env', () {
      for (final (where, env) in [
        ('workflow', wf['env']),
        ('plan job', (jobs['plan'] as YamlMap)['env']),
      ]) {
        final keys = env is YamlMap
            ? env.keys.map((k) => k.toString()).toList()
            : const <String>[];
        expect(keys, isNot(contains('PUB_CACHE')), reason: where);
        expect(keys, isNot(contains('PUB_HOSTED_URL')), reason: where);
      }
    });

    test('no other step in any job saves a cache from a PR run', () {
      for (final j in jobs.entries) {
        final steps = (j.value as YamlMap)['steps'] as YamlList?;
        for (final s in (steps ?? YamlList()).cast<YamlMap>()) {
          final uses = (s['uses'] ?? '').toString();
          if (!uses.startsWith('actions/cache/save@')) continue;
          expect(
            cond(s),
            contains("github.event_name != 'pull_request'"),
            reason: '${j.key}: ${s['name']}',
          );
        }
      }
    }, skip: skip);
  }, skip: skip);

  group('P3 Java only for the APK builds', () {
    test(
      'apk job: Java 17 + the APK builds; the job `if` is the APK '
      'condition; no other split job sets up Java except gates (openapi)',
      () {
        final apkIf = ((jobs['apk'] as YamlMap)['if'] as String)
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        expect(apkIf, contains("needs.plan.outputs.mode == 'full'"));
        expect(apkIf, contains("needs.plan.outputs.native == 'true'"));
        expect(step('apk', 'Set up Java 17').containsKey('if'), isFalse);
        step('apk', 'Build APK (debug)');
        for (final j in ['unit', 'tz-sweeps', 'goldens', 'coverage']) {
          final names = [
            for (final s in ((jobs[j] as YamlMap)['steps'] as YamlList))
              (s as YamlMap)['name'].toString(),
          ];
          expect(names, isNot(contains('Set up Java 17')), reason: j);
        }
      },
    );
  }, skip: skip);

  group('L1 selector tests run in CI', () {
    test('selector-tests job runs dart test in tool/ci/affected_tests', () {
      final job = jobs['selector-tests'] as YamlMap?;
      expect(job, isNotNull, reason: 'selector-tests job missing');
      final s = step('selector-tests', 'Selector dart test');
      expect(s['working-directory'], 'tool/ci/affected_tests');
      final run = s['run'].toString();
      expect(run, contains('dart pub get --enforce-lockfile'));
      expect(_bareGet.hasMatch(run), isFalse, reason: 'every pub get pinned');
      // F6 / phase 575 D2: two legs, cores-wide, no `|| true`; the e2e leg
      // runs BOTH former halves (each tag once, a failure in either is red);
      // an unknown leg is an error, never a silent no-op.
      expect(
        run,
        contains(r'fast) dart test --concurrency="$(nproc)" -x e2e ;;'),
      );
      expect(
        run,
        contains(
          '  e2e)\n'
          '    rc=0\n'
          r'    dart test --concurrency="$(nproc)" -t e2e-a || rc=1'
          '\n'
          r'    dart test --concurrency="$(nproc)" -t e2e-b || rc=1'
          '\n'
          r'    exit "$rc" ;;',
        ),
      );
      expect(run, isNot(contains('e2e-a | e2e-b)')));
      expect(run, isNot(contains(r'-t "$LEG"')));
      expect(run, contains('exit 1'));
      expect(run, isNot(contains('|| true')));
      expect(s.containsKey('if'), isFalse);
      expect(s.containsKey('continue-on-error'), isFalse);
      expect(job!.containsKey('continue-on-error'), isFalse);
    });

    // QA 575 D2: the merged e2e leg EXECUTED (stand-in `dart`): both halves
    // always run, and the leg is red iff either half is red.
    test('575 D2 Selector dart test (real bash): e2e runs -t e2e-a then '
        '-t e2e-b even when the first fails; rc 0/0,0/1,1/0,1/1 -> '
        '0,1,1,1; fast = -x e2e; an unknown leg is red', () {
      final run = step(
        'selector-tests',
        'Selector dart test',
      )['run'].toString();
      final w = Directory.systemTemp.createTempSync('selector_step_');
      addTearDown(() => w.deleteSync(recursive: true));
      Directory(p.join(w.path, 'bin')).createSync();
      final log = File(p.join(w.path, 'dart_args'));
      final dart = File(p.join(w.path, 'bin', 'dart'))
        ..writeAsStringSync(
          '#!/bin/bash\necho "\$*" >> "${log.path}"\n'
          'case "\$*" in\n'
          '  *"-t e2e-a"*) exit "\${RC_A:-0}" ;;\n'
          '  *"-t e2e-b"*) exit "\${RC_B:-0}" ;;\n'
          'esac\nexit 0\n',
        );
      Process.runSync('chmod', ['+x', dart.path]);
      (int, List<String>) go(String leg, {int a = 0, int b = 0}) {
        if (log.existsSync()) log.deleteSync();
        final r = Process.runSync(
          'bash',
          ['-c', run],
          workingDirectory: w.path,
          environment: {
            'PATH': '${p.join(w.path, 'bin')}:${Platform.environment['PATH']}',
            'LEG': leg,
            'RC_A': '$a',
            'RC_B': '$b',
          },
        );
        final calls = log.existsSync()
            ? log
                  .readAsLinesSync()
                  .where((l) => l.startsWith('test '))
                  .map((l) => l.replaceFirst(RegExp(r'--concurrency=\d+ '), ''))
                  .toList()
            : <String>[];
        return (r.exitCode, calls);
      }

      const both = ['test -t e2e-a', 'test -t e2e-b'];
      for (final (a, b, want) in [(0, 0, 0), (0, 1, 1), (1, 0, 1), (1, 1, 1)]) {
        final (rc, calls) = go('e2e', a: a, b: b);
        expect(rc, want, reason: 'e2e-a=$a e2e-b=$b');
        expect(calls, both, reason: 'both halves, in order ($a/$b)');
      }
      final (fastRc, fastCalls) = go('fast');
      expect(fastRc, 0);
      expect(fastCalls, ['test -x e2e']);
      final (bad, badCalls) = go('e2e-a');
      expect(bad, isNot(0), reason: 'old leg name is unknown now');
      expect(badCalls, isEmpty);
    });

    // QA 575 D2: no declared tag silently dropped by the merge. The e2e leg
    // selects exactly the declared leg tags (every tag except `e2e`), and the
    // fast leg excludes exactly `e2e` -- so fast + e2e cover every tag.
    test('575 D2: tags selected by the e2e leg == tags declared in '
        'dart_test.yaml minus e2e; fast excludes only e2e', () {
      final run = step(
        'selector-tests',
        'Selector dart test',
      )['run'].toString();
      final declared =
          ((loadYaml(
                        File(
                          p.join(Directory.current.path, 'dart_test.yaml'),
                        ).readAsStringSync(),
                      )
                      as YamlMap)['tags']
                  as YamlMap)
              .keys
              .cast<String>()
              .toSet();
      final e2eBranch = RegExp(
        r'^\s*e2e\)\n(.*?);;',
        multiLine: true,
        dotAll: true,
      ).firstMatch(run)!.group(1)!;
      final fastBranch = RegExp(
        r'^\s*fast\)(.*?);;',
        multiLine: true,
      ).firstMatch(run)!.group(1)!;
      Set<String> flags(String s, String f) => {
        for (final m in RegExp('$f ([\\w-]+)').allMatches(s)) m.group(1)!,
      };
      expect(declared, contains('e2e'));
      expect(flags(e2eBranch, '-t'), declared.difference({'e2e'}));
      expect(flags(e2eBranch, '-x'), isEmpty);
      expect(flags(fastBranch, '-x'), {'e2e'});
      expect(flags(fastBranch, '-t'), isEmpty);
    });

    test('fetches the pre-400 parity commit before dart test (no cache, '
        'no continue-on-error, no own if:)', () {
      final s = step('selector-tests', 'Fetch pre-400 parity commit');
      expect(
        s['run'].toString().trim(),
        'git fetch --no-tags --depth=1 origin $pre400Sha',
      );
      expect(s.containsKey('if'), isFalse);
      expect(s.containsKey('continue-on-error'), isFalse);
      expect(s.containsKey('uses'), isFalse);
      final names = [
        for (final st
            in ((jobs['selector-tests'] as YamlMap)['steps'] as YamlList)
                .cast<YamlMap>())
          st['name'],
      ];
      expect(
        names.indexOf('Fetch pre-400 parity commit'),
        lessThan(names.indexOf('Selector dart test')),
      );
      // Same SHA the parity test pins.
      final e2e = File(
        p.join('test', 'support_pipeline.dart'),
      ).readAsStringSync();
      expect(e2e, contains("const pre400CommitSha = '$pre400Sha';"));
    });

    test('runs on every non-noop event, exactly like gates: the job itself '
        'has no selector_needed condition (phase 566 L7)', () {
      final job = jobs['selector-tests'] as YamlMap;
      final gates = jobs['gates'] as YamlMap;
      final c = job['if'].toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      expect(c, gates['if'].toString().replaceAll(RegExp(r'\s+'), ' ').trim());
      expect(job['needs'], 'plan');
    });

    test('same uncached Dart as the selector step (D8)', () {
      final mine = step('selector-tests', 'Set up Dart (selector tests)');
      final plan = step('plan', 'Set up Dart (selector)');
      expect(mine['uses'], plan['uses']);
      expect(
        (mine['with'] as YamlMap)['sdk'],
        (plan['with'] as YamlMap)['sdk'],
      );
      final steps = (jobs['selector-tests'] as YamlMap)['steps'] as YamlList;
      for (final st in steps.cast<YamlMap>()) {
        expect(
          (st['uses'] ?? '').toString(),
          isNot(startsWith('actions/cache')),
          reason: 'selector-tests: ${st['name']}',
        );
        final env = (st['env'] as YamlMap?) ?? YamlMap();
        expect(
          env.keys.map((k) => k.toString()).where((k) => k.startsWith('PUB_')),
          isEmpty,
        );
      }
    });

    test('ci-gate needs selector-tests (a failure is RED)', () {
      final needs = (jobs['ci-gate'] as YamlMap)['needs'] as YamlList;
      expect(needs, contains('selector-tests'));
    });
  }, skip: skip);

  group('S3 tests-ran per stream', () {
    test('selective streams are checked one by one, never concatenated', () {
      final run = step(
        'tests-ran',
        'Verify tests actually ran',
      )['run'].toString();
      expect(run, contains(r'for st in "${streams[@]}"; do'));
      expect(run, contains(r'bash "$chk" "$st" selective'));
      // QA INFO: every non-empty list owes its stream (not only existing).
      // Unit streams are per shard (phase 402): verify_unit -> verify_shards.sh.
      expect(run, contains('verify_unit'));
      for (final o in [
        r'owe golden "$GOLDEN_COUNT"',
        r'owe tz-tokyo "$TZ_COUNT"',
        r'owe tz-honolulu "$TZ_COUNT"',
        r'owe tz-kyiv "$KYIV_COUNT"',
      ]) {
        expect(run, contains(o));
      }
      expect(run, isNot(contains('all-events.json')));
    });

    test('Kyiv stream owed from the base resolver (plan.outputs.kyiv_count '
        '<- steps.sel), Tokyo inference only as a warned fallback', () {
      final outputs = (jobs['plan'] as YamlMap)['outputs'] as YamlMap;
      expect(outputs['kyiv_count'], r'${{ steps.sel.outputs.kyiv_count }}');
      final s = step('tests-ran', 'Verify tests actually ran');
      final env = s['env'] as YamlMap;
      expect(env['KYIV_COUNT'], r'${{ needs.plan.outputs.kyiv_count }}');
      final run = s['run'].toString();
      final primary = run.indexOf(r'if [ -n "${KYIV_COUNT:-}" ]; then');
      final owe = run.indexOf(r'owe tz-kyiv "$KYIV_COUNT"');
      final warn = run.indexOf(
        '::warning::base resolver has no kyiv_count; '
        'inferring from the Tokyo stream',
      );
      final infer = run.indexOf('events/tz-tokyo-events.json >/dev/null');
      expect(primary, isNot(-1));
      expect(owe, greaterThan(primary));
      expect(warn, greaterThan(owe), reason: 'fallback is the else branch');
      expect(infer, greaterThan(warn), reason: 'inference only after warning');
    });
  }, skip: skip);

  group('phase 402 job split wiring', () {
    List<YamlMap> steps(String job) =>
        ((jobs[job] as YamlMap)['steps'] as YamlList).cast<YamlMap>().toList();
    List<String> needsOf(String job) {
      final n = (jobs[job] as YamlMap)['needs'];
      if (n == null) return const [];
      return n is YamlList ? [for (final x in n) x.toString()] : [n.toString()];
    }

    String flat(Object? o) =>
        o.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    final actionFile = File(
      p.join(
        wfFile.parent.parent.path,
        'actions',
        'flutter-setup',
        'action.yml',
      ),
    );

    test('D1: gates, unit, tz-sweeps, goldens, apk, coverage exist; the old '
        '`validate` is gone and `test` is only the bootstrap aggregator', () {
      for (final j in [
        'gates-fast',
        'gates',
        'unit',
        'tz-sweeps',
        'goldens',
        'apk',
        'coverage',
      ]) {
        expect(jobs.containsKey(j), isTrue, reason: j);
      }
      expect(jobs.containsKey('validate'), isFalse);
      for (final st in steps('test')) {
        expect((st['run'] ?? '').toString(), isNot(contains('flutter')));
        expect(st.containsKey('uses'), isFalse);
      }
      // Audit F2: coverage is non-blocking, so the aggregator (which an OLD
      // base gate.sh reads) must not inherit its failures.
      expect(needsOf('test'), ['unit', 'tz-sweeps', 'goldens', 'apk']);
      expect(
        ((jobs['test'] as YamlMap)['if']).toString(),
        contains('always()'),
      );
    });

    test(
      'D1: unit / tz-sweeps / goldens need plan, apk needs plan only '
      '(audit 2: no gates-fast edge); coverage needs plan + unit; gates starts at once',
      () {
        for (final j in ['unit', 'tz-sweeps', 'goldens']) {
          expect(needsOf(j), ['plan'], reason: j);
        }
        expect(needsOf('apk'), ['plan']);
        expect(needsOf('coverage'), ['plan', 'unit']);
        expect(needsOf('gates'), isEmpty);
        expect(needsOf('gates-fast'), isEmpty);
      },
    );

    test('ci-gate needs EVERY other job (a job missing here is never judged)', () {
      // 603 WP10: integration-host IS judged (gate.sh ignores it in shadow, demands success under
      // host_tier=required); parity-check stays a self-blocking, non-gate job.
      expect(
        needsOf('ci-gate').toSet(),
        jobs.keys.map((k) => k.toString()).toSet()
          ..remove('ci-gate')
          // Audit 3: `coverage` (continue-on-error, tail time) is NOT a ci-gate need.
          ..removeAll({'parity-check', 'dev-red-report', 'coverage'}),
      );
      expect(needsOf('ci-gate'), isNot(contains('coverage')));
      expect(needsOf('test'), isNot(contains('coverage')));
    });

    test('D1: unit matrix = fromJSON(plan.unit_shards), fail-fast off, no '
        'include/exclude; tz-sweeps matrix = fromJSON(plan.tz_zones)', () {
      final u = (jobs['unit'] as YamlMap)['strategy'] as YamlMap;
      expect(u['fail-fast'], isFalse);
      final um = u['matrix'] as YamlMap;
      expect(um.keys.map((k) => '$k').toList(), ['shard']);
      expect(
        um['shard'],
        r"${{ fromJSON(needs.plan.outputs.unit_shards || '[1]') }}",
      );
      final t = (jobs['tz-sweeps'] as YamlMap)['strategy'] as YamlMap;
      expect(t['fail-fast'], isFalse);
      final tm = t['matrix'] as YamlMap;
      expect(tm.keys.map((k) => '$k').toList(), ['zone']);
      expect(
        tm['zone'],
        r'''${{ fromJSON(needs.plan.outputs.tz_zones || '["tokyo"]') }}''',
      );
    });

    test(
      'job `if:`s: label gate + (full or the job\'s own list non-empty)',
      () {
        const label =
            "(github.event.action != 'labeled' || "
            "github.event.label.name == 'full-ci' || "
            "github.event.label.name == 'run-patrol')";
        for (final e in {
          'unit': 'unit_count',
          'tz-sweeps': 'tz_count',
          'goldens': 'golden_count',
        }.entries) {
          expect(
            flat((jobs[e.key] as YamlMap)['if']),
            "$label && (needs.plan.outputs.mode == 'full' || "
            "(needs.plan.outputs.mode == 'selective' && "
            "needs.plan.outputs.${e.value} != '0'))",
            reason: e.key,
          );
        }
        expect(
          flat((jobs['coverage'] as YamlMap)['if']),
          "$label && needs.plan.outputs.run_all == 'true' && "
          "needs.unit.result == 'success'",
        );
      },
    );

    test('D5: every app job uses the ONE flutter-setup action; the selector '
        'jobs never do (D8: no cache feeds the selector)', () {
      // Audit S-L4: integration, integration-profile and patrol use it too.
      for (final j in [
        'gates',
        'unit',
        'tz-sweeps',
        'goldens',
        'apk',
        'integration',
        'integration-shard',
        'integration-profile',
        'patrol',
      ]) {
        final uses = [for (final st in steps(j)) (st['uses'] ?? '').toString()];
        expect(
          uses.where((u) => u == './.github/actions/flutter-setup'),
          hasLength(1),
          reason: j,
        );
        expect(
          uses.where((u) => u.startsWith('subosito/flutter-action')),
          isEmpty,
          reason: '$j: no second copy of the Flutter setup',
        );
        final runs = steps(
          j,
        ).map((st) => (st['run'] ?? '').toString()).join('\n');
        expect(runs, isNot(contains('flutter pub get')), reason: j);
        expect(runs, isNot(contains('build_runner')), reason: j);
      }
      for (final j in ['plan', 'selector-tests']) {
        for (final st in steps(j)) {
          expect(
            (st['uses'] ?? '').toString(),
            isNot(startsWith('./')),
            reason: '$j: ${st['name']}',
          );
        }
      }
    });

    test('flutter-setup action: Flutter 3.41, SHA-pinned, pub cache keyed on '
        'the lock + codegen inputs, pub get then build_runner, no output '
        'cache', () {
      expect(actionFile.existsSync(), isTrue);
      final y = loadYaml(actionFile.readAsStringSync()) as YamlMap;
      final st = ((y['runs'] as YamlMap)['steps'] as YamlList).cast<YamlMap>();
      expect((y['runs'] as YamlMap)['using'], 'composite');
      final fl = st.first;
      expect(
        fl['uses'],
        matches(RegExp(r'^subosito/flutter-action@[0-9a-f]{40}$')),
      );
      final w = fl['with'] as YamlMap;
      expect(w['flutter-version'], '3.41.x');
      expect(w['cache'], isTrue);
      expect(w['pub-cache-key'], contains("hashFiles('pubspec.lock'"));
      expect(w['pub-cache-key'], contains('build.yaml'));
      expect(
        [for (final x in st) x['name']],
        [
          'Set up Flutter',
          'Flutter version output',
          'Pub get',
          'Codegen (build_runner)',
        ],
      );
      for (final x in st.skip(1)) {
        expect(x['shell'], 'bash');
      }
      // The resolved SDK version feeds the integration Gradle-cache key.
      expect(st[1]['id'], 'flutter-version');
      expect(st[1]['run'], contains('frameworkVersion'));
      expect(
        ((y['outputs'] as YamlMap)['flutter-version'] as YamlMap)['value'],
        r'${{ steps.flutter-version.outputs.version }}',
      );
      expect(st[2]['run'], 'flutter pub get');
      expect(
        st[3]['run'],
        'dart run build_runner build --delete-conflicting-outputs',
      );
      expect(actionFile.readAsStringSync(), isNot(contains('actions/cache')));
      // D14 audit-fix (perf LOW): optional extra key glob, default none.
      final inp = (y['inputs'] as YamlMap)['extra-pub-key-files'] as YamlMap;
      expect(inp['required'], isFalse);
      expect(inp['default'], '');
      expect(
        w['pub-cache-key'],
        endsWith(
          "\${{ inputs.extra-pub-key-files != '' && format('-{0}', "
          "hashFiles(inputs.extra-pub-key-files)) || '' }}",
        ),
      );
    });

    test('D14 audit-fix: only gates keys its pub cache on the selector lock; '
        'plan and selector-tests stay cache-free (D8)', () {
      for (final j in jobs.keys) {
        for (final st in steps(j.toString())) {
          if (st['uses'] != './.github/actions/flutter-setup') continue;
          final w = st['with'] as YamlMap?;
          if (j == 'gates') {
            expect(
              w?['extra-pub-key-files'],
              'tool/ci/affected_tests/pubspec.lock',
            );
          } else {
            expect(w, isNull, reason: '$j: default key, unchanged');
          }
        }
      }
      for (final j in ['plan', 'selector-tests']) {
        for (final st in steps(j)) {
          final u = (st['uses'] ?? '').toString();
          expect(
            u,
            isNot(startsWith('actions/cache')),
            reason: '$j: ${st['name']}',
          );
          expect(u, isNot(startsWith('./')), reason: '$j: ${st['name']}');
          expect(
            (st['with'] ?? '').toString(),
            isNot(contains('pub-cache')),
            reason: '$j: ${st['name']}',
          );
        }
      }
    });

    test('every external action in the jobs and the composite is pinned to a '
        '40-hex SHA', () {
      final pin = RegExp(r'^[\w.-]+/[\w./-]+@[0-9a-f]{40}$');
      void check(String where, Object? stepsY) {
        for (final st in (stepsY as YamlList).cast<YamlMap>()) {
          final u = (st['uses'] ?? '').toString();
          if (u.isEmpty || u.startsWith('./')) continue;
          expect(u, matches(pin), reason: '$where: ${st['name']}');
        }
      }

      for (final j in jobs.entries) {
        check(j.key.toString(), (j.value as YamlMap)['steps']);
      }
      final comp = loadYaml(actionFile.readAsStringSync()) as YamlMap;
      check('flutter-setup', (comp['runs'] as YamlMap)['steps']);
    });

    test('D2/D3a: the shard step passes the resolver\'s threshold, runs the '
        'BASE script, and no second threshold literal exists', () {
      final st = step('plan', 'Shard unit tests (script from the BASE commit)');
      final env = st['env'] as YamlMap;
      expect(env['SHARD_MODE'], r'${{ steps.sel.outputs.mode }}');
      expect(env['SHARD_UNIT_COUNT'], r'${{ steps.sel.outputs.unit_count }}');
      expect(
        env['SHARD_THRESHOLD'],
        r'${{ steps.sel.outputs.unit_warn_threshold }}',
      );
      final names = [for (final x in steps('plan')) x['name']];
      expect(
        names.indexOf('Shard unit tests (script from the BASE commit)'),
        greaterThan(
          names.indexOf('Select tests (selector from the BASE commit)'),
        ),
      );
      final ci = Directory('..').absolute.path;
      final shardSh = File(p.join(ci, 'shard_units.sh')).readAsStringSync();
      expect(shardSh, isNot(contains('80')));
      expect(shardSh, isNot(matches(RegExp(r'THRESHOLD:-\d'))));
      final cli = File('lib/cli.dart').readAsStringSync();
      expect(
        cli,
        isNot(matches(RegExp('threshold\\s*(\\?\\?|=)\\s*[\'"]?\\d'))),
      );
      final resolver = File(
        p.join(ci, 'resolve_selection.sh'),
      ).readAsStringSync();
      expect(
        RegExp(r'^unit_warn_default=\d+', multiLine: true).allMatches(resolver),
        hasLength(1),
      );
      // The shard count of a full run comes from the selector, not the script.
      expect(shardSh, contains('--shards-for full'));
    });

    test('plan outputs: unit_shards / unit_shard_count come from the shard '
        'step; the shard-list artifact is uploaded only for real shards', () {
      final outs = (jobs['plan'] as YamlMap)['outputs'] as YamlMap;
      expect(
        outs['unit_shards'],
        r"${{ steps.shard.outputs.unit_shards || '[1]' }}",
      );
      expect(
        outs['unit_shard_count'],
        r"${{ steps.shard.outputs.unit_shard_count || '0' }}",
      );
      final up = step('plan', 'Upload unit shard lists');
      expect((up['with'] as YamlMap)['name'], 'ci-unit-shards');
      expect(cond(up), contains('["whole"]'));
      expect(cond(up), contains("unit_shard_count != '0'"));
    });

    test('unit job: lists from the plan artifact (not the selector), '
        'per-shard stream + lcov (full only) artifacts', () {
      final dl = step('unit', 'Download unit shard lists');
      expect((dl['with'] as YamlMap)['name'], 'ci-unit-shards');
      expect(cond(dl), "matrix.shard != 'whole'");
      final run = step('unit', 'Test')['run'].toString();
      expect(run, isNot(contains('affected_tests')));
      expect(run, isNot(contains('dart ')));
      final ev = step('unit', 'Upload unit event stream');
      expect(cond(ev), 'always()');
      expect(
        (ev['with'] as YamlMap)['name'],
        r'events-unit-${{ matrix.shard }}',
      );
      final cov = step('unit', 'Upload shard coverage');
      expect(cond(cov), "success() && needs.plan.outputs.run_all == 'true'");
      expect(
        (cov['with'] as YamlMap)['name'],
        r'lcov-unit-${{ matrix.shard }}',
      );
      expect((cov['with'] as YamlMap)['path'], 'coverage/lcov.info');
    });

    test('D4: coverage merges every shard lcov with lcov -a and uploads '
        'once', () {
      final dl = step('coverage', 'Download shard coverage');
      expect((dl['with'] as YamlMap)['pattern'], 'lcov-unit-*');
      final m = step(
        'coverage',
        'Merge shard coverage (lcov -a)',
      )['run'].toString();
      // S-L3: pinned version, no recommends (never a bare `install lcov`).
      expect(
        m,
        contains(
          r'apt-get install -y -qq --no-install-recommends "lcov=$LCOV_VERSION"',
        ),
      );
      expect(m, isNot(contains('install -y -qq lcov')));
      expect(m, contains(r'args+=(-a "$f")'));
      expect(m, contains('-o coverage/lcov.info'));
      // Phase 408 D9: the token-bearing upload is gone; exactly ONE codecov
      // upload remains and it uploads the merged lcov once.
      final uploads = steps('coverage')
          .where((st) => (st['uses'] ?? '').toString().startsWith('codecov/'))
          .toList();
      expect(uploads, hasLength(1));
      expect((uploads.single['with'] as YamlMap)['file'], 'coverage/lcov.info');
      for (final j in jobs.entries) {
        if (j.key == 'coverage') continue;
        for (final st in steps(j.key.toString())) {
          expect(
            (st['uses'] ?? '').toString(),
            isNot(startsWith('codecov/')),
            reason: '${j.key}',
          );
        }
      }
    });

    test('tests-ran: needs the three test jobs, runs on a sound plan with no '
        'failed job, base-owned scripts, all event artifacts merged', () {
      expect(needsOf('tests-ran'), ['plan', 'unit', 'tz-sweeps', 'goldens']);
      final c = flat((jobs['tests-ran'] as YamlMap)['if']);
      expect(c, contains('always()'));
      expect(c, contains("needs.plan.result == 'success'"));
      expect(c, contains("needs.plan.outputs.mode != 'none'"));
      expect(c, contains("!contains(needs.*.result, 'failure')"));
      expect(c, contains("!contains(needs.*.result, 'cancelled')"));
      expect(c, contains("github.event.action != 'labeled'"));
      final co = steps('tests-ran').first;
      expect(
        (co['with'] as YamlMap)['sparse-checkout'].toString(),
        allOf(
          contains('tool/ci/tests_ran.sh'),
          contains('tool/ci/verify_shards.sh'),
          contains('tool/ci/collect_events.sh'),
          contains('tool/ci/min_tests.txt'),
        ),
      );
      final dl = step('tests-ran', 'Download event streams');
      final w = dl['with'] as YamlMap;
      expect(w['pattern'], 'events-*');
      // S-L1: one directory per artifact; never merged into one.
      expect(w.containsKey('merge-multiple'), isFalse);
      expect(w['path'], 'events-dl');
      final env =
          step('tests-ran', 'Verify tests actually ran')['env'] as YamlMap;
      expect(env['UNIT_SHARDS'], r'${{ needs.plan.outputs.unit_shards }}');
      expect(
        env['UNIT_SHARD_COUNT'],
        r'${{ needs.plan.outputs.unit_shard_count }}',
      );
    });

    test('no combined actions/cache step anywhere (it saves from PR runs)', () {
      for (final j in jobs.entries) {
        for (final st in steps(j.key.toString())) {
          expect(
            (st['uses'] ?? '').toString(),
            isNot(startsWith('actions/cache@')),
            reason: '${j.key}: ${st['name']}',
          );
        }
      }
    });
  }, skip: skip);

  group('phase 402 audit cycle 1 wiring', () {
    List<YamlMap> steps(String job) =>
        ((jobs[job] as YamlMap)['steps'] as YamlList).cast<YamlMap>().toList();
    String flat(Object? o) =>
        o.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    String runs(String job) =>
        steps(job).map((st) => (st['run'] ?? '').toString()).join('\n');
    final mobile = wfFile.parent.parent.parent;

    // D10 ------------------------------------------------------------------
    test('D10: both selector setup steps tolerate a failure ONLY in full '
        'mode (exact expression); no other plan step does', () {
      const expr =
          r"${{ (steps.guard.outputs.mode || steps.plan.outputs.mode) == 'full' }}";
      for (final n in [
        'Set up Dart (selector)',
        'Selector pub get (base commit)',
      ]) {
        expect(step('plan', n)['continue-on-error'], expr, reason: n);
      }
      for (final st in steps('plan')) {
        final n = '${st['name']}';
        if (n == 'Set up Dart (selector)' ||
            n == 'Selector pub get (base commit)') {
          continue;
        }
        expect(
          st.containsKey('continue-on-error'),
          isFalse,
          reason: 'plan step "$n" must stay a hard failure',
        );
      }
      // The expression reads the ids it names.
      expect(
        step('plan', 'Compute plan (planner from the BASE commit)')['id'],
        'plan',
      );
      expect(
        step('plan', 'Guard - CI machinery changes force full')['id'],
        'guard',
      );
    });

    test('D10: the shard step runs after both and falls back with the '
        'documented warning', () {
      final names = [for (final x in steps('plan')) x['name']];
      final shard = names.indexOf(
        'Shard unit tests (script from the BASE commit)',
      );
      expect(shard, greaterThan(names.indexOf('Set up Dart (selector)')));
      expect(
        shard,
        greaterThan(names.indexOf('Selector pub get (base commit)')),
      );
      expect(
        step(
          'plan',
          'Shard unit tests (script from the BASE commit)',
        ).containsKey('if'),
        isFalse,
      );
      final su = File(
        p.join(mobile.path, 'tool', 'ci', 'shard_units.sh'),
      ).readAsStringSync();
      expect(
        su,
        contains('::warning::selector unavailable, unsharded fallback'),
      );
    });

    // F1 -------------------------------------------------------------------
    test('F1: gates-fast needs no toolchain: checkout + run steps only, no '
        'dart/flutter/java/build_runner anywhere in it', () {
      final job = jobs['gates-fast'] as YamlMap;
      expect(job.containsKey('needs'), isFalse);
      expect(flat(job['if']), flat((jobs['gates'] as YamlMap)['if']));
      expect((job['permissions'] as YamlMap)['contents'], 'read');
      for (final st in steps('gates-fast')) {
        final uses = (st['uses'] ?? '').toString();
        expect(
          uses.isEmpty || uses.startsWith('actions/checkout@'),
          isTrue,
          reason: 'gates-fast: ${st['name']} uses $uses',
        );
      }
      final r = runs('gates-fast');
      for (final bad in [
        'dart ',
        'flutter',
        'build_runner',
        'java',
        'gradle',
      ]) {
        expect(r, isNot(contains(bad)), reason: 'gates-fast runs "$bad"');
      }
      expect(job['timeout-minutes'], lessThanOrEqualTo(10));
    });

    test('F1: every scripts/forbid_*.sh gate is enforced in gates-fast, except '
        'the two that need the toolchain (they stay in gates)', () {
      const needsToolchain = {
        'forbid_raw_ui_strings.sh', // runs `dart tool/lints/...`
        'forbid_bare_keepalive_family_invalidation.sh', // reads *.g.dart
      };
      final fast = runs('gates-fast');
      final slow = runs('gates');
      final scripts = [
        for (final f in Directory(p.join(mobile.path, 'scripts')).listSync())
          if (f is File &&
              RegExp(r'forbid_.*\.sh$').hasMatch(p.basename(f.path)))
            p.basename(f.path),
      ];
      expect(scripts.length, greaterThan(30));
      for (final sc in scripts) {
        final inv = RegExp(
          '^\\s*\\./scripts/${RegExp.escape(sc)}\\s*\$',
          multiLine: true,
        );
        if (needsToolchain.contains(sc)) {
          expect(inv.hasMatch(slow), isTrue, reason: '$sc must stay in gates');
          expect(
            inv.hasMatch(fast),
            isFalse,
            reason: '$sc needs the toolchain',
          );
        } else {
          expect(
            inv.hasMatch(fast),
            isTrue,
            reason: '$sc must run in gates-fast',
          );
          expect(
            inv.hasMatch(slow),
            isFalse,
            reason: '$sc must not be duplicated',
          );
        }
      }
      // The self-test runner (it executes forbid_raw_ui_strings --self-test,
      // i.e. dart) is a gates step.
      expect(slow, contains('./scripts/verify_guards.sh --self-test'));
      expect(fast, isNot(contains('verify_guards.sh')));
    });

    test('F1: gates (the toolchain job) no longer carries the grep-only '
        'guards, and gates-fast is a ci-gate need', () {
      expect(
        (jobs['ci-gate'] as YamlMap)['needs'] as YamlList,
        containsAll(['gates-fast', 'gates']),
      );
      expect(
        flat((jobs['gates-fast'] as YamlMap)['name']),
        isNot(flat((jobs['gates'] as YamlMap)['name'])),
      );
    });

    // F2 / S-L2 / S-L3 -------------------------------------------------------
    test('F2: coverage is non-blocking and light: job continue-on-error, no '
        'checkout, read-only token, needs only plan + unit', () {
      final job = jobs['coverage'] as YamlMap;
      expect(job['continue-on-error'], isTrue);
      expect((job['permissions'] as YamlMap)['contents'], 'read');
      expect((job['needs'] as YamlList).toList(), ['plan', 'unit']);
      for (final st in steps('coverage')) {
        expect(
          (st['uses'] ?? '').toString(),
          isNot(startsWith('actions/checkout')),
          reason: 'nothing in the tree is read',
        );
      }
      expect(job['timeout-minutes'], lessThanOrEqualTo(15));
    });

    test('S-L2: coverage has exactly one codecov upload, tokenless; '
        'secrets.CODECOV_TOKEN appears nowhere (phase 408 D9)', () {
      final uploads = steps('coverage')
          .where((st) => (st['uses'] ?? '').toString().startsWith('codecov/'))
          .toList();
      expect(uploads, hasLength(1));
      final upload = uploads.single;
      expect(upload['name'], 'Upload coverage (pull_request, tokenless)');
      expect((upload['with'] as YamlMap).containsKey('token'), isFalse);
      expect((upload['with'] as YamlMap)['fail_ci_if_error'], isFalse);
      expect(upload['uses'], startsWith('codecov/codecov-action@'));
      expect(
        RegExp(r'secrets\.CODECOV_TOKEN').allMatches(wfFile.readAsStringSync()),
        isEmpty,
        reason: 'phase 408 D9: no secrets.CODECOV_TOKEN reference anywhere',
      );
      expect((wf['permissions'] as YamlMap)['contents'], 'read');
    });

    test('S-L3: lcov is pinned to the noble version, installed without '
        'recommends, and the version is logged', () {
      final m = step('coverage', 'Merge shard coverage (lcov -a)');
      expect((m['env'] as YamlMap)['LCOV_VERSION'], '2.0-4ubuntu2');
      expect(
        (jobs['coverage'] as YamlMap)['runs-on'],
        r"${{ (github.event_name != 'pull_request' || "
        r'github.event.pull_request.head.repo.full_name == github.repository) '
        r"&& vars.CI_RUNNER_LINUX || 'ubuntu-24.04' }}",
        reason: 'the lcov pin is noble-only; ubuntu-latest (ubuntu26) lacks it',
      );
      final run = m['run'].toString();
      expect(run, contains('--no-install-recommends "lcov=\$LCOV_VERSION"'));
      expect(run, contains('lcov --version'));
    });

    // F5 ---------------------------------------------------------------------
    test('F5: apk is a debug|release matrix; every step touching a signing '
        'secret is release-only AND off pull_request', () {
      final job = jobs['apk'] as YamlMap;
      final strat = job['strategy'] as YamlMap;
      expect(strat['fail-fast'], isFalse);
      // Phase 566 L5 (Q2): only a draft non-promotion PR without full-ci
      // drops the debug leg; ready PRs, push and dispatch build both.
      expect((strat['matrix'] as YamlMap)['variant'], _apkVariantExpr);
      expect(needsOfJob(job), ['plan']); // audit 2: no gates-fast edge
      var secretSteps = 0;
      for (final st in steps('apk')) {
        final blob = '${st['env']} ${st['run']} ${st['with']}';
        if (blob.contains('secrets.')) {
          secretSteps++;
          final c = flat(st['if']);
          expect(
            c,
            contains("github.event_name != 'pull_request'"),
            reason: '${st['name']}',
          );
          expect(
            c,
            contains("matrix.variant == 'release'"),
            reason: '${st['name']}',
          );
        }
      }
      expect(secretSteps, 2, reason: 'keystore decode + signed release build');
      expect(
        flat(step('apk', 'Build APK (debug)')['if']),
        "matrix.variant == 'debug'",
      );
      expect(
        flat(
          step('apk', 'Build APK (release, compile check, no secrets)')['if'],
        ),
        "github.event_name == 'pull_request' && matrix.variant == 'release'",
      );
      // The job id is unchanged: gate.sh / jobRuns / `test` read needs.apk.
      expect(jobs.containsKey('apk'), isTrue);
    });

    // F6 ---------------------------------------------------------------------
    test('F6 / 575 D2: selector-tests = two legs (fast, e2e); the e2e leg runs '
        'both tag halves; every pipeline_e2e file carries e2e + exactly one '
        'of e2e-a / e2e-b', () {
      final strat = (jobs['selector-tests'] as YamlMap)['strategy'] as YamlMap;
      expect(strat['fail-fast'], isFalse);
      // 566 L7: both legs unless selector_needed=false (then fast only).
      expect((strat['matrix'] as YamlMap)['leg'], _tc9LegExpr);
      expect(_tc9LegExpr, contains("""'["fast","e2e"]'"""));
      expect(_tc9LegExpr, isNot(contains('e2e-a')));
      expect(_tc9LegExpr, isNot(contains('e2e-b')));
      expect(
        (step('selector-tests', 'Selector dart test')['env'] as YamlMap)['LEG'],
        r'${{ matrix.leg }}',
      );
      final pkg = Directory.current;
      final declared =
          (loadYaml(File(p.join(pkg.path, 'dart_test.yaml')).readAsStringSync())
                  as YamlMap)['tags']
              as YamlMap;
      expect(declared.keys, containsAll(['e2e', 'e2e-a', 'e2e-b']));
      final tagLine = RegExp(r"^@Tags\(\[(.*)\]\)", multiLine: true);
      final byFile = <String, List<String>>{};
      for (final f in Directory(
        p.join(pkg.path, 'test'),
      ).listSync(recursive: true)) {
        if (f is File && f.path.endsWith('_test.dart')) {
          final m = tagLine.firstMatch(f.readAsStringSync());
          if (m != null) {
            byFile[p.basename(f.path)] = m
                .group(1)!
                .split(',')
                .map((t) => t.trim().replaceAll("'", ''))
                .toList();
          }
        }
      }
      expect(byFile, {
        'pipeline_e2e_test.dart': ['e2e', 'e2e-a'],
        'pipeline_e2e_integration_test.dart': ['e2e', 'e2e-a'],
        'pipeline_e2e_sharding_test.dart': ['e2e', 'e2e-b'],
        'pipeline_e2e_audit1_test.dart': ['e2e', 'e2e-b'],
      });
    });

    // S-L1 -------------------------------------------------------------------
    test('S-L1: tests-ran never merge-multiples; the base-owned collector '
        'builds events/ before any check', () {
      final run = step(
        'tests-ran',
        'Verify tests actually ran',
      )['run'].toString();
      expect(run, contains('collect_events.sh'));
      // The collector's verdict gates the step: never `|| true`-ed away.
      expect(
        run,
        contains(
          r'bash "$col" events-dl events || { echo "::error::tests-ran RED',
        ),
      );
      expect(
        run.indexOf('collect_events.sh'),
        lessThan(run.indexOf('verify_unit()')),
      );
      expect(
        run.indexOf('collect_events.sh'),
        greaterThan(run.indexOf('tests_ran.sh; skipping')),
      );
      for (final j in jobs.entries) {
        for (final st in steps(j.key.toString())) {
          final w = st['with'];
          if (w is YamlMap) {
            expect(
              w.containsKey('merge-multiple'),
              isFalse,
              reason: '${j.key}: ${st['name']}',
            );
          }
        }
      }
      expect(
        File(
              p.join(mobile.path, 'tool', 'ci', 'collect_events.sh'),
            ).statSync().mode &
            0x40,
        isNot(0),
        reason: 'executable',
      );
    });
  }, skip: skip);

  group('phase 402 audit cycle 2 wiring', () {
    List<YamlMap> steps(String job) =>
        ((jobs[job] as YamlMap)['steps'] as YamlList).cast<YamlMap>().toList();
    List<String> needsOf(String job) {
      final n = (jobs[job] as YamlMap)['needs'];
      if (n == null) return const [];
      return n is YamlList ? [for (final x in n) x.toString()] : [n.toString()];
    }

    // N2 ---------------------------------------------------------------------
    test('N2 (audit 2): apk has NO gates-fast edge, stays required by ci-gate, '
        'and the unit shards do NOT wait for gates-fast', () {
      expect(needsOf('apk'), ['plan']);
      expect(needsOf('apk'), isNot(contains('gates-fast')));
      expect(needsOf('ci-gate'), contains('apk'));
      expect(needsOf('unit'), ['plan']);
      expect(
        needsOf('gates-fast'),
        isEmpty,
        reason: 'gates-fast starts at once',
      );
      // gate.sh must still demand apk (a skipped apk in a full run is RED).
      final gate = File(
        p.join(wfFile.parent.parent.parent.path, 'tool', 'ci', 'gate.sh'),
      ).readAsStringSync();
      expect(gate, contains('for j in unit tz-sweeps goldens apk; do'));
    });

    // N-L2 -------------------------------------------------------------------
    const trusted = 'ci-trusted-secrets';
    // The ONLY accepted `environment:` expressions: each evaluates to the
    // empty string (= no environment) on a pull_request event.
    // Phase 408 F7: coverage no longer references a secret nor declares an
    // environment; only the apk release leg keeps the trusted environment.
    final okEnvironment = {
      'apk':
          r"${{ (github.event_name != 'pull_request' && matrix.variant == "
              r"'release') && '" +
          trusted +
          r"' || '' }}",
    };

    test('N-L2: every job that references a secret declares the '
        '$trusted environment; no other job names one', () {
      final withSecrets = <String>{};
      final withEnv = <String>{};
      for (final j in jobs.entries) {
        final job = j.value as YamlMap;
        if (job.containsKey('environment')) withEnv.add(j.key.toString());
        final blob = job.toString();
        final refs = RegExp(r'secrets\.([A-Za-z0-9_]+)')
            .allMatches(blob)
            .map((m) => m.group(1)!)
            .where((n) => n != 'GITHUB_TOKEN');
        if (refs.isNotEmpty) withSecrets.add(j.key.toString());
      }
      // Phase 408 D9/F7: apk is the ONLY job with secrets / the environment.
      expect(withSecrets, {'apk'});
      expect(withEnv, {'apk'});
      expect(withEnv, withSecrets);
      expect((jobs['coverage'] as YamlMap).containsKey('environment'), isFalse);
    });

    test('N-L2: the environment expression is the pull_request-safe form '
        '(empty string on pull_request), never a bare literal', () {
      for (final e in okEnvironment.entries) {
        final env = (jobs[e.key] as YamlMap)['environment'];
        expect(env, isA<String>(), reason: e.key);
        expect(
          env.toString().replaceAll(RegExp(r'\s+'), ' ').trim(),
          e.value,
          reason: '${e.key}: must be "<non-PR> && env || \'\'"',
        );
        expect(env.toString(), startsWith(r'${{'));
        // A pull_request run takes the `|| ''` branch: the guard is a
        // conjunction headed by the != 'pull_request' test.
        expect(env.toString(), contains("github.event_name != 'pull_request'"));
        expect(env.toString(), endsWith("|| '' }}"));
      }
    });

    test('N-L2: the apk environment is the signed release leg only (the '
        'debug leg and every PR evaluate to no environment)', () {
      final env = (jobs['apk'] as YamlMap)['environment'].toString();
      expect(env, contains("matrix.variant == 'release'"));
    });

    test(
      'N-L2: the secret-using steps keep their own guards (belt and '
      'braces: a PR never reaches them even if the environment is empty)',
      () {
        // Phase 408 D9: apk only (coverage has no secret-using step any more).
        for (final st in steps('coverage')) {
          expect('${st['env']}${st['with']}', isNot(contains('secrets.')));
        }
        for (final st in steps('apk')) {
          if ('${st['env']}'.contains('secrets.')) {
            expect(
              st['if'].toString().replaceAll(RegExp(r'\s+'), ' '),
              contains("github.event_name != 'pull_request'"),
              reason: '${st['name']}',
            );
          }
        }
      },
    );

    // N-L1 -------------------------------------------------------------------
    test('N-L1: PR coverage is documented best-effort; the single codecov '
        'step stays SHA-pinned (v4) with fail_ci_if_error false', () {
      final src = wfFile.readAsStringSync();
      expect(src, contains('PR coverage is BEST-EFFORT'));
      expect(src, contains('dev / main runs'));
      // Phase 408 D9: one tokenless step, not two.
      final st = step('coverage', 'Upload coverage (pull_request, tokenless)');
      expect(
        st['uses'],
        matches(RegExp(r'^codecov/codecov-action@[0-9a-f]{40}$')),
      );
      expect(
        RegExp(r'codecov/codecov-action@[0-9a-f]{40}\s+# v4').hasMatch(src),
        isTrue,
        reason: 'the pin keeps its # v4 comment',
      );
      expect((st['with'] as YamlMap)['fail_ci_if_error'], isFalse);
    });
  }, skip: skip);

  // N-L3 ---------------------------------------------------------------------
  group('phase 402 audit cycle 2: test tag legs (N-L3)', () {
    test('every file under test/ tagged e2e carries exactly one of e2e-a / '
        'e2e-b, and neither leg tag appears without e2e', () {
      final root = Directory(p.join(Directory.current.path, 'test'));
      expect(root.existsSync(), isTrue);
      var scanned = 0;
      final bad = <String>[];
      for (final f in root.listSync(recursive: true)) {
        if (f is! File) continue;
        scanned++;
        // latin1: never trip on a non-UTF-8 fixture (grep -a lesson).
        final v = tagViolation(f.readAsStringSync(encoding: latin1));
        if (v != null) bad.add('${p.relative(f.path, from: root.path)}: $v');
      }
      expect(scanned, greaterThan(10));
      expect(bad, isEmpty);
    });

    test(
      'tagViolation: a file tagged e2e alone is red; the two legs are '
      'exclusive; leg tags need e2e; test-level e2e tags need the file tag',
      () {
        String file(String tags) => '@Tags($tags)\nlibrary;\nvoid main() {}\n';
        expect(tagViolation(file("['e2e']")), isNotNull);
        expect(tagViolation(file("['e2e', 'e2e-a', 'e2e-b']")), isNotNull);
        expect(tagViolation(file("['e2e-a']")), isNotNull);
        expect(tagViolation(file("['e2e-b']")), isNotNull);
        expect(tagViolation(file('["e2e", "e2e-a"]')), isNull);
        expect(tagViolation(file("['e2e', 'e2e-b']")), isNull);
        expect(tagViolation(file("['slow']")), isNull);
        expect(tagViolation('void main() {}\n'), isNull);
        // multi-line annotation
        expect(tagViolation("@Tags([\n  'e2e',\n])\nlibrary;\n"), isNotNull);
        expect(
          tagViolation("@Tags([\n  'e2e',\n  'e2e-a',\n])\nlibrary;\n"),
          isNull,
        );
        // a test-level e2e tag in an untagged file would run in NO leg
        expect(
          tagViolation(
            "void main() {\n  test('x', () {}, "
            'ta'
            "gs: 'e2e');\n}\n",
          ),
          isNotNull,
        );
        expect(
          tagViolation(
            "@Tags(['e2e', 'e2e-a'])\nlibrary;\nvoid main() {\n  test('x', () {}, "
            'ta'
            "gs: 'e2e');\n}\n",
          ),
          isNull,
        );
      },
    );
  }, skip: skip);

  group('phase 401 integration job wiring', () {
    List<YamlMap> steps(String job) =>
        ((jobs[job] as YamlMap)['steps'] as YamlList).cast<YamlMap>().toList();
    YamlMap byId(String id) => steps(
      'integration',
    ).singleWhere((s) => s['id'] == id, orElse: () => YamlMap());
    String script(String id) =>
        ((byId(id)['with'] as YamlMap)['script']).toString();

    test(
      'D4: needs plan; if = label gate AND (full OR integration_count != 0)',
      () {
        final job = jobs['integration'] as YamlMap;
        expect(job['needs'], 'plan');
        final c = job['if'].toString().replaceAll(RegExp(r'\s+'), ' ').trim();
        expect(
          c,
          "(github.event.action != 'labeled' || "
          "github.event.label.name == 'full-ci' || "
          "github.event.label.name == 'run-patrol') && "
          "(needs.plan.outputs.mode == 'full' || "
          "needs.plan.outputs.integration_count != '0')",
        );
        final outs = (jobs['plan'] as YamlMap)['outputs'] as YamlMap;
        expect(
          outs['integration_count'],
          r'${{ steps.sel.outputs.integration_count }}',
        );
      },
    );

    // 2026-11-06 (mobile-perf P0): the two part files could not finish
    // (~300 tests each at ~13 s/test vs a 1500 s bound, 6 attempts vs 180
    // min). FULL mode now runs `integrationShards` generated shards of
    // all_tests.dart as a matrix, each with its own 3 attempts.
    List<YamlMap> shardSteps() => steps('integration-shard');
    YamlMap shardById(String id) =>
        shardSteps().singleWhere((s) => s['id'] == id, orElse: () => YamlMap());
    String flat(Object? o) =>
        o.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    int generatorShards() => int.parse(
      RegExp(r'const integrationShards = (\d+);')
          .firstMatch(
            File('bin/gen_integration_entry.dart').readAsStringSync(),
          )!
          .group(1)!,
    );

    test('integration job: no part attempt left; FULL mode builds nothing '
        'there (setup selective-only, emulator only for selected) and the '
        'job publishes `entry` (FULL = parts)', () {
      final ids = [for (final s in steps('integration')) s['id']];
      expect(ids.where((i) => '$i'.startsWith('it-part')), isEmpty);
      expect(wfFile.readAsStringSync(), isNot(contains('all_tests_part')));
      // The Choose step runs `dart` (Flutter setup) in selective mode; Java and
      // the Gradle cache only once it picked `selected` (566 perf P2).
      expect(
        cond(step('integration', 'Set up Flutter, pub get, codegen')),
        "needs.plan.outputs.mode == 'selective'",
      );
      const afterChoose = [
        'Set up Java 17',
        'Restore Gradle cache',
        'Enable KVM',
        'Install Android SDK platform',
      ];
      final inames = [for (final s in steps('integration')) s['name']];
      for (final n in afterChoose) {
        expect(
          inames.indexOf(n),
          greaterThan(
            inames.indexOf(
              'Choose integration entry (selected flows or the full suite)',
            ),
          ),
          reason: n,
        );
        expect(
          inames.indexOf(n),
          lessThan(
            inames.indexOf('Pre-build the integration APK — selected flows'),
          ),
          reason: n,
        );
      }
      for (final n in afterChoose) {
        expect(
          cond(step('integration', n)),
          "steps.entry.outputs.entry == 'selected'",
          reason: n,
        );
      }
      final job = jobs['integration'] as YamlMap;
      expect(
        (job['outputs'] as YamlMap)['entry'],
        r'${{ steps.out.outputs.entry }}',
      );
      final out = byId('out');
      expect(cond(out), isEmpty, reason: 'runs in FULL and selective mode');
      final env = out['env'] as YamlMap;
      expect(env['MODE'], r'${{ needs.plan.outputs.mode }}');
      expect(env['ENTRY'], r'${{ steps.entry.outputs.entry }}');
      final names = [for (final s in steps('integration')) s['name']];
      expect(
        names.indexOf(out['name']),
        greaterThan(names.indexOf(byId('entry')['name'])),
      );
    });

    test('Publish integration entry (real bash): FULL -> parts; selective '
        'passes selected/parts through; anything else fails closed', () {
      final run = byId('out')['run'].toString();
      final d = Directory.systemTemp.createTempSync('it_out_');
      addTearDown(() => d.deleteSync(recursive: true));
      (int, String) go(String mode, String entry) {
        final o = File(p.join(d.path, 'o'))..writeAsStringSync('');
        final r = Process.runSync(
          'bash',
          ['-c', run],
          environment: {'MODE': mode, 'ENTRY': entry, 'GITHUB_OUTPUT': o.path},
        );
        return (r.exitCode, o.readAsStringSync().trim());
      }

      expect(go('full', ''), (0, 'entry=parts'));
      expect(go('full', 'selected'), (0, 'entry=parts'));
      expect(go('selective', 'selected'), (0, 'entry=selected'));
      expect(go('selective', 'parts'), (0, 'entry=parts'));
      expect(go('selective', '').$1, isNot(0));
      expect(go('selective', 'none').$1, isNot(0));
      expect(go('selective', 'parts\nentry=selected').$1, isNot(0));
    });

    test('566 L3 Publish integration entry (real bash): parts + '
        'it_fanout=false => deferred; selected never deferred; empty '
        'it_fanout = parts (old planner)', () {
      final run = byId('out')['run'].toString();
      expect(
        (byId('out')['env'] as YamlMap)['IT_FANOUT'],
        r'${{ needs.plan.outputs.it_fanout }}',
      );
      final d = Directory.systemTemp.createTempSync('it_out566_');
      addTearDown(() => d.deleteSync(recursive: true));
      (int, String, String) go(String mode, String entry, String fanout) {
        final o = File(p.join(d.path, 'o'))..writeAsStringSync('');
        final sum = File(p.join(d.path, 's'))..writeAsStringSync('');
        final r = Process.runSync(
          'bash',
          ['-c', run],
          environment: {
            'MODE': mode,
            'ENTRY': entry,
            'IT_FANOUT': fanout,
            'GITHUB_OUTPUT': o.path,
            'GITHUB_STEP_SUMMARY': sum.path,
          },
        );
        return (
          r.exitCode,
          o.readAsStringSync().trim(),
          sum.readAsStringSync(),
        );
      }

      expect(go('full', '', 'false').$2, 'entry=deferred');
      expect(go('full', '', 'false').$3, contains('fan-out deferred'));
      expect(go('selective', 'parts', 'false').$2, 'entry=deferred');
      expect(go('selective', 'selected', 'false').$2, 'entry=selected');
      expect(go('full', '', 'true').$2, 'entry=parts');
      expect(go('full', '', '').$2, 'entry=parts');
      expect(go('selective', 'parts', '').$2, 'entry=parts');
      expect(go('selective', 'none', 'false').$1, isNot(0));
    });

    test('integration-shard: an 8-leg matrix 1..N (N = the generator\'s '
        'integrationShards), fail-fast off, runs only for entry=parts, '
        '120-min ceiling, IT_SHARD/IT_SHARDS from the matrix on every '
        'consuming STEP (no job-level env)', () {
      final job = jobs['integration-shard'] as YamlMap;
      final n = generatorShards();
      expect(n, 8);
      final strat = job['strategy'] as YamlMap;
      expect(strat['fail-fast'], isFalse);
      expect((strat['matrix'] as YamlMap)['shard'], [
        for (var i = 1; i <= n; i++) i,
      ]);
      expect(job['needs'], ['plan', 'integration']);
      // plan.sh never emits emu_scope=skip (audit 14): the shard matrix has no skip condition;
      // a stray skip is rejected by gate.sh instead (pinned in the WP10 group).
      expect(job['if'], "needs.integration.outputs.entry == 'parts'");
      expect(job['timeout-minutes'], 120);
      // mobile-perf cycle 3 P2: ONE wave (8 legs), so the critical path is
      // entry + one 120-min shard, under the 205-min ci-gate wait; 8 + the
      // other PR jobs stay within the account-wide 20-job limit.
      expect(strat['max-parallel'], n);
      expect(job['timeout-minutes'] as int, lessThan(205 - 60));
      // PR #137: a job-level env block breaks dst_rail_ci_coverage_test
      // (the main suite must stay UTC); every reader carries its own env.
      expect(job.containsKey('env'), isFalse);
      final readers = [
        for (final s in shardSteps())
          if (RegExp(r'\$IT_SHARDS?\b').hasMatch(
            '${s['run'] ?? ''}${(s['with'] as YamlMap?)?['script'] ?? ''}',
          ))
            s,
      ];
      expect(
        [for (final s in readers) s['name']],
        [
          'Generate the shard entry',
          for (var k = 1; k <= 3; k++)
            'Run integration tests — shard (attempt $k)',
          'Verify the shard passed on some attempt',
        ],
      );
      for (final s in readers) {
        final env = s['env'] as YamlMap;
        final body =
            '${s['run'] ?? ''}${(s['with'] as YamlMap?)?['script'] ?? ''}';
        expect(env['IT_SHARD'], r'${{ matrix.shard }}', reason: '${s['name']}');
        if (body.contains(r'$IT_SHARDS')) {
          expect(env['IT_SHARDS'], n, reason: '${s['name']}');
        }
      }
      expect(job['name'], contains('/$n'));
    });

    // Phase 576 D6: without it_timings.json the bound covers the largest
    // COUNT shard (1.2 x testWidgets x 12 s); with it, the largest SECONDS
    // shard of the generator's own weights (1.2 x seconds + 240 s (attempt
    // overhead: install, launch, group start-up; measured mean 168 s, worst
    // about 410 s, phase 592)),
    // and the count rule is NOT applied (a fast shard may hold > 104 tests).
    test('QA INFO (perf cycle 3) + phase 576 D6: the shard bound covers the '
        'LARGEST real shard (count rule, or seconds rule with timings) and '
        'equals the selected upper clamp; 3 attempts fit the 120-min leg', () {
      final repo = p.normalize(
        p.join(Directory.current.path, '..', '..', '..'),
      );
      final names = entrygen.partFlows(
        File(p.join(repo, entrygen.allTestsFile)).readAsStringSync(),
      );
      expect(names, isNotEmpty);
      // Keyed like the generator's shard mode (and it_timings.json flows).
      final counts = <String, int>{
        for (final f in names)
          'integration_test/$f': entrygen.testWidgetsCount(
            File(p.join(repo, 'integration_test', f)).readAsStringSync(),
          ),
      };
      final need = requiredShardBound(counts, entrygen.loadTimings(repo));
      final script =
          (shardById('it-shard-attempt-1')['with'] as YamlMap)['script']
              .toString();
      final bound = int.parse(
        RegExp(r'shard\.log (\d+) ').firstMatch(script)!.group(1)!,
      );
      expect(bound, greaterThanOrEqualTo(need.seconds), reason: need.why);
      final sel = byId('entry')['run'].toString();
      expect(sel, contains('[ "\$bound" -gt $bound ] && bound=$bound'));
      // setup ~8 + pre-build <= 15 + 3 x (boot <= 5 + bound).
      expect(8 + 15 + 3 * (5 + bound / 60), lessThanOrEqualTo(120));
    });

    test('phase 576 D6 (fixture): with timings a seconds-fast shard holding '
        '> 104 testWidgets fits the real bound; a 1.2x seconds overrun does '
        'not; without timings the count rule decides', () {
      final script =
          (shardById('it-shard-attempt-1')['with'] as YamlMap)['script']
              .toString();
      final bound = int.parse(
        RegExp(r'shard\.log (\d+) ').firstMatch(script)!.group(1)!,
      );
      // 8 flows (one per shard), each 120 testWidgets: the count rule wants
      // 1.2 x 120 x 12 = 1728 s > bound.
      final counts = <String, int>{
        for (var i = 0; i < entrygen.integrationShards; i++)
          'integration_test/f${i}_test.dart': 120,
      };
      final countOnly = requiredShardBound(counts, null);
      expect(countOnly.seconds, greaterThan(bound), reason: countOnly.why);
      // Measured fast: 900 s per flow -> 1.2 x 900 + 240 = 1320 s <= bound.
      final fast = requiredShardBound(counts, {
        for (final f in counts.keys) f: 900,
      });
      expect(fast.seconds, 1320);
      expect(bound, greaterThanOrEqualTo(fast.seconds), reason: fast.why);
      // A seconds shard whose 1.2x (+ build) overruns the bound is red.
      final slow = requiredShardBound(counts, {
        for (final f in counts.keys) f: 1200,
      });
      expect(slow.seconds, (1.2 * 1200).ceil() + 240);
      expect(slow.seconds, greaterThan(bound), reason: slow.why);
      // Timings naming no flow fall back to the count rule.
      expect(
        requiredShardBound(counts, {'integration_test/gone_test.dart': 1}),
        countOnly,
      );
    });

    test('phase 576 D5: each shard attempt keeps its filtered events under '
        'runner.temp/it-diag/attempt-<n>/ (n = its IT_ATTEMPT); no other step '
        'or job sets IT_EVENTS_KEEP', () {
      for (var k = 1; k <= 3; k++) {
        final env = shardById('it-shard-attempt-$k')['env'] as YamlMap;
        expect(env['IT_ATTEMPT'], k, reason: 'attempt $k');
        expect(
          env['IT_EVENTS_KEEP'],
          '\${{ runner.temp }}/it-diag/attempt-$k/events.json',
          reason: 'attempt $k',
        );
      }
      final keepers = <String>[];
      for (final MapEntry(:key, :value) in jobs.entries) {
        final job = value as YamlMap;
        if ((job['env'] as YamlMap?)?.containsKey('IT_EVENTS_KEEP') ?? false) {
          keepers.add('$key (job env)');
        }
        for (final s
            in ((job['steps'] as YamlList?) ?? YamlList()).cast<YamlMap>()) {
          final env = s['env'] as YamlMap?;
          final body = '${s['run'] ?? ''}${(s['with'] as YamlMap?) ?? ''}';
          if ((env?.containsKey('IT_EVENTS_KEEP') ?? false) ||
              body.contains('IT_EVENTS_KEEP')) {
            keepers.add('$key/${s['id'] ?? s['name']}');
          }
        }
      }
      expect(keepers, [
        for (var k = 1; k <= 3; k++) 'integration-shard/it-shard-attempt-$k',
      ]);
      expect(
        (wf['env'] as YamlMap?)?.containsKey('IT_EVENTS_KEEP'),
        isNot(true),
      );
      for (var k = 1; k <= 3; k++) {
        final env = byId('it-sel-attempt-$k')['env'] as YamlMap?;
        expect(
          env?.containsKey('IT_EVENTS_KEEP'),
          isNot(true),
          reason: 'sel $k',
        );
      }
    });

    test('shard entry step: the generator in --shard K/N mode with an EMPTY '
        'packages config, target removed first, fail closed unless '
        'entry=shard', () {
      final g = shardSteps().singleWhere(
        (s) => s['name'] == 'Generate the shard entry',
      );
      final run = g['run'].toString();
      expect(run, contains('set -euo pipefail'));
      expect(run, contains('{"configVersion":2,"packages":[]}'));
      final rm = run.indexOf('rm -rf integration_test/ci_shard_tests.dart');
      final gen = run.indexOf(
        r'dart --packages="$pk" '
        'tool/ci/affected_tests/bin/gen_integration_entry.dart',
      );
      expect(rm, isNonNegative);
      expect(gen, greaterThan(rm));
      expect(flat(run), contains(r'--shard "$IT_SHARD/$IT_SHARDS"'));
      expect(
        run,
        contains(
          r'''[ "$(sed -n 's/^entry=//p' "$RUNNER_TEMP/shard.out")" = shard ]''',
        ),
      );
      final names = [for (final s in shardSteps()) s['name']];
      expect(
        names.indexOf('Generate the shard entry'),
        lessThan(names.indexOf('Run integration tests — shard (attempt 1)')),
      );
    });

    test('shard attempts: ONE run_it_attempt.sh call on the generated entry '
        '(PR tree, 1500 s bound, own state dir, label SHARD K), -gpu guest '
        '-feature -Vulkan, identical, chained with the deterministic skip', () {
      final a1 = (shardById('it-shard-attempt-1')['with'] as YamlMap)['script']
          .toString()
          .trim();
      expect(
        a1,
        'bash tool/ci/it_diag.sh stop-build-daemons\n'
        'bash tool/ci/it_diag.sh run "\$RUNNER_TEMP/it-diag/attempt-\$IT_ATTEMPT" '
        '-- bash tool/ci/run_it_attempt.sh integration_test/ci_shard_tests.dart '
        'shard.log 1500 "\$RUNNER_TEMP/it-shard" "SHARD \$IT_SHARD"',
      );
      for (var k = 1; k <= 3; k++) {
        final st = shardById('it-shard-attempt-$k');
        final w = st['with'] as YamlMap;
        expect(w['script'].toString().trim(), a1, reason: 'attempt $k');
        // PR #137: per-attempt diagnostics dir, from step-level env.
        expect((st['env'] as YamlMap)['IT_ATTEMPT'], k, reason: 'attempt $k');
        expect(st['continue-on-error'], isTrue);
        // PR #137 run 42230622003: a post-verdict hang ate the job ceiling.
        // Step cap >= boot 5 + 1500 s bound + 60 s kill-after, and the
        // pre-build (15) + 3 caps stay within the 120-min job ceiling.
        expect(st['timeout-minutes'], 35, reason: 'attempt $k');
        expect(5 + (1500 + 60) / 60, lessThan(st['timeout-minutes'] as int));
        expect(15 + 3 * (st['timeout-minutes'] as int), lessThanOrEqualTo(120));
        expect(
          w['emulator-options'],
          '-no-window -no-snapshot -noaudio -no-boot-anim -camera-back none '
          '-gpu guest -feature -Vulkan',
          reason: 'attempt $k',
        );
        // PR #137 run 42243856309: the emulator process died at fixed tests
        // with healthy memory; hiding guest Vulkan makes Impeller use GLES.
        expect(
          w['emulator-options'].toString(),
          endsWith(' -feature -Vulkan'),
          reason: 'attempt $k',
        );
        expect(
          st['uses'].toString(),
          startsWith('reactivecircus/android-emulator-runner@'),
        );
      }
      expect(cond(shardById('it-shard-attempt-1')), 'success()');
      for (final id in [
        for (var k = 1; k <= 3; k++) 'it-shard-attempt-$k',
        for (var k = 1; k <= 3; k++) 'it-sel-attempt-$k',
      ]) {
        final st = id.startsWith('it-sel') ? byId(id) : shardById(id);
        // cycle 2 P2: a bounded boot, so the 120-min ceiling covers 3 attempts.
        expect(
          (st['with'] as YamlMap)['emulator-boot-timeout'],
          300,
          reason: id,
        );
      }
      expect(
        cond(shardById('it-shard-attempt-2')),
        "steps.it-shard-attempt-1.outcome == 'failure'",
      );
      expect(
        cond(shardById('it-shard-attempt-3')),
        "steps.it-shard-attempt-1.outcome == 'failure' && "
        "steps.it-shard-attempt-2.outcome == 'failure' && "
        "steps.it-shard-attempt-2.outputs.deterministic != 'true'",
      );
      final v = shardSteps().singleWhere(
        (s) => s['name'] == 'Verify the shard passed on some attempt',
      );
      expect(cond(v), 'always()');
      final env = v['env'] as YamlMap;
      for (var k = 1; k <= 3; k++) {
        expect(env['A$k'], '\${{ steps.it-shard-attempt-$k.outcome }}');
      }
    });

    // QA 2026-11-06: the shard entry step EXECUTED (stand-in `dart`), not only
    // pinned as text: a refused / crashed generator, or one that prints
    // something other than entry=shard, must turn the step red (pipefail on
    // the tee pipe + the entry= check), and a stale entry never survives.
    test('shard entry step (real bash): green only on entry=shard with exit '
        '0; refusal, crash after entry=shard, or another entry is RED; the '
        'stale entry is removed first', () {
      final run = shardSteps()
          .singleWhere((s) => s['name'] == 'Generate the shard entry')['run']
          .toString();
      final w = Directory.systemTemp.createTempSync('shard_step_');
      addTearDown(() => w.deleteSync(recursive: true));
      Directory(p.join(w.path, 'bin')).createSync();
      Directory(p.join(w.path, 'integration_test')).createSync();
      final dart = File(p.join(w.path, 'bin', 'dart'))
        ..writeAsStringSync(
          '#!/bin/bash\necho "\$*" > "${w.path}/dart_args"\n'
          'printf "%b" "\$FAKE_OUT"\nexit "\${FAKE_RC:-0}"\n',
        );
      Process.runSync('chmod', ['+x', dart.path]);
      final summary = File(p.join(w.path, 'summary'));
      final stale = File(
        p.join(w.path, 'integration_test', 'ci_shard_tests.dart'),
      );
      int go(String out, int rc) {
        stale.writeAsStringSync("group('stale', s.main);");
        summary.writeAsStringSync('');
        final r = Process.runSync(
          'bash',
          ['-c', run],
          workingDirectory: w.path,
          environment: {
            'PATH': '${p.join(w.path, 'bin')}:${Platform.environment['PATH']}',
            'FAKE_OUT': out,
            'FAKE_RC': '$rc',
            'IT_SHARD': '3',
            'IT_SHARDS': '8',
            'RUNNER_TEMP': w.path,
            'GITHUB_WORKSPACE': w.path,
            'GITHUB_STEP_SUMMARY': summary.path,
          },
        );
        expect(stale.existsSync(), isFalse, reason: 'stale entry ($out)');
        return r.exitCode;
      }

      expect(go(r'entry=shard\ncount=19\ntests=74\n', 0), 0);
      expect(summary.readAsStringSync(), contains('count: 19'));
      expect(summary.readAsStringSync(), contains('tests: 74'));
      expect(
        File(p.join(w.path, 'dart_args')).readAsStringSync(),
        contains('--shard 3/8 --repo ${w.path}'),
      );
      expect(go(r'entry=error\n', 1), isNot(0), reason: 'refused');
      expect(go(r'entry=shard\ncount=19\n', 1), isNot(0), reason: 'crashed');
      expect(go(r'entry=selected\ncount=1\n', 0), isNot(0), reason: 'other');
      expect(go('', 0), isNot(0), reason: 'silent');
    });

    test('shard verify (real bash): passes iff some attempt succeeded', () {
      final run = shardSteps()
          .singleWhere(
            (s) => s['name'] == 'Verify the shard passed on some attempt',
          )['run']
          .toString();
      int go(String a1, String a2, String a3) => Process.runSync(
        'bash',
        ['-c', run],
        environment: {
          'A1': a1,
          'A2': a2,
          'A3': a3,
          'IT_SHARD': '3',
          'IT_SHARDS': '8',
        },
      ).exitCode;
      expect(go('success', 'skipped', 'skipped'), 0);
      expect(go('failure', 'success', 'skipped'), 0);
      expect(go('failure', 'failure', 'success'), 0);
      expect(go('failure', 'failure', 'skipped'), isNot(0));
      expect(go('failure', 'failure', 'failure'), isNot(0));
      expect(go('skipped', 'skipped', 'skipped'), isNot(0));
      expect(go('', '', ''), isNot(0));
    });

    test('fan-in: integration-verify carries the old check name, needs the '
        'entry job AND the shard matrix, runs unless cancelled / no '
        'integration; ci-gate needs every job', () {
      final v = jobs['integration-verify'] as YamlMap;
      expect(v['name'], 'Integration tests (emulator)');
      expect(
        (jobs['integration'] as YamlMap)['name'],
        isNot('Integration tests (emulator)'),
      );
      expect(v['needs'], ['plan', 'integration', 'integration-shard']);
      expect(
        v['if'],
        r"${{ !cancelled() && needs.integration.result != 'skipped' }}",
      );
      final env =
          ((v['steps'] as YamlList).single as YamlMap)['env'] as YamlMap;
      expect(env['INTEGRATION'], r'${{ needs.integration.result }}');
      expect(env['ENTRY'], r'${{ needs.integration.outputs.entry }}');
      expect(env['SHARDS'], r'${{ needs.integration-shard.result }}');
      final gate = (jobs['ci-gate'] as YamlMap)['needs'] as YamlList;
      // Every job is in ci-gate's needs (a job left out is never judged).
      // 603 WP10: integration-host is judged (parity-check is not).
      expect(
        gate.toSet(),
        {...jobs.keys.cast<String>()}
          ..remove('ci-gate')
          ..removeAll({'parity-check', 'dev-red-report', 'coverage'}),
      );
    });

    test('fan-in verdict (real bash): selected needs only the entry job; '
        'parts needs EVERY shard (skipped/failed/cancelled RED); a failed '
        'entry job or an unknown entry is RED', () {
      final run = ((jobs['integration-verify'] as YamlMap)['steps'] as YamlList)
          .cast<YamlMap>()
          .single['run']
          .toString();
      int go(String integ, String entry, String shards) => Process.runSync(
        'bash',
        ['-c', run],
        environment: {'INTEGRATION': integ, 'ENTRY': entry, 'SHARDS': shards},
      ).exitCode;
      expect(go('success', 'selected', 'skipped'), 0);
      expect(go('success', 'parts', 'success'), 0);
      for (final s in ['skipped', 'failure', 'cancelled', '']) {
        expect(go('success', 'parts', s), isNot(0), reason: s);
      }
      expect(go('failure', 'selected', 'skipped'), isNot(0));
      expect(go('failure', 'parts', 'success'), isNot(0));
      expect(go('cancelled', 'parts', 'success'), isNot(0));
      expect(go('success', '', 'success'), isNot(0));
      expect(go('success', 'none', 'success'), isNot(0));
      // Phase 566 L3: no IT_FANOUT in the env => `deferred` fails closed.
      expect(go('success', 'deferred', 'skipped'), isNot(0));
    });

    test('566 L3 fan-in verdict (real bash): deferred is green only with '
        'it_fanout=false; parts / selected unchanged', () {
      final st = ((jobs['integration-verify'] as YamlMap)['steps'] as YamlList)
          .cast<YamlMap>()
          .single;
      expect(
        (st['env'] as YamlMap)['IT_FANOUT'],
        r'${{ needs.plan.outputs.it_fanout }}',
      );
      final run = st['run'].toString();
      int go(String entry, String shards, String fanout) => Process.runSync(
        'bash',
        ['-c', run],
        environment: {
          'INTEGRATION': 'success',
          'ENTRY': entry,
          'SHARDS': shards,
          'IT_FANOUT': fanout,
        },
      ).exitCode;
      expect(go('deferred', 'skipped', 'false'), 0);
      expect(go('deferred', 'skipped', 'true'), isNot(0));
      expect(go('deferred', 'skipped', ''), isNot(0));
      expect(go('parts', 'skipped', 'false'), isNot(0));
      expect(go('parts', 'success', 'false'), 0);
      expect(go('selected', 'skipped', 'false'), 0);
    });

    const attemptScript =
        r'bash "$GITHUB_WORKSPACE/trusted/tool/ci/run_it_attempt.sh" '
        r'integration_test/ci_selected_tests.dart selected.log '
        r'"$SEL_BOUND" "$RUNNER_TEMP/it-sel"';

    test('P7/S5: the three selected attempts are ONE base-owned script call '
        '(no inline copy of the timeout/success logic)', () {
      for (var k = 1; k <= 3; k++) {
        final sc = script('it-sel-attempt-$k').trim();
        expect(sc, attemptScript, reason: 'attempt $k');
        expect(sc, isNot(contains('flutter test')));
        final env = byId('it-sel-attempt-$k')['env'] as YamlMap;
        expect(env['SEL_BOUND'], r'${{ steps.entry.outputs.bound }}');
        expect(byId('it-sel-attempt-$k')['continue-on-error'], isTrue);
        // -gpu guest: no host-side ColorBuffer crash on app relaunch (mirrors
        // the Patrol job; why: docs/ci/patrol.md#patrol-gpu-guest).
        expect(
          (byId('it-sel-attempt-$k')['with'] as YamlMap)['emulator-options'],
          '-no-window -no-snapshot -noaudio -no-boot-anim -camera-back none '
          '-gpu guest',
          reason: 'attempt $k',
        );
        expect(
          byId('it-sel-attempt-$k')['if'].toString(),
          startsWith("steps.entry.outputs.entry == 'selected'"),
        );
      }
      // The script lives under tool/ci (forced FULL when edited) and is run
      // from the BASE checkout.
      expect(File('../run_it_attempt.sh').existsSync(), isTrue);
    });

    test('P5: attempt 2 needs 1 failed; attempt 3 needs 1 and 2 failed and '
        'attempt 2 NOT flagged deterministic', () {
      expect(
        byId('it-sel-attempt-2')['if'],
        "steps.entry.outputs.entry == 'selected' && "
        "steps.it-sel-attempt-1.outcome == 'failure'",
      );
      expect(
        byId('it-sel-attempt-3')['if'],
        "steps.entry.outputs.entry == 'selected' && "
        "steps.it-sel-attempt-1.outcome == 'failure' && "
        "steps.it-sel-attempt-2.outcome == 'failure' && "
        "steps.it-sel-attempt-2.outputs.deterministic != 'true'",
      );
    });

    test('entry step: selective only, generator + attempt script from the '
        'BASE checkout, every non-"selected" result falls back to parts', () {
      final e = byId('entry');
      expect(e['if'], "needs.plan.outputs.mode == 'selective'");
      final run = e['run'].toString();
      expect(run, contains(r'$GITHUB_WORKSPACE/trusted/tool/ci'));
      expect(run, contains('gen_integration_entry.dart'));
      expect(run, contains('run_it_attempt.sh'));
      expect(run, contains('entry=parts'));
      final names = steps('integration').map((s) => s['name']).toList();
      expect(
        names.indexOf('Checkout trusted tooling (base commit)'),
        lessThan(names.indexOf(e['name'])),
      );
      final trusted = steps('integration').singleWhere(
        (s) => s['name'] == 'Checkout trusted tooling (base commit)',
      );
      expect((trusted['with'] as YamlMap)['path'], 'trusted');
      expect(
        (trusted['with'] as YamlMap)['ref'],
        r'${{ github.event.pull_request.base.sha || github.sha }}',
      );
      expect(cond(trusted), "needs.plan.outputs.mode == 'selective'");
    });

    test('S1: the entry step deletes any PR-made target BEFORE the generator '
        'runs', () {
      final run = byId('entry')['run'].toString();
      final rm = run.indexOf('rm -rf integration_test/ci_selected_tests.dart');
      final gen = run.indexOf('dart --packages=');
      expect(rm, isNonNegative);
      expect(gen, greaterThan(rm));
    });

    test('S3: the generator runs with an EMPTY packages config (the PR '
        'tree\'s .dart_tool is ignored) and has no package imports', () {
      final run = byId('entry')['run'].toString();
      expect(run, contains(r'dart --packages="$pk" "$gen"'));
      expect(run, contains('{"configVersion":2,"packages":[]}'));
      expect(run, isNot(contains(r'dart "$gen"')));
      final src = File('bin/gen_integration_entry.dart').readAsStringSync();
      final imports = RegExp(
        '^import\\s+[\'"]([^\'"]+)[\'"]',
        multiLine: true,
      ).allMatches(src).map((m) => m.group(1)!).toList();
      expect(imports, isNotEmpty);
      expect(
        imports.where((i) => !i.startsWith('dart:')),
        isEmpty,
        reason: 'the generator must stay dart:-only: $imports',
      );
    });

    test('P3/P4 (perf cycle 3 P2): bound = clamp(480 + 20 * tests, 600, '
        '1500 = the shard bound); the YAML flow AND test caps equal the generator caps (one '
        'shard); the integration job ceiling is 120 min', () {
      final run = byId('entry')['run'].toString();
      expect(run, contains(r'bound=$((480 + 20 * tests))'));
      expect(run, contains(r'[ "$bound" -lt 600 ] && bound=600'));
      expect(run, contains(r'[ "$bound" -gt 1500 ] && bound=1500'));
      expect(run, contains('bound=1500\n'));
      expect(run, isNot(contains('1800')));
      expect(run, contains(r'echo "bound=$bound"'));
      expect(run, contains(r'echo "tests=$tests"'));
      final src = File('bin/gen_integration_entry.dart').readAsStringSync();
      String gen(String n) =>
          RegExp('const $n = (\\d+);').firstMatch(src)!.group(1)!;
      expect(
        RegExp(r'"\$c" -le (\d+)').firstMatch(run)!.group(1)!,
        gen('maxSelectedFlows'),
      );
      expect(
        RegExp(r'"\$n" -le (\d+)').firstMatch(run)!.group(1)!,
        gen('maxSelectedTests'),
      );
      expect((jobs['integration'] as YamlMap)['timeout-minutes'], 120);
    });

    test('P2 (perf cycle 2): the debug APK is pre-built ONCE before attempt 1 '
        '(outside the bound) by prebuild_it_apk.sh, in both families; attempt '
        '1 needs it; the selected one is base-owned and its absence falls '
        'back to the shards', () {
      final names = [for (final s in steps('integration')) s['name']];
      final sb = byId('it-sel-build');
      expect(cond(sb), "steps.entry.outputs.entry == 'selected'");
      expect(
        sb['run'].toString().trim(),
        r'bash "$GITHUB_WORKSPACE/trusted/tool/ci/prebuild_it_apk.sh" '
        'integration_test/ci_selected_tests.dart',
      );
      expect(sb['timeout-minutes'], 15);
      expect(
        names.indexOf(sb['name']),
        allOf(
          greaterThan(names.indexOf('Install Android SDK platform')),
          lessThan(names.indexOf(byId('it-sel-attempt-1')['name'])),
        ),
      );
      expect(
        cond(byId('it-sel-attempt-1')),
        "steps.entry.outputs.entry == 'selected' && "
        "steps.it-sel-build.outcome == 'success'",
      );
      expect(
        byId('entry')['run'].toString(),
        contains(r'[ -f "$t/prebuild_it_apk.sh" ]'),
      );
      final hb = shardById('it-shard-build');
      expect(cond(hb), isEmpty, reason: 'attempt 1 is gated by success()');
      expect(
        hb['run'].toString().trim(),
        'bash tool/ci/prebuild_it_apk.sh integration_test/ci_shard_tests.dart',
      );
      expect(hb['timeout-minutes'], 15);
      final sn = [for (final s in shardSteps()) s['name']];
      expect(
        sn.indexOf(hb['name']),
        allOf(
          greaterThan(sn.indexOf('Install Android SDK platform')),
          greaterThan(sn.indexOf('Generate the shard entry')),
          lessThan(sn.indexOf('Run integration tests — shard (attempt 1)')),
        ),
      );
      expect(File('../prebuild_it_apk.sh').existsSync(), isTrue);
    });

    test('PR #137 memory: Gradle runs daemon-less with in-process Kotlin '
        'BEFORE the pre-build, the daemons are stopped after it, and every '
        'shard attempt uploads its diagnostics (never a verdict)', () {
      final sn = [for (final s in shardSteps()) s['name']];
      final g = shardSteps().singleWhere(
        (s) => s['name'] == 'Gradle without lingering daemons',
      );
      expect(cond(g), isEmpty);
      final run = g['run'].toString();
      expect(run, contains('>>~/.gradle/gradle.properties'));
      expect(run, contains("'org.gradle.daemon=false'"));
      expect(run, contains("'kotlin.compiler.execution.strategy=in-process'"));
      // 603 WP3 / 596: the retry lives in the shared composite (pinned for every
      // Gradle job in 'every Gradle job applies the network retry').
      expect(run, isNot(contains('network.retry')));
      final stop = shardSteps().singleWhere(
        (s) => s['name'] == 'Stop the build daemons',
      );
      expect(
        stop['run'].toString().trim(),
        'bash tool/ci/it_diag.sh stop-build-daemons',
      );
      final build = shardById('it-shard-build')['name'];
      expect(sn.indexOf(g['name']), lessThan(sn.indexOf(build)));
      expect(
        sn.indexOf(g['name']),
        greaterThan(sn.indexOf('Restore Gradle cache')),
      );
      expect(
        sn.indexOf(stop['name']),
        allOf(
          greaterThan(sn.indexOf(build)),
          lessThan(sn.indexOf('Run integration tests — shard (attempt 1)')),
        ),
      );
      final up = shardSteps().singleWhere(
        (s) => s['name'] == 'Upload emulator diagnostics — shard',
      );
      expect(
        cond(up),
        r"${{ !cancelled() && steps.it-shard-attempt-1.outcome != 'skipped' }}",
      );
      expect(
        up['uses'].toString(),
        matches(RegExp(r'^actions/upload-artifact@[0-9a-f]{40}$')),
      );
      expect(up.containsKey('continue-on-error'), isFalse);
      final w = up['with'] as YamlMap;
      expect(w['name'], r'it-diag-shard-${{ matrix.shard }}');
      expect(w['path'], r'${{ runner.temp }}/it-diag/');
      expect(w['if-no-files-found'], 'ignore');
      // Public repo: emulator DB dumps / logcat must not live the 90d default.
      expect(w['retention-days'], 7);
      expect(
        sn.indexOf(up['name']),
        greaterThan(sn.indexOf('Run integration tests — shard (attempt 3)')),
      );
      expect(File('../it_diag.sh').existsSync(), isTrue);
    });

    test('S2: a PR-made trusted/ is removed BEFORE the base checkout, and the '
        'checkout is proven to be the base commit before anything runs', () {
      final names = [for (final s in steps('integration')) s['name']];
      final rm = names.indexOf('Remove any PR-made trusted/ path');
      final co = names.indexOf('Checkout trusted tooling (base commit)');
      final vf = names.indexOf(
        'Verify the trusted checkout is the base commit',
      );
      final ch = names.indexOf(byId('entry')['name']);
      expect(rm, isNonNegative);
      expect(co, greaterThan(rm));
      expect(vf, greaterThan(co));
      expect(ch, greaterThan(vf));
      final rmStep = steps('integration')[rm];
      expect(rmStep['run'], r'rm -rf "$GITHUB_WORKSPACE/trusted"');
      expect(cond(rmStep), "needs.plan.outputs.mode == 'selective'");
      final vs = steps('integration')[vf];
      expect(cond(vs), "needs.plan.outputs.mode == 'selective'");
      expect(vs['run'], contains('rev-parse HEAD'));
      expect(
        (vs['env'] as YamlMap)['EXPECTED_SHA'],
        r'${{ github.event.pull_request.base.sha || github.sha }}',
      );
    });

    test('S4: no `run:` step of the integration job interpolates step '
        'outputs / needs / event data into the script text', () {
      for (final st in [
        ...steps('integration'),
        ...steps('integration-shard'),
        ...steps('integration-verify'),
      ]) {
        final run = (st['run'] ?? '').toString();
        expect(
          RegExp(r'\$\{\{\s*(steps|needs|github\.event|matrix)').hasMatch(run),
          isFalse,
          reason: '${st['name']}',
        );
      }
      final v = steps('integration').singleWhere(
        (s) => s['name'] == 'Verify integration tests passed on some attempt',
      );
      final env = v['env'] as YamlMap;
      expect(env['ENTRY'], r'${{ steps.entry.outputs.entry }}');
      for (var k = 1; k <= 3; k++) {
        expect(env['SEL$k'], '\${{ steps.it-sel-attempt-$k.outcome }}');
      }
    });

    test('integration verify step (real bash): judges the selected attempts '
        'when selected; any other entry defers to the shards + fan-in', () {
      final v = steps('integration').singleWhere(
        (s) => s['name'] == 'Verify integration tests passed on some attempt',
      );
      final run = v['run'].toString();
      expect(run, isNot(contains('P1A')));
      int go(String entry, List<String> sel) => Process.runSync(
        'bash',
        ['-c', run],
        environment: {
          'ENTRY': entry,
          for (var k = 1; k <= 3; k++) 'SEL$k': sel[k - 1],
        },
      ).exitCode;
      expect(go('selected', ['failure', 'success', 'skipped']), 0);
      expect(go('selected', ['failure', 'failure', 'skipped']), isNot(0));
      expect(go('selected', ['skipped', 'skipped', 'skipped']), isNot(0));
      expect(go('parts', ['skipped', 'skipped', 'skipped']), 0);
      expect(go('', ['skipped', 'skipped', 'skipped']), 0);
    });

    test('P2: Gradle cache restored in the selective entry job and every '
        'shard; SAVED only by shard 1 outside pull_request; SHA-pinned; same '
        'key; no combined actions/cache', () {
      final restore = shardById('gradle-cache');
      final ru = restore['uses'].toString();
      expect(ru, matches(RegExp(r'^actions/cache/restore@[0-9a-f]{40}$')));
      final selRestore = byId('gradle-cache');
      expect(selRestore['uses'], ru);
      expect(
        (selRestore['with'] as YamlMap)['key'],
        (restore['with'] as YamlMap)['key'],
      );
      expect(
        steps('integration').where((s) => s['name'] == 'Save Gradle cache'),
        isEmpty,
        reason: 'selective runs are PR-only: a save there could never run',
      );
      final save = shardSteps().singleWhere(
        (s) => s['name'] == 'Save Gradle cache',
      );
      expect(save['uses'].toString(), startsWith('actions/cache/save@'));
      expect(
        save['uses'].toString().split('@').last,
        ru.split('@').last,
        reason: 'one pinned version for restore and save',
      );
      expect(cond(save), contains("github.event_name != 'pull_request'"));
      // perf cycle 2 P2: saved also on a red shard once the build ran;
      // cycle 3: never on a cancelled run.
      expect(cond(save), startsWith(r'${{ !cancelled() && '));
      expect(cond(save), isNot(contains('always()')));
      expect(cond(save), isNot(contains('success()')));
      expect(
        cond(save),
        contains("steps.it-shard-attempt-1.outcome != 'skipped'"),
      );
      expect(cond(save), contains('matrix.shard == 1'));
      final rw = restore['with'] as YamlMap;
      final sw = save['with'] as YamlMap;
      // N1: the SAVE key is the restore step's own computed key.
      expect(sw['key'], r'${{ steps.gradle-cache.outputs.cache-primary-key }}');
      expect(sw['key'].toString(), isNot(contains('hashFiles')));
      expect(sw['path'], rw['path']);
      expect(rw['key'], contains("hashFiles('android/**/*.gradle*'"));
      // The Flutter SDK's own Gradle plugin classpath (Kotlin stdlib / KGP)
      // changes with the floating 3.41.x patch: it must be part of the key.
      expect(
        rw['key'],
        contains(r'flutter${{ steps.flutter-setup.outputs.flutter-version }}'),
      );
      expect(rw['key'], contains('gradle-wrapper.properties'));
      expect(rw['key'], contains("'android/gradle.properties'"));
      expect(rw['key'], contains("'pubspec.lock'"));
      expect(rw['path'].toString(), contains('~/.gradle/caches'));
      expect(rw['path'].toString(), contains('~/.gradle/wrapper'));
      for (final st in [...steps('integration'), ...shardSteps()]) {
        expect(
          (st['uses'] ?? '').toString(),
          isNot(matches(RegExp(r'^actions/cache@'))),
          reason: '${st['name']}',
        );
      }
      final names = [for (final st in shardSteps()) st['name']];
      expect(
        names.indexOf('Restore Gradle cache'),
        lessThan(names.indexOf('Run integration tests — shard (attempt 1)')),
      );
      expect(
        names.indexOf('Save Gradle cache'),
        greaterThan(names.indexOf('Verify the shard passed on some attempt')),
      );
    });

    test('P1: the plan checkout stays full-history on pull_request (a bounded '
        'window was measured at <5% of the fetch and dropped, D7)', () {
      final co = ((jobs['plan'] as YamlMap)['steps'] as YamlList)
          .cast<YamlMap>();
      final tree = co.singleWhere(
        (s) => s['name'] == 'Checkout tree under test (full history)',
      );
      // 0 is falsy in Actions expressions, so `cond && 0 || 1` always yields 1 (shallow
      // clone, base missing, every PR forced FULL). The truthy branch must come first.
      final depth = (tree['with'] as YamlMap)['fetch-depth'].toString();
      // Phase 566 L1: push needs `before` too; only dispatch stays shallow.
      expect(
        depth,
        r"${{ github.event_name == 'workflow_dispatch' && 1 || 0 }}",
      );
      expect(
        depth,
        isNot(matches(RegExp(r'&&\s*0\s*\|\|'))),
        reason: 'a falsy 0 in the && branch is always skipped',
      );
      expect([
        for (final s in co) s['name'],
      ], isNot(contains(startsWith('Deepen history'))));
    });

    test('D5: patrol and integration-profile gating is untouched (native '
        'paths / run-patrol label on PRs; dispatch always)', () {
      final patrol = (jobs['patrol'] as YamlMap)['if']
          .toString()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      expect(
        patrol,
        "(github.event_name == 'workflow_dispatch' || "
        "(github.event_name == 'push' && github.ref == 'refs/heads/dev') || "
        "(github.event_name == 'pull_request' && "
        "(contains(github.event.pull_request.labels.*.name, 'run-patrol') || "
        "needs.plan.outputs.native == 'true'))) && "
        "needs.plan.outputs.patrol_matrix != '[]'",
      );
      final prof = (jobs['integration-profile'] as YamlMap)['if']
          .toString()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      expect(prof, contains("github.event_name == 'workflow_dispatch'"));
      expect(prof, contains("'run-patrol'"));
      expect(prof, isNot(contains('integration_count')));
      expect(patrol, isNot(contains('integration_count')));
    });

    test('no stale commented-out `flutter test integration_test/` example '
        'left above the integration job', () {
      final txt = wfFile.readAsStringSync();
      final head = txt.substring(
        txt.indexOf('# End-to-end integration tests'),
        txt.indexOf('\n  integration:\n'),
      );
      expect(head, isNot(contains('#   flutter test integration_test/\n')));
    });
  }, skip: skip);

  // Public repo: the golden failure-diff artifact must not live the 90d default.
  group('golden failure-diff artifact retention', () {
    test('Upload golden failure diffs keeps 7 days and the golden path', () {
      final g = step('goldens', 'Upload golden failure diffs');
      expect(
        g['uses'].toString(),
        matches(RegExp(r'^actions/upload-artifact@[0-9a-f]{40}$')),
      );
      final w = g['with'] as YamlMap;
      expect(w['path'].toString().trim(), 'test/golden/failures/');
      expect(w['if-no-files-found'], 'ignore');
      expect(w['retention-days'], 7);
    });
  }, skip: skip);

  // Phase 402 D14 + security review: the CI-paths guard is base-owned like the
  // planner/selector; the PR copy NEVER runs (bootstrap forces full instead).
  // 596 / 603: a Gradle dependency 429 (Maven Central) killed `apk`
  // (:add_2_calendar:lintVitalAnalyzeRelease); every job that runs Gradle applies
  // the retry hardening through ONE composite, before its first Gradle command.
  group('every Gradle job applies the network retry', () {
    const retryUses = './.github/actions/gradle-network-retry';
    final gradleCmd = RegExp(
      r'flutter build apk|gradlew|bash "?\S*prebuild_it_apk\.sh|patrol (build|test)|'
      r'flutter drive',
    );

    String stepText(YamlMap s) =>
        '${s['run'] ?? ''}\n${(s['with'] is YamlMap) ? (s['with'] as YamlMap)['script'] ?? '' : ''}';

    test('composite holds the locked values once', () {
      final f = File(
        p.join(
          wfFile.parent.parent.path,
          'actions',
          'gradle-network-retry',
          'action.yml',
        ),
      );
      expect(f.existsSync(), isTrue);
      final src = f.readAsStringSync();
      expect(src, contains('>>~/.gradle/gradle.properties'));
      expect(
        src,
        contains(
          "'systemProp.org.gradle.internal.network.retry.max.attempts=6'",
        ),
      );
      expect(
        src,
        contains(
          "'systemProp.org.gradle.internal.network.retry.initial.backOff=2000'",
        ),
      );
    });

    test(
      'jobs running flutter build apk / gradlew / the APK prebuild / '
      'patrol / flutter drive call it first (and the set is non-trivial)',
      () {
        final gradleJobs = <String>[];
        for (final e in jobs.entries) {
          final steps =
              ((e.value as YamlMap)['steps'] as YamlList?)?.cast<YamlMap>() ??
              const <YamlMap>[];
          final first = steps.indexWhere(
            (s) => gradleCmd.hasMatch(stepText(s)),
          );
          if (first < 0) continue;
          gradleJobs.add(e.key as String);
          final retry = steps.indexWhere((s) => s['uses'] == retryUses);
          expect(
            retry,
            greaterThanOrEqualTo(0),
            reason: '${e.key}: no retry hardening',
          );
          expect(
            retry,
            lessThan(first),
            reason: '${e.key}: retry after the first Gradle step',
          );
        }
        expect(
          gradleJobs,
          containsAll([
            'apk',
            'integration',
            'integration-shard',
            'integration-profile',
            'patrol',
          ]),
        );
      },
    );

    test('nightly.yml runs no Gradle', () {
      final nf = File(p.join(wfFile.parent.path, 'nightly.yml'));
      if (nf.existsSync()) {
        expect(gradleCmd.hasMatch(nf.readAsStringSync()), isFalse);
      }
    });
  }, skip: skip);

  group('phase 402 D14 base-owned CI-paths guard', () {
    test('guard step runs trusted/ ci_paths_guard.sh only; bootstrap forces '
        'full without running the PR copy', () {
      final g = step('plan', 'Guard - CI machinery changes force full');
      expect(g['id'], 'guard');
      expect(g['working-directory'], 'pr');
      expect(
        cond(g),
        "github.event_name == 'pull_request' || github.event_name == 'push'",
      );
      expect((g['env'] as YamlMap).keys.toSet(), {'BASE_SHA', 'HEAD_SHA'});
      expect(
        (g['env'] as YamlMap)['BASE_SHA'],
        r"${{ github.event_name == 'pull_request' && "
        r"steps.tree.outputs.base || steps.plan.outputs.base }}",
      );
      final lines = [
        for (final l in g['run'].toString().split('\n'))
          if (l.trim().isNotEmpty) l.trim(),
      ];
      expect(lines, [
        r'g="$GITHUB_WORKSPACE/trusted/tool/ci/ci_paths_guard.sh"',
        r'if [ -f "$g" ]; then',
        r'bash "$g"',
        'else',
        '# Bootstrap only (the PR that introduces the guard): the base has',
        "# none, so refuse to run the PR's copy and run everything.",
        'echo "::warning::ci_paths_guard bootstrap: base lacks the script, '
            'forcing full"',
        r'{ echo "mode=full"; echo "run_all=true"; echo "selector_needed=true"; } '
            r'| tee -a "$GITHUB_OUTPUT"',
        'fi',
      ]);
      expect(g['run'].toString(), isNot(contains('pr/tool/ci')));
      // trusted/ is the base commit and carries tool/ci (sparse checkout).
      final t = step('plan', 'Checkout trusted tooling (base commit)');
      expect((t['with'] as YamlMap)['path'], 'trusted');
      expect((t['with'] as YamlMap)['sparse-checkout'], 'tool/ci');
    });
  }, skip: skip);

  // Phase 402 D14: one `Enable KVM` composite for the three emulator jobs; a
  // local `uses: ./` loads from the PR head, so never in the trusted jobs.
  group('phase 402 D14 enable-kvm composite', () {
    List<YamlMap> steps(String job) =>
        ((jobs[job] as YamlMap)['steps'] as YamlList).cast<YamlMap>().toList();

    test('integration, integration-profile and patrol use it; no inline '
        'udevadm left', () {
      for (final j in [
        'integration',
        'integration-shard',
        'integration-profile',
        'patrol',
      ]) {
        final kvm = step(j, 'Enable KVM');
        expect(kvm['uses'], './.github/actions/enable-kvm', reason: j);
        expect(kvm.containsKey('run'), isFalse, reason: j);
      }
      expect(wfFile.readAsStringSync(), isNot(contains('udevadm')));
      final action = File(
        p.join(
          wfFile.parent.parent.path,
          'actions',
          'enable-kvm',
          'action.yml',
        ),
      );
      final y = loadYaml(action.readAsStringSync()) as YamlMap;
      expect((y['runs'] as YamlMap)['using'], 'composite');
      expect(
        action.readAsStringSync(),
        contains('udevadm trigger --name-match=kvm'),
      );
    });

    test('no local `uses: ./` in plan, tests-ran or ci-gate', () {
      for (final j in ['plan', 'tests-ran', 'ci-gate']) {
        for (final st in steps(j)) {
          expect(
            (st['uses'] ?? '').toString(),
            isNot(startsWith('./')),
            reason: '$j: ${st['name']}',
          );
        }
      }
    });
  }, skip: skip);

  // Phase 402 D14: a workflow comment is <= 3 lines (what/why + a
  // `# why: docs/ci/<topic>.md#<anchor>` pointer); narratives live in docs/ci.
  group('566 CI-minutes levers', () {
    String flat(Object? o) =>
        o.toString().replaceAll(RegExp(r'\s+'), ' ').trim();

    test('pull_request.types carries ready_for_review (L3)', () {
      final on = wf['on'] as YamlMap;
      final types = ((on['pull_request'] as YamlMap)['types'] as YamlList)
          .toList();
      expect(types, [
        'opened',
        'synchronize',
        'reopened',
        'labeled',
        'ready_for_review',
      ]);
    });

    test('Scope 8a: every integration-shard emulator attempt runs '
        'tool/ci/ensure_adb.sh as pre-emulator-launch-script; the script, '
        'its doc anchor and every `why:` pointer near it resolve', () {
      final root = wfFile.parent.parent.parent.path;
      List<String> missing(YamlMap shardJob) => [
        for (final st in (shardJob['steps'] as YamlList).cast<YamlMap>())
          if (st['uses'].toString().startsWith(
                'reactivecircus/android-emulator-runner@',
              ) &&
              (st['with'] as YamlMap)['pre-emulator-launch-script'] !=
                  'bash tool/ci/ensure_adb.sh')
            st['name'].toString(),
      ];
      final shard = jobs['integration-shard'] as YamlMap;
      final emu = [
        for (final st in (shard['steps'] as YamlList).cast<YamlMap>())
          if (st['uses'].toString().startsWith(
            'reactivecircus/android-emulator-runner@',
          ))
            st['name'].toString(),
      ];
      expect(emu, [
        'Run integration tests — shard (attempt 1)',
        'Run integration tests — shard (attempt 2)',
        'Run integration tests — shard (attempt 3)',
      ]);
      expect(missing(shard), isEmpty);
      // Falsified: dropping the hook from one attempt is red.
      final src = wfFile.readAsStringSync();
      const hook =
          '          pre-emulator-launch-script: bash tool/ci/ensure_adb.sh\n';
      // 3 shard + 1 integration-profile + 2 patrol attempts.
      expect(hook.allMatches(src).length, 6);
      final cut =
          loadYaml(
                src.replaceFirst(
                  '          # why: docs/ci/emulator-integration.md#emulator-device-loss\n'
                      '          emulator-options: -no-window -no-snapshot -noaudio -no-boot-anim -camera-back none -gpu guest -feature -Vulkan\n'
                      '          # Repairs a platform-tools install left without adb (else boot poll + 35-min idle).\n'
                      '          # why: docs/ci/emulator-integration.md#adb-missing\n'
                      '$hook',
                  '          # why: docs/ci/emulator-integration.md#emulator-device-loss\n'
                      '          emulator-options: -no-window -no-snapshot -noaudio -no-boot-anim -camera-back none -gpu guest -feature -Vulkan\n',
                ),
              )
              as YamlMap;
      expect(
        missing((cut['jobs'] as YamlMap)['integration-shard'] as YamlMap),
        hasLength(1),
      );
      final script = File(p.join(root, 'tool', 'ci', 'ensure_adb.sh'));
      expect(script.existsSync(), isTrue);
      expect(
        Process.runSync('test', ['-x', script.path]).exitCode,
        0,
        reason: 'ensure_adb.sh must be executable',
      );
      final doc = File(
        p.join(root, 'docs', 'ci', 'emulator-integration.md'),
      ).readAsStringSync();
      expect(doc, contains('<a id="adb-missing"></a>'));
      final ptr = RegExp(r'why: docs/ci/([\w.-]+\.md)#([\w-]+)\s*$');
      final whys = [
        for (final l in [
          ...script.readAsLinesSync(),
          ...src.split('\n').where((l) => l.contains('#adb-missing')),
        ])
          if (l.contains('why:')) l,
      ];
      expect(
        whys.length,
        10,
        reason: 'script + 3 shard + 3 entry + 1 profile + 2 patrol attempts',
      );
      for (final l in whys) {
        final m = ptr.firstMatch(l);
        expect(m, isNotNull, reason: l);
        final f = File(p.join(root, 'docs', 'ci', m![1]));
        expect(
          f.existsSync() &&
              f.readAsStringSync().contains('<a id="${m[2]}"></a>'),
          isTrue,
          reason: l,
        );
      }
    });

    test('Scope 8a: every `integration` entry (selected-flow) emulator '
        'attempt runs the BASE-owned trusted/ ensure_adb.sh, skipped only '
        'when the base predates it, never swallowing its failure', () {
      const entryHook =
          r't="$GITHUB_WORKSPACE/trusted/tool/ci/ensure_adb.sh"; '
          r'test ! -f "$t" || bash "$t"';
      List<String> emu(YamlMap job) => [
        for (final st in (job['steps'] as YamlList).cast<YamlMap>())
          if (st['uses'].toString().startsWith(
            'reactivecircus/android-emulator-runner@',
          ))
            st['name'].toString(),
      ];
      List<String> missing(YamlMap job) => [
        for (final st in (job['steps'] as YamlList).cast<YamlMap>())
          if (st['uses'].toString().startsWith(
                'reactivecircus/android-emulator-runner@',
              ) &&
              (st['with'] as YamlMap)['pre-emulator-launch-script'] !=
                  entryHook)
            st['name'].toString(),
      ];
      final entry = jobs['integration'] as YamlMap;
      expect(emu(entry), [
        'Run integration tests — selected flows (attempt 1)',
        'Run integration tests — selected flows (attempt 2)',
        'Run integration tests — selected flows (attempt 3)',
      ]);
      expect(missing(entry), isEmpty);
      // The hook must not mask a failed repair (no `|| true`).
      expect(entryHook, isNot(contains('|| true')));
      // Executed like the action does (`sh -c <line>`): no trusted copy -> 0
      // (skip); trusted copy failing -> its rc; trusted copy ok -> 0.
      final ws = Directory.systemTemp.createTempSync('entry_hook');
      addTearDown(() => ws.deleteSync(recursive: true));
      int run() => Process.runSync(
        'sh',
        ['-c', entryHook],
        environment: {'GITHUB_WORKSPACE': ws.path},
      ).exitCode;
      expect(run(), 0, reason: 'base without ensure_adb.sh -> skip');
      final t = File(p.join(ws.path, 'trusted', 'tool', 'ci', 'ensure_adb.sh'))
        ..createSync(recursive: true)
        ..writeAsStringSync('exit 7\n');
      expect(run(), 7, reason: 'trusted guard failure must fail the attempt');
      t.writeAsStringSync('exit 0\n');
      expect(run(), 0);
      // Falsified: dropping the hook from one entry attempt is red.
      final src = wfFile.readAsStringSync();
      final line = '          pre-emulator-launch-script: $entryHook\n';
      expect(line.allMatches(src).length, 3);
      final cut = loadYaml(src.replaceFirst(line, '')) as YamlMap;
      expect(
        missing((cut['jobs'] as YamlMap)['integration'] as YamlMap),
        hasLength(1),
      );
    });

    test('Scope 8a: EVERY android-emulator-runner step in EVERY workflow '
        'carries the adb-missing hook in the form its job\'s script: trusts '
        '(base-owned trusted/ for `integration`, PR tree elsewhere)', () {
      const trustedHook =
          r't="$GITHUB_WORKSPACE/trusted/tool/ci/ensure_adb.sh"; '
          r'test ! -f "$t" || bash "$t"';
      const prHook = 'bash tool/ci/ensure_adb.sh';
      // Jobs whose emulator script: runs base-owned trusted/ code.
      const trustedJobs = {'integration'};
      List<String> missing(String file, YamlMap doc) {
        final out = <String>[];
        ((doc['jobs'] as YamlMap?) ?? YamlMap()).forEach((name, job) {
          for (final st
              in ((job as YamlMap)['steps'] as YamlList? ?? YamlList())
                  .cast<YamlMap>()) {
            if (!st['uses'].toString().startsWith(
              'reactivecircus/android-emulator-runner@',
            )) {
              continue;
            }
            final want = trustedJobs.contains(name) ? trustedHook : prHook;
            final got = (st['with'] as YamlMap?)?['pre-emulator-launch-script'];
            if (got != want) out.add('$file/$name: ${st['name']}');
          }
        });
        return out;
      }

      final dir = wfFile.parent;
      final files =
          dir
              .listSync()
              .whereType<File>()
              .where((f) => RegExp(r'\.ya?ml$').hasMatch(f.path))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      var steps = 0;
      for (final f in files) {
        final src = f.readAsStringSync();
        steps += 'reactivecircus/android-emulator-runner@'
            .allMatches(src)
            .length;
        final doc = loadYaml(src);
        if (doc is! YamlMap) continue;
        expect(missing(p.basename(f.path), doc), isEmpty);
      }
      // Guards against the scan silently matching nothing.
      expect(steps, 9, reason: '3 entry + 3 shard + 1 profile + 2 patrol');
      // Falsified: dropping the integration-profile hook is red.
      final src = wfFile.readAsStringSync();
      const profileHook =
          '          profile: pixel_6\n'
          '          # Repairs a platform-tools install left without adb (else boot poll + long idle).\n'
          '          # why: docs/ci/emulator-integration.md#adb-missing\n'
          '          pre-emulator-launch-script: bash tool/ci/ensure_adb.sh\n'
          '          # AOT, asserts stripped.';
      expect(profileHook.allMatches(src).length, 1);
      final cut =
          loadYaml(
                src.replaceFirst(
                  profileHook,
                  '          profile: pixel_6\n          # AOT, asserts stripped.',
                ),
              )
              as YamlMap;
      expect(missing('pr-validate.yml', cut), [
        'pr-validate.yml/integration-profile: '
            'Run logout flow in profile mode on emulator',
      ]);
    });

    test('every secret/keystore decode writes under \$RUNNER_TEMP and is '
        'deleted by a later if: always() step in the same job', () {
      final decode = RegExp(r'base64 (?:--decode|-d)[\s\\]*>\s*"([^"]+)"');
      List<String> violations(YamlMap jobsMap) {
        final out = <String>[];
        var decodes = 0;
        jobsMap.forEach((name, job) {
          final steps = ((job as YamlMap)['steps'] as YamlList? ?? YamlList())
              .cast<YamlMap>()
              .toList();
          for (var i = 0; i < steps.length; i++) {
            final run = (steps[i]['run'] ?? '').toString();
            for (final m in decode.allMatches(run)) {
              decodes++;
              final path = m[1]!;
              if (!path.startsWith(r'$RUNNER_TEMP/')) {
                out.add('$name: ${steps[i]['name']} decodes to $path');
              }
              final cleaned = steps
                  .skip(i + 1)
                  .any(
                    (s) =>
                        (s['if'] ?? '').toString().startsWith('always()') &&
                        (s['run'] ?? '').toString().contains('rm -f "$path"'),
                  );
              if (!cleaned) {
                out.add('$name: $path has no later always() rm -f');
              }
            }
          }
        });
        if (decodes == 0) out.add('no decode found (regex rotted?)');
        return out;
      }

      expect(violations(jobs), isEmpty);
      final sign = step('apk', 'Build APK (release, signed)')['env'] as YamlMap;
      expect(
        sign['BEAUTICA_KEYSTORE_PATH'],
        r'${{ runner.temp }}/beautica-release.jks',
      );
      final rm = step('apk', 'Remove release keystore');
      expect(cond(rm), 'always()');
      // Falsified: workspace decode target, or no cleanup step, is red.
      final src = wfFile.readAsStringSync();
      final toWs = src.replaceFirst(
        r'> "$RUNNER_TEMP/beautica-release.jks"',
        r'> "$GITHUB_WORKSPACE/beautica-release.jks"',
      );
      expect(toWs, isNot(src));
      expect(
        violations((loadYaml(toWs) as YamlMap)['jobs'] as YamlMap),
        hasLength(2),
      );
      const rmStep =
          '      - name: Remove release keystore\n'
          '        if: always()\n'
          '        run: rm -f "\$RUNNER_TEMP/beautica-release.jks"\n';
      expect(rmStep.allMatches(src).length, 1);
      expect(
        violations(
          (loadYaml(src.replaceFirst(rmStep, '')) as YamlMap)['jobs']
              as YamlMap,
        ),
        hasLength(1),
      );
    });

    test('plan: it_fanout / selector_needed outputs, push diff inputs, '
        'guard on push', () {
      final outs = (jobs['plan'] as YamlMap)['outputs'] as YamlMap;
      expect(outs['it_fanout'], r'${{ steps.plan.outputs.it_fanout }}');
      expect(
        outs['selector_needed'],
        r"${{ steps.sel.outputs.mode == 'full' && 'true' || "
        r'steps.guard.outputs.selector_needed || '
        r'steps.plan.outputs.selector_needed }}',
      );
      final env =
          step('plan', 'Compute plan (planner from the BASE commit)')['env']
              as YamlMap;
      expect(env['EVENT_BEFORE'], r'${{ github.event.before }}');
      expect(env['PR_DRAFT'], r'${{ github.event.pull_request.draft }}');
      expect(env['PR_BASE_REF'], r'${{ github.event.pull_request.base.ref }}');
      expect(env['PR_HEAD_REF'], r'${{ github.event.pull_request.head.ref }}');
      expect(
        env['PR_HEAD_REPO'],
        r'${{ github.event.pull_request.head.repo.full_name }}',
      );
      expect(env['REPO'], r'${{ github.repository }}');
      expect(
        env['HEAD_SHA'],
        r"${{ (github.event.pull_request.number || github.event_name == "
        r"'push') && steps.tree.outputs.sha || '' }}",
      );
      expect(
        cond(step('plan', 'Guard - CI machinery changes force full')),
        contains("github.event_name == 'push'"),
      );
    });

    test('603 WP4: plan wires REF_NAME and the exact CI_HOST_TIER variable; '
        'device + host_tier are plan job outputs', () {
      final outs = (jobs['plan'] as YamlMap)['outputs'] as YamlMap;
      expect(outs['device'], r'${{ steps.plan.outputs.device }}');
      expect(outs['host_tier'], r'${{ steps.plan.outputs.host_tier }}');
      final env =
          step('plan', 'Compute plan (planner from the BASE commit)')['env']
              as YamlMap;
      expect(env['REF_NAME'], r'${{ github.ref_name }}');
      expect(env['CI_HOST_TIER'], r'${{ vars.CI_HOST_TIER }}');
    });

    test('593: PR diff base = the merge commit first parent (tree step), '
        'never the stale pull_request.base.sha', () {
      final tree = step('plan', 'Resolve the checked-out commit');
      expect(tree['id'], 'tree');
      expect(
        (tree['env'] as YamlMap)['EVENT_NAME'],
        r'${{ github.event_name }}',
      );
      expect(
        (tree['env'] as YamlMap)['PR_HEAD_SHA'],
        r'${{ github.event.pull_request.head.sha }}',
      );
      final run = tree['run'].toString();
      expect(run, contains('HEAD^1'));
      expect(run, contains('--parents'));
      expect(run, contains('PR_HEAD_SHA'));
      expect(run, contains('base='));
      // Plan: the tree base, with NO `|| base.sha` fallback (an empty base must fail closed).
      final plan = step('plan', 'Compute plan (planner from the BASE commit)');
      expect(
        (plan['env'] as YamlMap)['BASE_SHA'],
        r'${{ steps.tree.outputs.base }}',
      );
      // base.sha is only ever the trusted/ checkout ref (+ the integration job's EXPECTED_SHA
      // pin of that same ref): never a diff base.
      final code = [
        for (final l in wfFile.readAsLinesSync())
          if (!l.trimLeft().startsWith('#') &&
              l.contains('github.event.pull_request.base.sha'))
            l.trim(),
      ];
      expect(code, isNotEmpty);
      for (final l in code) {
        expect(
          l,
          anyOf(startsWith('ref: '), startsWith('EXPECTED_SHA: ')),
          reason: 'base.sha must not feed a diff base: $l',
        );
      }
      final trusted = step('plan', 'Checkout trusted tooling (base commit)');
      expect(
        (trusted['with'] as YamlMap)['ref'],
        r'${{ github.event.pull_request.base.sha || github.sha }}',
      );
      for (final st
          in ((jobs['plan'] as YamlMap)['steps'] as YamlList).cast<YamlMap>()) {
        if (st['name'] == 'Checkout trusted tooling (base commit)') continue;
        expect(
          st.toString(),
          isNot(contains('pull_request.base.sha')),
          reason: 'plan step "${st['name']}" must not use the stale base.sha',
        );
      }
      // The selector's --base-ref is the plan's merge-base output (= M^1 now).
      expect(
        (step('plan', 'Select tests (selector from the BASE commit)')['env']
            as YamlMap)['MERGE_BASE'],
        r'${{ steps.plan.outputs.base }}',
      );
    });

    test('selector-tests needs plan; selector_needed shapes only the e2e '
        'legs of the matrix; ci-gate never relaxes on it (L7)', () {
      final job = jobs['selector-tests'] as YamlMap;
      expect(job['needs'], 'plan');
      expect(flat(job['if']), isNot(contains('selector_needed')));
      expect(
        ((job['strategy'] as YamlMap)['matrix'] as YamlMap)['leg'],
        _tc9LegExpr,
      );
      final ev = step('ci-gate', 'Evaluate needs (fail closed)');
      expect((ev['env'] as YamlMap).containsKey('SELECTOR_NEEDED'), isFalse);
    });

    test('apk: release only on a DRAFT non-promotion PR without full-ci, '
        'both legs otherwise (L5, Q2); the expression evaluates as intended', () {
      final m =
          ((jobs['apk'] as YamlMap)['strategy'] as YamlMap)['matrix']
              as YamlMap;
      final expr = m['variant'].toString();
      final pr = RegExp(r"&& '(\[[^']*\])'").firstMatch(expr)!.group(1)!;
      final other = RegExp(r"\|\| '(\[[^']*\])'").firstMatch(expr)!.group(1)!;
      expect(jsonDecode(pr), ['release']);
      expect(jsonDecode(other), ['debug', 'release']);
      expect(
        expr,
        r'''${{ fromJSON(github.event_name == 'pull_request' && '''
        r'''github.event.pull_request.draft && '''
        r'''github.event.pull_request.base.ref != 'main' && '''
        r'''!contains(github.event.pull_request.labels.*.name, 'full-ci') && '''
        "'[\"release\"]' || '[\"debug\",\"release\"]') }}",
        reason: 'legs() below models exactly this expression',
      );
      List<String> legs({
        String event = 'pull_request',
        bool draft = false,
        String base = 'dev',
        List<String> labels = const [],
      }) =>
          event == 'pull_request' &&
              draft &&
              base != 'main' &&
              !labels.contains('full-ci')
          ? ['release']
          : ['debug', 'release'];
      expect(legs(draft: true), ['release']);
      expect(legs(), ['debug', 'release'], reason: 'ready PR (Q2)');
      expect(legs(draft: true, base: 'main'), ['debug', 'release']);
      expect(legs(draft: true, labels: ['full-ci']), ['debug', 'release']);
      expect(legs(event: 'push'), ['debug', 'release']);
      expect(legs(event: 'workflow_dispatch'), ['debug', 'release']);
      // Phase 575 (D1 dropped): the mode / fan-out never drops the debug leg
      // (the only pre-merge build of the staging flavor + staging.json), so a
      // full ready PR, dispatch or push is `legs()` above: both legs.
      expect(expr, isNot(contains('it_fanout')));
      expect(expr, isNot(contains('needs.plan.outputs.mode')));
    });

    test('apk: Gradle cache RESTORE (integration key, same pin) before the '
        'builds, no save (L6a); plan / selector still uncached (D8)', () {
      final apk = ((jobs['apk'] as YamlMap)['steps'] as YamlList)
          .cast<YamlMap>()
          .toList();
      final restore = step('apk', 'Restore Gradle cache');
      final itRestore =
          ((jobs['integration-shard'] as YamlMap)['steps'] as YamlList)
              .cast<YamlMap>()
              .singleWhere((s) => s['id'] == 'gradle-cache');
      expect(restore['uses'], itRestore['uses']);
      expect(
        (restore['with'] as YamlMap)['key'],
        (itRestore['with'] as YamlMap)['key'],
      );
      expect(
        (restore['with'] as YamlMap)['path'],
        (itRestore['with'] as YamlMap)['path'],
      );
      for (final st in apk) {
        final u = (st['uses'] ?? '').toString();
        expect(
          u,
          isNot(startsWith('actions/cache/save')),
          reason: '${st['name']}',
        );
        expect(
          u,
          isNot(matches(RegExp(r'^actions/cache@'))),
          reason: '${st['name']}',
        );
      }
      final names = [for (final st in apk) st['name']];
      for (final b in [
        'Build APK (debug)',
        'Build APK (release, compile check, no secrets)',
        'Build APK (release, signed)',
      ]) {
        expect(
          names.indexOf('Restore Gradle cache'),
          lessThan(names.indexOf(b)),
        );
      }
      for (final j in ['plan', 'selector-tests']) {
        for (final st
            in ((jobs[j] as YamlMap)['steps'] as YamlList).cast<YamlMap>()) {
          expect(
            (st['uses'] ?? '').toString(),
            isNot(startsWith('actions/cache')),
            reason: '$j: ${st['name']}',
          );
        }
      }
    });

    // L8 + Q9 (security HIGH): a fork PR never reaches a self-hosted runner.
    const forkGuard =
        "(github.event_name != 'pull_request' || "
        'github.event.pull_request.head.repo.full_name == github.repository)';
    List<String> runsOnViolations(Map<dynamic, dynamic> js) {
      const kvm = {
        'integration',
        'integration-shard',
        'integration-profile',
        'patrol',
      };
      final out = <String>[];
      for (final e in js.entries) {
        final v = kvm.contains(e.key) ? 'CI_RUNNER_KVM' : 'CI_RUNNER_LINUX';
        final img = e.key == 'coverage' ? 'ubuntu-24.04' : 'ubuntu-latest';
        // Audit 13: the one write-token job (dev-red-report) is on the literal hosted label.
        final want = e.key == 'dev-red-report'
            ? 'ubuntu-latest'
            : '\${{ $forkGuard && vars.$v || \'$img\' }}';
        final got = (e.value as Map)['runs-on'].toString();
        if (got != want) out.add('${e.key}: $got');
      }
      return out;
    }

    test('every runs-on is the fork-guarded repo variable with today\'s '
        'image as fallback (L8, Q9): KVM for the emulator jobs, LINUX '
        'otherwise, ubuntu-24.04 only for coverage', () {
      expect(runsOnViolations(jobs), isEmpty);
      // Every workflow file: no `vars.CI_RUNNER_*` without the fork guard.
      for (final f in wfFile.parent.listSync().whereType<File>()) {
        if (!f.path.endsWith('.yml') && !f.path.endsWith('.yaml')) continue;
        final t = f.readAsStringSync();
        final all = RegExp(r'vars\.CI_RUNNER_\w+').allMatches(t).length;
        final guarded = RegExp(
          '${RegExp.escape(forkGuard)} && vars\\.CI_RUNNER_\\w+',
        ).allMatches(t).length;
        expect(guarded, all, reason: p.basename(f.path));
      }
    });

    test('runs-on falsification: dropping the fork guard (or swapping the '
        'variable / fallback) on ONE job is caught', () {
      Map<dynamic, dynamic> mutate(String job, String Function(String) f) => {
        for (final e in jobs.entries)
          e.key: e.key == job
              ? {
                  ...Map<dynamic, dynamic>.from(e.value as Map),
                  'runs-on': f((e.value as Map)['runs-on'].toString()),
                }
              : e.value,
      };
      String unguard(String r) => r.replaceFirst('$forkGuard && ', '');
      expect(runsOnViolations(mutate('unit', unguard)), [
        "unit: \${{ vars.CI_RUNNER_LINUX || 'ubuntu-latest' }}",
      ]);
      expect(runsOnViolations(mutate('patrol', unguard)), hasLength(1));
      expect(runsOnViolations(mutate('coverage', unguard)), hasLength(1));
      expect(
        runsOnViolations(
          mutate('patrol', (r) => r.replaceFirst('_KVM', '_LINUX')),
        ),
        hasLength(1),
      );
      expect(
        runsOnViolations(
          mutate('coverage', (r) => r.replaceFirst('24.04', 'latest')),
        ),
        hasLength(1),
      );
      expect(
        runsOnViolations(
          mutate(
            'ci-gate',
            (r) => r.replaceFirst("!= 'pull_request'", "== 'push'"),
          ),
        ),
        hasLength(1),
      );
    });

    test('ci-gate: pull-requests: read + the live draft re-check env '
        '(L3/Q3) and the promotion refs (L11/Q1)', () {
      final cg = jobs['ci-gate'] as YamlMap;
      final perms = cg['permissions'] as YamlMap;
      expect(perms.keys.toSet(), {
        'actions',
        'contents',
        'pull-requests',
        'issues',
      });
      expect(perms['pull-requests'], 'read');
      final env =
          step('ci-gate', 'Evaluate needs (fail closed)')['env'] as YamlMap;
      expect(env['EVENT_NAME'], r'${{ github.event_name }}');
      expect(env['GH_TOKEN'], r'${{ github.token }}');
      expect(env['GH_REPO'], r'${{ github.repository }}');
      expect(env['PR_NUMBER'], r'${{ github.event.pull_request.number }}');
      expect(env['PR_BASE_REF'], r'${{ github.event.pull_request.base.ref }}');
      expect(env['PR_HEAD_REF'], r'${{ github.event.pull_request.head.ref }}');
      expect(env['NEEDS_JSON'], r'${{ toJSON(needs) }}');
      // gate.sh reads it_fanout / entry from NEEDS_JSON: both jobs are needed.
      expect(needsOfJob(cg), containsAll(['plan', 'integration']));
    });

    // website-security: the fork guard keys on event_name == 'pull_request', so a
    // `pull_request_target` run (fork code possible) would pass it. Such a
    // workflow must use only literal GitHub-hosted labels, never an expression.
    const hosted = {'ubuntu-latest', 'ubuntu-24.04', 'ubuntu-22.04'};
    List<String> prtViolations(String name, Object? doc) {
      final w = doc as Map;
      final on = w['on'] ?? w[true];
      final triggers = on is Map
          ? on.keys.map((k) => '$k').toSet()
          : on is List
          ? on.map((k) => '$k').toSet()
          : {'$on'};
      if (!triggers.contains('pull_request_target')) return const [];
      return [
        for (final e
            in ((w['jobs'] ?? const <Object?, Object?>{}) as Map).entries)
          if (!hosted.contains((e.value as Map)['runs-on']))
            '$name/${e.key}: ${(e.value as Map)['runs-on']}',
      ];
    }

    test('pull_request_target workflows run ONLY on literal GitHub-hosted '
        'labels (the fork guard does not cover that event); falsified', () {
      var prt = 0;
      for (final f in wfFile.parent.listSync().whereType<File>()) {
        if (!f.path.endsWith('.yml') && !f.path.endsWith('.yaml')) continue;
        final doc = loadYaml(f.readAsStringSync());
        final w = doc as Map;
        final on = w['on'] ?? w[true];
        if (on is Map && on.containsKey('pull_request_target')) prt++;
        expect(prtViolations(p.basename(f.path), doc), isEmpty);
      }
      expect(prt, greaterThanOrEqualTo(1), reason: 'promotion-source.yml');
      // pr-validate (vars-routed) must never gain the trigger.
      expect((wf['on'] as Map).containsKey('pull_request_target'), isFalse);
      // Falsify: a vars label or a guarded expression in a prt workflow is red.
      for (final bad in [
        r"${{ vars.CI_RUNNER_LINUX || 'ubuntu-latest' }}",
        '\${{ $forkGuard && vars.CI_RUNNER_LINUX || \'ubuntu-latest\' }}',
        'self-hosted',
      ]) {
        expect(
          prtViolations('x.yml', {
            'on': {'pull_request_target': null},
            'jobs': {
              'a': {'runs-on': 'ubuntu-latest'},
              'b': {'runs-on': bad},
            },
          }),
          ['x.yml/b: $bad'],
        );
      }
      expect(
        prtViolations('y.yml', {
          'on': {'pull_request': null},
          'jobs': {
            'b': {'runs-on': r'${{ vars.X }}'},
          },
        }),
        isEmpty,
      );
    });

    test(
      'integration entry step hands --fanout=false to the generator only '
      'on an explicit it_fanout=false (old base generator never sees it)',
      () {
        final e = ((jobs['integration'] as YamlMap)['steps'] as YamlList)
            .cast<YamlMap>()
            .singleWhere((s) => s['id'] == 'entry');
        expect(
          (e['env'] as YamlMap)['IT_FANOUT'],
          r'${{ needs.plan.outputs.it_fanout }}',
        );
        final run = e['run'].toString();
        expect(
          run,
          contains(
            r'fo=(); [ "${IT_FANOUT:-}" = false ] && fo=(--fanout=false)',
          ),
        );
        expect(run, contains(r'"${fo[@]}"'));
      },
    );
  }, skip: skip);

  // QA 566 (owner rule: the optimization must not lose quality). The draft /
  // fan-out / selector levers may only reach the jobs they are meant for.
  group('566 QA invariants', () {
    String flat(Object? o) =>
        o.toString().replaceAll(RegExp(r'\s+'), ' ').trim();

    // Every scalar leaf of a job as "<job>/<path>" -> text (comments dropped).
    Map<String, String> leaves(Object? node, String at) {
      final out = <String, String>{};
      if (node is YamlMap) {
        for (final e in node.entries) {
          out.addAll(leaves(e.value, '$at/${e.key}'));
        }
      } else if (node is YamlList) {
        for (var i = 0; i < node.length; i++) {
          final v = node[i];
          final id = v is YamlMap ? (v['id'] ?? v['name'] ?? i) : i;
          out.addAll(leaves(v, '$at[$id]'));
        }
      } else if (node != null) {
        out[at] = node.toString();
      }
      return out;
    }

    Set<String> where(RegExp re) => {
      for (final e in jobs.entries)
        for (final l in leaves(e.value, '${e.key}').entries)
          if (re.hasMatch(l.value)) l.key,
    };

    test('(4) it_fanout reaches ONLY the integration entry/publish steps and '
        'integration-verify: unit, tz-sweeps, goldens, apk, selector-tests, '
        'tests-ran, patrol and every if: ignore it', () {
      expect(where(RegExp('it_fanout|IT_FANOUT')), {
        'plan/outputs/it_fanout',
        'integration/steps[entry]/env/IT_FANOUT',
        'integration/steps[entry]/run',
        'integration/steps[out]/env/IT_FANOUT',
        'integration/steps[out]/run',
        'integration-verify/steps[Verify the integration verdict]/env/IT_FANOUT',
        'integration-verify/steps[Verify the integration verdict]/run',
      });
    });

    test('(4) the draft flag is read ONLY by the planner step: no job or step '
        'condition looks at draft / ready_for_review', () {
      expect(where(RegExp(r'pull_request\.draft|PR_DRAFT')), {
        'plan/steps[plan]/env/PR_DRAFT',
        // L5 (Q2): only a draft drops the debug APK leg.
        'apk/strategy/matrix/variant',
      });
      expect(
        where(
          RegExp('ready_for_review|draft'),
        ).where((k) => k.endsWith('/if') || k.endsWith(']/if')),
        isEmpty,
      );
    });

    test('(1)(2) selector_needed reaches ONLY the selector-tests leg matrix; '
        'the guard overrides the planner, never the reverse', () {
      expect(where(RegExp('selector_needed|SELECTOR_NEEDED')), {
        'plan/outputs/selector_needed',
        // bootstrap guard branch (base lacks the guard): forced full => true.
        'plan/steps[guard]/run',
        'selector-tests/strategy/matrix/leg',
      });
      expect(
        ((jobs['plan'] as YamlMap)['outputs'] as YamlMap)['selector_needed'],
        r"${{ steps.sel.outputs.mode == 'full' && 'true' || "
        r'steps.guard.outputs.selector_needed || '
        r'steps.plan.outputs.selector_needed }}',
      );
      expect(
        flat((jobs['selector-tests'] as YamlMap)['if']),
        "(github.event.action != 'labeled' || github.event.label.name == "
        "'full-ci' || github.event.label.name == 'run-patrol')",
      );
    });

    test(
      '(1) nightly = workflow_dispatch of pr-validate on main, and the '
      'planner sees github.event_name verbatim (=> full, fan-out, selector)',
      () {
        final on = wf['on'] as YamlMap;
        expect(on.containsKey('workflow_dispatch'), isTrue);
        final nightly = File(
          p.join(wfFile.parent.path, 'nightly.yml'),
        ).readAsStringSync();
        expect(
          nightly,
          contains(
            'gh workflow run pr-validate.yml --ref "\$REF" -f reason=nightly',
          ),
        );
        final env =
            step('plan', 'Compute plan (planner from the BASE commit)')['env']
                as YamlMap;
        expect(env['EVENT_NAME'], r'${{ github.event_name }}');
        // A FULL verdict publishes `parts` (fan-out) unless it_fanout=false.
        final ent = ((jobs['integration'] as YamlMap)['steps'] as YamlList)
            .cast<YamlMap>()
            .singleWhere((s) => s['id'] == 'out');
        expect(
          (ent['env'] as YamlMap)['MODE'],
          r'${{ needs.plan.outputs.mode }}',
        );
      },
    );

    test('(2) empty plan outputs (old/bootstrap planner) keep today: entry '
        'fans out, both selector legs run (gate side: plan_sh_test.sh)', () {
      final st = jobs['selector-tests'] as YamlMap;
      final leg = ((st['strategy'] as YamlMap)['matrix'] as YamlMap)['leg'];
      expect(leg, contains("selector_needed == 'false' && '[\"fast\"]'"));
      expect(leg, isNot(contains("selector_needed == 'true'")));
      final run = ((jobs['integration'] as YamlMap)['steps'] as YamlList)
          .cast<YamlMap>()
          .singleWhere((s) => s['id'] == 'out')['run']
          .toString();
      final d = Directory.systemTemp.createTempSync('qa566_');
      addTearDown(() => d.deleteSync(recursive: true));
      String go(Map<String, String> env) {
        final o = File(p.join(d.path, 'o'))..writeAsStringSync('');
        final r = Process.runSync(
          'bash',
          ['-c', run],
          environment: {...env, 'GITHUB_OUTPUT': o.path},
          includeParentEnvironment: false,
        );
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        return o.readAsStringSync().trim();
      }

      // IT_FANOUT absent entirely (not even empty) = parts.
      expect(
        go({'MODE': 'full', 'ENTRY': '', 'PATH': '/usr/bin:/bin'}),
        'entry=parts',
      );
      expect(
        go({'MODE': 'selective', 'ENTRY': 'parts', 'PATH': '/usr/bin:/bin'}),
        'entry=parts',
      );
    });
  }, skip: skip);

  group('phase 402 D14 comment hygiene', () {
    test('no run of more than 4 consecutive comment lines', () {
      final offenders = longCommentRuns(wfFile.readAsStringSync(), 4);
      expect(offenders, isEmpty, reason: 'move the text to docs/ci/');
    });

    test('the gate itself flags a 5-line run and passes a 4-line one', () {
      String block(int n) => [for (var i = 0; i < n; i++) '  # c$i'].join('\n');
      expect(longCommentRuns('a: 1\n${block(4)}\nb: 2', 4), isEmpty);
      expect(longCommentRuns('a: 1\n${block(5)}\nb: 2', 4), ['2-6 (5)']);
      // Comment lines inside a `run:` body count too, and EOF closes a run.
      expect(longCommentRuns('run: |\n${block(5)}', 4), ['2-6 (5)']);
    });

    test('every `# why:` pointer names an existing docs/ci file + anchor', () {
      final docs = p.join(wfFile.parent.parent.parent.path, 'docs', 'ci');
      final ptr = RegExp(r'# why: docs/ci/([\w.-]+\.md)#([\w-]+)\s*$');
      final bad = <String>[];
      var n = 0;
      for (final l in wfFile.readAsLinesSync()) {
        if (!l.contains('# why:')) continue;
        n++;
        final m = ptr.firstMatch(l);
        final f = m == null ? null : File(p.join(docs, m[1]));
        if (m == null ||
            !f!.existsSync() ||
            !f.readAsStringSync().contains('<a id="${m[2]}"></a>')) {
          bad.add(l.trim());
        }
      }
      expect(n, greaterThan(50));
      expect(bad, isEmpty);
    });

    test('`why:` pointers in local composite actions resolve too', () {
      final root = wfFile.parent.parent.parent.path;
      final ptr = RegExp(r'why: docs/ci/([\w.-]+\.md)#([\w-]+)\s*$');
      final actions = Directory(p.join(root, '.github', 'actions'))
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => p.basename(f.path) == 'action.yml');
      final bad = <String>[];
      var n = 0;
      for (final a in actions) {
        for (final l in a.readAsLinesSync()) {
          if (!l.contains('why:')) continue;
          n++;
          final m = ptr.firstMatch(l);
          final f = m == null ? null : File(p.join(root, 'docs', 'ci', m[1]));
          if (m == null ||
              !f!.existsSync() ||
              !f.readAsStringSync().contains('<a id="${m[2]}"></a>')) {
            bad.add('${p.relative(a.path, from: root)}: ${l.trim()}');
          }
        }
      }
      expect(n, greaterThan(0), reason: 'enable-kvm carries a trust pointer');
      expect(bad, isEmpty);
    });
  }, skip: skip);

  group(
    '577 promotion PR forces patrol (plan native=true -> patrol `if:`)',
    () {
      final mobile = wfFile.parent.parent.parent.path;
      String ifOf(String job) => ((jobs[job] as YamlMap)['if'] as String)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      const patrolIf =
          "(github.event_name == 'workflow_dispatch' || "
          "(github.event_name == 'push' && github.ref == 'refs/heads/dev') || "
          "(github.event_name == 'pull_request' && "
          "(contains(github.event.pull_request.labels.*.name, 'run-patrol') || "
          "needs.plan.outputs.native == 'true'))) && "
          "needs.plan.outputs.patrol_matrix != '[]'";
      // Models exactly `patrolIf` (pinned below before it is used); the
      // matrix check is the extra `&& != '[]'` term.
      bool patrolRuns(
        String event,
        List<String> labels,
        String native, [
        String matrix = 'x',
      ]) =>
          matrix != '[]' &&
          (event == 'workflow_dispatch' ||
              (event == 'pull_request' &&
                  (labels.contains('run-patrol') || native == 'true')));
      Map<String, String> plan(Map<String, String> env) {
        final d = Directory.systemTemp.createTempSync('qa577_');
        addTearDown(() => d.deleteSync(recursive: true));
        final changes = File(p.join(d.path, 'c.txt'))
          ..writeAsStringSync('M\tlib/features/x.dart\n');
        final r = Process.runSync(
          'bash',
          [p.join(mobile, 'tool', 'ci', 'plan.sh')],
          environment: {
            'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
            'PLAN_CHANGES_FILE': changes.path,
            'PLAN_OUT_DIR': p.join(d.path, 'o'),
            'HEAD_SHA': 'h',
            'EVENT_NAME': 'pull_request',
            'PR_DRAFT': 'false',
            'SELECTIVE_ENABLED': 'true',
            ...env,
          },
          includeParentEnvironment: false,
        );
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        return {
          for (final l in LineSplitter.split(r.stdout as String))
            if (RegExp(r'^[a-z_]+=').hasMatch(l))
              l.substring(0, l.indexOf('=')): l.substring(l.indexOf('=') + 1),
        };
      }

      test('603 WP4 end to end: push to dev is full + native + device; push to '
          'main and a PR stay selective; only the exact `required` flips '
          'host_tier', () {
        const push = {
          'EVENT_NAME': 'push',
          'EVENT_BEFORE': 'abc1234',
          'BASE_SHA': 'abc1234',
        };
        final dev = plan({...push, 'REF_NAME': 'dev'});
        expect(dev['mode'], 'full');
        expect(dev['native'], 'true');
        expect(dev['device'], 'true');
        final main = plan({...push, 'REF_NAME': 'main'});
        expect(main['mode'], 'selective');
        expect(main['native'], 'false');
        final pr = plan({'PR_BASE_REF': 'dev', 'PR_HEAD_REF': 'feat/x'});
        expect(pr['mode'], 'selective');
        expect(pr['host_tier'], 'shadow');
        for (final v in ['', 'Required', 'REQUIRED', 'required ', 'true']) {
          expect(plan({'CI_HOST_TIER': v})['host_tier'], 'shadow', reason: v);
        }
        expect(plan({'CI_HOST_TIER': 'required'})['host_tier'], 'required');
      });

      test(
        'end to end: same-repo dev->main with a non-native diff -> plan '
        'native=true -> the patrol `if:` is true; a fork dev->main is not',
        () {
          expect(ifOf('patrol'), patrolIf);
          const promo = {'PR_BASE_REF': 'main', 'PR_HEAD_REF': 'dev'};
          final same = plan({...promo, 'PR_HEAD_REPO': 'o/r', 'REPO': 'o/r'});
          expect(same['native'], 'true');
          expect(same['mode'], 'full');
          expect(patrolRuns('pull_request', const [], same['native']!), isTrue);
          final fork = plan({
            ...promo,
            'PR_HEAD_REPO': 'fork/r',
            'REPO': 'o/r',
          });
          expect(fork['native'], 'false');
          expect(
            patrolRuns('pull_request', const [], fork['native']!),
            isFalse,
          );
          // The same non-native diff on an ordinary PR stays native=false.
          final feat = plan({'PR_BASE_REF': 'dev', 'PR_HEAD_REF': 'feat/x'});
          expect(feat['native'], 'false');
        },
      );

      test('`native` is read only by the apk + patrol jobs, so forcing it on a '
          'promotion PR cannot change any other job', () {
        final readers = <String>{
          for (final j in jobs.entries)
            if (json.encode(j.value).contains('needs.plan.outputs.native'))
              j.key as String,
        };
        expect(readers, {'apk', 'patrol'});
        // apk already runs on a promotion PR (mode=full); native only adds patrol.
        expect(ifOf('apk'), contains("needs.plan.outputs.mode == 'full'"));
      });
    },
    skip: skip,
  );
  group('603 WP9 Patrol tiering: plan picks the legs, the job runs them, a '
      'skipped leg is not red', () {
    const both =
        '[{"api-level":34,"target":"default"},'
        '{"api-level":36,"target":"google_apis"}]';
    final mobile = wfFile.parent.parent.parent.path;
    Map<String, String> plan(Map<String, String> env) {
      final d = Directory.systemTemp.createTempSync('qa603wp9_');
      addTearDown(() => d.deleteSync(recursive: true));
      final changes = File(p.join(d.path, 'c.txt'))
        ..writeAsStringSync('M\tpubspec.yaml\n');
      final r = Process.runSync(
        'bash',
        [p.join(mobile, 'tool', 'ci', 'plan.sh')],
        environment: {
          'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
          'PLAN_CHANGES_FILE': changes.path,
          'PLAN_OUT_DIR': p.join(d.path, 'o'),
          'HEAD_SHA': 'h',
          'BASE_SHA': 'b',
          'EVENT_NAME': 'pull_request',
          'SELECTIVE_ENABLED': 'true',
          ...env,
        },
        includeParentEnvironment: false,
      );
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      return {
        for (final l in LineSplitter.split(r.stdout as String))
          if (RegExp(r'^[a-z_]+=').hasMatch(l))
            l.substring(0, l.indexOf('=')): l.substring(l.indexOf('=') + 1),
      };
    }

    List<int> levels(String m) => [
      for (final e in jsonDecode(m) as List) (e as Map)['api-level'] as int,
    ];

    test('patrol matrix.include is the plan fromJSON with the fail-closed '
        '34+36 fallback; the matrix has no other axis; fail-fast off', () {
      final strat = (jobs['patrol'] as YamlMap)['strategy'] as YamlMap;
      expect(strat['fail-fast'], isFalse);
      final matrix = strat['matrix'] as YamlMap;
      expect(matrix.keys.toList(), ['include']);
      expect(
        matrix['include'],
        "\${{ fromJSON(needs.plan.outputs.patrol_matrix || '$both') }}",
      );
    }, skip: skip);

    test('no literal API 36 matrix entry remains in pr-validate.yml', () {
      final txt = wfFile.readAsStringSync();
      expect(RegExp(r'api-level:\s*36\b').hasMatch(txt), isFalse);
      expect(RegExp(r'-\s*36\b').hasMatch(txt), isFalse);
    }, skip: skip);

    test('plan exposes patrol_matrix from its plan step; patrol needs '
        'plan and the plan job itself is the only reader', () {
      final outs = (jobs['plan'] as YamlMap)['outputs'] as YamlMap;
      expect(outs['patrol_matrix'], r'${{ steps.plan.outputs.patrol_matrix }}');
      expect((jobs['patrol'] as YamlMap)['needs'], 'plan');
      final readers = <String>{
        for (final j in jobs.entries)
          if (json.encode(j.value).contains('outputs.patrol_matrix'))
            j.key as String,
      };
      expect(readers, {'plan', 'patrol'});
    }, skip: skip);

    test('every table row, end to end through plan.sh', () {
      const promo = {
        'PR_BASE_REF': 'main',
        'PR_HEAD_REF': 'dev',
        'PR_HEAD_REPO': 'o/r',
        'REPO': 'o/r',
      };
      String pm(Map<String, String> e) => plan(e)['patrol_matrix']!;
      // native PR, no label: API 34 only.
      expect(levels(pm({'LABELS': ''})), [34]);
      expect(levels(pm({'LABELS': 'bug'})), [34]);
      // run-patrol label, promotion PR, push to dev, dispatch: both.
      expect(pm({'LABELS': 'x,run-patrol'}), both);
      expect(pm({...promo, 'LABELS': ''}), both);
      expect(pm({'EVENT_NAME': 'push', 'REF_NAME': 'dev'}), both);
      expect(pm({'EVENT_NAME': 'workflow_dispatch'}), both);
      // other pushes run no patrol; fail closed on an unreadable label input.
      expect(pm({'EVENT_NAME': 'push', 'REF_NAME': 'main'}), '[]');
      expect(pm({}), both);
    }, skip: skip);

    test('ci-gate keeps patrol as a need; a skipped leg is green, a failed '
        'or cancelled one is red', () {
      final needs = (jobs['ci-gate'] as YamlMap)['needs'] as YamlList;
      expect(needs, contains('patrol'));
      int gate(String patrol) => Process.runSync(
        'bash',
        [p.join(mobile, 'tool', 'ci', 'gate.sh')],
        environment: {
          'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
          'NEEDS_JSON': jsonEncode({
            'plan': {'result': 'success', 'outputs': <String, String>{}},
            'patrol': {'result': patrol},
          }),
          'PLAN_MODE': 'selective',
          'PLAN_SELECTION_COUNT': '0',
          'EXPECT_TESTS': 'false',
          'EVENT_NAME': 'push',
        },
        includeParentEnvironment: false,
      ).exitCode;
      expect(gate('skipped'), 0);
      expect(gate('success'), 0);
      expect(gate('failure'), isNot(0));
      expect(gate('cancelled'), isNot(0));
    }, skip: skip);

    test('dev-red-report stays wired: after ci-gate, push to dev only', () {
      final j = jobs['dev-red-report'] as YamlMap;
      expect(j['needs'], ['ci-gate']);
      expect(
        j['if'],
        r"${{ always() && github.event_name == 'push' && "
        "github.ref == 'refs/heads/dev' }}",
      );
    }, skip: skip);
  }, skip: skip);
  group(
    '603 WP6 host tier (shadow): never a ci-gate need, never a red run',
    () {
      List<String> needsOfJob(String job) {
        final n = (jobs[job] as YamlMap)['needs'];
        return n is YamlList
            ? [for (final e in n) e.toString()]
            : [n.toString()];
      }

      final tool = p.join(wfFile.parent.parent.parent.path, 'tool', 'ci');

      test(
        'integration-host: 2 shards, fail-fast off, needs plan + integration, '
        'runs on entry=parts, and its red is masked unless host_tier=required',
        () {
          final j = jobs['integration-host'] as YamlMap;
          expect(needsOfJob('integration-host'), ['plan', 'integration']);
          expect(j['if'], "needs.integration.outputs.entry == 'parts'");
          expect(
            j['continue-on-error'],
            r"${{ needs.plan.outputs.host_tier != 'required' }}",
          );
          expect(j['timeout-minutes'], isA<int>());
          final s = j['strategy'] as YamlMap;
          expect(s['fail-fast'], isFalse);
          final m = s['matrix'] as YamlMap;
          // Audit 5: the count is defined once (`shards`); the shard list matches it.
          expect(m['shards'], [2]);
          expect(m['shard'], [1, 2]);
          expect(s['max-parallel'], 2);
          expect(
            j['name'],
            r'Integration host shard ${{ matrix.shard }}/${{ matrix.shards }} (fake clock, shadow)',
          );
          expect(j['name'].toString(), isNot(contains('/4')));
          expect(j.containsKey('env'), isFalse);
        },
      );

      test(
        'integration-host generates shard K/N (N = matrix.shards) with the fake binding and the '
        'exclude list, then runs it through run_host_flow.sh under a timeout',
        () {
          final gen = step('integration-host', 'Generate the host shard entry');
          expect(
            (gen['env'] as YamlMap)['HOST_SHARDS'],
            r'${{ matrix.shards }}',
          );
          final g = gen['run'].toString();
          expect(g, contains('--shard "\$HOST_SHARD/\$HOST_SHARDS"'));
          expect(g, contains('--binding fake'));
          expect(g, contains('--exclude tool/ci/host_exclude_flows.txt'));
          expect(g, contains('= shard ]'));
          final run = step(
            'integration-host',
            'Run the host shard (fake clock)',
          );
          expect((run['env'] as YamlMap)['HOST_SHARD_TIMEOUT'], 900);
          expect(run['timeout-minutes'], isA<int>());
          expect(
            run['run'].toString(),
            contains('tool/ci/run_host_flow.sh --entry'),
          );
          final sh = File(p.join(tool, 'run_host_flow.sh')).readAsStringSync();
          expect(sh, contains('--dart-define=E2E_BINDING=fake'));
          expect(sh, contains('timeout --signal=TERM'));
          expect(sh, isNot(contains('flutter test -d')));
          expect(sh, isNot(contains(' -d flutter-tester')));
        },
      );

      test('WP10: integration-host is a ci-gate need, parity-check is not; no '
          'other job reads either; gate.sh names integration-host only under '
          'host_tier=required', () {
        final gate = needsOfJob('ci-gate');
        expect(gate, contains('integration-host'));
        expect(gate, isNot(contains('parity-check')));
        for (final e in jobs.entries) {
          final k = e.key.toString();
          if (k == 'integration-host' ||
              k == 'parity-check' ||
              k == 'ci-gate') {
            continue;
          }
          final text = jsonEncode(e.value);
          expect(text, isNot(contains('integration-host')), reason: k);
          expect(text, isNot(contains('parity-check')), reason: k);
        }
        final gateSh = File(p.join(tool, 'gate.sh')).readAsStringSync();
        expect(gateSh, isNot(contains('parity-check')));
        expect(
          gateSh,
          contains(r'if [ "$htier" = required ] && [ "$ient" = parts ]; then'),
        );
      });

      test(
        'parity-check: needs both tiers, non-blocking unless host_tier=required,'
        ' joins through parity_ledger.sh, uploads parity-ledger',
        () {
          final j = jobs['parity-check'] as YamlMap;
          expect(needsOfJob('parity-check'), [
            'plan',
            'integration',
            'integration-shard',
            'integration-host',
          ]);
          expect(
            j['continue-on-error'],
            r"${{ needs.plan.outputs.host_tier != 'required' }}",
          );
          final c = j['if'].toString();
          expect(c, contains("needs.integration.outputs.entry == 'parts'"));
          expect(c, contains("needs.integration-host.result != 'skipped'"));
          // 603 WP10: a narrowed emulator lane has no row for host-run flows.
          expect(c, contains("needs.plan.outputs.emu_scope != 'narrow'"));
          final run = step(
            'parity-check',
            'Join the verdicts',
          )['run'].toString();
          expect(run, contains('tool/ci/parity_ledger.sh'));
          expect(run, contains('--emu-shards 8 --host-shards 2'));
          // Audit 5: the ledger's host shard count equals the host matrix's `shards`.
          final hm =
              ((jobs['integration-host'] as YamlMap)['strategy']
                      as YamlMap)['matrix']
                  as YamlMap;
          expect(
            run,
            contains('--host-shards ${(hm['shards'] as YamlList).single}'),
          );
          final up = step('parity-check', 'Upload the parity ledger');
          expect((up['with'] as YamlMap)['name'], 'parity-ledger');
        },
      );

      test('the generated test_host/ is git-ignored', () {
        final gi = File(
          p.join(wfFile.parent.parent.parent.path, '.gitignore'),
        ).readAsLinesSync();
        expect(gi, contains('test_host/'));
      });
    },
    skip: skip,
  );

  group('603 WP10 the flip: emulator scope, blocking host tier', () {
    final tool = p.join(wfFile.parent.parent.parent.path, 'tool', 'ci');
    const lib = 'M\tlib/features/x.dart\n';
    ProcessResult planRun(
      Map<String, String?> env, {
      String changes = lib,
      String? exclude = 'a_flow_test.dart\n',
      String? smoke = 'b_flow_test.dart\n',
    }) {
      final d = Directory.systemTemp.createTempSync('qa603wp10_');
      addTearDown(() => d.deleteSync(recursive: true));
      File(p.join(d.path, 'c.txt')).writeAsStringSync(changes);
      final ex = p.join(d.path, 'exclude.txt');
      final sm = p.join(d.path, 'smoke.txt');
      if (exclude != null) File(ex).writeAsStringSync(exclude);
      if (smoke != null) File(sm).writeAsStringSync(smoke);
      final merged = <String, String?>{
        'PLAN_CHANGES_FILE': p.join(d.path, 'c.txt'),
        'PLAN_OUT_DIR': p.join(d.path, 'o'),
        'HOST_EXCLUDE_FILE': ex,
        'DEVICE_SMOKE_FILE': sm,
        'HEAD_SHA': 'h',
        'BASE_SHA': 'b',
        'EVENT_NAME': 'pull_request',
        'PR_BASE_REF': 'dev',
        'PR_HEAD_REF': 'feat/x',
        'LABELS': '',
        'SELECTIVE_ENABLED': 'true',
        'CI_HOST_TIER': 'required',
        ...env,
      }..removeWhere((_, v) => v == null);
      final r = Process.runSync(
        'bash',
        [p.join(tool, 'plan.sh')],
        environment: {
          'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
          for (final e in merged.entries) e.key: e.value!,
        },
        includeParentEnvironment: false,
      );
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      return r;
    }

    String scope(
      Map<String, String?> env, {
      String changes = lib,
      String? exclude = 'a_flow_test.dart\n',
      String? smoke = 'b_flow_test.dart\n',
    }) {
      final out =
          planRun(env, changes: changes, exclude: exclude, smoke: smoke).stdout
              as String;
      return LineSplitter.split(
        out,
      ).firstWhere((l) => l.startsWith('emu_scope=')).substring(10);
    }

    test('plan.sh emu_scope: narrow ONLY for a required-tier PR to dev', () {
      expect(scope({}), 'narrow');
      // shadow (unset / not the exact value) never narrows: byte-for-byte today.
      for (final v in ['', 'Required', 'required ', 'true', null]) {
        expect(scope({'CI_HOST_TIER': v}), 'full', reason: '$v');
      }
      // Promotion, push (dev / main), nightly / dispatch, unknown event: FULL.
      expect(
        scope({
          'PR_BASE_REF': 'main',
          'PR_HEAD_REF': 'dev',
          'REPO': 'o/r',
          'PR_HEAD_REPO': 'o/r',
        }),
        'full',
      );
      for (final ref in ['dev', 'main']) {
        expect(
          scope({
            'EVENT_NAME': 'push',
            'REF_NAME': ref,
            'EVENT_BEFORE': 'abc1234',
          }),
          'full',
          reason: 'push $ref',
        );
      }
      expect(scope({'EVENT_NAME': 'workflow_dispatch'}), 'full');
      expect(scope({'EVENT_NAME': 'schedule'}), 'full');
      // A PR into any other base is not the dev lane.
      expect(scope({'PR_BASE_REF': 'main'}), 'full');
      expect(scope({'PR_BASE_REF': ''}), 'full');
    });

    test('plan.sh emu_scope fails closed on unreadable / unknown input', () {
      // Unreadable label input (LABELS unset) = full.
      expect(scope({'LABELS': null}), 'full');
      // Diff unknown / merge-base failure.
      expect(scope({'PLAN_FORCE_MERGE_BASE_FAIL': '1'}), 'full');
      // Unreadable or empty smoke list, unreadable exclude list.
      expect(scope({}, smoke: null), 'full');
      expect(scope({}, smoke: '# only a comment\n'), 'full');
      expect(scope({}, exclude: null), 'full');
      // The harness itself changed: everything runs (a PR must not shrink its own run).
      expect(scope({}, changes: 'M\ttool/ci/host_exclude_flows.txt\n'), 'full');
      expect(
        scope({}, changes: 'M\t.github/workflows/pr-validate.yml\n'),
        'full',
      );
    });

    test(
      'plan.sh emu_scope never emits skip (audit 14); the harness dirs force full (audit 8)',
      () {
        // Empty exclude list + device=false used to be `skip`; the smoke list always runs now.
        expect(scope({}, exclude: '# drained\n'), 'narrow');
        for (final h in [
          'integration_test/support/it_helpers.dart',
          'test/helpers/fake_clock.dart',
          'scripts/forbid_direct_it_binding.sh',
        ]) {
          expect(scope({}, changes: 'M\t$h\n'), 'full', reason: h);
        }
        expect(
          scope({}, changes: 'M\tintegration_test/x_flow_test.dart\n'),
          'narrow',
        );
        // device=true (native diff) keeps the smoke lane even with an empty list.
        expect(
          scope(
            {},
            exclude: '# drained\n',
            changes: 'M\tandroid/app/build.gradle\n',
          ),
          'narrow',
        );
        // The non-empty exclude list alone is enough, device or not.
        expect(scope({}), 'narrow');
        // 603 decision: the `full-ci` label does not widen the emulator lane (host tier covers it).
        expect(scope({'LABELS': 'full-ci'}), 'narrow');
      },
    );

    test('integration-shard: never skipped on emu_scope (no skip condition); '
        'narrows via the two lists only on narrow', () {
      final j = jobs['integration-shard'] as YamlMap;
      expect(j['if'], "needs.integration.outputs.entry == 'parts'");
      expect(j['if'].toString(), isNot(contains('emu_scope')));
      final gen = step('integration-shard', 'Generate the shard entry');
      expect(
        (gen['env'] as YamlMap)['EMU_SCOPE'],
        r'${{ needs.plan.outputs.emu_scope }}',
      );
      final run = gen['run'].toString();
      expect(run, contains(r'if [ "${EMU_SCOPE:-}" = narrow ]; then'));
      expect(
        run,
        contains(
          '--include tool/ci/device_smoke_flows.txt '
          '--include tool/ci/host_exclude_flows.txt',
        ),
      );
      expect(run, contains(r'"${narrow[@]}"'));
      expect(((j['strategy'] as YamlMap)['matrix'] as YamlMap)['shard'], [
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        8,
      ]);
    });

    test('plan job publishes emu_scope; integration-verify accepts a '
        'skipped shard matrix only on emu_scope=skip', () {
      final outs = (jobs['plan'] as YamlMap)['outputs'] as YamlMap;
      expect(outs['emu_scope'], r'${{ steps.plan.outputs.emu_scope }}');
      final v = step('integration-verify', 'Verify the integration verdict');
      expect(
        (v['env'] as YamlMap)['EMU_SCOPE'],
        r'${{ needs.plan.outputs.emu_scope }}',
      );
      expect(
        v['run'].toString(),
        contains(r'[ "${EMU_SCOPE:-}" = skip ] && [ "$SHARDS" = skipped ]'),
      );
    });

    test('integration-host stays masked in shadow, blocking when required', () {
      final j = jobs['integration-host'] as YamlMap;
      expect(
        j['continue-on-error'],
        r"${{ needs.plan.outputs.host_tier != 'required' }}",
      );
      expect(j['if'], "needs.integration.outputs.entry == 'parts'");
    });

    int gate(
      Map<String, Object> needs, {
      Map<String, String> plan = const {},
      String event = 'pull_request',
      String base = 'dev',
      String head = 'feat/x',
    }) => Process.runSync(
      'bash',
      [p.join(tool, 'gate.sh')],
      environment: {
        'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
        'NEEDS_JSON': jsonEncode({
          'plan': {'result': 'success', 'outputs': plan},
          ...needs,
        }),
        'PLAN_MODE': 'selective',
        'PLAN_SELECTION_COUNT': '0',
        'EXPECT_TESTS': 'false',
        'EVENT_NAME': event,
        'PR_BASE_REF': base,
        'PR_HEAD_REF': head,
      },
      includeParentEnvironment: false,
    ).exitCode;
    Map<String, Object> job(String r, [Map<String, String>? o]) => {
      'result': r,
      if (o != null) 'outputs': o,
    };

    test('gate.sh: host tier blocks only when required (entry=parts)', () {
      final parts = {
        'integration': job('success', {'entry': 'parts'}),
      };
      const req = {'host_tier': 'required', 'emu_scope': 'narrow'};
      const shadow = {'host_tier': 'shadow'};
      // required: host success = green; failure / skipped / missing = RED.
      expect(
        gate({...parts, 'integration-host': job('success')}, plan: req),
        0,
      );
      expect(
        gate({...parts, 'integration-host': job('failure')}, plan: req),
        isNot(0),
      );
      expect(
        gate({...parts, 'integration-host': job('skipped')}, plan: req),
        isNot(0),
      );
      expect(gate({...parts}, plan: req), isNot(0));
      // required but no `parts` entry (selected flows): a skipped host is fine.
      expect(
        gate({
          'integration': job('success', {'entry': 'selected'}),
          'integration-host': job('skipped'),
        }, plan: req),
        0,
      );
      // shadow: a skipped / missing host never blocks.
      expect(
        gate({...parts, 'integration-host': job('skipped')}, plan: shadow),
        0,
      );
      expect(gate({...parts}, plan: shadow), 0);
    });

    test('gate.sh: narrowed / skipped emulator only on a required PR to dev; '
        'promotion must be full', () {
      const ok = {'host_tier': 'required'};
      final host = {
        'integration': job('success', {'entry': 'parts'}),
        'integration-host': job('success'),
      };
      for (final sc in ['narrow', 'skip']) {
        final pl = {...ok, 'emu_scope': sc};
        expect(gate(host, plan: pl), 0, reason: sc);
        // shadow, push, other base: never narrowed.
        expect(
          gate(host, plan: {'host_tier': 'shadow', 'emu_scope': sc}),
          isNot(0),
        );
        expect(gate(host, plan: pl, event: 'push'), isNot(0));
        expect(gate(host, plan: pl, base: 'main'), isNot(0));
        expect(gate(host, plan: pl, base: 'main', head: 'dev'), isNot(0));
      }
      expect(gate(host, plan: {...ok, 'emu_scope': 'bogus'}), isNot(0));
      // empty / full are green (old base planner).
      expect(gate(host, plan: {...ok, 'emu_scope': 'full'}), 0);
      expect(gate(host, plan: ok), 0);
    });
  }, skip: skip);

  group(
    '603 WP8 safety net: dev-red-report, nightly on dev + main, promotion block',
    () {
      String flat(Object? v) =>
          v.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      final nightlyFile = File(p.join(wfFile.parent.path, 'nightly.yml'));
      late YamlMap nightly;
      setUpAll(
        () => nightly = loadYaml(nightlyFile.readAsStringSync()) as YamlMap,
      );
      YamlMap njob(String n) => (nightly['jobs'] as YamlMap)[n] as YamlMap;
      Set<String> perms(YamlMap job) => {
        for (final e in (job['permissions'] as YamlMap).entries)
          '${e.key}:${e.value}',
      };
      final sha = RegExp(r'@[0-9a-f]{40}$');

      test(
        'cancel-in-progress only on pull_request (a push to dev is never cancelled)',
        () {
          expect(
            flat((wf['concurrency'] as YamlMap)['cancel-in-progress']),
            r"${{ github.event_name == 'pull_request' }}",
          );
        },
      );

      test(
        'dev-red-report: push to dev only, after ci-gate, write scopes on THIS job only',
        () {
          final j = jobs['dev-red-report'] as YamlMap;
          expect(j['needs'], ['ci-gate']);
          expect(
            flat(j['if']),
            r"${{ always() && github.event_name == 'push' && github.ref == 'refs/heads/dev' }}",
          );
          // Audit 10/12: pull-requests stays READ (comments use the issues API); actions: write only
          // here, to re-run the promotion PR's ci-gate job.
          expect(perms(j), {
            'actions:write',
            'contents:read',
            'issues:write',
            'pull-requests:read',
          });
          // Audit 13: a write-scoped token never rides the vars-routed (self-hosted) runner.
          expect(j['runs-on'], 'ubuntu-latest');
          final st = step(
            'dev-red-report',
            'Open, update or close the ci-dev-red issue',
          );
          final env = st['env'] as YamlMap;
          expect(env['RESULT'], r'${{ needs.ci-gate.result }}');
          expect(env['BRANCH'], 'dev');
          expect(env['RERUN_PROMOTION_GATE'], '1');
          expect(
            st['run'].toString(),
            contains('scripts/ci/report_dev_red.sh'),
          );
          for (final e in jobs.entries) {
            final k = e.key.toString();
            if (k == 'dev-red-report') continue;
            final w =
                ((e.value as YamlMap)['permissions'] as YamlMap?) ?? YamlMap();
            expect(
              w['issues'],
              anyOf(isNull, 'read'),
              reason: '$k must not write issues',
            );
            expect(
              w['pull-requests'],
              anyOf(isNull, 'read'),
              reason: '$k must not write PRs',
            );
            expect(
              w['actions'],
              anyOf(isNull, 'read'),
              reason:
                  '$k must not write actions (audit 10: dev-red-report only)',
            );
          }
          expect(wf['permissions'], {'contents': 'read'});
          for (final stp in (j['steps'] as YamlList).cast<YamlMap>()) {
            final u = stp['uses']?.toString();
            if (u != null) expect(u, matches(sha), reason: u);
          }
        },
      );

      test('audit 11/13: every job holding a write scope runs on literal '
          'ubuntu-latest (pr-validate + nightly); the stale "no write job" '
          'comment is gone', () {
        final src = wfFile.readAsStringSync();
        expect(src, isNot(contains('no job in this workflow holds a')));
        for (final entry in {'pr-validate': wf, 'nightly': nightly}.entries) {
          var writers = 0;
          for (final e in (entry.value['jobs'] as YamlMap).entries) {
            final w =
                ((e.value as YamlMap)['permissions'] as YamlMap?) ?? YamlMap();
            if (w.values.any((v) => v == 'write')) {
              writers++;
              expect(
                (e.value as YamlMap)['runs-on'],
                'ubuntu-latest',
                reason: '${entry.key}/${e.key} holds a write token',
              );
            }
          }
          expect(writers, greaterThan(0), reason: entry.key);
        }
      });

      test(
        'ci-gate: a promotion PR (dev -> main) fails closed while a ci-dev-red issue is open',
        () {
          final g = jobs['ci-gate'] as YamlMap;
          expect((g['permissions'] as YamlMap)['issues'], 'read');
          final s0 = step('ci-gate', 'Block promotion while dev is red');
          final c = flat(s0['if']);
          expect(c, contains("github.event.pull_request.base.ref == 'main'"));
          expect(c, contains("github.event.pull_request.head.ref == 'dev'"));
          final run = s0['run'].toString();
          expect(run, contains('set -euo pipefail'));
          expect(
            run,
            contains('gh issue list --label ci-dev-red --state open'),
          );
          expect(run, contains('exit 1'));
        },
      );

      test(
        'nightly: matrix over dev AND main; report job alone owns issues: write',
        () {
          for (final n in ['dispatch', 'report']) {
            final m = njob(n)['strategy'] as YamlMap;
            expect((m['matrix'] as YamlMap)['ref'], ['dev', 'main'], reason: n);
            expect(m['fail-fast'], isFalse, reason: n);
          }
          expect(perms(njob('dispatch')), {'actions:write', 'contents:read'});
          expect(perms(njob('report')), {
            'actions:read',
            'contents:read',
            'issues:write',
            'pull-requests:read',
          });
          expect(njob('report')['needs'], ['dispatch']);
          final src = nightlyFile.readAsStringSync();
          expect(src, contains(r'REF: ${{ matrix.ref }}'));
          expect(src, contains('scripts/ci/report_dev_red.sh'));
          expect(src, isNot(contains('--ref main')));
          expect(nightly['permissions'], {'contents': 'read'});
          expect((nightly['on'] as YamlMap).containsKey('schedule'), isTrue);
          final uses = RegExp(
            r'uses:\s*(\S+)',
          ).allMatches(src).map((m) => m.group(1)!);
          expect(uses, isNotEmpty);
          for (final u in uses) {
            expect(u, matches(sha), reason: u);
          }
        },
      );
    },
    skip: skip,
  );
}

/// 1-based `start-end (length)` of every run of consecutive comment lines
/// (first non-blank char `#`) in [src] longer than [max].
/// Phase 576 D6: the minimum per-attempt shard bound (seconds) for flow ->
/// testWidgets [counts] and the committed [timings] (null = no
/// it_timings.json). The partition is rebuilt exactly as the generator's
/// shard mode builds it ([entrygen.shardWeights] + [entrygen.partitionShards]).
/// No timing naming a flow: `ceil(1.2 x maxShardTestWidgets x 12)`. Timings:
/// `ceil(1.2 x maxShardSeconds) + 240` (attempt overhead inside the bound:
/// install, launch, group start-up; measured mean 168 s, worst about 410 s,
/// phase 592), and the count rule is NOT applied.
({int seconds, String why}) requiredShardBound(
  Map<String, int> counts,
  Map<String, int>? timings,
) {
  int heaviest(Map<String, int> w) => entrygen
      .partitionShards(w, entrygen.integrationShards)
      .map((b) => b.fold<int>(0, (t, f) => t + w[f]!))
      .reduce((a, b) => a > b ? a : b);
  if (timings == null || !counts.keys.any(timings.containsKey)) {
    final n = heaviest(counts);
    return (
      seconds: (1.2 * n * 12).ceil(),
      why: 'count rule: largest shard $n testWidgets',
    );
  }
  final secs = heaviest(entrygen.shardWeights(counts, timings));
  return (
    seconds: (1.2 * secs).ceil() + 240,
    why: 'seconds rule: largest shard ${secs}s',
  );
}

List<String> longCommentRuns(String src, int max) {
  final out = <String>[];
  final lines = src.split('\n');
  var start = -1;
  for (var i = 0; i <= lines.length; i++) {
    final isComment = i < lines.length && lines[i].trimLeft().startsWith('#');
    if (isComment) {
      if (start < 0) start = i;
      continue;
    }
    if (start >= 0 && i - start > max) {
      out.add('${start + 1}-$i (${i - start})');
    }
    start = -1;
  }
  return out;
}

/// `needs` of a job node as a list.
List<String> needsOfJob(YamlMap job) {
  final n = job['needs'];
  if (n == null) return const [];
  return n is YamlList ? [for (final x in n) x.toString()] : [n.toString()];
}

/// A `dart pub get` NOT followed by `--enforce-lockfile`.
final _bareGet = RegExp(r'dart pub get(?! --enforce-lockfile)');

/// Last pre-400 workflow commit (on dev via PR #81).
const pre400Sha = '7b85cb18c809319fa1fd8519349e307dc9498cf4';

/// N-L3: why [src] (a file under test/) breaks the selector-tests leg split, or
/// null. A file tagged `e2e` must carry exactly one of `e2e-a` / `e2e-b` (the
/// `fast` leg is `-x e2e`, the e2e leg runs `-t e2e-a` then `-t e2e-b`: an `e2e` file
/// with neither leg tag would run in NO leg, one with both in two); the leg
/// tags without `e2e` would run the file in `fast` AND a leg.
String? tagViolation(String src) {
  final tags = <String>{};
  for (final m in RegExp(
    r'^@Tags\(([\s\S]*?)\)\s*$',
    multiLine: true,
  ).allMatches(src)) {
    tags.addAll(_quoted(m.group(1)!));
  }
  final fileTags = {...tags};
  // test()/group() level tags (outside the file annotation).
  for (final m in RegExp(
    r"""\btags:\s*(\[[^\]]*\]|'[^']*'|"[^"]*")""",
  ).allMatches(src)) {
    tags.addAll(_quoted(m.group(1)!));
  }
  if (tags.isEmpty) return null;
  final legs = tags.where((t) => t == 'e2e-a' || t == 'e2e-b').length;
  if (!fileTags.contains('e2e')) {
    return tags.contains('e2e') || legs > 0
        ? 'uses an e2e / leg tag without a file-level @Tags([e2e, e2e-x])'
        : null;
  }
  final fileLegs = fileTags.where((t) => t == 'e2e-a' || t == 'e2e-b').length;
  return fileLegs == 1
      ? null
      : 'tagged e2e with $fileLegs of e2e-a/e2e-b (need exactly one)';
}

Iterable<String> _quoted(String s) =>
    RegExp(r"""['"]([^'"]*)['"]""").allMatches(s).map((m) => m.group(1)!);

// Phase 566 TC-9 (L7, Q2): the selector-tests FAST leg runs on every event;
// only the e2e leg (phase 575 D2: was e2e-a + e2e-b) is conditional, on selector_needed.
// Red if the fast leg becomes conditional, or if any e2e-leg file (or a file
// it imports) reads a repo path outside `.github/**` + `tool/ci/**`.
const _tc9LegExpr =
    r'''${{ fromJSON(needs.plan.outputs.selector_needed == 'false' && '["fast"]' || '["fast","e2e"]') }}''';
const _tc9Allowed = ['.github/*', 'tool/ci/*'];

// The apk leg matrix (phase 566 L5 draft rule only; phase 575 D1 dropped).
const _apkVariantExpr =
    r'''${{ fromJSON(github.event_name == 'pull_request' && '''
    r'''github.event.pull_request.draft && '''
    r'''github.event.pull_request.base.ref != 'main' && '''
    r'''!contains(github.event.pull_request.labels.*.name, 'full-ci') && '''
    "'[\"release\"]' || '[\"debug\",\"release\"]') }}";

void _tc9() {
  final here = Directory.current.path; // tool/ci/affected_tests
  final mobile = p.normalize(p.join(here, '..', '..', '..'));
  final planFile = File(p.join(mobile, 'tool', 'ci', 'plan.sh'));
  final wfPath = p.join(mobile, '.github', 'workflows', 'pr-validate.yml');
  final skip = planFile.existsSync() && File(wfPath).existsSync()
      ? false
      : 'not inside the beautica-mobile tree';

  List<String> arms(String plan) {
    final body = RegExp(
      r'is_e2e_leg_input\(\) \{\n  case "\$1" in\n([\s\S]*?)\n  esac',
    ).firstMatch(plan)!.group(1)!;
    return [
      for (final l in body.split('\n'))
        for (final g in l.trim().split(')').first.split('|'))
          if (g.trim().isNotEmpty) g.trim(),
    ];
  }

  bool covered(List<String> globs, String path) => globs.any(
    (g) => g.endsWith('/*')
        ? path.startsWith(g.substring(0, g.length - 1))
        : g == path,
  );

  YamlMap selectorJob(String yaml) =>
      ((loadYaml(yaml) as YamlMap)['jobs'] as YamlMap)['selector-tests']
          as YamlMap;

  // Violations of "the fast leg is unconditional" for a selector-tests job.
  List<String> fastLegViolations(YamlMap job) {
    final bad = <String>[];
    final cond = job['if']?.toString() ?? '';
    if (RegExp('selector_needed|matrix').hasMatch(cond)) {
      bad.add('job if: $cond');
    }
    final strategy = job['strategy'] as YamlMap?;
    final leg = (strategy?['matrix'] as YamlMap?)?['leg']?.toString();
    final m = RegExp(
      r"^\$\{\{ fromJSON\(needs\.plan\.outputs\.selector_needed == 'false' && '(\[[^']*\])' \|\| '(\[[^']*\])'\) \}\}$",
    ).firstMatch(leg ?? '');
    if (m == null) {
      bad.add('matrix.leg not the pinned L7 shape: $leg');
    } else {
      final off = (jsonDecode(m.group(1)!) as List).cast<String>();
      final on = (jsonDecode(m.group(2)!) as List).cast<String>();
      if (!off.contains('fast')) bad.add('fast missing when not needed');
      if (!on.contains('fast')) bad.add('fast missing when needed');
      if (!on.toSet().containsAll(['fast', 'e2e'])) {
        bad.add('needed branch lacks a leg: $on');
      }
      // Phase 575 D2: the two halves run in ONE e2e leg; a split leg is red.
      if (on.any((l) => l != 'fast' && l != 'e2e') || on.length != 2) {
        bad.add('needed branch is not exactly fast + e2e: $on');
      }
      if (off.any((l) => l != 'fast')) bad.add('e2e leg ran unconditionally');
    }
    for (final st in (job['steps'] as YamlList).cast<YamlMap>()) {
      final c = st['if']?.toString() ?? '';
      if (RegExp(r'selector_needed|matrix\.leg').hasMatch(c)) {
        bad.add('step ${st['name']} if: $c');
      }
    }
    return bad;
  }

  // The e2e-leg sources: every test file tagged `e2e`, plus the files they
  // import transitively (relative imports only; packages come from the
  // tool/ci/affected_tests lockfile).
  Map<String, String> e2eSources() {
    final out = <String, String>{};
    final tagged = RegExp(r"^@Tags\(\[[^\]]*'e2e'", multiLine: true);
    final todo = [
      for (final f in Directory(p.join(here, 'test')).listSync())
        if (f is File &&
            f.path.endsWith('_test.dart') &&
            tagged.hasMatch(f.readAsStringSync()))
          p.normalize(f.path),
    ];
    final rel = RegExp(r"^(?:import|export|part) '([^':]+)'", multiLine: true);
    while (todo.isNotEmpty) {
      final f = todo.removeLast();
      if (out.containsKey(f)) continue;
      final src = File(f).readAsStringSync();
      out[f] = src;
      for (final m in rel.allMatches(src)) {
        todo.add(p.normalize(p.join(p.dirname(f), m.group(1)!)));
      }
    }
    return out;
  }

  // Repo paths ("<a>/<b>/x" or a root file) a set of sources reads through the
  // repo root (Directory.current/../../..). Anything the scanner cannot
  // classify is `unknown` (red): a new kind of read cannot slip past.
  ({Set<String> reads, List<String> unknown}) scan(Map<String, String> srcs) {
    final reads = <String>{};
    final unknown = <String>[];
    const rootExpr =
        r"p\.normalize\(\s*p\.join\(\s*Directory\.current\.path,\s*'\.\.',\s*'\.\.',\s*'\.\.',?\s*\),?\s*\)";
    final rootDef = RegExp('(?:final|var)\\s+(\\w+)\\s*=\\s*$rootExpr');
    final segRe = RegExp(r"^\s*,\s*'([^']+)'(?:\s*,\s*'([^']+)')?");
    void seg(String name, String after, int line) {
      final m = segRe.firstMatch(after);
      if (m == null) {
        unknown.add('$name:$line: repo root used without a literal path');
        return;
      }
      final top = m.group(1)!;
      reads.add(
        top.contains('.') && !top.startsWith('.')
            ? top
            : '$top/${m.group(2) ?? 'x'}/x',
      );
    }

    for (final e in srcs.entries) {
      final name = p.relative(e.key, from: here);
      final src = e.value;
      int lineOf(int off) => '\n'.allMatches(src.substring(0, off)).length + 1;
      String head(String s) => s.substring(0, s.length < 200 ? s.length : 200);
      if (!p.isWithin(p.join(mobile, 'tool', 'ci'), e.key)) {
        unknown.add('$name: e2e source outside tool/ci');
      }
      if (RegExp(r"^import 'package:beautica", multiLine: true).hasMatch(src)) {
        unknown.add('$name: imports the app package');
      }
      final vars = {
        for (final m in rootDef.allMatches(src)) m.group(1)!,
        if (src.contains('Pipeline(this.mobile')) 'mobile',
      };
      // Every climb out of tool/ci/affected_tests must be the root expression.
      final roots = RegExp(rootExpr).allMatches(src).toList();
      if (RegExp(r"'\.\.'").allMatches(src).length != roots.length * 3) {
        unknown.add('$name: a `..` path outside the repo-root expression');
      }
      for (final r in roots) {
        final pre = src.substring(0, r.start);
        if (RegExp(r'(?:final|var)\s+\w+\s*=\s*$').hasMatch(pre)) continue;
        if (RegExp(r'p\.join\(\s*$').hasMatch(pre)) {
          seg(name, head(src.substring(r.end)), lineOf(r.start));
        } else {
          unknown.add('$name:${lineOf(r.start)}: inline repo root use');
        }
      }
      for (final v in vars) {
        if (RegExp('\\\$\\{?$v\\b').hasMatch(src)) {
          unknown.add('$name: interpolates $v into a string');
        }
        final use = RegExp('(?<=[(,:]\\s*)\\b$v\\b(\\.path)?(?=\\s*[,)])');
        for (final m in use.allMatches(src)) {
          final pre = src.substring(0, m.start);
          final tail = head(src.substring(m.end));
          final line = lineOf(m.start);
          if (RegExp(r'p\.join\(\s*$').hasMatch(pre)) {
            seg(name, tail, line);
          } else if (RegExp(r'Pipeline\(\s*$').hasMatch(pre)) {
            // Links tool/ci scripts into its workspace, runs .github steps.
            reads.addAll(['tool/ci/x', '.github/x']);
          } else if (RegExp(r"'-C',\s*$").hasMatch(pre) &&
              RegExp(r"^\s*,\s*'show',\s*'\$\w+:\.github/").hasMatch(tail)) {
            reads.add('.github/x');
          } else if (RegExp(r'from:\s*$').hasMatch(pre)) {
            continue; // p.relative(..., from: root): no read
          } else {
            unknown.add('$name:$line: unclassified use of $v');
          }
        }
      }
    }
    return (reads: reads, unknown: unknown);
  }

  group('566 TC-9 L7: fast leg unconditional, e2e inputs = CI machinery', () {
    test('selector-tests: the fast leg runs on every event; only the e2e '
        'legs depend on selector_needed', () {
      final job = selectorJob(File(wfPath).readAsStringSync());
      expect(fastLegViolations(job), isEmpty);
    });

    test('plan.sh e2e-leg inputs are exactly .github/* + tool/ci/*, and every '
        'repo path the e2e legs (and their imports) read is covered', () {
      expect(arms(planFile.readAsStringSync()).toSet(), _tc9Allowed.toSet());
      final srcs = e2eSources();
      // Non-vacuous: the four tagged files plus their support imports.
      expect(
        srcs.keys.map(p.basename),
        containsAll([
          'pipeline_e2e_integration_test.dart',
          'pipeline_e2e_sharding_test.dart',
          'pipeline_e2e_test.dart',
          'pipeline_e2e_audit1_test.dart',
          'support_pipeline.dart',
          'support.dart',
          'gen_integration_entry.dart',
        ]),
      );
      final s = scan(srcs);
      expect(s.unknown, isEmpty, reason: 'classify the new read in _tc9');
      expect(s.reads, containsAll(['.github/x', 'tool/ci/x']));
      expect([
        for (final r in s.reads)
          if (!covered(_tc9Allowed, r)) r,
      ], isEmpty);
    });

    test('falsified: a conditional fast leg, an unconditional e2e leg, or an '
        'e2e read outside CI machinery is red', () {
      final yaml = File(wfPath).readAsStringSync();
      // Mutates the selector-tests job only (other jobs share its `if:`).
      YamlMap mutate(String from, String to) {
        final at = yaml.indexOf('\n  selector-tests:\n');
        expect(at, greaterThan(0));
        expect(yaml.indexOf(from, at), greaterThan(at), reason: from);
        return selectorJob(yaml.replaceFirst(from, to, at));
      }

      const offBranch = """selector_needed == 'false' && '["fast"]'""";
      for (final m in [
        mutate(offBranch, """selector_needed == 'false' && '[]'"""),
        mutate(offBranch, """selector_needed == 'false' && '["fast","e2e"]'"""),
        // 575 D2 mutation: restoring the split legs (e2e-b) is red.
        mutate("""'["fast","e2e"]') }}""", """'["fast","e2e","e2e-b"]') }}"""),
        mutate(
          """'["fast","e2e"]') }}""",
          """'["fast","e2e-a","e2e-b"]') }}""",
        ),
        mutate(
          "github.event.label.name == 'run-patrol')\n    timeout",
          "github.event.label.name == 'run-patrol')\n"
              "      && needs.plan.outputs.selector_needed != 'false'\n"
              '    timeout',
        ),
      ]) {
        expect(fastLegViolations(m), isNotEmpty);
      }
      expect(
        arms(
          planFile.readAsStringSync().replaceFirst(
            '.github/* | tool/ci/*)',
            '.github/* | tool/ci/* | lib/*)',
          ),
        ).toSet(),
        isNot(_tc9Allowed.toSet()),
      );
      final fake = p.join(here, 'test', 'fake_e2e_test.dart');
      const def =
          "final mobile = p.normalize(p.join(Directory.current.path, '..', '..', '..'));\n";
      bool red(String src) {
        final s = scan({fake: src});
        return s.unknown.isNotEmpty ||
            s.reads.any((r) => !covered(_tc9Allowed, r));
      }

      for (final bad in [
        "${def}f(File(p.join(mobile, 'lib', 'a.dart')));\n",
        "${def}f(Directory(mobile));\n",
        "${def}f('\$mobile/test');\n",
        "f(p.join(p.normalize(p.join(Directory.current.path, '..', '..', '..')), 'lib'));\n",
        "f(p.join(Directory.current.path, '..', 'x'));\n",
        "import 'package:beautica/main.dart';\n",
      ]) {
        expect(red(bad), isTrue, reason: bad);
      }
      expect(red("${def}f(p.join(mobile, 'tool', 'ci', 'x'));\n"), isFalse);
    });
  }, skip: skip);
}
