// Phase 692 R17: the workflow rules a security review relies on.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

final _dir = p.normalize(
  p.join(Directory.current.path, '..', '..', '..', '.github', 'workflows'),
);
YamlMap _load(String name, [String? override]) =>
    loadYaml(
          File(
            Platform.environment[override] ?? p.join(_dir, name),
          ).readAsStringSync(),
        )
        as YamlMap;

final _pr = _load('pr-validate.yml', 'CI_WORKFLOW');
final _jobs = (_pr['jobs'] as YamlMap).cast<String, YamlMap>();
final _night = (_load('nightly.yml', 'CI_NIGHTLY')['jobs'] as YamlMap)
    .cast<String, YamlMap>();
const _notPr = "github.event_name != 'pull_request'";

List<YamlMap> _steps(YamlMap job) =>
    ((job['steps'] ?? YamlList()) as YamlList).cast<YamlMap>().toList();
bool _secret(Object? node) =>
    jsonEncode(node).contains(RegExp(r'secrets\s*[.\[]'));
List<String> _writes(Object? permissions) => permissions is YamlMap
    ? [
        for (final e in permissions.entries)
          if (e.value == 'write') '${e.key}',
      ]
    : [if (permissions == 'write-all') 'write-all'];

void main() {
  test('the keystore lives under the runner temp dir and always goes', () {
    var seen = 0;
    for (final job in _jobs.values) {
      final text = jsonEncode(job);
      if (!text.contains('.jks')) continue;
      seen++;
      final inTemp = RegExp(
        r'(\$RUNNER_TEMP|\$\{\{ runner\.temp \}\})/beautica-release\.jks',
      );
      expect(inTemp.allMatches(text).length, '.jks'.allMatches(text).length);
      final steps = _steps(job);
      final cleanup = steps.indexWhere(
        (s) =>
            s['if'] == 'always()' &&
            '${s['run']}'.contains(
              r'rm -f "$RUNNER_TEMP/beautica-release.jks"',
            ),
      );
      final lastUse = steps.lastIndexWhere(
        (s) => _secret(s) && jsonEncode(s).contains('KEY'),
      );
      expect(cleanup, greaterThan(lastUse));
    }
    expect(seen, 1);
  });

  test('every secret is behind != pull_request (step and environment)', () {
    var steps = 0;
    for (final MapEntry(key: name, value: job) in _jobs.entries) {
      final outside = {...job}..remove('steps');
      expect(_secret(outside), isFalse, reason: '$name: job-level secret');
      expect(outside['secrets'], isNull, reason: '$name: secrets: inherit');
      if (job['environment'] case final env?) {
        expect('$env', contains('($_notPr &&'), reason: name);
      }
      for (final s in _steps(job).where(_secret)) {
        steps++;
        expect('${s['if']}', startsWith('$_notPr &&'), reason: name);
        expect('${s['if']}', isNot(contains('||')), reason: name);
      }
    }
    expect(steps, greaterThan(0));
  });

  test('nightly: write scopes sit on their own GitHub-hosted jobs only', () {
    final top = _load('nightly.yml', 'CI_NIGHTLY')['permissions'];
    expect(_writes(top), isEmpty);
    expect(
      {
        for (final e in _night.entries)
          if (_writes(e.value['permissions']).isNotEmpty)
            e.key: _writes(e.value['permissions']).join(' '),
      },
      {'dispatch': 'actions', 'report': 'issues'},
    );
    for (final job in _night.values) {
      expect(job['runs-on'], 'ubuntu-latest');
    }
  });

  test('both Patrol attempts run am monitor, held open until the run ends', () {
    final yml = File(
      '../../../.github/workflows/pr-validate.yml',
    ).readAsStringSync();
    // After the sentinel is removed: a stale one would end it at once.
    final attempts = RegExp(
      r'rm -f /tmp/patrol_approve_done[^\n]*\n[^\n]*set-app-links[^\n]*\n'
      r'[^\n]*#[^\n]*\n\s*'
      r'\( \( while \[ ! -f /tmp/patrol_approve_done \]; do sleep 1; done \) '
      r'\| adb shell am monitor -k -s; echo "am monitor ended" \) '
      r'>> /tmp/patrol_approve\.log 2>&1 &\n',
    );
    expect(attempts.allMatches(yml), hasLength(2));
    // Dialogs off would kill through the crash path, taking our activity too.
    expect(yml, isNot(contains('hide_error_dialogs')));
  });

  test('concurrency: only pull_request cancels; dev pushes never share', () {
    final c = _pr['concurrency'] as YamlMap;
    expect(
      '${c['cancel-in-progress']}',
      "\${{ github.event_name == 'pull_request' }}",
    );
    expect(
      '${c['group']}'.replaceAll(RegExp(r'\s+'), ' ').trim(),
      r'pr-validate-${{ github.event.pull_request.number || github.ref }}-'
      r'${{ github.event_name }}${{ '
      "(github.event.action == 'labeled' && "
      "github.event.label.name != 'full-ci' && "
      "github.event.label.name != 'run-patrol' && '-noop') || "
      "((github.event_name == 'workflow_dispatch' || "
      "(github.event_name == 'push' && github.ref == 'refs/heads/dev')) && "
      "format('-{0}', github.run_id)) || '' }}",
    );
  });

  test('every Gradle job runs gradle-network-retry before Gradle', () {
    final gradle = RegExp(
      r'flutter (build (apk|appbundle)|drive)|prebuild_it_apk|patrol build|gradlew',
    );
    final found = <String>[];
    for (final MapEntry(key: name, value: job) in _jobs.entries) {
      final steps = _steps(job);
      final first = steps.indexWhere(
        (s) =>
            gradle.hasMatch('${s['run']} ${(s['with'] as YamlMap?)?.values}'),
      );
      if (first < 0) continue;
      found.add(name);
      final retry = steps.indexWhere(
        (s) => s['uses'] == './.github/actions/gradle-network-retry',
      );
      expect(retry, inInclusiveRange(0, first - 1), reason: name);
    }
    expect(found, [
      'apk',
      'integration-shard',
      'integration-profile',
      'patrol',
    ]);
  });
}
