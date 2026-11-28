import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../bin/gen_integration_entry.dart' as gen;
import '../bin/refresh_it_timings.dart' as refresh;

/// Phase 576 D4: downloaded shard event streams -> it_timings.json.
void main() {
  final pkg = Directory.current.path;

  /// One package:test JSON stream (one event per line) of a shard entry:
  /// root group 1, one top-level group per flow, each test [start, end] in
  /// seconds; `result` defaults to success. A `null` end = never finished.
  String stream(
    Map<String, List<({num start, num? end, String result, bool hidden})>>
    flows, {
    Map<String, int> testCount = const {},
  }) {
    final lines = <Object>[
      {'type': 'start', 'protocolVersion': '0.1.1', 'time': 0},
      {
        'type': 'suite',
        'suite': {'id': 0, 'path': 'integration_test/ci_shard_tests.dart'},
        'time': 0,
      },
      {
        'type': 'group',
        'group': {'id': 1, 'suiteID': 0, 'parentID': null, 'name': null},
        'time': 0,
      },
    ];
    var gid = 10, tid = 100;
    for (final MapEntry(key: name, value: tests) in flows.entries) {
      final g = gid++;
      lines.add({
        'type': 'group',
        'group': {
          'id': g,
          'suiteID': 0,
          'parentID': 1,
          'name': name,
          'testCount': testCount[name] ?? tests.where((t) => !t.hidden).length,
        },
        'time': 0,
      });
      for (final t in tests) {
        final id = tid++;
        lines.add({
          'type': 'testStart',
          'test': {
            'id': id,
            'name': '$name t$id',
            'suiteID': 0,
            'groupIDs': [1, g],
            'url': 'file:///home/runner/work/x/$name.dart',
            'root_url': 'file:///home/runner/work/x/$name.dart',
          },
          'time': (t.start * 1000).round(),
        });
        lines.add({'type': 'print', 'testID': id, 'message': 'not json {'});
        if (t.end != null) {
          lines.add({
            'type': 'testDone',
            'testID': id,
            'result': t.result,
            'skipped': false,
            'hidden': t.hidden,
            'time': (t.end! * 1000).round(),
          });
        }
      }
    }
    lines.add({'type': 'done', 'success': true, 'time': 999999});
    return '${[for (final l in lines) jsonEncode(l)].join('\n')}\nnot json\n';
  }

  /// Phase 576 D5: [src] through the EXACT jq filter of run_it_attempt.sh's
  /// keep_events (read from the script, so the two cannot drift).
  String d5Filtered(String src) {
    final script = File(
      p.join(pkg, '..', 'run_it_attempt.sh'),
    ).readAsStringSync();
    final body = RegExp(r'keep_events\(\) \{[\s\S]*?\n\}').firstMatch(script);
    expect(body, isNotNull, reason: 'keep_events() in run_it_attempt.sh');
    final filter = RegExp(r"jq -R -c '([^']+)'").firstMatch(body!.group(0)!);
    expect(filter, isNotNull, reason: 'jq filter in keep_events');
    final w = Directory.systemTemp.createTempSync('d5_filter_');
    addTearDown(() => w.deleteSync(recursive: true));
    final f = File(p.join(w.path, 'events.json'))..writeAsStringSync(src);
    final r = Process.runSync('bash', [
      '-c',
      'jq -R -c "\$1" <"\$2"',
      'jq',
      filter!.group(1)!,
      f.path,
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return r.stdout as String;
  }

  ({num start, num? end, String result, bool hidden}) t(
    num start,
    num? end, {
    String result = 'success',
    bool hidden = false,
  }) => (start: start, end: end, result: result, hidden: hidden);

  group('flowSecondsOfStream', () {
    test('a flow = last testDone - first testStart of its tests, hidden '
        'setUpAll included', () {
      final s = refresh.flowSecondsOfStream(
        stream({
          'a_flow': [t(10, 12, hidden: true), t(12, 30), t(31, 70)],
          'b_flow': [t(70, 75.5)],
        }),
      );
      expect(s, {
        'integration_test/a_flow_test.dart': 60.0,
        'integration_test/b_flow_test.dart': 5.5,
      });
    });

    test('incomplete flows are not measured: a failure, a test that never '
        'finished, a truncated group (testCount above the tests seen)', () {
      final s = refresh.flowSecondsOfStream(
        stream(
          {
            'failed_flow': [t(0, 5), t(5, 9, result: 'failure')],
            'cut_flow': [t(9, 20), t(20, null)],
            'short_flow': [t(20, 30)],
            'ok_flow': [t(30, 31)],
          },
          testCount: {'short_flow': 3},
        ),
      );
      expect(s.keys, ['integration_test/ok_flow_test.dart']);
    });
  });

  group('phase 576 D5 filtered stream', () {
    test('the keep_events copy (group/testStart/testDone only) measures '
        'exactly what the full stream measures', () {
      final full = stream(
        {
          'a_flow': [t(10, 12, hidden: true), t(12, 30), t(31, 70)],
          'b_flow': [t(70, 75.5)],
          'failed_flow': [t(80, 85), t(85, 89, result: 'failure')],
          'cut_flow': [t(89, 100), t(100, null)],
          'short_flow': [t(100, 110)],
        },
        testCount: {'short_flow': 3},
      );
      final kept = d5Filtered(full);
      final types = {
        for (final l in const LineSplitter().convert(kept))
          (jsonDecode(l) as Map<String, Object?>)['type'],
      };
      expect(types, {'group', 'testStart', 'testDone'});
      expect(kept, isNot(contains('not json')));
      expect(full, contains('root_url'));
      for (final leak in ['url', 'file://', '/home/runner']) {
        expect(kept, isNot(contains(leak)), reason: leak);
      }
      final want = refresh.flowSecondsOfStream(full);
      expect(want, hasLength(2));
      expect(refresh.flowSecondsOfStream(kept), want);
      expect(
        refresh.buildTimings({
          '1': [kept],
        }),
        refresh.buildTimings({
          '1': [full],
        }),
      );
    });
  });

  group('CLI', () {
    late Directory w;
    setUp(() => w = Directory.systemTemp.createTempSync('refresh_it_'));
    tearDown(() => w.deleteSync(recursive: true));

    void events(String run, String rel, String src) =>
        File(p.join(w.path, run, rel))
          ..createSync(recursive: true)
          ..writeAsStringSync(src);

    ProcessResult go(List<String> args) => Process.runSync(
      Platform.resolvedExecutable,
      [p.join(pkg, 'bin', 'refresh_it_timings.dart'), ...args],
    );

    test('fixture events of 3 runs -> the D1 file: median per run then over '
        'runs, rounded, >= 1 s, sorted keys, run ids in order', () {
      // run 1: z_flow measured twice (two attempts) -> median 100.
      events(
        '46145907843',
        'it-shard-1/attempt-1/events.json',
        stream({
          'z_flow': [t(0, 90)],
          'm_flow': [t(0, 10)],
        }),
      );
      events(
        '46145907843',
        'it-shard-1/attempt-2/events.json',
        stream({
          'z_flow': [t(0, 110)],
        }),
      );
      events(
        '46141777320',
        'it-shard-3/events.json',
        stream({
          'z_flow': [t(0, 200)],
          'm_flow': [t(0, 20.4)],
          'tiny_flow': [t(0, 0.2)],
        }),
      );
      events(
        '46060847813',
        'it-shard-2/events.json',
        stream({
          'z_flow': [t(0, 140)],
          'm_flow': [t(0, 11), t(11, 19, result: 'error')], // not measured
        }),
      );
      events('46060847813', 'it-shard-2/notes.txt', 'ignored');
      final out = p.join(w.path, 'it_timings.json');
      final r = go([
        '--out',
        out,
        p.join(w.path, '46145907843'),
        p.join(w.path, '46141777320'),
        p.join(w.path, '46060847813'),
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      final text = File(out).readAsStringSync();
      expect(
        text,
        '{\n'
        '  "version": 1,\n'
        '  "source_runs": [\n'
        '    46145907843,\n'
        '    46141777320,\n'
        '    46060847813\n'
        '  ],\n'
        '  "flows": {\n'
        '    "integration_test/m_flow_test.dart": 15,\n'
        '    "integration_test/tiny_flow_test.dart": 1,\n'
        '    "integration_test/z_flow_test.dart": 140\n'
        '  }\n'
        '}\n',
      );
      // m: runs 10, 20.4 -> 15.2 -> 15; z: 100, 200, 140 -> 140.
      expect(gen.parseTimings(text), hasLength(3));
    });

    test('phase 576 D7 layout: gh run download of it-diag-shard-* -> '
        '<run>/it-diag-shard-N/attempt-K/events.json (D5-filtered) next to '
        'the other diagnostics; attempts of one run -> their median', () {
      const run = '46200000001';
      events(
        run,
        'it-diag-shard-1/attempt-1/events.json',
        d5Filtered(
          stream({
            'a_flow': [t(0, 50)],
            'b_flow': [t(50, 60), t(60, null)], // timed out mid-flow
          }),
        ),
      );
      events(
        run,
        'it-diag-shard-1/attempt-2/events.json',
        d5Filtered(
          stream({
            'a_flow': [t(0, 70)],
            'b_flow': [t(70, 79)],
          }),
        ),
      );
      events(
        run,
        'it-diag-shard-1/attempt-3/events.json',
        d5Filtered(
          stream({
            'a_flow': [t(0, 66)],
          }),
        ),
      );
      events(
        run,
        'it-diag-shard-2/attempt-1/events.json',
        d5Filtered(
          stream({
            'c_flow': [t(0, 30)],
          }),
        ),
      );
      for (final noise in [
        'it-diag-shard-1/attempt-1/host.txt',
        'it-diag-shard-1/attempt-1/host-mem.txt',
        'it-diag-shard-1/attempt-1/logcat.txt',
        'it-diag-shard-1/attempt-1/logcat-tail.txt',
      ]) {
        events(run, noise, 'not events {');
      }
      final out = p.join(w.path, 'it_timings.json');
      final r = go(['--out', out, p.join(w.path, run)]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect('${r.stderr}', contains('run $run: 4 stream(s)'));
      // a: 50, 70, 66 -> 66; b: only attempt 2 complete -> 9; c: 30.
      expect(jsonDecode(File(out).readAsStringSync()), {
        'version': 1,
        'source_runs': [46200000001],
        'flows': {
          'integration_test/a_flow_test.dart': 66,
          'integration_test/b_flow_test.dart': 9,
          'integration_test/c_flow_test.dart': 30,
        },
      });
    });

    test('a 0-byte events.json (keep_events: jq succeeded, no line kept) is a '
        'stream that measures nothing; next to a real stream it changes '
        'nothing', () {
      // The real producer of a 0-byte file: a stream with no kept event type.
      final empty = d5Filtered(
        '${jsonEncode({'type': 'print', 'message': 'boot'})}\n',
      );
      expect(empty, isEmpty);
      const run = '46200000002';
      events(
        run,
        'it-diag-shard-1/attempt-1/events.json',
        d5Filtered(
          stream({
            'a_flow': [t(0, 42)],
          }),
        ),
      );
      events(run, 'it-diag-shard-1/attempt-2/events.json', empty);
      events(run, 'it-diag-shard-2/attempt-1/events.json', empty);
      final out = p.join(w.path, 'it_timings.json');
      final r = go(['--out', out, p.join(w.path, run)]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect('${r.stderr}', contains('run $run: 3 stream(s)'));
      expect(jsonDecode(File(out).readAsStringSync()), {
        'version': 1,
        'source_runs': [46200000002],
        'flows': {'integration_test/a_flow_test.dart': 42},
      });
    });

    test('source_runs lists only runs that measured >= 1 flow: a run of '
        '0-byte / failed streams next to a good run is left out', () {
      events(
        '46200000003',
        'it-diag-shard-1/attempt-1/events.json',
        stream({
          'a_flow': [t(0, 20)],
        }),
      );
      events('46200000004', 'it-diag-shard-1/attempt-1/events.json', '');
      events(
        '46200000004',
        'it-diag-shard-2/attempt-1/events.json',
        stream({
          'a_flow': [t(0, 5, result: 'failure')],
        }),
      );
      final out = p.join(w.path, 'it_timings.json');
      final r = go([
        '--out',
        out,
        p.join(w.path, '46200000003'),
        p.join(w.path, '46200000004'),
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(jsonDecode(File(out).readAsStringSync()), {
        'version': 1,
        'source_runs': [46200000003],
        'flows': {'integration_test/a_flow_test.dart': 20},
      });
    });

    test('a run whose every events.json is 0 bytes -> exit 1, no file', () {
      events('7', 'it-diag-shard-1/attempt-1/events.json', '');
      events('7', 'it-diag-shard-2/attempt-1/events.json', '');
      final out = p.join(w.path, 'it_timings.json');
      final r = go(['--out', out, p.join(w.path, '7')]);
      expect(r.exitCode, 1, reason: '${r.stderr}');
      expect('${r.stderr}', contains('no complete flow measured'));
      expect(File(out).existsSync(), isFalse);
    });

    test('nothing measured -> exit 1, no file written', () {
      events(
        '1',
        'events.json',
        stream({
          'a_flow': [t(0, 1, result: 'failure')],
        }),
      );
      final out = p.join(w.path, 'it_timings.json');
      final r = go(['--out', out, p.join(w.path, '1')]);
      expect(r.exitCode, 1);
      expect(File(out).existsSync(), isFalse);
    });

    test('bad usage -> exit 64', () {
      Directory(p.join(w.path, 'r')).createSync();
      for (final args in [
        <String>[],
        ['--out'],
        ['--bogus', p.join(w.path, 'r')],
        [p.join(w.path, 'missing')],
        [p.join(w.path, 'r'), p.join(w.path, 'r')],
      ]) {
        expect(go(args).exitCode, 64, reason: '$args');
      }
    });
  });
}
