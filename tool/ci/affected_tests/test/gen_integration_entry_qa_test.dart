import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../bin/gen_integration_entry.dart' as gen;

/// QA additions: alias hygiene, output determinism and CLI edge arguments.
void main() {
  final pkg = Directory.current.path;
  String ip(String n) => 'integration_test/${n}_test.dart';

  group('renderEntry hygiene + determinism', () {
    test('input order and duplicates never change a byte of the output', () {
      final base = ['c_flow', 'a_flow', 'b'].map(ip).toList();
      final want = gen.renderEntry(base);
      expect(gen.renderEntry(base.reversed), want);
      expect(gen.renderEntry([...base, ...base]), want);
      expect(gen.renderEntry(base), want);
    });

    test('imports and groups are in the same sorted order', () {
      final out = gen.renderEntry(['z', 'm', 'a'].map(ip));
      final imports = RegExp(
        r"^import '(\w+)_test\.dart'",
        multiLine: true,
      ).allMatches(out).map((m) => m.group(1)).toList();
      final groups = RegExp(
        r"^  group\('(\w+)'",
        multiLine: true,
      ).allMatches(out).map((m) => m.group(1)).toList();
      expect(imports, ['a', 'm', 'z']);
      expect(groups, imports);
    });

    test(
      '4-way alias clash: unique aliases and each group uses ITS import alias',
      () {
        final flows = ['x_flow', 'x', 'x_2', 'x_2_flow'].map(ip).toList();
        final out = gen.renderEntry(flows);
        final aliasOfFile = {
          for (final m in RegExp(
            r"^import '(\w+)_test\.dart' as (\w+);",
            multiLine: true,
          ).allMatches(out))
            m.group(1)!: m.group(2)!,
        };
        final aliasOfGroup = {
          for (final m in RegExp(
            r"^  group\('(\w+)', (\w+)\.main\);",
            multiLine: true,
          ).allMatches(out))
            m.group(1)!: m.group(2)!,
        };
        expect(aliasOfFile.keys.toSet(), {'x_flow', 'x', 'x_2', 'x_2_flow'});
        expect(
          aliasOfFile.values.toSet(),
          hasLength(4),
          reason: '$aliasOfFile',
        );
        expect(aliasOfGroup, aliasOfFile);
      },
    );

    test('a flow whose name starts with a digit gets a valid identifier', () {
      final out = gen.renderEntry([ip('2fa_flow')]);
      expect(out, contains("as f_2fa;"));
      expect(out, contains("group('2fa_flow', f_2fa.main);"));
    });
  });

  group('CLI edges: bad usage fails closed (entry=error, exit 1)', () {
    for (final args in <List<String>>[
      [],
      ['--bogus'],
      ['--shard'],
      ['--selection', 'x.json'],
      ['--fanout=false'],
      ['--shard', '1/1', '--binding', 'other'],
    ]) {
      test('$args', () {
        final r = Process.runSync(Platform.resolvedExecutable, [
          p.join(pkg, 'bin', 'gen_integration_entry.dart'),
          ...args,
        ]);
        expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
        expect((r.stdout as String).trim(), 'entry=error');
      });
    }
  });
}
