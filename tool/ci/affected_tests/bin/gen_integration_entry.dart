// Phase 401: selection.json -> integration_test/ci_selected_tests.dart.
//
//   dart tool/ci/affected_tests/bin/gen_integration_entry.dart
//        --selection <selection.json> [--repo <root>] [--out <file>]
//        [--threshold 0.7] [--force-selected] [--fanout=true|false]
//
// Prints `entry=<parts|selected|none|deferred>` on the first stdout line (the workflow
// parses it) and, for `selected` only, `count=<N flows>` on the second and
// `tests=<testWidgets of those flows>` on the third (the workflow's per-attempt
// bound is derived from it, mobile-perf cycle 2 P1):
//   selected  <out> was written; run it instead of the two part files.
//   parts     run all_tests_part1.dart + all_tests_part2.dart unchanged.
//   none      the selection holds no flow; nothing was written.
//   deferred  phase 566 L3: `--fanout=false` (draft PR / push) and the result
//             would be `parts`; the workflow skips the shard fan-out.
//             `--fanout` absent or `true` = the behaviour before 566.
//
// Audit cycle 1 (401): a selection of more than [maxSelectedFlows] flows or
// [maxSelectedTests] testWidgets (one shard's size: above it the 8 parallel
// shards finish sooner than one serial run), or one naming a flow file that
// does not exist, also lands on `parts` (P4/S6).
// The entry file is written through a same-directory temp file + rename after
// removing whatever (file, directory, dangling symlink) sits at the target
// without following links (S1); any write failure prints `entry=parts` (Q2).
//
// D3: the parts win when the selection covers >= threshold (default 0.7) of
// the flows of EITHER part file. A hub change selects every flow, so it lands
// here too (100 %).
// Fail-safe (phase 400 D7): anything unexpected (unreadable or invalid JSON,
// a non-selective mode, a path that is not a flat integration_test/<x>_test.dart,
// unreadable part files) => `parts`, exit 0. It never falls through to a
// smaller run than the selector asked for.
//
// Shard mode (2026-11-06): `--shard K/N` writes shard K of N of the FULL
// suite to integration_test/ci_shard_tests.dart (or --out). The flows are the
// imports of all_tests.dart (the single source of flows), partitioned by
// [partitionShards]: deterministic, balanced by measured seconds per flow
// (phase 576, [timingsFile], see [shardWeights]; without that file by
// `testWidgets(` count). Prints `entry=shard`, `count=<flows>`,
// `tests=<testWidgets>`; anything wrong (bad K/N, unreadable all_tests.dart,
// a missing flow, an empty shard, a malformed timings file) prints
// `entry=error` and exits 1 -- a shard never silently runs less.
//
// Host tier (phase 603 WP6, additive): `--binding fake` renders the aggregator
// for plain `flutter test` (no `-d`) on the fake-clock binding, written to
// `test_host/host_shard_K_test.dart` (git-ignored; outside integration_test/
// because `flutter test integration_test/...` force-inits the live binding).
// `--exclude <list>` drops the files of tool/ci/host_exclude_flows.txt BEFORE
// partitioning (K/N shards of the REMAINING flows; an entry naming no flow is
// refused). `--include <list>` (603 WP10, repeatable, any binding) keeps only the
// union of the listed flows (smoke + exclude: the emulator lane of a
// required-host-tier PR) before partitioning; unreadable list / unknown entry /
// empty result = `entry=error`, exit 1. `--only <flow>` renders just that one flow (the local repro,
// tool/ci/run_host_flow.sh); it ignores --exclude and needs no --shard.
// Without these flags the output is byte-identical to before.
//
// Dependency-free on purpose (dart:io + dart:convert only): CI runs it with
// the SDK Dart of the emulator job, straight from the BASE commit, without a
// `pub get`.
import 'dart:convert';
import 'dart:io';

const defaultThreshold = 0.7;

/// P4: more selected flows than this in one process => the shards instead.
/// One shard's size (2026-12-02: 181 flows / 773 testWidgets in 8 shards of
/// 22-23 flows / 96-97 testWidgets), mobile-perf cycle 2 P1.
const maxSelectedFlows = 19;

