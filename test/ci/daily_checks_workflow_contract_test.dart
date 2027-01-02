// Phase 787 part 2 (D10-D12) — contract: `.github/workflows/daily-checks.yml`.
//
// Why a structural test: the workflow runs from `main` only, so a weakened step
// would stay green and unseen. The public log and the secret of environment
// `app-check-probe` hang on this shape; GitHub cannot limit an environment to one
// workflow file, so this test does. Detectors are pure and are also run on
// mutated copies of the real file.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The indentation-scoped YAML reader of the sibling contract test.
import 'release_aab_workflow_contract_test.dart'
    show Workflow, WorkflowStep, injectionViolations, mutate, pinViolations;

const String _kDaily = '.github/workflows/daily-checks.yml';
const String _environment = 'app-check-probe';
const String _repo = "github.repository == 'Denys-Zvarych/beautica-mobile'";
const String _secret = r'${{ secrets.BEAUTICA_GOOGLE_SERVICES_JSON_BASE64 }}';
const String _file = r'"$RUNNER_TEMP/google-services.json"';

const String _a1Run =
    'if [ "\$SELF_TEST" = "true" ]; then\n'
    './scripts/ci/app_check_probe.sh $_file daily --wrong-app\n'
    'else\n'
    './scripts/ci/app_check_probe.sh $_file daily\n'
    'fi';

/// The whole `run:` of the step `Prepare`, each line trimmed.
const String _prepareRun =
    'umask 077\n'
    'gs="\$RUNNER_TEMP/google-services.json"\n'
    'if [ -z "\$GOOGLE_SERVICES_JSON_BASE64" ] ||\n'
    "! printf '%s' \"\$GOOGLE_SERVICES_JSON_BASE64\" | base64 --decode > \"\$gs\" 2>/dev/null; then\n"
    'echo "::error::A1: setup failed (file)"\n'
    'exit 1\n'
    'fi\n'
    '# A file of another project could be green here (D11). Its output is not printed.\n'
    'if ! ./scripts/ci/check_google_services.sh "\$gs" config/env/prod.json > /dev/null 2>&1; then\n'
    'echo "::error::A1: setup failed (project)"\n'
    'exit 1\n'
    'fi';

/// GitHub ignores case in `secrets.`, `toJSON(secrets)` and environment names.
bool _has(String text, String part) =>
    text.toLowerCase().contains(part.toLowerCase());

bool _isNoise(String l) => l.trim().isEmpty || l.trim().startsWith('#');

/// The keys written at [indent] among [lines] (comments skipped).
List<String> _keys(Iterable<String> lines, int indent) => <String>[
  for (final String l in lines)
    if (!_isNoise(l) &&
        l.length - l.trimLeft().length == indent &&
        l.contains(':'))
      l.trim().split(':').first,
];

List<String> _jobKeys(Workflow w, String job) => _keys(
  w.lines
      .skip(w.jobs[job]! + 1)
      .takeWhile((String l) => _isNoise(l) || l.startsWith('    ')),
  4,
);

List<String> _stepKeys(WorkflowStep s) => _keys(s.lines, s.fieldIndent);

