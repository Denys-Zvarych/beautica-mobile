import 'dart:math';

import 'package:test/test.dart';

import '../lib/shard.dart';

/// Edges of [shard] / [parseShard]: garbage specs, empty and tiny lists, input
/// order, code-unit sort order.
void main() {
  group('parseShard + shard() reject out-of-range specs', () {
    test('syntactically bad specs throw FormatException', () {
      for (final s in [
        '',
        'x',
        '1',
        '1/',
        '/4',
        '-1/4',
        '1/-4',
        '1/4/',
        '+1/4',
        ' 1/4',
        '1/4 ',
        '1.0/4',
        '100/100',
      ]) {
        expect(() => parseShard(s), throwsFormatException, reason: '"$s"');
      }
    });

    test('well-formed but out-of-range specs parse, then shard() refuses', () {
      for (final s in ['0/4', '5/4', '1/0', '0/0']) {
        final r = parseShard(s);
        expect(
          () => shard(['test/a_test.dart'], r.index, r.count),
          throwsArgumentError,
          reason: s,
        );
      }
    });

    test('a valid spec round-trips', () {
      expect(parseShard('3/4'), (index: 3, count: 4));
      expect(parseShard('12/12'), (index: 12, count: 12));
    });
  });

  group('shard() edges', () {
    test('empty input: every shard is empty', () {
      for (var i = 1; i <= 4; i++) {
        expect(shard(const [], i, 4), isEmpty);
      }
    });

    test('fewer files than shards: the first get one, the rest are empty', () {
      final f = ['test/c_test.dart', 'test/a_test.dart', 'test/b_test.dart'];
      expect(shard(f, 1, 4), ['test/a_test.dart']);
      expect(shard(f, 2, 4), ['test/b_test.dart']);
      expect(shard(f, 3, 4), ['test/c_test.dart']);
      expect(shard(f, 4, 4), isEmpty);
    });

    test("does not mutate the caller's list", () {
      final f = ['test/b_test.dart', 'test/a_test.dart'];
      shard(f, 1, 2);
      expect(f, ['test/b_test.dart', 'test/a_test.dart']);
    });

    test('any input permutation yields identical shards', () {
      final base = [
        for (var d = 0; d < 9; d++)
          for (var i = 0; i < 3 + d; i++) 'test/f$d/x${d}_${i}_test.dart',
        'test/z_test.dart',
        'test/Z_test.dart',
      ];
      final want = [for (var i = 1; i <= 4; i++) shard(base, i, 4)];
      for (var seed = 0; seed < 5; seed++) {
        final shuffled = [...base]..shuffle(Random(seed));
        for (var i = 1; i <= 4; i++) {
          expect(shard(shuffled, i, 4), want[i - 1], reason: 'seed $seed');
        }
      }
    });

    test('order is by code unit, never locale (pinned split)', () {
      final f = [
        'test/a_test.dart',
        'test/Z_test.dart',
        'test/_x_test.dart',
        'test/B_test.dart',
      ];
      expect(shard(f, 1, 2), ['test/B_test.dart', 'test/_x_test.dart']);
      expect(shard(f, 2, 2), ['test/Z_test.dart', 'test/a_test.dart']);
    });

    test('a path listed twice is kept twice', () {
      final f = ['test/a_test.dart', 'test/a_test.dart'];
      expect([...shard(f, 1, 2), ...shard(f, 2, 2)], f);
    });
  });
}
