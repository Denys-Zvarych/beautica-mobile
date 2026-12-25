// Phase 683: the nightly skips a commit that is already tested (D1), and the
// profile drive job also runs on a push to dev (D2). The real `gate` step of
// nightly.yml runs here; a stub `gh` feeds its fixtures through the real `jq`
// with the step's own `--jq` filter.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

final _root = p.normalize(p.join(Directory.current.path, '..', '..', '..'));

YamlMap _job(String workflow, String job) {
  final file = File(p.join(_root, '.github', 'workflows', workflow));
  return (loadYaml(file.readAsStringSync()) as YamlMap)['jobs'][job] as YamlMap;
}

final _gate = (_job('nightly.yml', 'dispatch')['steps'] as YamlList)
    .cast<YamlMap>()
    .singleWhere((s) => s['id'] == 'gate');

const _head = '0123456789012345678901234567890123456789';
const _stub = r'''
#!/usr/bin/env bash
printf '%s\n' "$2" >>"$STUB/calls"
[ "$1" = api ] || exit 2
url="$2" filter=""
while [ $# -gt 0 ]; do [ "$1" = --jq ] && filter="$2"; shift; done
case "$url" in */commits/*) kind=commits ;; *) kind=runs ;; esac
[ "${GH_FAIL:-}" != "$kind" ] || exit 1
jq -r "$filter" "$STUB/$kind.json"
''';

Map<String, Object?> _run({
  String event = 'push',
  String title = 'Merge pull request #1',
  String status = 'completed',
  String? conclusion = 'success',
  Duration age = const Duration(hours: 1),
}) {
  final at = DateTime.now().toUtc().subtract(age).toIso8601String();
  return {
    'event': event,
    'display_title': title,
    'status': status,
    'conclusion': conclusion,
    // jq's fromdateiso8601 takes no fraction of a second (nor does GitHub).
    'created_at': '${at.substring(0, 19)}Z',
  };
}

void main() {
  late Directory w;
  setUp(() {
    w = Directory.systemTemp.createTempSync('gate_');
    File(p.join(w.path, 'gh')).writeAsStringSync(_stub);
    Process.runSync('chmod', ['+x', p.join(w.path, 'gh')]);
    File(p.join(w.path, 'commits.json')).writeAsStringSync('{"sha":"$_head"}');
  });
  tearDown(() => w.deleteSync(recursive: true));

  String read(String name) {
    final f = File(p.join(w.path, name));
    return f.existsSync() ? f.readAsStringSync().trim() : '';
  }

  ProcessResult gate(
    List<Map<String, Object?>> runs, {
    String event = 'schedule',
    String ref = 'dev',
    String? body,
    String fail = '',
  }) {
    File(
      p.join(w.path, 'runs.json'),
    ).writeAsStringSync(body ?? jsonEncode({'workflow_runs': runs}));
    for (final name in ['out', 'summary', 'calls']) {
      File(p.join(w.path, name)).writeAsStringSync('');
    }
    return Process.runSync(
      'bash',
      ['-c', '${_gate['run']}'],
      workingDirectory: w.path,
      environment: {
        'PATH': '${w.path}:${Platform.environment['PATH']}',
        'STUB': w.path,
        'GH_FAIL': fail,
        'GH_REPO': 'o/r',
        'REF': ref,
        'EVENT_NAME': event,
        'GITHUB_OUTPUT': p.join(w.path, 'out'),
        'GITHUB_STEP_SUMMARY': p.join(w.path, 'summary'),
      },
    );
  }

  void expectSkip(List<Map<String, Object?>> runs, bool skip) {
    final r = gate(runs);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(read('out'), 'skip=$skip');
    expect(read('summary').contains('already tested'), skip);
  }

  const day = Duration(days: 1);
  const hour = Duration(hours: 1);
  const nightly = 'dispatch:nightly:1-1';
  const manual = 'dispatch:manual:1-1';

  final cases = <String, (List<Map<String, Object?>>, bool)>{
    'push green 1 h old': ([_run()], true),
    'push green 6 d 23 h old': ([_run(age: day * 6 + hour * 23)], true),
    'push green 7 d 1 h old': ([_run(age: day * 7 + hour)], false),
    'nightly green': ([_run(event: 'workflow_dispatch', title: nightly)], true),
    'push queued': ([_run(status: 'queued', conclusion: null)], true),
    'push running': ([_run(status: 'in_progress', conclusion: null)], true),
    'push red': ([_run(conclusion: 'failure')], false),
    'push cancelled': ([_run(conclusion: 'cancelled')], false),
    'no run': ([], false),
    'only a green pull request run': ([_run(event: 'pull_request')], false),
    'only a green pull request run with a nightly title': (
      [_run(event: 'pull_request', title: nightly)],
      false,
    ),
    'only a running pull request run with a nightly title': (
      [
        _run(
          event: 'pull_request',
          title: nightly,
          status: 'in_progress',
          conclusion: null,
        ),
      ],
      false,
    ),
    'only a green manual dispatch': (
      [_run(event: 'workflow_dispatch', title: manual)],
      false,
    ),
    'red nightly, older green push': (
      [
        _run(event: 'workflow_dispatch', title: nightly, conclusion: 'failure'),
        _run(age: day),
      ],
      true,
    ),
  };
  for (final MapEntry(:key, value: (runs, skip)) in cases.entries) {
    test('$key -> skip=$skip', () => expectSkip(runs, skip));
  }

  test('asks for the runs of the ref and its HEAD', () {
    expect(gate([], ref: 'main').exitCode, 0);
    expect(read('calls').split('\n'), [
      'repos/o/r/commits/main',
      'repos/o/r/actions/workflows/pr-validate.yml/runs'
          '?branch=main&head_sha=$_head&per_page=100',
    ]);
  });

  test('a HEAD answer without a sha fails before the run list', () {
    File(p.join(w.path, 'commits.json')).writeAsStringSync('{}');
    final r = gate([_run()]);
    expect(r.exitCode, isNot(0));
    expect(read('out'), isEmpty);
    expect(read('calls').split('\n'), ['repos/o/r/commits/dev']);
  });

  test('a manual start never skips and calls no API', () {
    final r = gate([_run()], event: 'workflow_dispatch');
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(read('out'), 'skip=false');
    expect(read('calls'), isEmpty);
  });

  test('a gh error or a bad answer fails the step', () {
    final failures = {
      'gh fails on the HEAD lookup': () => gate([_run()], fail: 'commits'),
      'gh fails on the run list': () => gate([_run()], fail: 'runs'),
      'not JSON': () => gate([], body: '<html>'),
      'not a run list': () => gate([], body: '{"message":"Not Found"}'),
    };
    for (final MapEntry(:key, :value) in failures.entries) {
      expect(value().exitCode, isNot(0), reason: key);
      expect(read('out'), isEmpty, reason: key);
    }
  });

  test('the step reads the real event name', () {
    expect(
      (_gate['env'] as YamlMap)['EVENT_NAME'],
      r'${{ github.event_name }}',
    );
  });

  test('profile drive job: push to dev, dispatch or run-patrol', () {
    final when = '${_job('pr-validate.yml', 'integration-profile')['if']}';
    expect(
      when.replaceAll(RegExp(r'\s+'), ' '),
      endsWith(
        "&& (github.event_name == 'workflow_dispatch' || "
        "(github.event_name == 'push' && github.ref == 'refs/heads/dev') || "
        "(github.event_name == 'pull_request' && "
        "contains(github.event.pull_request.labels.*.name, 'run-patrol')))",
      ),
    );
  });
}