/// P4: more selected testWidgets than this => the shards instead (one shard).
const maxSelectedTests = 97;

const partFiles = [
  'integration_test/all_tests_part1.dart',
  'integration_test/all_tests_part2.dart',
];

/// The full suite runs as this many parallel `integration-shard` matrix legs.
const integrationShards = 11;

/// One stderr warning line: on GitHub Actions ([ci]) it carries the
/// `::warning::` workflow-command prefix so it shows as an annotation.
String warningLine(String message, {required bool ci}) =>
    '${ci ? '::warning::' : ''}gen_integration_entry: warning: $message';

/// Phase 592 R3: warn (never fail) when the untimed flows weigh more than this
/// share of the total shard weight.
const untimedWarnShare = 0.05;

/// The single source of flows the shards are cut from.
const allTestsFile = 'integration_test/all_tests.dart';

final _testWidgets = RegExp(r'\btestWidgets\s*\(');

final _flowPath = RegExp(r'^integration_test/([A-Za-z0-9_]+_test)\.dart$');
// Q3: single- OR double-quoted imports (the back-reference pairs the quotes).
final _partImport = RegExp(
  "^import ([\'\"])([A-Za-z0-9_]+_test\\.dart)\\1",
  multiLine: true,
);

/// Identifiers an import alias must never be (S6): Dart reserved words and
/// built-in identifiers (illegal as a prefix), plus names the generated
/// `main` and the test framework use, which an alias would shadow.
const _badAliases = {
  'abstract', 'as', 'assert', 'async', 'await', 'break', 'case', 'catch',
  'class', 'const', 'continue', 'covariant', 'default', 'deferred', 'do',
  'dynamic', 'else', 'enum', 'export', 'extends', 'extension', 'external',
  'factory', 'false', 'final', 'finally', 'for', 'function', 'get', 'hide',
  'if', 'implements', 'import', 'in', 'interface', 'is', 'late', 'library',
  'mixin', 'new', 'null', 'on', 'operator', 'part', 'required', 'rethrow',
  'return', 'set', 'show', 'static', 'super', 'switch', 'sync', 'this',
  'throw', 'true', 'try', 'typedef', 'var', 'void', 'while', 'with', 'yield',
  // Shadowed by / used in the generated file.
  'group', 'main', 'test', 'expect', 'setUp', 'tearDown', 'setUpAll',
  'tearDownAll', 'print', 'IntegrationTestWidgetsFlutterBinding',
};

/// `integration_test/auth_login_flow_test.dart` -> `auth_login_flow`.
String groupName(String flowPath) => _flowPath
    .firstMatch(flowPath)!
    .group(1)!
    .replaceFirst(RegExp(r'_test$'), '');

/// Unique Dart import alias per flow: the group name without `_flow` (the
/// convention of the part files), `_2`, `_3`... on a clash.
Map<String, String> aliasesFor(List<String> flows) {
  final used = <String>{};
  final out = <String, String>{};
  for (final f in flows) {
    var base = groupName(f).replaceFirst(RegExp(r'_flow$'), '');
    if (base.isEmpty || RegExp(r'^[0-9]').hasMatch(base)) base = 'f_$base';
    var a = base;
    for (var n = 2; used.contains(a) || _badAliases.contains(a); n++) {
      a = '${base}_$n';
    }
    used.add(a);
    out[f] = a;
  }
  return out;
}

