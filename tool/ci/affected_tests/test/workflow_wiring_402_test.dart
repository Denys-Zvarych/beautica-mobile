// Split from the former workflow_wiring_test.dart; shared helpers: support_wiring.dart.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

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
      // 603 WP10: integration-host IS judged (gate.sh demands success by default, ignores it only under
      // CI_HOST_TIER=shadow); parity-check stays a self-blocking, non-gate job.
      expect(
        needsOf('ci-gate').toSet(),
        jobs.keys.map((k) => k.toString()).toSet()
          ..remove('ci-gate')
          // Audit 3: `coverage` (continue-on-error, tail time) is NOT a ci-gate need.
          ..removeAll({
            'parity-check',
            'parity-report',
            'dev-red-report',
            'coverage',
          }),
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
      // Phase 680 D1: no SDK / pub cache save on macOS.
      expect(w['cache'], r"${{ runner.os != 'macOS' }}");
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
      expect((strat['matrix'] as YamlMap)['variant'], apkVariantExpr);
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
      expect((strat['matrix'] as YamlMap)['leg'], tc9LegExpr);
      expect(tc9LegExpr, contains("""'["fast","e2e"]'"""));
      expect(tc9LegExpr, isNot(contains('e2e-a')));
      expect(tc9LegExpr, isNot(contains('e2e-b')));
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
}
