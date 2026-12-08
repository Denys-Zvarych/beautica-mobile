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

    // 429 on Maven Central is a hard error (no fall-through to the next repo):
    // the composite writes an init script that puts Google's Maven Central
    // mirror ahead of every repository list. CI only; android/ is untouched.
    test(
      'composite writes the init script with the mirror before Maven Central',
      () {
        final src = File(
          p.join(
            wfFile.parent.parent.path,
            'actions',
            'gradle-network-retry',
            'action.yml',
          ),
        ).readAsStringSync();
        expect(src, contains('~/.gradle/init.d/'));
        expect(src, contains('.init.gradle'));
        const mirror =
            'https://maven-central.storage-download.googleapis.com/maven2/';
        expect(src, contains(mirror));
        final mirrorAt = src.indexOf(mirror);
        // The init script is the only place the mirror is named; Maven Central
        // itself must never be listed ahead of it.
        final central = src.indexOf('mavenCentral()');
        expect(
          central < 0 || mirrorAt < central,
          isTrue,
          reason: 'mirror must precede mavenCentral()',
        );
        // Structural ordering: one helper inserts the mirror at index 0, and it is
        // applied to each of the three repository containers.
        expect(src, contains('repos.add(0, mirror)'));
        expect(src, contains('repos.remove(mirror)'));
        expect(
          src,
          contains('prependMirror(settings.pluginManagement.repositories)'),
        );
        expect(src, contains('prependMirror(repositories)'));
        expect(src, contains('prependMirror(buildscript.repositories)'));
        expect(
          src,
          contains(
            'prependMirror(settings.dependencyResolutionManagement.repositories)',
          ),
        );
        expect(src, contains('mode != RepositoriesMode.FAIL_ON_PROJECT_REPOS'));
        expect(src, isNot(contains('addMirror')));
        // Google-owned groups skip the mirror (resolve from google() as before):
        // the exclude filter must name each of them.
        final filter = RegExp(
          r"content\s*\{\s*excludeGroupByRegex\('([^']*)'\)\s*\}",
        ).firstMatch(src);
        expect(filter, isNotNull, reason: 'mirror needs an exclude filter');
        final pattern = filter!.group(1)!;
        for (final g in [
          'androidx',
          'com\\\\.android',
          'com\\\\.google\\\\.android',
          'com\\\\.google\\\\.firebase',
          'com\\\\.google\\\\.gms',
          'io\\\\.flutter',
        ]) {
          expect(pattern, contains(g), reason: 'filter must exclude $g');
        }
        // No bare com.google catch-all: guava, protobuf, errorprone ... exist only
        // on Maven Central and must come from the mirror (429 hardening).
        expect(
          pattern,
          isNot(contains('com\\\\.google(')),
          reason: 'bare com.google catch-all sends Central-only artifacts '
              'straight to repo.maven.apache.org',
        );
        // google() stays untouched.
        expect(src, isNot(contains('google()')));
      },
    );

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
