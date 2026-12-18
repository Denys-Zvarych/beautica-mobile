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
  late YamlMap jobs;
  setUpAll(() {
    if (!env.haveWf) return;
    jobs = env.jobs;
  });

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
          'main and a PR stay selective; host_tier defaults to required, '
          'only the exact `shadow` opts out', () {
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
        expect(pr['host_tier'], 'required');
        expect(plan({'CI_HOST_TIER': ''})['host_tier'], 'required');
        expect(plan({'CI_HOST_TIER': 'shadow'})['host_tier'], 'shadow');
        // Unknown values behave as shadow (non-blocking host, emu_scope full pinned in the host-tier test).
        for (final v in ['Required', 'REQUIRED', 'required ', 'true']) {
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

    test(
      'offline init script is gated on the dependencies task name and never '
      'sets offline unconditionally (UTP configs resolve at connected-test time)',
      () {
        final txt = wfFile.readAsStringSync();
        expect(txt, contains('zz-offline.init.gradle'));
        expect(
          txt,
          contains(
            "gradle.startParameter.taskNames.any { it == 'dependencies' || "
            "it.endsWith(':dependencies') }",
          ),
        );
        expect(txt, contains("[zz-offline] offline ON for dependencies task"));
        // the only offline assignment sits inside the gated `if` block.
        expect('startParameter.offline = true'.allMatches(txt).length, 1);
        expect(
          txt,
          matches(
            RegExp(
              r"it\.endsWith\(':dependencies'\) \}\) \{\s*\n\s*"
              r'gradle\.startParameter\.offline = true',
            ),
          ),
        );
        expect(txt, isNot(contains('BEAUTICA_GRADLE_OFFLINE')));
        expect(txt, isNot(contains('warm-android-test-util')));
      },
      skip: skip,
    );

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
}
