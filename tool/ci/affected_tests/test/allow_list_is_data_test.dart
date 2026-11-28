import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Phase 573 D2 / security INFO — `scripts/.<name>_allow` files are DATA.
///
/// The guard (`ci_paths_guard.sh`) and the selector (`rules.yaml` none_globs)
/// exempt top-level allow-list files from forcing FULL on the premise that a
/// guard only READS them. If any CI script, workflow or tool ever sourced,
/// evaluated or executed one, an allow-file edit would be a code change that
/// skips the full fan-out. This pins the premise on the real tree.

/// A line that runs an `_allow` file as code: shell `source` / `.` / `eval` /
/// `exec` / an interpreter invocation, or a `chmod +x` on it.
final _executes = <RegExp>[
  RegExp(
    r'''(?<![\w./-])(source|eval|exec|bash|sh|zsh|dash)\s+["']?[^\s;|&"']*_allow\b''',
  ),
  RegExp(r'''(^|[\s;&|(])\.\s+["']?[^\s;|&"']*_allow\b'''),
  RegExp(r'''\bchmod\s+\S*x\S*\s+["']?[^\s;|&"']*_allow\b'''),
  RegExp(r'''Process\.(run|start)(Sync)?\(\s*["'][^"']*_allow\b'''),
];

/// Offending `path:line: text` entries in [text] (pure, for the self-test).
List<String> executingLines(String path, String text) => [
  for (final (i, l) in text.split('\n').indexed)
    if (_executes.any((r) => r.hasMatch(l))) '$path:${i + 1}: ${l.trim()}',
];

void main() {
  final repoRoot = p.normalize(
    p.join(Directory.current.path, '..', '..', '..'),
  );
  final scriptsDir = Directory(p.join(repoRoot, 'scripts'));
  final haveRepo = File(
    p.join(repoRoot, 'tool', 'ci', 'ci_paths_guard.sh'),
  ).existsSync();
  final skip = haveRepo ? false : 'not inside the beautica-mobile tree';
  final selfDir = p.join(repoRoot, 'tool', 'ci', 'affected_tests', 'test');

  group('573 allow-list files are data, never code', () {
    test('the detector flags executing forms and ignores reads', () {
      for (final bad in [
        r'source "$here/.raw_push_allow"',
        r'. "$here/.raw_push_allow"',
        r'  . scripts/.fixed_wait_allow',
        r'bash scripts/.raw_push_allow',
        r'eval "$(cat x)"; sh $dir/.a_allow',
        r'chmod +x scripts/.raw_push_allow',
        "Process.run('scripts/.raw_push_allow', [])",
      ]) {
        expect(executingLines('f', bad), hasLength(1), reason: bad);
      }
      for (final ok in [
        r'allow_file="$here/.fixed_wait_allow"',
        r'if check "$repo" "$here/.raw_push_allow"; then',
        r'grep -qxF "$k" "$allow_file"',
        r'while IFS= read -r l; do :; done < "$here/.cyrillic_finder_allow"',
        r'echo "scripts/.fixed_wait_allow — the baseline only shrinks"',
        "const String kAllowListPath = 'scripts/.raw_ui_strings_allow';",
        '# Mirrors ci_paths_guard.sh `scripts/.*_allow) return 1`.',
      ]) {
        expect(executingLines('f', ok), isEmpty, reason: ok);
      }
    });

    test('no script, workflow or tool sources or executes an _allow file', () {
      final roots = [
        scriptsDir,
        Directory(p.join(repoRoot, 'tool')),
        Directory(p.join(repoRoot, '.github')),
      ];
      final scanned = <String>[];
      final offenders = <String>[];
      for (final d in roots.where((d) => d.existsSync())) {
        for (final f in d.listSync(recursive: true).whereType<File>()) {
          if (p.isWithin(selfDir, f.path)) continue; // this file's fixtures
          if (!RegExp(r'\.(sh|bash|ya?ml|dart|py)$').hasMatch(f.path) &&
              !_hasShebang(f)) {
            continue;
          }
          final rel = p.relative(f.path, from: repoRoot);
          scanned.add(rel);
          offenders.addAll(executingLines(rel, f.readAsStringSync()));
        }
      }
      expect(scanned, contains('tool/ci/ci_paths_guard.sh'));
      expect(scanned, contains('scripts/forbid_raw_push.sh'));
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    }, skip: skip);

    test('every top-level allow file is plain data (no shebang, not +x)', () {
      final allow = scriptsDir
          .listSync()
          .whereType<File>()
          .where((f) => RegExp(r'^\.[^/]*_allow$').hasMatch(p.basename(f.path)))
          .toList();
      expect(allow.length, greaterThanOrEqualTo(10));
      for (final f in allow) {
        expect(_hasShebang(f), isFalse, reason: '${f.path} has a shebang');
        final mode = f.statSync().mode;
        expect(mode & 0x49, 0, reason: '${f.path} is executable');
      }
    }, skip: skip);
  });
}

bool _hasShebang(File f) {
  try {
    final raf = f.openSync();
    try {
      final head = raf.readSync(2);
      return head.length == 2 && head[0] == 0x23 && head[1] == 0x21;
    } finally {
      raf.closeSync();
    }
  } on FileSystemException {
    return false;
  }
}
