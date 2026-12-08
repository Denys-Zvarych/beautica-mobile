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
  final cond = env.cond;
  late YamlMap jobs;
  setUpAll(() {
    if (!env.haveWf) return;
    jobs = env.jobs;
  });

  // Public repo: the golden failure-diff artifact must not live the 90d default.
  group('golden failure-diff artifact retention', () {
    test('Upload golden failure diffs keeps 7 days and the golden path', () {
      final g = step('goldens', 'Upload golden failure diffs');
      expect(
        g['uses'].toString(),
        matches(RegExp(r'^actions/upload-artifact@[0-9a-f]{40}$')),
      );
      final w = g['with'] as YamlMap;
      expect(w['path'].toString().trim(), 'test/golden/failures/');
      expect(w['if-no-files-found'], 'ignore');
      expect(w['retention-days'], 7);
    });
  }, skip: skip);

  group('phase 402 D14 base-owned CI-paths guard', () {
    test('guard step runs trusted/ ci_paths_guard.sh only; bootstrap forces '
        'full without running the PR copy', () {
      final g = step('plan', 'Guard - CI machinery changes force full');
      expect(g['id'], 'guard');
      expect(g['working-directory'], 'pr');
      expect(
        cond(g),
        "github.event_name == 'pull_request' || github.event_name == 'push'",
      );
      expect((g['env'] as YamlMap).keys.toSet(), {'BASE_SHA', 'HEAD_SHA'});
      expect(
        (g['env'] as YamlMap)['BASE_SHA'],
        r"${{ github.event_name == 'pull_request' && "
        r"steps.tree.outputs.base || steps.plan.outputs.base }}",
      );
      final lines = [
        for (final l in g['run'].toString().split('\n'))
          if (l.trim().isNotEmpty) l.trim(),
      ];
      expect(lines, [
        r'g="$GITHUB_WORKSPACE/trusted/tool/ci/ci_paths_guard.sh"',
        r'if [ -f "$g" ]; then',
        r'bash "$g"',
        'else',
        '# Bootstrap only (the PR that introduces the guard): the base has',
        "# none, so refuse to run the PR's copy and run everything.",
        'echo "::warning::ci_paths_guard bootstrap: base lacks the script, '
            'forcing full"',
        r'{ echo "mode=full"; echo "run_all=true"; echo "selector_needed=true"; } '
            r'| tee -a "$GITHUB_OUTPUT"',
        'fi',
      ]);
      expect(g['run'].toString(), isNot(contains('pr/tool/ci')));
      // trusted/ is the base commit and carries tool/ci (sparse checkout).
      final t = step('plan', 'Checkout trusted tooling (base commit)');
      expect((t['with'] as YamlMap)['path'], 'trusted');
      expect((t['with'] as YamlMap)['sparse-checkout'], 'tool/ci');
    });
  }, skip: skip);

  // Phase 402 D14: one `Enable KVM` composite for the three emulator jobs; a
  // local `uses: ./` loads from the PR head, so never in the trusted jobs.
  group('phase 402 D14 enable-kvm composite', () {
    List<YamlMap> steps(String job) =>
        ((jobs[job] as YamlMap)['steps'] as YamlList).cast<YamlMap>().toList();

    test('integration, integration-profile and patrol use it; no inline '
        'udevadm left', () {
      for (final j in [
        'integration',
        'integration-shard',
        'integration-profile',
        'patrol',
      ]) {
        final kvm = step(j, 'Enable KVM');
        expect(kvm['uses'], './.github/actions/enable-kvm', reason: j);
        expect(kvm.containsKey('run'), isFalse, reason: j);
      }
      expect(wfFile.readAsStringSync(), isNot(contains('udevadm')));
      final action = File(
        p.join(
          wfFile.parent.parent.path,
          'actions',
          'enable-kvm',
          'action.yml',
        ),
      );
      final y = loadYaml(action.readAsStringSync()) as YamlMap;
      expect((y['runs'] as YamlMap)['using'], 'composite');
      expect(
        action.readAsStringSync(),
        contains('udevadm trigger --name-match=kvm'),
      );
    });

    test('no local `uses: ./` in plan, tests-ran or ci-gate', () {
      for (final j in ['plan', 'tests-ran', 'ci-gate']) {
        for (final st in steps(j)) {
          expect(
            (st['uses'] ?? '').toString(),
            isNot(startsWith('./')),
            reason: '$j: ${st['name']}',
          );
        }
      }
    });
  }, skip: skip);

  // Phase 402 D14: a workflow comment is <= 3 lines (what/why + a
  // `# why: docs/ci/<topic>.md#<anchor>` pointer); narratives live in docs/ci.
  group('phase 402 D14 comment hygiene', () {
    test('no run of more than 4 consecutive comment lines', () {
      final offenders = longCommentRuns(wfFile.readAsStringSync(), 4);
      expect(offenders, isEmpty, reason: 'move the text to docs/ci/');
    });

    test('the gate itself flags a 5-line run and passes a 4-line one', () {
      String block(int n) => [for (var i = 0; i < n; i++) '  # c$i'].join('\n');
      expect(longCommentRuns('a: 1\n${block(4)}\nb: 2', 4), isEmpty);
      expect(longCommentRuns('a: 1\n${block(5)}\nb: 2', 4), ['2-6 (5)']);
      // Comment lines inside a `run:` body count too, and EOF closes a run.
      expect(longCommentRuns('run: |\n${block(5)}', 4), ['2-6 (5)']);
    });

    test('every `# why:` pointer names an existing docs/ci file + anchor', () {
      final docs = p.join(wfFile.parent.parent.parent.path, 'docs', 'ci');
      final ptr = RegExp(r'# why: docs/ci/([\w.-]+\.md)#([\w-]+)\s*$');
      final bad = <String>[];
      var n = 0;
      for (final l in wfFile.readAsLinesSync()) {
        if (!l.contains('# why:')) continue;
        n++;
        final m = ptr.firstMatch(l);
        final f = m == null ? null : File(p.join(docs, m[1]));
        if (m == null ||
            !f!.existsSync() ||
            !f.readAsStringSync().contains('<a id="${m[2]}"></a>')) {
          bad.add(l.trim());
        }
      }
      expect(n, greaterThan(50));
      expect(bad, isEmpty);
    });

    test('`why:` pointers in local composite actions resolve too', () {
      final root = wfFile.parent.parent.parent.path;
      final ptr = RegExp(r'why: docs/ci/([\w.-]+\.md)#([\w-]+)\s*$');
      final actions = Directory(p.join(root, '.github', 'actions'))
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => p.basename(f.path) == 'action.yml');
      final bad = <String>[];
      var n = 0;
      for (final a in actions) {
        for (final l in a.readAsLinesSync()) {
          if (!l.contains('why:')) continue;
          n++;
          final m = ptr.firstMatch(l);
          final f = m == null ? null : File(p.join(root, 'docs', 'ci', m[1]));
          if (m == null ||
              !f!.existsSync() ||
              !f.readAsStringSync().contains('<a id="${m[2]}"></a>')) {
            bad.add('${p.relative(a.path, from: root)}: ${l.trim()}');
          }
        }
      }
      expect(n, greaterThan(0), reason: 'enable-kvm carries a trust pointer');
      expect(bad, isEmpty);
    });
  }, skip: skip);
}
