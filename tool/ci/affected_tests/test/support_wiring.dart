import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import '../bin/gen_integration_entry.dart' as entrygen;

/// Shared by the `workflow_wiring_*_test.dart` files (split from the former
/// `workflow_wiring_test.dart`): the `pr-validate.yml` loader and the
/// job / step lookups. Construct it inside `main()` (it registers a `setUpAll`).
class WiringEnv {
  WiringEnv() {
    setUpAll(() {
      if (!haveWf) return;
      wf = loadYaml(wfFile.readAsStringSync()) as YamlMap;
      jobs = wf['jobs'] as YamlMap;
    });
  }

  final File wfFile = File(
    p.normalize(
      p.join(
        Directory.current.path,
        '..',
        '..',
        '..',
        '.github',
        'workflows',
        'pr-validate.yml',
      ),
    ),
  );
  late final bool haveWf = wfFile.existsSync();
  late final Object skip = haveWf
      ? false
      : 'not inside the beautica-mobile tree';

  late YamlMap wf;
  late YamlMap jobs;

  YamlMap step(String job, String name) {
    final steps = (jobs[job] as YamlMap)['steps'] as YamlList;
    final hits = [
      for (final s in steps.cast<YamlMap>())
        if (s['name'] == name) s,
    ];
    expect(hits, hasLength(1), reason: '$job: step "$name"');
    return hits.single;
  }

  String cond(YamlMap s) => (s['if'] ?? '').toString();
}

/// 1-based `start-end (length)` of every run of consecutive comment lines
/// (first non-blank char `#`) in [src] longer than [max].
/// Phase 576 D6: the minimum per-attempt shard bound (seconds) for flow ->
/// testWidgets [counts] and the committed [timings] (null = no
/// it_timings.json). The partition is rebuilt exactly as the generator's
/// shard mode builds it ([entrygen.shardWeights] + [entrygen.partitionShards]).
/// No timing naming a flow: `ceil(1.2 x maxShardTestWidgets x 12)`. Timings:
/// `ceil(1.2 x maxShardSeconds) + 240` (attempt overhead inside the bound:
/// install, launch, group start-up; measured mean 168 s, worst about 410 s,
/// phase 592), and the count rule is NOT applied.
({int seconds, String why}) requiredShardBound(
  Map<String, int> counts,
  Map<String, int>? timings,
) {
  int heaviest(Map<String, int> w) => entrygen
      .partitionShards(w, entrygen.integrationShards)
      .map((b) => b.fold<int>(0, (t, f) => t + w[f]!))
      .reduce((a, b) => a > b ? a : b);
  if (timings == null || !counts.keys.any(timings.containsKey)) {
    final n = heaviest(counts);
    return (
      seconds: (1.2 * n * 12).ceil(),
      why: 'count rule: largest shard $n testWidgets',
    );
  }
  final secs = heaviest(entrygen.shardWeights(counts, timings));
  return (
    seconds: (1.2 * secs).ceil() + 240,
    why: 'seconds rule: largest shard ${secs}s',
  );
}

List<String> longCommentRuns(String src, int max) {
  final out = <String>[];
  final lines = src.split('\n');
  var start = -1;
  for (var i = 0; i <= lines.length; i++) {
    final isComment = i < lines.length && lines[i].trimLeft().startsWith('#');
    if (isComment) {
      if (start < 0) start = i;
      continue;
    }
    if (start >= 0 && i - start > max) {
      out.add('${start + 1}-$i (${i - start})');
    }
    start = -1;
  }
  return out;
}

/// `needs` of a job node as a list.
List<String> needsOfJob(YamlMap job) {
  final n = job['needs'];
  if (n == null) return const [];
  return n is YamlList ? [for (final x in n) x.toString()] : [n.toString()];
}

/// A `dart pub get` NOT followed by `--enforce-lockfile`.
final bareGet = RegExp(r'dart pub get(?! --enforce-lockfile)');

/// Last pre-400 workflow commit (on dev via PR #81).
const pre400Sha = '7b85cb18c809319fa1fd8519349e307dc9498cf4';

/// N-L3: why [src] (a file under test/) breaks the selector-tests leg split, or
/// null. A file tagged `e2e` must carry exactly one of `e2e-a` / `e2e-b` (the
/// `fast` leg is `-x e2e`, the e2e leg runs `-t e2e-a` then `-t e2e-b`: an `e2e` file
/// with neither leg tag would run in NO leg, one with both in two); the leg
/// tags without `e2e` would run the file in `fast` AND a leg.
String? tagViolation(String src) {
  final tags = <String>{};
  for (final m in RegExp(
    r'^@Tags\(([\s\S]*?)\)\s*$',
    multiLine: true,
  ).allMatches(src)) {
    tags.addAll(quoted(m.group(1)!));
  }
  final fileTags = {...tags};
  // test()/group() level tags (outside the file annotation).
  for (final m in RegExp(
    r"""\btags:\s*(\[[^\]]*\]|'[^']*'|"[^"]*")""",
  ).allMatches(src)) {
    tags.addAll(quoted(m.group(1)!));
  }
  if (tags.isEmpty) return null;
  final legs = tags.where((t) => t == 'e2e-a' || t == 'e2e-b').length;
  if (!fileTags.contains('e2e')) {
    return tags.contains('e2e') || legs > 0
        ? 'uses an e2e / leg tag without a file-level @Tags([e2e, e2e-x])'
        : null;
  }
  final fileLegs = fileTags.where((t) => t == 'e2e-a' || t == 'e2e-b').length;
  return fileLegs == 1
      ? null
      : 'tagged e2e with $fileLegs of e2e-a/e2e-b (need exactly one)';
}

Iterable<String> quoted(String s) =>
    RegExp(r"""['"]([^'"]*)['"]""").allMatches(s).map((m) => m.group(1)!);

// Phase 566 TC-9 (L7, Q2): the selector-tests FAST leg runs on every event;
// only the e2e leg (phase 575 D2: was e2e-a + e2e-b) is conditional, on selector_needed.
// Red if the fast leg becomes conditional, or if any e2e-leg file (or a file
// it imports) reads a repo path outside `.github/**` + `tool/ci/**`.
const tc9LegExpr =
    r'''${{ fromJSON(needs.plan.outputs.selector_needed == 'false' && '["fast"]' || '["fast","e2e"]') }}''';
const tc9Allowed = ['.github/*', 'tool/ci/*'];

// The apk leg matrix (phase 566 L5 draft rule only; phase 575 D1 dropped).
const apkVariantExpr =
    r'''${{ fromJSON(github.event_name == 'pull_request' && '''
    r'''github.event.pull_request.draft && '''
    r'''github.event.pull_request.base.ref != 'main' && '''
    r'''!contains(github.event.pull_request.labels.*.name, 'full-ci') && '''
    "'[\"release\"]' || '[\"debug\",\"release\"]') }}";