/// The aggregator text for [flows] (sorted, de-duplicated). Same shape as
/// all_tests_part*.dart: one `import` and one `group(...)` per flow.
///
/// [fake] (phase 603 WP6): the host-tier shape for plain `flutter test`. The
/// flows are imported from `../integration_test/` (the entry lives in
/// test_host/), `main` first calls `ensureE2eBinding()` and then FAILS CLOSED
/// when the binding is an `IntegrationTestWidgetsFlutterBinding` (a run
/// without `--dart-define=E2E_BINDING=fake` must not pass as host tier).
String renderEntry(
  Iterable<String> flows, {
  List<String>? header,
  bool fake = false,
}) {
  final sorted = ({...flows}.toList()..sort());
  final alias = aliasesFor(sorted);
  final b = StringBuffer()
    ..writeln(
      '// GENERATED by tool/ci/affected_tests/bin/gen_integration_entry.dart',
    )
    ..writeln(
      fake
          ? '// (phase 603). Gitignored; never edit or commit.'
          : '// (phase 401). Gitignored; never edit or commit.',
    );
  for (final l
      in header ??
          const [
            'The selected integration flows of this PR, in one process, like',
            'all_tests_part1.dart / all_tests_part2.dart.',
          ]) {
    b.writeln('// $l');
  }
  b
    ..writeln(
      fake
          ? "import 'package:flutter/widgets.dart' show WidgetsBinding;"
          : "import 'package:flutter_test/flutter_test.dart';",
    )
    ..writeln("import 'package:integration_test/integration_test.dart';");
  if (fake) {
    b
      ..writeln("import 'package:flutter_test/flutter_test.dart';")
      ..writeln(
        "import '../integration_test/support/app_harness.dart' show ensureE2eBinding;",
      );
  }
  b.writeln();
  final prefix = fake ? '../integration_test/' : '';
  for (final f in sorted) {
    b.writeln(
      "import '$prefix${f.substring('integration_test/'.length)}' as ${alias[f]};",
    );
  }
  b
    ..writeln()
    ..writeln('void main() {');
  if (fake) {
    b
      ..writeln('  ensureE2eBinding();')
      ..writeln('  if (WidgetsBinding.instance')
      ..writeln('      is IntegrationTestWidgetsFlutterBinding) {')
      ..writeln('    throw StateError(')
      ..writeln("      'host tier needs the fake-clock binding: run with '")
      ..writeln("      '--dart-define=E2E_BINDING=fake (phase 603 S7).',")
      ..writeln('    );')
      ..writeln('  }');
  } else {
    b.writeln('  IntegrationTestWidgetsFlutterBinding.ensureInitialized();');
  }
  b.writeln();
  for (final f in sorted) {
    b.writeln("  group('${groupName(f)}', ${alias[f]}.main);");
  }
  // Audit cycle 4: no in-band completion marker. run_it_attempt.sh judges the
  // host-side JSON test protocol (group testCount vs testDone), which a test's
  // print() cannot forge, so the entry carries no build-time secret.
  b.writeln('}');
  return b.toString();
}

/// Flow file names (`x_test.dart`) a part file imports.
Set<String> partFlows(String partSource) => {
  for (final m in _partImport.allMatches(partSource)) m.group(2)!,
};

/// `testWidgets(` calls in a flow source, `//` comments stripped: the shard
/// weight (an app boot per testWidgets; plain `test(` is cheap).
int testWidgetsCount(String src) =>
    _testWidgets.allMatches(src.replaceAll(RegExp(r'//[^\n]*'), '')).length;

/// Phase 576 D1: measured seconds per flow, committed and base-owned (it sits
/// under tool/ci/, which forces FULL). Written by bin/refresh_it_timings.dart.
const timingsFile = 'tool/ci/affected_tests/it_timings.json';

/// The only [timingsFile] schema version this generator reads.
const timingsVersion = 1;

/// D1/D3: parses a [timingsFile] source to flow path -> seconds. Throws a
/// [FormatException] on anything malformed (bad JSON, another `version`, a
/// missing or extra top-level key, a key that is not a flat
/// integration_test/<x>_test.dart, a value that is not a positive int): the
/// file is committed, tested data, so it is never silently ignored.
Map<String, int> parseTimings(String source) {
  final Object? j = jsonDecode(source); // FormatException on bad JSON
  if (j is! Map<String, Object?>) {
    throw const FormatException('top level is not an object');
  }
  final extra = j.keys.toSet().difference({'version', 'source_runs', 'flows'});
  if (extra.isNotEmpty) {
    throw FormatException('unknown key(s) ${(extra.toList()..sort())}');
  }
  if (j['version'] != timingsVersion) {
    throw FormatException('version is ${j['version']}, want $timingsVersion');
  }
  final runs = j['source_runs'];
  if (runs is! List || runs.any((r) => r is! int && r is! String)) {
    throw const FormatException('source_runs is not a list of run ids');
  }
  final flows = j['flows'];
  if (flows is! Map<String, Object?>) {
    throw const FormatException('flows is not an object');
  }
  final out = <String, int>{};
  for (final MapEntry(:key, :value) in flows.entries) {
    if (!_flowPath.hasMatch(key)) {
      throw FormatException('"$key" is not a flat integration_test flow path');
    }
    if (value is! int || value <= 0) {
      throw FormatException('"$key": $value is not a positive int of seconds');
    }
    out[key] = value;
  }
  return out;
}