List<String> dailyViolations(String text) {
  final Workflow w = Workflow(text);
  final List<String> v = <String>[];
  final List<String> live = w.lines.where((String l) => !_isNoise(l)).toList();
  final String body = live.join('\n');

  // Triggers, permissions, nothing at the top level that reaches every job.
  final String on =
      RegExp(
        r'^on:\n((?:  .*\n)+)',
        multiLine: true,
      ).firstMatch('$body\n')?.group(1) ??
      '';
  final List<String> events = _keys(on.split('\n'), 2);
  if (events.join(',') != 'schedule,workflow_dispatch') {
    v.add('triggers must be exactly schedule + workflow_dispatch: $events');
  }
  if (!on.contains("- cron: '20 6 * * *'")) v.add('cron must be 20 6 * * *');
  final List<String> inputs = _keys(on.split('\n'), 6);
  if (inputs.join(',') != 'self_test_wrong_app' ||
      !on.contains('type: boolean') ||
      !on.contains('default: false')) {
    v.add('one boolean input self_test_wrong_app, default false: $inputs');
  }
  final List<String> top = _keys(w.lines, 0);
  if (top.join(',') != 'name,on,permissions,concurrency,jobs') {
    v.add('top-level keys: $top');
  }
  if (!body.contains('\npermissions:\n  contents: read\n')) {
    v.add('top-level permissions must be contents: read');
  }
  if (!body.contains(
    'concurrency:\n'
    '  group: daily-checks-\${{ github.event_name }}\n'
    '  cancel-in-progress: false',
  )) {
    v.add('concurrency group with the event name, never cancelling');
  }

  // The three forbidden forms, and nothing that turns red into green.
  for (final String form in <String>[
    r'secrets\[',
    r'toJSON\(\s*secrets',
    r'secrets:\s*inherit',
    r'continue-on-error',
    r'\|\|\s*(true|:)(\s|$)',
  ]) {
    final RegExp re = RegExp(form, caseSensitive: false);
    if (live.any(re.hasMatch)) {
      v.add('forbidden: $form');
    }
  }
  v
    ..addAll(pinViolations(text))
    ..addAll(injectionViolations(text));

  if (w.jobs.keys.join(',') != 'a1,c1') {
    return <String>[...v, 'jobs must be exactly a1, c1: ${w.jobs.keys}'];
  }
  for (final String job in w.jobs.keys) {
    final String want = job == 'a1'
        ? 'name,if,runs-on,environment,timeout-minutes,permissions,steps'
        : 'name,if,runs-on,timeout-minutes,permissions,steps';
    if (_jobKeys(w, job).join(',') != want) {
      v.add('job $job keys: ${_jobKeys(w, job)}');
    }
    if (w.jobField(job, 'name') != job.toUpperCase()) {
      v.add('job $job must be named ${job.toUpperCase()}');
    }
    if (w.jobField(job, 'if') != _repo) v.add('job $job must have if: $_repo');
    if (w.jobField(job, 'timeout-minutes') != '5') {
      v.add('job $job needs timeout-minutes: 5');
    }
    // A GitHub runner: a1 writes the secret file to its disk.
    if (w.jobField(job, 'runs-on') != 'ubuntu-24.04') {
      v.add('job $job must run on ubuntu-24.04');
    }
    final WorkflowStep checkout = w.steps(job).first;
    if (!(checkout.field('uses') ?? '').startsWith('actions/checkout@') ||
        checkout.mapping('with')['persist-credentials'] != 'false') {
      v.add('job $job: checkout with persist-credentials: false first');
    }
    // `ref:` or `repository:` would run another script next to the secret.
    if (checkout.mapping('with').keys.join(',') != 'persist-credentials') {
      v.add('job $job: checkout takes only persist-credentials');
    }
  }
  if ('permissions:\n      contents: read\n    steps:'
          .allMatches(body)
          .length !=
      2) {
    v.add('both jobs need permissions: contents: read only');
  }

  // a1: one secret in one step, the probe in daily mode, the file removed.
  if (w.jobField('a1', 'environment') != _environment) {
    v.add('a1 must use environment $_environment');
  }
  if (live.where((String l) => _has(l, 'secrets.')).length != 1) {
    v.add('exactly one line may read a secret');
  }
  final List<WorkflowStep> a1 = w.steps('a1');
  if (a1.length != 4) return <String>[...v, 'a1 must have four steps'];
  final WorkflowStep prepare = a1[1];
  if (_stepKeys(prepare).join(',') != 'name,env,run' ||
      prepare.mapping('env').toString() !=
          '{GOOGLE_SERVICES_JSON_BASE64: $_secret}') {
    v.add('the second step of a1 reads the one secret in its env:');
  }
  if (prepare.field('run')?.trim() != _prepareRun) {
    v.add('prepare must run exactly as written');
  }
  final WorkflowStep probe = a1[2];
  if (_stepKeys(probe).join(',') != 'name,env,run' ||
      probe.mapping('env').toString() !=
          r'{SELF_TEST: ${{ inputs.self_test_wrong_app }}}' ||
      probe.field('run')?.trim() != _a1Run) {
    v.add('a1 must run the probe in daily mode, exactly as written');
  }
  final WorkflowStep remove = a1[3];
  if (remove.field('if') != 'always()' ||
      remove.field('run')?.trim() != 'rm -f $_file') {
    v.add('a1 must end with removing the file, if: always()');
  }

  // c1: no environment, no secret, one call.
  final List<WorkflowStep> c1 = w.steps('c1');
  if (c1.length != 2 ||
      _stepKeys(c1.last).join(',') != 'name,run' ||
      c1.last.field('run')?.trim() != './scripts/ci/api_certificate_probe.sh') {
    v.add('c1 must run exactly api_certificate_probe.sh without arguments');
  }
  return v;
}

