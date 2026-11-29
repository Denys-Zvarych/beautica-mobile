// Phase 576 D4: downloaded integration-shard event streams -> it_timings.json.
//
//   dart tool/ci/affected_tests/bin/refresh_it_timings.dart
//        [--out <file>] <events dir>...
//
// One <events dir> per CI run, named after the run id (its basename becomes a
// `source_runs` entry). Every `*.json` file under it is read as the
// package:test JSON protocol (`--file-reporter json:<file>`, one event per
// line), as run_it_attempt.sh writes it for a shard attempt.
//
// A flow is the top-level group of the shard entry (`group('<flow>', ...)`,
// gen_integration_entry.dart renderEntry) -> integration_test/<flow>_test.dart.
// Its seconds in one stream = last testDone - first testStart of its tests
// (hidden setUpAll/tearDownAll included). A flow is measured in a stream only
// when it is complete: every started test finished with result `success` and
// the visible tests done equal the group's testCount (a truncated or failed
// attempt never under-reports a flow). Per run: the median over that run's
// streams; the file: the median over the runs, rounded, at least 1 s.
//
// Writes [gen.timingsFile] (or --out) in the D1 format with sorted keys.
// Exit 0 written, 1 nothing measured (nothing written), 64 bad usage.
// Manual tool: a dev runs it after a timing drift and commits the file
// (docs/ci/emulator-integration.md#integration-shards).
import 'dart:convert';
import 'dart:io';

import 'gen_integration_entry.dart' as gen;

/// Seconds per flow (`integration_test/<flow>_test.dart`) measured in ONE
/// event stream [source] (newline-delimited JSON events). Lines that are not
/// JSON objects are skipped.
Map<String, double> flowSecondsOfStream(String source) {
  final groups = <int, ({String name, int? parent, int testCount})>{};
  final starts = <int, ({int time, List<int> groupIds})>{};
  final done = <int, ({int time, String result, bool hidden})>{};
  for (final line in const LineSplitter().convert(source)) {
    final Object? e;
    try {
      e = jsonDecode(line);
    } on FormatException {
      continue;
    }
    if (e is! Map<String, Object?>) continue;
    final time = e['time'];
    switch (e['type']) {
      case 'group':
        final g = e['group'];
        if (g is Map<String, Object?> && g['id'] is int) {
          groups[g['id']! as int] = (
            name: g['name'] is String ? g['name']! as String : '',
            parent: g['parentID'] is int ? g['parentID']! as int : null,
            testCount: g['testCount'] is int ? g['testCount']! as int : -1,
          );
        }
      case 'testStart':
        final t = e['test'];
        if (t is Map<String, Object?> && t['id'] is int && time is int) {
          final ids = t['groupIDs'];
          starts[t['id']! as int] = (
            time: time,
            groupIds: ids is List ? [...ids.whereType<int>()] : const [],
          );
        }
      case 'testDone':
        if (e['testID'] is int && time is int) {
          done[e['testID']! as int] = (
            time: time,
            result: e['result'] is String ? e['result']! as String : '',
            hidden: e['hidden'] == true,
          );
        }
    }
  }
  // Top-level group of a test: the first of its groups whose parent is a
  // root group (parentID null).
  int? flowGroupOf(List<int> ids) {
    for (final id in ids) {
      final parent = groups[id]?.parent;
      if (parent != null && groups[parent]?.parent == null) return id;
    }
    return null;
  }

  final tests = <int, List<int>>{}; // flow group id -> test ids
  for (final MapEntry(:key, :value) in starts.entries) {
    final g = flowGroupOf(value.groupIds);
    if (g != null) (tests[g] ??= []).add(key);
  }
  final out = <String, double>{};
  for (final MapEntry(key: g, value: ids) in tests.entries) {
    final group = groups[g]!;
    final path = 'integration_test/${group.name}_test.dart';
    if (!RegExp(
      r'^integration_test/[A-Za-z0-9_]+_test\.dart$',
    ).hasMatch(path)) {
      continue;
    }
    final ends = [for (final id in ids) done[id]];
    if (ends.any((d) => d == null || d.result != 'success')) continue;
    final visible = ends.where((d) => !d!.hidden).length;
    if (visible != group.testCount) continue;
    final first = ids.map((id) => starts[id]!.time).reduce(_min);
    final last = ends.map((d) => d!.time).reduce(_max);
    out[path] = (last - first) / 1000;
  }
  return out;
}

int _min(int a, int b) => a < b ? a : b;
int _max(int a, int b) => a > b ? a : b;

double _median(List<double> xs) {
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// The D1 document for [runs] (run id -> that run's event-stream sources).
/// `source_runs` lists only the runs that measured at least one flow.
/// Null when no flow was measured in any run.
Map<String, Object>? buildTimings(Map<String, List<String>> runs) {
  final perRun = <String, List<double>>{}; // flow -> one median per run
  final sources = <String>[]; // runs that measured >= 1 flow, in order
  for (final MapEntry(key: run, value: streams) in runs.entries) {
    final obs = <String, List<double>>{};
    for (final s in streams) {
      for (final MapEntry(:key, :value) in flowSecondsOfStream(s).entries) {
        (obs[key] ??= []).add(value);
      }
    }
    for (final MapEntry(:key, :value) in obs.entries) {
      (perRun[key] ??= []).add(_median(value));
    }
    if (obs.isNotEmpty) sources.add(run);
  }
  if (perRun.isEmpty) return null;
  final flows = perRun.keys.toList()..sort();
  return {
    'version': gen.timingsVersion,
    'source_runs': [for (final r in sources) int.tryParse(r) ?? r],
    'flows': {for (final f in flows) f: _max(1, _median(perRun[f]!).round())},
  };
}

/// The file text: two-space indent, sorted keys, trailing newline.
String renderTimings(Map<String, Object> doc) =>
    '${const JsonEncoder.withIndent('  ').convert(doc)}\n';

int run(List<String> args) {
  var out = gen.timingsFile;
  final dirs = <String>[];
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--out') {
      if (i + 1 >= args.length) return _usage('--out needs a value');
      out = args[++i];
    } else if (args[i].startsWith('-')) {
      return _usage('unknown argument ${args[i]}');
    } else {
      dirs.add(args[i]);
    }
  }
  if (dirs.isEmpty) return _usage('no events dir given');
  final runs = <String, List<String>>{};
  for (final d in dirs) {
    final dir = Directory(d);
    if (!dir.existsSync()) return _usage('$d is not a directory');
    final id = dir.absolute.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    if (runs.containsKey(id)) return _usage('run $id given twice');
    final files =
        dir
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    runs[id] = [for (final f in files) f.readAsStringSync()];
    stderr.writeln('refresh_it_timings: run $id: ${files.length} stream(s)');
  }
  final doc = buildTimings(runs);
  if (doc == null) {
    stderr.writeln(
      'refresh_it_timings: no complete flow measured; not written',
    );
    return 1;
  }
  final text = renderTimings(doc);
  gen.parseTimings(text); // the generator must accept what we write
  File(out).writeAsStringSync(text);
  stderr.writeln(
    'refresh_it_timings: ${(doc['flows']! as Map).length} flows -> $out',
  );
  return 0;
}

int _usage(String why) {
  stderr
    ..writeln('refresh_it_timings: $why')
    ..writeln('usage: refresh_it_timings.dart [--out <file>] <events dir>...');
  return 64;
}

void main(List<String> args) => exitCode = run(args);
