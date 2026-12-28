// Writes one integration aggregator: a shard of the suite, or one flow.
//
//   dart tool/ci/affected_tests/bin/gen_integration_entry.dart
//        --shard K/N | --only <flow>
//        [--repo <root>] [--out <file>] [--binding fake|live]
//        [--include <list>]... [--exclude <list>]
//
// Shard mode writes shard K of N of the suite to
// integration_test/ci_shard_tests.dart (or --out). The flows are the imports of
// all_tests.dart (the single source of flows), dealt by testWidgets count (or
// [costWeights]), most first ([shard], phase 692 D4). N comes from tool/ci/ci_shards.sh. Prints
// `entry=shard`, `count=<flows>`, `tests=<testWidgets>`. Anything wrong (bad
// usage or K/N, unreadable all_tests.dart, a missing flow, an empty shard)
// prints `entry=error` and exits 1: a shard never silently runs less.
// The entry file is written through a same-directory temp file + rename after
// removing whatever (file, directory, dangling symlink) sits at the target
// without following links (S1).
//
// Host tier (phase 603 WP6): `--binding fake` renders the aggregator for plain
// `flutter test` (no `-d`) on the fake-clock binding, written to
// `test_host/host_shard_K_test.dart` (git-ignored; outside integration_test/
// because `flutter test integration_test/...` force-inits the live binding).
// `--exclude <list>` drops the files of tool/ci/host_exclude_flows.txt BEFORE
// partitioning (an entry naming no flow is refused). `--include <list>` (603
// WP10, repeatable, any binding) keeps only the union of the listed flows (the
// PR emulator set, ci_shards.sh emu-flows.txt) before partitioning. `--only
// <flow>` renders just that one flow (the local repro, tool/ci/run_host_flow.sh);
// it ignores --exclude and needs no --shard.
//
// Dependency-free on purpose (dart:io + dart:convert + lib/shard.dart by
// relative path): CI runs it with the SDK Dart of the emulator job without a
// `pub get`.
import 'dart:convert';
import 'dart:io';

import '../lib/shard.dart';

/// The single source of flows the shards are cut from.
const allTestsFile = 'integration_test/all_tests.dart';

final _testWidgets = RegExp(r'\btestWidgets\s*\(');

final _flowPath = RegExp(r'^integration_test/([A-Za-z0-9_]+_test)\.dart$');
// Q3: single- OR double-quoted imports (the back-reference pairs the quotes).
final _partImport = RegExp(
  "^import ([\'\"])([A-Za-z0-9_]+_test\\.dart)\\1",
  multiLine: true,
);

/// Shard weight, in testWidgets, of a flow whose testWidgets count hides its
/// cost. Only the split reads it; `tests=` keeps reporting the real count.
const costWeights = <String, int>{
  // 5 testWidgets but every tab of five roles, twice, frame by frame: 484 s on
  // the emulator before the #372 fix (a typical test there takes 8-15 s), 240 s
  // -> 157 s headless after it, so about 290 s / 12 s = 24 on the emulator.
  'integration_test/nav_bar_stays_still_flow_test.dart': 24,
};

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

/// Flow file names (`x_test.dart`) an aggregator imports.
Set<String> partFlows(String partSource) => {
  for (final m in _partImport.allMatches(partSource)) m.group(2)!,
};

/// `testWidgets(` calls in a flow source, `//` comments stripped (reported as
/// `tests=`).
int testWidgetsCount(String src) =>
    _testWidgets.allMatches(src.replaceAll(RegExp(r'//[^\n]*'), '')).length;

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
  var k = 0, n = 0;
  if (spec != null) {
    try {
      (index: k, count: n) = parseShard(spec);
    } on FormatException {
      // k = n = 0: refused below
    }
  }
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
  var kept = [...counts.keys];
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
      if (!counts.containsKey(f)) {
        return refuse(
          'exclude list names $f, which is no flow of $allTestsFile',
        );
      }
    }
    kept = [
      for (final f in kept)
        if (!excluded.contains(f)) f,
    ];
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
        if (!counts.containsKey(f)) {
          return refuse(
            'include list names $f, which is no flow of $allTestsFile',
          );
        }
      }
      wanted.addAll(listed);
    }
    kept = [
      for (final f in kept)
        if (wanted.contains(f)) f,
    ];
    includedCount = kept.length;
    if (kept.isEmpty) return refuse('include lists select no flow');
  }
  List<String> mine;
  List<List<String>> bins;
  if (only != null) {
    final path = only.startsWith('integration_test/')
        ? only
        : 'integration_test/$only';
    if (!counts.containsKey(path)) {
      return refuse('--only $path is no flow of $allTestsFile');
    }
    mine = [path];
    bins = [mine];
  } else {
    final weights = {...counts, ...costWeights};
    bins = [for (var i = 1; i <= n; i++) shard(kept, i, n, weights: weights)];
    mine = bins[k - 1];
  }
  if (mine.isEmpty) return refuse('shard $k/$n would be empty');
  int tests(List<String> b) => b.fold(0, (s, f) => s + counts[f]!);
  // Weight = testWidgets per flow (D4, R18) unless [costWeights] says otherwise:
  // no timings file, no cache.
  const by = 'balanced by testWidgets';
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
    'gen_integration_entry: ${only != null ? 'only ${mine.single}' : 'shard $k/$n'}; $by; '
    'testWidgets per shard: ${bins.map(tests).join(' ')}',
  );
  stdout
    ..writeln('entry=shard')
    ..writeln('count=${mine.length}')
    ..writeln('tests=${tests(mine)}');
  return 0;
}

int run(List<String> args) {
  String? out, spec, binding, exclude, only;
  final include = <String>[];
  var repo = Directory.current.path;
  try {
    for (var i = 0; i < args.length; i++) {
      String next() => i + 1 < args.length
          ? args[++i]
          : throw FormatException('${args[i]} needs a value');
      switch (args[i]) {
        case '--repo':
          repo = next();
        case '--out':
          out = next();
        case '--shard':
          spec = next();
        case '--binding':
          binding = next();
        case '--exclude':
          exclude = next();
        case '--only':
          only = next();
        case '--include':
          include.add(next());
        default:
          throw FormatException('unknown argument ${args[i]}');
      }
    }
    if (binding != null && binding != 'fake' && binding != 'live') {
      throw FormatException('--binding must be fake or live, got $binding');
    }
    if (spec == null && only == null) {
      throw const FormatException('--shard or --only is required');
    }
  } on FormatException catch (e) {
    stderr.writeln('gen_integration_entry: ${e.message}');
    stdout.writeln('entry=error');
    return 1;
  }
  return runShard(
    spec,
    repo,
    out,
    fake: binding == 'fake',
    excludeFile: exclude,
    only: only,
    includeFiles: include,
  );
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
