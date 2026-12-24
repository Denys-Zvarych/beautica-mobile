// Pins that every `scripts/forbid_*.sh` gate and every shell test under
// scripts/test/ and scripts/perf/tests/ actually runs in `pr-validate.yml`.
//
// A gate that exists on disk but is never invoked is fail-OPEN. Since phase 692
// D5 they are DISCOVERED, never listed: the static job runs
// `./scripts/verify_guards.sh` (enforcing) and `--self-test`, and a glob loop
// over the shell tests. So this test pins those three invocations plus the two
// properties of verify_guards.sh that make the delegation real:
//   (1) it discovers guards by the `forbid_*.sh` glob, not a hand-kept list;
//   (2) a self-test counts only with the `SELF-TEST OK: <name>` sentinel.
// The invocations are matched as whole step lines, so a comment that mentions
// them never satisfies a check. NO ALLOW-LIST, BY DESIGN.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final File _workflow = File('.github/workflows/pr-validate.yml');
final File _verifyGuardsScript = File('scripts/verify_guards.sh');

/// Operational substring of `discover_guards`' `find` call.
const String _globDiscoverySnippet = r"""-name 'forbid_*.sh'""";

/// Operational substring of `run_one`'s sentinel check.
const String _sentinelRequirementSnippet = r'grep -q "^SELF-TEST OK: $base\$"';

/// True when [yaml] holds [command] as a whole `run:` line (never a comment).
bool _runs(String yaml, String command) => RegExp(
  r'^\s*(run: )?' + RegExp.escape(command) + r'\s*$',
  multiLine: true,
).hasMatch(yaml);

void main() {
  group('guards and shell tests are wired into pr-validate.yml', () {
    late final String yaml;
    late final String runner;

    setUpAll(() {
      expect(
        _workflow.existsSync(),
        isTrue,
        reason: '${_workflow.path} not found — run from the package root.',
      );
      expect(_verifyGuardsScript.existsSync(), isTrue);
      yaml = _workflow.readAsStringSync();
      runner = _verifyGuardsScript.readAsStringSync();
      expect(
        Directory(
          'scripts',
        ).listSync().where((f) => f.path.contains('/forbid_')),
        isNotEmpty,
        reason: 'no scripts/forbid_*.sh on disk: wrong working directory?',
      );
    });

    test('every gate is enforced and self-tested through verify_guards.sh', () {
      expect(_runs(yaml, './scripts/verify_guards.sh'), isTrue);
      expect(_runs(yaml, './scripts/verify_guards.sh --self-test'), isTrue);
      expect(
        runner,
        contains(_globDiscoverySnippet),
        reason: 'verify_guards.sh no longer discovers guards by glob',
      );
      expect(
        runner,
        contains(_sentinelRequirementSnippet),
        reason: 'verify_guards.sh no longer requires the SELF-TEST OK sentinel',
      );
    });

    test('every shell test is reached by the glob loop', () {
      expect(
        _runs(
          yaml,
          'for t in scripts/test/*.sh scripts/perf/tests/*.test.sh; do',
        ),
        isTrue,
      );
      expect(
        _runs(yaml, r'bash "$t" || { echo "::error::$t failed"; rc=1; }'),
        isTrue,
      );
      expect(_runs(yaml, r'exit "$rc"'), isTrue);
      final unreached = [
        for (final f in Directory('scripts/perf/tests').listSync())
          if (f.path.endsWith('.sh') && !f.path.endsWith('.test.sh')) f.path,
      ];
      expect(unreached, isEmpty, reason: 'name perf tests *.test.sh');
    });
  });
}