/// Reads `<repo>/[timingsFile]`: null when absent (count-only weights).
/// Throws [FormatException] when it is malformed or not a regular file.
Map<String, int>? loadTimings(String repo) {
  final path = '$repo/$timingsFile';
  switch (FileSystemEntity.typeSync(path, followLinks: false)) {
    case FileSystemEntityType.notFound:
      return null;
    case FileSystemEntityType.file:
      final String src;
      try {
        src = File(path).readAsStringSync();
      } on FileSystemException catch (e) {
        throw FormatException('unreadable (${e.message})');
      }
      return parseTimings(src);
    default:
      throw const FormatException('not a regular file');
  }
}

/// Median of [xs] (non-empty); the mean of the two middle values when even.
double _median(List<double> xs) {
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// D2: the shard weight per flow. [counts] is flow -> testWidgets count.
/// A flow with a timing weighs its measured seconds; one without weighs
/// `count x median(seconds per testWidgets over the timed flows)`, rounded.
/// No timings (null, or none naming a flow of [counts]) => [counts] itself,
/// the behaviour before phase 576. Timing keys naming no flow are reported to
/// [warn] (a renamed or removed flow) and otherwise ignored.
Map<String, int> shardWeights(
  Map<String, int> counts,
  Map<String, int>? timings, {
  void Function(String message)? warn,
}) {
  if (timings == null) return {...counts};
  for (final k in timings.keys.toList()..sort()) {
    if (!counts.containsKey(k)) {
      warn?.call('timing for $k ignored: no such flow in $allTestsFile');
    }
  }
  final timed = [
    for (final f in counts.keys)
      if (timings.containsKey(f)) f,
  ];
  if (timed.isEmpty) return {...counts};
  final rates = [
    for (final f in timed)
      if (counts[f]! > 0) timings[f]! / counts[f]!,
  ];
  final rate = rates.isEmpty ? 0.0 : _median(rates);
  final result = {
    for (final f in counts.keys) f: timings[f] ?? (counts[f]! * rate).round(),
  };
  final untimed = [
    for (final f in counts.keys)
      if (!timings.containsKey(f)) f,
  ];
  final total = result.values.fold<int>(0, (a, b) => a + b);
  final u = untimed.fold<int>(0, (a, f) => a + result[f]!);
  if (total > 0 && u / total > untimedWarnShare) {
    final pct = (100 * u / total).toStringAsFixed(1);
    warn?.call(
      'IT timings stale: ${untimed.length}/${counts.length} flows untimed '
      '($u s of $total s, $pct %) - refresh $timingsFile '
      '(docs/ci/emulator-integration.md#integration-shards-timings-refresh)',
    );
  }
  return result;
}

/// Deterministic greedy (LPT) partition of [weights] (flow -> weight)
/// into [n] shards: heaviest flow first (ties by name), each into the shard
/// with the least load (ties: fewer flows, then lowest index). Every flow lands
/// in exactly one shard.
List<List<String>> partitionShards(Map<String, int> weights, int n) {
  final flows = weights.keys.toList()
    ..sort((a, b) {
      final c = weights[b]!.compareTo(weights[a]!);
      return c != 0 ? c : a.compareTo(b);
    });
  final bins = [for (var i = 0; i < n; i++) <String>[]];
  final load = List<int>.filled(n, 0);
  for (final f in flows) {
    var best = 0;
    for (var i = 1; i < n; i++) {
      if (load[i] < load[best] ||
          (load[i] == load[best] && bins[i].length < bins[best].length)) {
        best = i;
      }
    }
    bins[best].add(f);
    load[best] += weights[f]!;
  }
  for (final b in bins) {
    b.sort();
  }
  return bins;
}

/// Host tier: the flow files of an exclude list (tool/ci/host_exclude_flows.txt)
/// as flat `integration_test/<x>_test.dart` paths. One entry per line, either
/// `x_test.dart` or `integration_test/x_test.dart`; `#` starts a comment (own
/// line or trailing); blank lines are ignored. Throws a [FormatException] on a
/// malformed or duplicated entry: the file is committed data, never half-read.
List<String> parseExcludeList(String source) {
  final out = <String>[];
  for (final raw in const LineSplitter().convert(source)) {
    final line = raw.replaceFirst(RegExp(r'#.*$'), '').trim();
    if (line.isEmpty) continue;
    final path = line.startsWith('integration_test/')
        ? line
        : 'integration_test/$line';
    if (!_flowPath.hasMatch(path)) {
      throw FormatException('"$line" is not a flat flow file name');
    }
    if (out.contains(path)) throw FormatException('"$line" is listed twice');
    out.add(path);
  }
  return out;
}

/// Shard mode: writes shard [k] of [n] of all_tests.dart's flows to [out].
///
/// Host tier (603 WP6): [fake] renders the fake-clock aggregator (default
/// [out] `test_host/host_shard_K_test.dart`), [excludeFile] removes its flows
/// before partitioning, [only] writes just that flow (then [spec] may be null).
/// Returns the exit code (0 written, 1 refused -- fail closed).
int runShard(
  String? spec,
  String repo,
  String? out, {
  bool fake = false,
  String? excludeFile,
  String? only,
  List<String> includeFiles = const [],
}) {
  out ??= fake
      ? '$repo/test_host/${only != null ? 'host_flow' : 'host_shard_${spec?.split('/').first}'}_test.dart'
      : '$repo/integration_test/ci_shard_tests.dart';
  int refuse(String why) {
    stderr.writeln('gen_integration_entry: shard refused ($why)');
    stdout.writeln('entry=error');
    return 1;
  }

  // A stale entry must never survive a refusal.
  try {
    _clear(out);
  } on FileSystemException catch (e) {
    return refuse('cannot clear the entry (${e.message})');
  }
  final m = spec == null
      ? null
      : RegExp(r'^([0-9]{1,2})/([0-9]{1,2})$').firstMatch(spec);
  final k = m == null ? 0 : int.parse(m.group(1)!);
  final n = m == null ? 0 : int.parse(m.group(2)!);
  if (only == null && (n < 1 || k < 1 || k > n)) {
    return refuse('bad --shard "$spec", want K/N');
  }
  if (only != null && spec != null) {
    return refuse('--only and --shard are exclusive');
  }
  if (!fake && (excludeFile != null || only != null)) {
    return refuse('--exclude / --only need --binding fake');
  }
  if (only != null && includeFiles.isNotEmpty) {
    return refuse('--only and --include are exclusive');
  }
  final String src;
  try {
    src = File('$repo/$allTestsFile').readAsStringSync();
  } on FileSystemException {
    return refuse('$allTestsFile unreadable');
  }
  final names = partFlows(src).toList()..sort();
  if (names.isEmpty) return refuse('$allTestsFile imports no flow');
  final counts = <String, int>{};
  for (final name in names) {
    final path = 'integration_test/$name';
    if (!_flowPath.hasMatch(path) ||
        FileSystemEntity.typeSync('$repo/$path', followLinks: false) !=
            FileSystemEntityType.file) {
      return refuse('$path is not a regular flow file');
    }
    counts[path] = testWidgetsCount(File('$repo/$path').readAsStringSync());
  }
  final Map<String, int>? timings;
  try {
    timings = loadTimings(repo);
  } on FormatException catch (e) {
    return refuse('$timingsFile is malformed (${e.message})');
  }
  final weights = shardWeights(
    counts,
    timings,
    warn: (m) => stderr.writeln(
      warningLine(m, ci: Platform.environment['GITHUB_ACTIONS'] == 'true'),
    ),
  );
  final timed = timings == null
      ? 0
      : counts.keys.where(timings.containsKey).length;
  var kept = {...weights};
  var excludedCount = 0;
  if (excludeFile != null) {
    final List<String> excluded;
    try {
      excluded = parseExcludeList(File(excludeFile).readAsStringSync());
    } on FileSystemException catch (e) {
      return refuse('exclude list unreadable (${e.message})');
    } on FormatException catch (e) {
      return refuse('exclude list is malformed (${e.message})');
    }
    for (final f in excluded) {
      if (!weights.containsKey(f)) {
        return refuse(
          'exclude list names $f, which is no flow of $allTestsFile',
        );
      }
    }
    kept = {
      for (final e in weights.entries)
        if (!excluded.contains(e.key)) e.key: e.value,
    };
    excludedCount = excluded.length;
  }
  // 603 WP10: `--include <list>` (repeatable, either binding) narrows the suite to the UNION of the
  // listed flows BEFORE partitioning (the emulator lane of a required-host-tier PR: smoke + exclude).
  // An unreadable / malformed list or an entry naming no flow is a refusal, never a smaller run.
  var includedCount = 0;
  if (includeFiles.isNotEmpty) {
    final wanted = <String>{};
    for (final file in includeFiles) {
      final List<String> listed;
      try {
        listed = parseExcludeList(File(file).readAsStringSync());
      } on FileSystemException catch (e) {
        return refuse('include list unreadable (${e.message})');
      } on FormatException catch (e) {
        return refuse('include list is malformed (${e.message})');
      }
      for (final f in listed) {
        if (!weights.containsKey(f)) {
          return refuse(
            'include list names $f, which is no flow of $allTestsFile',
          );
        }
      }
      wanted.addAll(listed);
    }
    kept = {
      for (final e in kept.entries)
        if (wanted.contains(e.key)) e.key: e.value,
    };
    includedCount = kept.length;
    if (kept.isEmpty) return refuse('include lists select no flow');
  }
  List<String> mine;
  List<List<String>> bins;
  if (only != null) {
    final path = only.startsWith('integration_test/')
        ? only
        : 'integration_test/$only';
    if (!weights.containsKey(path)) {
      return refuse('--only $path is no flow of $allTestsFile');
    }
    mine = [path];
    bins = [mine];
  } else {
    bins = partitionShards(kept, n);
    mine = bins[k - 1];
  }
  if (mine.isEmpty) return refuse('shard $k/$n would be empty');
  int tests(List<String> b) => b.fold(0, (s, f) => s + counts[f]!);
  int load(List<String> b) => b.fold(0, (s, f) => s + weights[f]!);
  final by = timed == 0
      ? 'balanced by testWidgets count'
      : 'balanced by measured seconds ($timed/${counts.length} flows timed)';
  try {
    if (fake) Directory(File(out).parent.path).createSync(recursive: true);
    _writeAtomically(
      out,
      renderEntry(
        mine,
        fake: fake,
        header: only != null
            ? [
                'Host tier (fake-clock binding), one flow: ${mine.single}',
                '${tests(mine)} testWidgets (tool/ci/run_host_flow.sh).',
              ]
            : [
                if (fake)
                  'Host-tier shard $k of $n (fake-clock binding, $excludedCount excluded),'
                else
                  includeFiles.isNotEmpty
                      ? 'Shard $k of $n of the NARROWED integration suite ($includedCount flows from the include lists),'
                      : 'Shard $k of $n of the FULL integration suite (all_tests.dart),',
                '$by; ${mine.length} flows, ${tests(mine)} testWidgets.',
              ],
      ),
    );
  } on FileSystemException catch (e) {
    return refuse('cannot write the entry (${e.message})');
  }
  stderr.writeln(
    'gen_integration_entry: ${only != null ? 'only ${mine.single}' : 'shard $k/$n'}; $by; testWidgets per shard: '
    '${bins.map(tests).join(' ')}'
    '${timed == 0 ? '' : '; seconds per shard: ${bins.map(load).join(' ')}'}',
  );
  stdout
    ..writeln('entry=shard')
    ..writeln('count=${mine.length}')
    ..writeln('tests=${tests(mine)}');
  return 0;
}

/// `true` when [flows] covers >= [threshold] of any part's flows.
bool coversPart(Set<String> flows, List<Set<String>> parts, double threshold) {
  final names = {
    for (final f in flows) f.substring('integration_test/'.length),
  };
  for (final part in parts) {
    if (part.isEmpty) continue;
    if (names.where(part.contains).length >= threshold * part.length) {
      return true;
    }
  }
  return false;
}

/// Pure decision; returns (entry, source-to-write-or-null, why, count, tests).
///
/// [exists] answers "is this repo-relative flow path a file on disk"; when
/// given, a selected path that is not => `parts` (S6). [testsOf] answers "how
/// many testWidgets does this flow declare" (null => 0 each); `tests` is their
/// sum and is capped at [maxSelectedTests]. [forceSelected] (test hook, never
/// used by the workflow) skips D3, both caps and [exists].
({String entry, String? source, String why, int count, int tests}) decide({
  required String selectionJson,
  required List<String> partSources,
  double threshold = defaultThreshold,
  bool forceSelected = false,
  bool Function(String flowPath)? exists,
  int Function(String flowPath)? testsOf,
}) {
  ({String entry, String? source, String why, int count, int tests}) parts(
    String why,
  ) => (entry: 'parts', source: null, why: why, count: 0, tests: 0);
  final Object? j;
  try {
    j = jsonDecode(selectionJson);
  } on FormatException {
    return parts('selection.json is not valid JSON');
  }
  if (j is! Map || j['mode'] != 'selective' || j['integration'] is! List) {
    return parts(
      'selection is not a selective verdict with an integration list',
    );
  }
  final list = j['integration'] as List;
  if (list.any((e) => e is! String || !_flowPath.hasMatch(e))) {
    return parts(
      'a selected path is not a flat integration_test/<x>_test.dart',
    );
  }
  final flows = {...list.cast<String>()};
  if (flows.isEmpty) {
    return (
      entry: 'none',
      source: null,
      why: 'no flow selected',
      count: 0,
      tests: 0,
    );
  }
  if (!forceSelected) {
    if (exists != null && !flows.every(exists)) {
      return parts('a selected flow file does not exist in the tree');
    }
    if (flows.length > maxSelectedFlows) {
      return parts(
        '${flows.length} flows exceed the $maxSelectedFlows-flow cap (P4)',
      );
    }
  }
  final tests = testsOf == null ? 0 : flows.fold(0, (s, f) => s + testsOf(f));
  if (!forceSelected) {
    if (tests > maxSelectedTests) {
      return parts(
        '$tests testWidgets exceed the $maxSelectedTests-test cap (P4)',
      );
    }
    final sets = [for (final s in partSources) partFlows(s)];
    if (sets.length != partFiles.length || sets.any((s) => s.isEmpty)) {
      return parts('part files unreadable or empty');
    }
    if (coversPart(flows, sets, threshold)) {
      return parts(
        'selection covers >= ${(threshold * 100).round()}% of a part (D3)',
      );
    }
  }
  return (
    entry: 'selected',
    source: renderEntry(flows),
    why: '${flows.length} flow(s), $tests testWidgets selected',
    count: flows.length,
    tests: tests,
  );
}

int run(List<String> args) {
  String? selection, out, shard, binding, exclude, only;
  final include = <String>[];
  var repo = Directory.current.path,
      force = false,
      fanout = true,
      threshold = defaultThreshold;
  // L3: `parts` becomes `deferred` only on an explicit --fanout=false.
  String finalEntry(String e) => (!fanout && e == 'parts') ? 'deferred' : e;
  try {
    for (var i = 0; i < args.length; i++) {
      String next() => i + 1 < args.length
          ? args[++i]
          : throw FormatException('${args[i]} needs a value');
      switch (args[i]) {
        case '--selection':
          selection = next();
        case '--repo':
          repo = next();
        case '--out':
          out = next();
        case '--threshold':
          threshold = double.parse(next());
        case '--force-selected':
          force = true;
        case '--shard':
          shard = next();
        case '--binding':
          binding = next();
        case '--exclude':
          exclude = next();
        case '--only':
          only = next();
        case '--include':
          include.add(next());
        case '--fanout=true':
          fanout = true;
        case '--fanout=false':
          fanout = false;
        default:
          throw FormatException('unknown argument ${args[i]}');
      }
    }
    if (binding != null && binding != 'fake' && binding != 'live') {
      throw FormatException('--binding must be fake or live, got $binding');
    }
    if (shard != null || only != null) {
      return runShard(
        shard,
        repo,
        out,
        fake: binding == 'fake',
        excludeFile: exclude,
        only: only,
        includeFiles: include,
      );
    }
    if (binding != null || exclude != null || include.isNotEmpty) {
      throw const FormatException(
        '--binding / --exclude / --include need --shard or --only',
      );
    }
    if (selection == null) {
      throw const FormatException('--selection is required');
    }
  } on FormatException catch (e) {
    stderr.writeln('gen_integration_entry: ${e.message}');
    stdout.writeln('entry=parts');
    return 0; // fail-safe: bad usage never shrinks the run
  }
  out ??= '$repo/integration_test/ci_selected_tests.dart';
  String read(String p) {
    try {
      return File(p).readAsStringSync();
    } on FileSystemException {
      return '';
    }
  }

  final d = decide(
    selectionJson: read(selection),
    partSources: [for (final p in partFiles) read('$repo/$p')],
    threshold: threshold,
    forceSelected: force,
    exists: (f) =>
        FileSystemEntity.typeSync('$repo/$f', followLinks: false) ==
        FileSystemEntityType.file,
    testsOf: (f) {
      try {
        return testWidgetsCount(File('$repo/$f').readAsStringSync());
      } on FileSystemException {
        return 0;
      }
    },
  );
  try {
    _clear(out);
    final src = d.source;
    if (src != null) _writeAtomically(out, src);
  } on FileSystemException catch (e) {
    // Q2: a failed write must never reach the workflow as `selected`.
    stderr.writeln(
      'gen_integration_entry: cannot write the entry (${e.message})',
    );
    try {
      _clear(out);
    } on FileSystemException {
      // best effort; the workflow rm -f's it again for `parts`
    }
    stdout.writeln('entry=${finalEntry('parts')}');
    return 0;
  }
  stderr.writeln('gen_integration_entry: ${d.entry} (${d.why})');
  stdout.writeln('entry=${finalEntry(d.entry)}');
  if (d.entry == 'selected') {
    stdout
      ..writeln('count=${d.count}')
      ..writeln('tests=${d.tests}');
  }
  return 0;
}

/// Removes whatever sits at [path] WITHOUT following links (S1): a regular
/// file, a directory tree, or a (possibly dangling) symlink.
void _clear(String path) {
  switch (FileSystemEntity.typeSync(path, followLinks: false)) {
    case FileSystemEntityType.link:
      Link(path).deleteSync();
    case FileSystemEntityType.file:
      File(path).deleteSync();
    case FileSystemEntityType.directory:
      Directory(path).deleteSync(recursive: true);
    default:
      break;
  }
}

/// Writes [src] to [out] through a temp file in the same directory + rename
/// (rename replaces a link at the destination instead of writing through it).
/// The parent must be a real directory, not a link.
void _writeAtomically(String out, String src) {
  final dir = File(out).parent.path;
  if (FileSystemEntity.typeSync(dir, followLinks: false) !=
      FileSystemEntityType.directory) {
    throw FileSystemException('parent is not a real directory', dir);
  }
  final tmp = '$out.tmp$pid';
  _clear(tmp);
  File(tmp).writeAsStringSync(src, flush: true);
  File(tmp).renameSync(out);
  if (FileSystemEntity.typeSync(out, followLinks: false) !=
      FileSystemEntityType.file) {
    throw FileSystemException('entry is not a regular file after write', out);
  }
}

void main(List<String> args) => exitCode = run(args);
