import 'dart:io';

import 'package:test/test.dart';

import '../bin/gen_integration_entry.dart' show costWeights, testWidgetsCount;
import '../lib/shard.dart';

/// Phase 692 D4: files are dealt heaviest first, by their weight.
void main() {
  group('shard() longest-first greedy', () {
    // 7,6,5,4,3,2 over 2 shards, by hand: 7->A 6->B 5->B(11) 4->A(11)
    // 3->A(14, tie goes to the LOWEST shard) 2->B(13).
    final w = {
      for (final n in [7, 6, 5, 4, 3, 2]) 'test/g${n}_test.dart': n,
    };
    final files = w.keys.toList();

    test('pinned split: heaviest first, least-loaded shard, tie -> lowest', () {
      expect(shard(files, 1, 2, weights: w), [
        'test/g3_test.dart',
        'test/g4_test.dart',
        'test/g7_test.dart',
      ]);
      expect(shard(files, 2, 2, weights: w), [
        'test/g2_test.dart',
        'test/g5_test.dart',
        'test/g6_test.dart',
      ]);
    });

    test('union == input, disjoint, any input order, repeatable, sorted', () {
      final all = [
        for (var d = 0; d < 9; d++)
          for (var i = 0; i < 4 + d; i++) 'test/d$d/s${d}_${i}_test.dart',
      ];
      final wt = {
        for (var i = 0; i < all.length; i++) all[i]: 1 + (i * 37) % 11,
      };
      for (final n in [1, 2, 3, 6, 12]) {
        final parts = [
          for (var i = 1; i <= n; i++) shard(all, i, n, weights: wt),
        ];
        expect(parts.expand((x) => x).toList()..sort(), [...all]..sort());
        expect(parts.expand((x) => x).toSet(), hasLength(all.length));
        for (var i = 1; i <= n; i++) {
          expect(shard(all.reversed.toList(), i, n, weights: wt), parts[i - 1]);
          expect(parts[i - 1], [...parts[i - 1]]..sort());
          expect(parts[i - 1], isNotEmpty);
        }
      }
    });

    test('equal weights tie-break by path, so equal weights == no weights', () {
      final all = [for (var i = 0; i < 23; i++) 'test/x${i}_test.dart'];
      final ones = {for (final f in all) f: 5};
      for (var i = 1; i <= 4; i++) {
        expect(shard(all, i, 4, weights: ones), shard(all, i, 4));
      }
    });

    test('missing, zero and negative weights count as 1', () {
      final f = ['test/a_test.dart', 'test/b_test.dart', 'test/c_test.dart'];
      final plain = [for (var i = 1; i <= 2; i++) shard(f, i, 2)];
      expect([
        for (var i = 1; i <= 2; i++)
          shard(
            f,
            i,
            2,
            weights: {'test/a_test.dart': 0, 'test/b_test.dart': -9},
          ),
      ], plain);
    });

    test('at least as many files as shards: no shard is empty', () {
      for (var n = 1; n <= 12; n++) {
        for (var c = n; c <= n + 6; c++) {
          final all = [for (var i = 0; i < c; i++) 'test/e${i}_test.dart'];
          final wt = {all.first: 1 << 30};
          for (var i = 1; i <= n; i++) {
            expect(shard(all, i, n, weights: wt), isNotEmpty);
          }
        }
      }
    });
  });

  group('costWeights (flows whose testWidgets count hides their cost)', () {
    test('each names an existing flow and outweighs its own count', () {
      expect(costWeights, isNotEmpty);
      for (final e in costWeights.entries) {
        final flow = File('../../../${e.key}');
        expect(flow.existsSync(), isTrue, reason: e.key);
        expect(
          e.value,
          greaterThan(testWidgetsCount(flow.readAsStringSync())),
          reason: e.key,
        );
      }
    });

    test('an override moves load off the heavy flow\'s shard', () {
      final w = {'test/slow_test.dart': 20, 'test/b_test.dart': 9};
      final f = [...w.keys, 'test/c_test.dart', 'test/d_test.dart'];
      expect(shard(f, 1, 2, weights: w), ['test/slow_test.dart']);
    });
  });
}
