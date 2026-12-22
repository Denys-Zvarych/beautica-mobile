// Split from the former workflow_wiring_test.dart; shared helpers: support_wiring.dart.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import '../bin/gen_integration_entry.dart' as entrygen;
import 'support_wiring.dart';

void main() {
  final env = WiringEnv();
  final wfFile = env.wfFile;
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

    test('integration-shard: a 9-leg matrix 1..N (N = the generator\'s '
        'integrationShards), fail-fast off, runs only for entry=parts, '
        '120-min ceiling, IT_SHARD/IT_SHARDS from the matrix on every '
        'consuming STEP (no job-level env)', () {
      final job = jobs['integration-shard'] as YamlMap;
      final n = generatorShards();
      expect(n, 11);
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
      // mobile-perf cycle 3 P2: ONE wave (11 legs), so the critical path is
      // entry + one 120-min shard, under the 205-min ci-gate wait; 11 + the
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
        'shard.log 1500 "\$RUNNER_TEMP/it-shard" "SHARD \$IT_SHARD"; '
        'rc=\$?; bash tool/ci/it_diag.sh stop-emulator; exit \$rc',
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
            'IT_SHARDS': '9',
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
        contains('--shard 3/9 --repo ${w.path}'),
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
          'IT_SHARDS': '9',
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
          ..removeAll({
            'parity-check',
            'parity-report',
            'dev-red-report',
            'coverage',
          }),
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
        r'"$SEL_BOUND" "$RUNNER_TEMP/it-sel"; rc=$?; '
        r't="$GITHUB_WORKSPACE/trusted/tool/ci/it_diag.sh"; '
        r'test ! -f "$t" || bash "$t" stop-emulator; exit $rc';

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

    // Phase 660 (run 48990564495): all attempts passed 92/92, then hung in the
    // emulator-runner's own `emu kill` until the step cap. Each script stops
    // the emulator itself, bounded, on its last line.
    // why: docs/ci/emulator-integration.md#emulator-teardown-hang
    test('phase 660: every emulator-runner step ends with stop-emulator', () {
      final all = <String, YamlMap>{};
      for (final job in jobs.keys) {
        for (final st in steps(job as String)) {
          final uses = st['uses']?.toString() ?? '';
          if (uses.startsWith('reactivecircus/android-emulator-runner@')) {
            all['$job/${st['id'] ?? st['name']}'] = st;
          }
        }
      }
      // Exactly 9: guards a vacuous pass and a 10th step without the wrapper.
      expect(all.length, 9, reason: all.keys.join(', '));
      final last = RegExp(r'(rc|RC)=\$\?;.*stop-emulator; exit "?\$(rc|RC)"?$');
      final bare = 'bash tool/ci/it_diag.sh stop-emulator';
      const guarded =
          r't="$GITHUB_WORKSPACE/trusted/tool/ci/it_diag.sh"; '
          r'test ! -f "$t" || bash "$t" stop-emulator; exit $rc';
      for (final e in all.entries) {
        final lines = ((e.value['with'] as YamlMap)['script'] as String)
            .split('\n')
            .where((l) => l.trim().isNotEmpty && !l.trim().startsWith('#'))
            .toList();
        expect(lines.last, matches(last), reason: e.key);
        for (final l in lines) {
          for (final m in RegExp(r'\bexit\b').allMatches(l)) {
            expect(
              l.substring(0, m.start),
              anyOf(
                endsWith('stop-emulator; '),
                endsWith(r'bash "$t" stop-emulator; '),
              ),
              reason: '${e.key}: exit without stop-emulator in: $l',
            );
          }
        }
        if (e.key.contains('it-sel-attempt-')) {
          expect(lines.last, contains(guarded), reason: e.key);
        } else {
          expect(lines.last, contains(bare), reason: e.key);
          expect(lines.last, isNot(contains('trusted/')), reason: e.key);
        }
      }
      for (var k = 1; k <= 3; k++) {
        final st = all['integration/it-sel-attempt-$k']!;
        expect(st['timeout-minutes'], 35, reason: 'it-sel-attempt-$k');
        expect(5 + (1500 + 60) / 60, lessThan(35));
        expect(15 + 3 * 35, lessThanOrEqualTo(120));
        expect(
          all['integration-shard/it-shard-attempt-$k']!['timeout-minutes'],
          35,
        );
      }
      // Phase 680 D7: the inner patrol bounds fit inside the step cap.
      const stopSecs = 60; // stop-emulator
      const seedSecs = 90; // gallery seed
      const tailSecs = 5 * 60;
      const setupSecs = 8 * 60;
      final caps = <int>[];
      for (final id in ['patrol-attempt-1', 'patrol-attempt-2']) {
        final st = all['patrol/$id']!;
        final cap = st['timeout-minutes'] as int;
        caps.add(cap);
        expect(cap, 36, reason: id);
        final w = st['with'] as YamlMap;
        final boot = w['emulator-boot-timeout'] as int?;
        expect(boot, 300, reason: id);
        final sc = w['script'] as String;
        int bound(String cmd) => int.parse(
          RegExp(
            '--kill-after=60 (\\d+) patrol $cmd ',
          ).firstMatch(sc)!.group(1)!,
        );
        final build = bound('build');
        final run = bound('test');
        expect(build, 300, reason: id);
        expect(run, 1200, reason: id);
        expect(sc, contains('PATROL BUILD TIMED OUT after ${build}s'));
        expect(
          boot! + (build + 60) + seedSecs + (run + 60) + stopSecs,
          lessThan(cap * 60),
          reason: id,
        );
      }
      final warm = step(
        'patrol',
        'Build patrol APKs online (warms Gradle cache)',
      );
      final warmRun = warm['run'] as String;
      final tries = RegExp(
        r'for try in ([\d ]+); do',
      ).firstMatch(warmRun)!.group(1)!.trim().split(' ').length;
      final warmBound = int.parse(
        RegExp(
          r'--kill-after=60 (\d+) patrol build ',
        ).firstMatch(warmRun)!.group(1)!,
      );
      final warmCap = warm['timeout-minutes'] as int;
      expect(tries, 2);
      expect(warmBound, 540);
      expect(tries * (warmBound + 60) + tries * 60, lessThan(warmCap * 60));
      expect(warmRun, contains('tee -a'));
      // D8: two failed tries fail the step before the summary and zz-offline.
      final gate = warmRun.indexOf(r'[ "$rc" -eq 0 ] || exit "$rc"');
      expect(gate, greaterThan(warmRun.indexOf('done')));
      expect(gate, lessThan(warmRun.indexOf('GITHUB_STEP_SUMMARY')));
      expect(gate, lessThan(warmRun.indexOf('zz-offline.init.gradle')));
      expect(
        setupSecs + (warmCap + caps[0] + caps[1]) * 60 + tailSecs,
        lessThanOrEqualTo(
          ((jobs['patrol'] as YamlMap)['timeout-minutes'] as int) * 60,
        ),
      );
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
}
