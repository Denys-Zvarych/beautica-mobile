// Phase 692: who blocks, where the judging scripts come from, security rules,
// and the wiring that would break unseen. Keep it at 340 lines or less.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

final _root = p.normalize(p.join(Directory.current.path, '..', '..', '..'));
final _text = File(
  Platform.environment['CI_WORKFLOW'] ??
      p.join(_root, '.github', 'workflows', 'pr-validate.yml'),
).readAsStringSync();
final _wf = loadYaml(_text) as YamlMap;
final _jobs = (_wf['jobs'] as YamlMap).cast<String, YamlMap>();

const _reporters = {'ci-gate', 'dev-red-report', 'ci-health'};
const _judges = ['plan', 'prove', 'ci-gate'];
const _red = 'actions:write contents:read issues:write pull-requests:write';
const _health = 'actions:read checks:read contents:read issues:write';
const _scripts = ['ci_profile', 'ci_shards', 'prove_tests_ran', 'pr_gate'];

List<YamlMap> _steps(String job) =>
    (_jobs[job]!['steps'] as YamlList).cast<YamlMap>().toList();
YamlMap _step(String job, String id) =>
    _steps(job).singleWhere((s) => s['id'] == id);
List<String> _needs(String job) {
  final n = _jobs[job]!['needs'];
  return n == null ? [] : (n is String ? [n] : (n as YamlList).cast<String>());
}

String _runs(String job) =>
    _steps(job).map((s) => '${s['run'] ?? ''}').join('\n');
Iterable<(String, YamlMap)> get _allSteps => [
  for (final j in _jobs.keys)
    for (final s in _steps(j)) (j, s),
];
bool _uses(YamlMap s, String action) => '${s['uses']}'.startsWith(action);
YamlMap _with(YamlMap s) => s['with'] as YamlMap;

(ProcessResult, String) _exec(Directory w, String id, Map<String, String> env) {
  final out = File(p.join(w.path, 'out'))..writeAsStringSync('');
  final r = Process.runSync(
    'bash',
    ['-c', '${_step('plan', id)['run']}'],
    workingDirectory: w.path,
    environment: {
      ...env,
      'GITHUB_WORKSPACE': w.path,
      'GITHUB_OUTPUT': out.path,
    },
  );
  return (r, out.readAsStringSync().trim());
}

