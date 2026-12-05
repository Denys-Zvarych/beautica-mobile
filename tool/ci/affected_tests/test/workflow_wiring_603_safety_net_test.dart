// Split from the former workflow_wiring_test.dart; shared helpers: support_wiring.dart.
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
  late YamlMap wf;
  late YamlMap jobs;
  setUpAll(() {
    if (!env.haveWf) return;
    wf = env.wf;
    jobs = env.jobs;
  });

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
            // parity-report (audit 16): issues: write ONLY; no actions / PR write.
            final w =
                ((e.value as YamlMap)['permissions'] as YamlMap?) ?? YamlMap();
            expect(
              w['issues'],
              k == 'parity-report' ? 'write' : anyOf(isNull, 'read'),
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
