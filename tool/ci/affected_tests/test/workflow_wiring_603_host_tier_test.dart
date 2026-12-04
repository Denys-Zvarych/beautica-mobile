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
  late YamlMap jobs;
  setUpAll(() {
    if (!env.haveWf) return;
    jobs = env.jobs;
  });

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
}