void main() {
  group('who blocks', () {
    test('ci-gate needs every judging job, pr_gate.sh ones included', () {
      final judged = _jobs.keys.toSet().difference(_reporters);
      expect(_needs('ci-gate').toSet(), judged);
      expect(_jobs['ci-gate']!['if'], 'always()');
      final gate = File(p.join(_root, 'tool', 'ci', 'pr_gate.sh'));
      final required = {
        for (final m in RegExp(
          r'required="([^"]*)"',
        ).allMatches(gate.readAsStringSync()))
          ...m.group(1)!.split(' ').where((w) => !w.startsWith(r'$')),
      };
      expect(required, contains('integration-host'));
      expect(judged.containsAll(required), isTrue);
      final block = '${_steps('ci-gate').last['if']}';
      expect(block, contains("head.ref == 'dev'"));
      expect(block, isNot(contains('label')));
    });

    test(
      'prove gets every stream, per run attempt; a lost one is an error',
      () {
        final uploaders = <String>{};
        for (final (job, s) in _allSteps) {
          if (!_uses(s, 'actions/upload-artifact')) continue;
          final w = _with(s);
          if (!'${w['name']}'.startsWith('ev-')) continue;
          uploaders.add(job);
          expect('${w['name']}', endsWith(r'-a${{ github.run_attempt }}'));
          expect(w['if-no-files-found'], 'error', reason: job);
          expect('${s['if']}', contains('!cancelled()'), reason: job);
          expect(s['continue-on-error'], isNull, reason: job);
          expect(_jobs[job]!['continue-on-error'], isNull, reason: job);
        }
        expect(uploaders, isNotEmpty);
        expect(_needs('prove').toSet().containsAll(uploaders), isTrue);
        expect(_jobs['prove']!['if'], contains('!cancelled()'));
      },
    );
  });

  // dart format off
  group('wiring', () {
    YamlMap named(String j, String name) => _steps(j).singleWhere((s) => s['name'] == name);
    Object? env(YamlMap s, String key) => (s['env'] as YamlMap)[key];

    test('analyze, format, drift and the APK check can never be skipped', () {
      final always = [for (final j in ['analyze', 'apk']) for (final s in _steps(j)) if (s['if'] == null && s['continue-on-error'] == null) s['run']];
      expect(always, containsAll([
        'flutter analyze --fatal-infos --fatal-warnings',
        'dart format --output=none --set-exit-if-changed lib/ test/',
        './scripts/regenerate_api.sh --check',
        r'compgen -G "build/app/outputs/flutter-apk/app-*-$VARIANT.apk"',
      ]));
      final release = [for (final s in _steps('apk')) if ('${s['run']}'.contains('build apk --release')) '${s['if']}'];
      expect(release, [for (final op in ['==', '!=']) "github.event_name $op 'pull_request' && matrix.variant == 'release'"]);
    });

    test('shard index and count; prove runs on the downloaded events', () {
      expect('${_jobs['unit']!['strategy']}', contains('needs.plan.outputs.unit_shards'));
      expect('${_jobs['integration-shard']!['strategy']}', contains('needs.plan.outputs.emu_shards'));
      final unit = named('unit', 'Test');
      expect(env(unit, 'SHARD'), r'${{ matrix.shard }}');
      expect(unit['run'], contains(r'shards/unit-shard-$SHARD.txt'));
      final gen = named('integration-shard', 'Generate the shard entry');
      expect(env(gen, 'IT_SHARD'), r'${{ matrix.shard }}');
      expect(env(gen, 'IT_SHARDS'), r'${{ needs.plan.outputs.emu_count }}');
      expect(gen['run'], contains(r'--shard "$IT_SHARD/$IT_SHARDS"'));
      final run = _steps('prove').last;
      expect([env(run, 'EVENTS_DIR'), env(run, 'EVENT_NAME')], [_with(named('prove', 'Download the event streams'))['path'], r'${{ github.event_name }}']);
      expect(run['run'], endsWith(r'bash "$CI_DIR/prove_tests_ran.sh"'));
      // Patrol's pass and skip counts reach the job summary.
      final counts = '${named('patrol', 'Patrol pass and skip counts')['run']}';
      expect(counts, allOf(contains('Successful|Failed|Skipped'), contains(r'>>"$GITHUB_STEP_SUMMARY"')));
    });
  });
  // dart format on

  group('base scripts (D11)', () {
    test('judges: one first-parent checkout and pick, no PR code run', () {
      List<YamlMap> head(String j) => _steps(j).take(5).toList();
      for (final j in _judges) {
        expect('${head(j)}', '${head('plan')}', reason: j);
        final s = head(j);
        expect(
          '${s[0]['run']}',
          contains(r'rm -rf "$GITHUB_WORKSPACE/trusted"'),
        );
        final tree = _with(s[1]);
        expect(
          [tree['path'], tree['fetch-depth'], tree['ref']],
          ['pr', 2, null],
        );
        expect('${s[2]['run']}', contains('rev-parse HEAD^1'));
        final base = _with(s[3]);
        expect(base['ref'], r'${{ steps.tree.outputs.trusted }}');
        expect(base['path'], 'trusted');
        expect('${base['sparse-checkout']}'.split('\n'), contains('scripts'));
      }
      for (final j in _judges) {
        for (final s in _steps(j)) {
          expect('${s['uses']}', isNot(startsWith('./')), reason: j);
        }
        expect(_runs(j), isNot(contains('flutter ')), reason: j);
        expect(_runs(j), isNot(contains('dart ')), reason: j);
        for (final f in _scripts) {
          expect(_runs(j), isNot(contains('bash tool/ci/$f')), reason: j);
        }
      }
    });

    group('executed steps', () {
      late Directory w;
      setUp(() => w = Directory.systemTemp.createTempSync('wf_'));
      tearDown(() => w.deleteSync(recursive: true));

      test('pick: all four -> base; none -> the PR tree; some -> red', () {
        final base = p.join(w.path, 'trusted', 'tool', 'ci');
        for (var n = 0; n <= _scripts.length; n++) {
          Directory(base).createSync(recursive: true);
          for (final f in _scripts.take(n)) {
            File(p.join(base, '$f.sh')).createSync();
          }
          final (r, out) = _exec(w, 'ci', {});
          final green = n == 0 || n == _scripts.length;
          final dir = n == 0 ? 'pr' : 'trusted';
          expect(r.exitCode, green ? 0 : 1, reason: '$n in base');
          expect(out, green ? 'dir=${w.path}/$dir/tool/ci' : '');
          Directory(base).deleteSync(recursive: true);
        }
      });

      test('tree: base = first parent even after dev moved on; else empty', () {
        final pr = Directory(p.join(w.path, 'pr'))..createSync();
        String git(String a) {
          const who = ['user.email=ci@example.invalid', 'user.name=ci'];
          final r = Process.runSync('git', [
            for (final c in [...who, 'commit.gpgsign=false']) ...['-c', c],
            ...a.split(' '),
          ], workingDirectory: pr.path);
          expect(r.exitCode, 0, reason: '$a ${r.stderr}');
          return '${r.stdout}'.trim();
        }

        void commit(String f) {
          File(p.join(pr.path, f)).writeAsStringSync(f);
          git('add $f');
          git('commit -qm $f');
        }

        Map<String, String> resolve(String event, String prHead) {
          final (r, out) = _exec(w, 'tree', {
            'EVENT_NAME': event,
            'PR_HEAD_SHA': prHead,
            'PR_BASE_SHA': 'a' * 40,
          });
          expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
          final lines = out.split('\n').map((l) => l.split('='));
          return {for (final l in lines) l.first: l.last};
        }

        git('init -q -b dev');
        commit('one');
        git('checkout -qb feature');
        commit('mine');
        final head = git('rev-parse HEAD');
        git('checkout -q dev');
        commit('theirs');
        final dev = git('rev-parse HEAD');
        git('merge -q --no-ff -m merge feature');
        final got = resolve('pull_request', head);
        expect([got['base'], got['trusted']], [dev, dev]);
        expect(git('diff --name-only ${got['base']} ${got['head']}'), 'mine');
        final other = resolve('pull_request', 'b' * 40);
        expect([other['base'], other['trusted']], ['', 'a' * 40]);
        final push = resolve('push', '');
        expect([push['base'], push['trusted']], [push['head'], push['head']]);
      });
    });
  });

  group('security', () {
    test('pinned actions, no kept token, no PR cache save, no expression '
        'in a script', () {
      for (final (job, s) in _allSteps) {
        final u = '${s['uses'] ?? './'}';
        if (!u.startsWith('./')) {
          expect(u, matches(r'@[0-9a-f]{40}$'), reason: job);
        }
        if (u.startsWith('actions/checkout')) {
          expect(_with(s)['persist-credentials'], false, reason: job);
        }
        expect(u, isNot(startsWith('actions/cache@')), reason: job);
        if (u.startsWith('actions/cache/save')) {
          expect('${s['if']}', contains("github.event_name != 'pull_request'"));
        }
        final script = (s['with'] as YamlMap?)?['script'];
        expect('${s['run']} $script', isNot(contains(r'${{')), reason: job);
      }
    });

    test('only the two dev-push reporters write, exactly these scopes', () {
      expect(_wf['permissions'], {'contents': 'read'});
      const scopes = {'dev-red-report': _red, 'ci-health': _health};
      for (final e in _jobs.entries) {
        final got = e.value['permissions'] as YamlMap?;
        if (!scopes.containsKey(e.key)) {
          expect('$got', isNot(contains('write')), reason: e.key);
          continue;
        }
        expect(got!.keys.map((k) => '$k:${got[k]}').join(' '), scopes[e.key]);
        expect(e.value['runs-on'], 'ubuntu-latest');
        expect(
          e.value['if'],
          r"${{ always() && github.event_name == 'push' && "
          r"github.ref == 'refs/heads/dev' }}",
        );
        final co = _with(_steps(e.key).first);
        expect(co['ref'], isNull);
        expect('${co['sparse-checkout']}', startsWith('scripts/ci'));
        expect(_runs(e.key).trim(), matches(r'^bash scripts/ci/\w+\.sh$'));
      }
    });

    test('a fork PR never reaches a vars-routed runner', () {
      const gate =
          "(github.event_name != 'pull_request' || github.event.pull_request"
          '.head.repo.full_name == github.repository) && vars.';
      for (final e in _jobs.entries) {
        final on = '${e.value['runs-on']}';
        if (on.contains('vars.')) expect(on, contains(gate), reason: e.key);
      }
    });

    test('secrets and environments follow event_name, not the profile', () {
      for (final e in _jobs.entries) {
        final env = e.value['environment'];
        if (env != null) {
          expect('$env', contains('github.event_name'));
          expect('$env', isNot(contains('needs.')));
        }
      }
      for (final (job, s) in _allSteps) {
        if (!'$s'.contains('secrets.')) continue;
        expect('${s['if']}', contains('github.event_name'), reason: job);
        expect('${s['if']}', isNot(contains('needs.')), reason: job);
      }
    });

    test('no PR-controlled rerun: every emulator attempt knows the event', () {
      final attempts = _steps(
        'integration-shard',
      ).where((s) => _uses(s, 'reactivecircus/')).toList();
      for (final s in attempts) {
        expect(
          (s['env'] as YamlMap)['IT_RETRY_FAILED'],
          r"${{ github.event_name == 'pull_request' && '0' || '1' }}",
        );
      }
      expect('${attempts[1]['if']}', contains("deterministic != 'true'"));
    });
  });

  test('D5 keepers', () {
    final run = _runs('static');
    for (final k in [
      './scripts/verify_guards.sh\n',
      './scripts/verify_guards.sh --self-test',
      'for t in scripts/test/*.sh scripts/perf/tests/*.test.sh',
      // each script test once: *_test.sh belong to --self-test
      'scripts/test/*_test.sh) continue ;;',
      'shellcheck -S error',
      'patrol_retry_gate.sh --self-test',
      'sync_error_codes.sh --check --source',
      'scripts/ios/check_usage_strings.sh',
    ]) {
      expect('$run\n', contains(k));
    }
    final tools = _steps(
      'analyze',
    ).singleWhere((s) => s['working-directory'] == 'tool/ci/affected_tests');
    expect(tools['run'], contains('dart test'));
  });
}