/// D11: only daily-checks.yml may name the environment, and only job `apk` of
/// pr-validate.yml may make an environment name from an expression.
List<String> environmentViolations(Map<String, String> files) {
  final List<String> v = <String>[];
  files.forEach((String path, String text) {
    final bool daily = path.endsWith('/daily-checks.yml');
    if (!daily && _has(text, _environment)) {
      v.add('$path names $_environment');
    }
    final Workflow w = Workflow(text);
    for (final String job in w.jobs.keys) {
      String? env = w.jobField(job, 'environment');
      if (env == null) continue;
      if (env.isEmpty) {
        // Mapping form: `environment:` + `name:`.
        env = w.lines
            .skip(w.jobs[job]! + 1)
            .skipWhile((String l) => l.trim() != 'environment:')
            .skip(1)
            .takeWhile((String l) => l.startsWith('      '))
            .join(' ');
      }
      if (env.contains(r'${{') &&
          !(path.endsWith('/pr-validate.yml') && job == 'apk')) {
        v.add('$path job $job: environment made by an expression');
      }
    }
  });
  return v;
}

Map<String, String> _yamlFiles() => <String, String>{
  for (final File f
      in Directory('.github')
          .listSync(recursive: true)
          .whereType<File>()
          .where(
            (File f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml'),
          ))
    f.path: f.readAsStringSync(),
};

void main() {
  late String wf;
  late Map<String, String> files;

  setUpAll(() {
    wf = File(_kDaily).readAsStringSync();
    files = _yamlFiles();
  });

  group('daily-checks.yml contract (real files)', () {
    test('triggers, jobs, secret, modes and cleanup are as decided', () {
      expect(dailyViolations(wf), isEmpty);
    });
    test('no other workflow names app-check-probe', () {
      expect(files.keys, contains(_kDaily));
      expect(files.length, greaterThan(5));
      expect(environmentViolations(files), isEmpty);
    });
  });

  group('detectors fail on mutated copies', () {
    void mutated(String name, String from, String to) {
      test(name, () {
        expect(dailyViolations(mutate(wf, from, to)), isNotEmpty);
      });
    }

    mutated('pull_request trigger', 'on:\n', 'on:\n  pull_request:\n');
    mutated(
      'a free text input',
      '      self_test_wrong_app:\n',
      '      app_id:\n        type: string\n      self_test_wrong_app:\n',
    );
    mutated('no repository condition', '    if: $_repo\n', '');
    mutated(
      'write permission',
      '    permissions:\n      contents: read\n',
      '    permissions:\n      contents: write\n',
    );
    mutated('no time limit', '    timeout-minutes: 5\n', '');
    mutated(
      'a1 on another runner',
      '    runs-on: ubuntu-24.04\n    environment:',
      '    runs-on: self-hosted\n    environment:',
    );
    mutated(
      'a1 checks out another ref',
      'persist-credentials: false\n\n      - name: Prepare',
      'persist-credentials: false\n          ref: dev\n\n      - name: Prepare',
    );
    mutated(
      'another environment',
      'environment: $_environment',
      'environment: ci-trusted-secrets',
    );
    mutated(
      'c1 in an environment',
      '  c1:\n    name: C1\n',
      '  c1:\n    name: C1\n    environment: $_environment\n',
    );
    mutated(
      'a second secret in a1',
      '          GOOGLE_SERVICES_JSON_BASE64: $_secret\n',
      '          GOOGLE_SERVICES_JSON_BASE64: $_secret\n'
          '          OTHER: \${{ secrets.OTHER }}\n',
    );
    mutated(
      'the daily job in release mode',
      '$_file daily\n          fi',
      '$_file release\n          fi',
    );
    mutated(
      'the probe neutralised',
      '$_file daily\n          fi',
      '$_file daily || true\n          fi',
    );
    mutated('the file stays', '        if: always()\n', '');
    mutated(
      'project check output printed',
      ' > /dev/null 2>&1; then',
      '; then',
    );
    mutated(
      'unpinned checkout',
      'actions/checkout@34e114876b0b11c390a56381ad16ebd13914f8d5  # v4',
      'actions/checkout@v4',
    );
    mutated(
      'token kept by checkout',
      'persist-credentials: false',
      'persist-credentials: true',
    );
    mutated(
      'expression in run:',
      'run: ./scripts/ci/api_certificate_probe.sh',
      'run: ./scripts/ci/api_certificate_probe.sh \${{ github.ref }}',
    );
    mutated(
      'job continue-on-error',
      '  c1:\n    name: C1\n',
      '  c1:\n    name: C1\n    continue-on-error: true\n',
    );
    mutated(
      'every secret inherited',
      '  c1:\n    name: C1\n',
      '  c1:\n    name: C1\n    secrets: inherit\n',
    );

    mutated(
      'prepare: an exit 1 removed',
      'setup failed (file)"\n            exit 1\n',
      'setup failed (file)"\n',
    );
    mutated(
      'prepare: the file printed',
      '            echo "::error::A1: setup failed (project)"\n',
      '            jq . "\$gs"\n'
          '            echo "::error::A1: setup failed (project)"\n',
    );

    // Each of these is caught by one detector only; its message proves which.
    void caseless(String name, String with_, String message) {
      test(name, () {
        final String copy = mutate(wf, '  c1:\n', '  c1:\n    # mutated\n')
            .replaceFirst(
              'persist-credentials: false\n\n      - name: C1',
              'persist-credentials: false\n          token: $with_\n\n'
                  '      - name: C1',
            );
        expect(dailyViolations(copy), contains(contains(message)));
      });
    }

    caseless(
      'a second secret, other case',
      r'${{ SECRETS.OTHER }}',
      'exactly one line may read a secret',
    );
    caseless(
      'every secret at once, other case',
      r'${{ ToJson(Secrets) }}',
      r'forbidden: toJSON',
    );

    test('another workflow names the environment in another case', () {
      expect(
        environmentViolations(<String, String>{
          '.github/workflows/other.yml':
              'jobs:\n  x:\n    environment: App-Check-Probe\n',
        }),
        isNotEmpty,
      );
    });

    test('another workflow names the environment', () {
      expect(
        environmentViolations(<String, String>{
          ...files,
          '.github/workflows/other.yaml':
              'jobs:\n  x:\n    environment: $_environment\n',
        }),
        isNotEmpty,
      );
    });
    test('another workflow builds an environment name', () {
      expect(
        environmentViolations(<String, String>{
          '.github/workflows/other.yml':
              'jobs:\n  x:\n    environment:\n      name: \${{ vars.E }}\n',
        }),
        isNotEmpty,
      );
    });
  });
}
