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
  late YamlMap jobs;
  setUpAll(() {
    if (!env.haveWf) return;
    jobs = env.jobs;
  });

  // Phase 402 D14 + security review: the CI-paths guard is base-owned like the
  // planner/selector; the PR copy NEVER runs (bootstrap forces full instead).
  // 596 / 603: a Gradle dependency 429 (Maven Central) killed `apk`
  // (:add_2_calendar:lintVitalAnalyzeRelease); every job that runs Gradle applies
  // the retry hardening through ONE composite, before its first Gradle command.
  group('every Gradle job applies the network retry', () {
    const retryUses = './.github/actions/gradle-network-retry';
    final gradleCmd = RegExp(
      r'flutter build apk|gradlew|bash "?\S*prebuild_it_apk\.sh|patrol (build|test)|'
      r'flutter drive',
    );

    String stepText(YamlMap s) =>
        '${s['run'] ?? ''}\n${(s['with'] is YamlMap) ? (s['with'] as YamlMap)['script'] ?? '' : ''}';

    test('composite holds the locked values once', () {
      final f = File(
        p.join(
          wfFile.parent.parent.path,
          'actions',
          'gradle-network-retry',
          'action.yml',
        ),
      );
      expect(f.existsSync(), isTrue);
      final src = f.readAsStringSync();
      expect(src, contains('>>~/.gradle/gradle.properties'));
      expect(
        src,
        contains(
          "'systemProp.org.gradle.internal.network.retry.max.attempts=6'",
        ),
      );
      expect(
        src,
        contains(
          "'systemProp.org.gradle.internal.network.retry.initial.backOff=2000'",
        ),
      );
    });

    test(
      'jobs running flutter build apk / gradlew / the APK prebuild / '
      'patrol / flutter drive call it first (and the set is non-trivial)',
      () {
        final gradleJobs = <String>[];
        for (final e in jobs.entries) {
          final steps =
              ((e.value as YamlMap)['steps'] as YamlList?)?.cast<YamlMap>() ??
              const <YamlMap>[];
          final first = steps.indexWhere(
            (s) => gradleCmd.hasMatch(stepText(s)),
          );
          if (first < 0) continue;
          gradleJobs.add(e.key as String);
          final retry = steps.indexWhere((s) => s['uses'] == retryUses);
          expect(
            retry,
            greaterThanOrEqualTo(0),
            reason: '${e.key}: no retry hardening',
          );
          expect(
            retry,
            lessThan(first),
            reason: '${e.key}: retry after the first Gradle step',
          );
        }
        expect(
          gradleJobs,
          containsAll([
            'apk',
            'integration',
            'integration-shard',
            'integration-profile',
            'patrol',
          ]),
        );
      },
    );

    test('nightly.yml runs no Gradle', () {
      final nf = File(p.join(wfFile.parent.path, 'nightly.yml'));
      if (nf.existsSync()) {
        expect(gradleCmd.hasMatch(nf.readAsStringSync()), isFalse);
      }
    });
  }, skip: skip);
}
