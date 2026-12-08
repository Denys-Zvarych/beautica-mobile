// Split from the former workflow_wiring_test.dart; shared helpers: support_wiring.dart.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'support_wiring.dart';

void main() {
  final env = WiringEnv();
  final skip = env.skip;
  final step = env.step;
  final cond = env.cond;
  late YamlMap wf;
  late YamlMap jobs;
  setUpAll(() {
    if (!env.haveWf) return;
    wf = env.wf;
    jobs = env.jobs;
  });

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
      expect(bareGet.hasMatch(run), isFalse, reason: 'every pub get pinned');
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
      expect(bareGet.hasMatch(run), isFalse, reason: 'every pub get pinned');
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
}
