/// Linux only (phase 659 R48): execs the linux-ci-only it_diag/run_it_attempt/run_host_flow scripts (R3), which are
/// GNU-only by design. CI runs it in the Linux `analyze` job; a macOS `dart test` must skip it.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../bin/gen_integration_entry.dart' show costWeights, testWidgetsCount;

/// Phase 401 audit cycles 1 + 4: behaviour of the base-owned
/// `run_it_attempt.sh` the workflow runs from `trusted/` (S5 / P3 / P5 / P7,
/// selected-flow attempts).
///
/// Cycle 4 (SEC LOW): pass/fail is judged from the host-side JSON test
/// protocol (`--file-reporter json:`), never from stdout, which a test's
/// print() can forge. The streams below are built by [_Stream] in the exact
/// event shapes of a REAL report (test/fixtures/unit_events_real.json, pinned
/// key-for-key by the first test).
void main() {
  final ci = p.normalize(p.join(Directory.current.path, '..'));
  final attempt = p.join(ci, 'run_it_attempt.sh');
  final have = File(attempt).existsSync();
  final skip = have ? false : 'tool/ci/run_it_attempt.sh not found';

  group('run_it_attempt.sh', () {
    late Directory w;
    late File entry;
    late String out; // GITHUB_OUTPUT
    setUp(() {
      w = Directory.systemTemp.createTempSync('it_attempt_');
      Directory(p.join(w.path, 'bin')).createSync();
      // Stand-in `flutter`: records argv, copies $FAKE_EVENTS to the path of
      // its --file-reporter=json:<file> (when set), prints $FAKE_LOG, exits
      // $FAKE_RC (or sleeps).
      _exe(p.join(w.path, 'bin', 'flutter'), '''#!/bin/bash
if [ -n "\${FAKE_SLEEP:-}" ]; then exec sleep "\$FAKE_SLEEP"; fi
echo "\$@" >> "${w.path}/flutter_args"
dest=""
for a in "\$@"; do
  case "\$a" in --file-reporter=json:*) dest="\${a#--file-reporter=json:}" ;; esac
done
if [ -n "\${FAKE_EVENTS:-}" ] && [ -n "\$dest" ]; then cp "\$FAKE_EVENTS" "\$dest"; fi
cat "\$FAKE_LOG"
exit "\${FAKE_RC:-0}"
''');
      // Stand-in `timeout`: records its bound argument, then runs the command.
      Directory(p.join(w.path, 'tbin')).createSync();
      _exe(p.join(w.path, 'tbin', 'timeout'), '''#!/bin/bash
# F3: parse like coreutils timeout: options (-s/-k take a value), then the
# first non-option is the DURATION, the rest is the command.
while [ \$# -gt 0 ]; do
  case "\$1" in
    -s|-k) shift 2 ;;
    -*) shift ;;
    *) break ;;
  esac
done
echo "\$1" >> "${w.path}/timeout_args"
shift
exec "\$@"
''');
      entry = File(p.join(w.path, 'ci_selected_tests.dart'))
        ..writeAsStringSync(
          "void main() {\n  group('master_archive_flow', a.main);\n"
          "  group('notification_bell_flow', b.main);\n}\n",
        );
      out = p.join(w.path, 'gh_output');
      File(out).writeAsStringSync('');
    });
    tearDown(() => w.deleteSync(recursive: true));

    /// Runs one attempt. [events] is the JSON stream the stand-in flutter
    /// writes (null = it writes no file at all); [log] is its stdout.
    ProcessResult run(
      String? events, {
      String log = '',
      int rc = 0,
      String bound = '900',
      Map<String, String> env = const {},
      bool fakeTimeout = true,
      String? label,
    }) {
      final lf = File(p.join(w.path, 'fake.log'))..writeAsStringSync(log);
      final environment = {
        'PATH':
            '${fakeTimeout ? p.join(w.path, 'tbin') : ''}:${p.join(w.path, 'bin')}:${Platform.environment['PATH']}',
        'FLUTTER': p.join(w.path, 'bin', 'flutter'),
        'FAKE_LOG': lf.path,
        'FAKE_RC': '$rc',
        'GITHUB_OUTPUT': out,
        ...env,
      };
      if (events != null) {
        final ef = File(p.join(w.path, 'fake_events.json'))
          ..writeAsStringSync(events);
        environment['FAKE_EVENTS'] = ef.path;
      }
      return Process.runSync(
        'bash',
        [
          attempt,
          entry.path,
          p.join(w.path, 'selected.log'),
          bound,
          p.join(w.path, 'state'),
          ?label,
        ],
        environment: environment,
        includeParentEnvironment: false,
      );
    }

    String gh() => File(out).readAsStringSync();
    String text(ProcessResult r) => '${r.stdout}${r.stderr}';
    File failset() => File(p.join(w.path, 'state', 'failset'));

    // A real github-reporter log (job 114260709916, pr-validate run
    // 38068424570), used as the human stdout the script must NOT judge.
    final realPassLog = _fixture('integration_log_pass.txt');
    const flows = {
      'master_archive_flow': [_T.ok, _T.ok, _T.ok],
      'notification_bell_flow': [_T.ok, _T.ok],
    };
    final pass = _Stream(flows).build();

    test('the JSON builder emits the exact event shapes of a REAL report '
        '(key-for-key against test/fixtures/unit_events_real.json)', () {
      Map<String, Set<String>> shapes(String src) {
        final m = <String, Set<String>>{};
        for (final l in const LineSplitter().convert(src)) {
          final e = jsonDecode(l) as Map<String, dynamic>;
          final t = e['type'] as String;
          final inner = e['group'] ?? e['test'] ?? e['suite'];
          m.putIfAbsent(t, () => {}).addAll([
            ...e.keys,
            if (inner is Map) ...inner.keys.map((k) => '$t.$k'),
          ]);
        }
        return m;
      }

      final real = shapes(_fixture('unit_events_real.json'));
      final mine = shapes(
        _Stream(
          {
            'g': [_T.ok, _T.skip],
          },
          prints: const ['x'],
        ).build(),
      );
      for (final t in ['start', 'suite', 'group', 'testStart', 'testDone']) {
        expect(mine[t], real[t], reason: 'event type $t');
      }
      expect(mine['allSuites'], real['allSuites']);
      expect(mine['done'], real['done']);
    });

    test('the run is pinned to the github reporter + a JSON file reporter in '
        'the state dir; NO --dart-define (audit 4: the nonce is gone)', () {
      run(pass);
      final args = File(p.join(w.path, 'flutter_args')).readAsStringSync();
      expect(args, startsWith('test --'), reason: 'subcommand is argv[1]');
      expect(args, contains('--no-enable-impeller'));
      expect(args, contains('--reporter=github'));
      expect(
        args,
        contains('--file-reporter=json:${p.join(w.path, 'state')}/events.json'),
      );
      expect(args, isNot(contains('--dart-define')));
      expect(args, isNot(contains('NONCE')));
    });

    test('all groups fully pass -> pass (rc irrelevant: the emulator-teardown '
        'flake exits non-zero after a real pass)', () {
      for (final rc in [0, 1]) {
        final r = run(pass, rc: rc);
        expect(r.exitCode, 0, reason: text(r));
        expect(text(r), contains('SELECTED FLOWS: All 2 groups ran'));
      }
    });

    test('teardown flake: every testDone present but NO `done` event -> pass '
        '(and `done` success=false with no failing test -> pass)', () {
      expect(run(_Stream(flows, done: null).build()).exitCode, 0);
      final r = run(_Stream(flows, done: false).build(), rc: 1);
      expect(r.exitCode, 0, reason: text(r));
    });

    test('crash mid-group: fewer success testDone than the group testCount '
        '-> FAIL naming the group (the group event is declared up front)', () {
      final r = run(
        _Stream({
          'master_archive_flow': [_T.ok, _T.ok, _T.ok],
          'notification_bell_flow': [_T.ok, _T.missing],
        }, done: null).build(),
        rc: 1,
      );
      expect(r.exitCode, 1, reason: text(r));
      expect(text(r), contains('notification_bell_flow: 1 passed'));
      expect(text(r), contains('of 2 declared'));
      expect(text(r), isNot(contains('master_archive_flow:')));
    });

    test('a selected group that never started (no tests) -> FAIL', () {
      final r = run(
        _Stream({
          'master_archive_flow': [_T.ok, _T.ok, _T.ok],
          'notification_bell_flow': [_T.missing, _T.missing],
        }, done: null).build(),
      );
      expect(r.exitCode, 1, reason: text(r));
      expect(text(r), contains('notification_bell_flow: 0 passed'));
    });

    test('a selected group absent from the stream entirely -> FAIL', () {
      final r = run(
        _Stream({
          'master_archive_flow': [_T.ok],
        }).build(),
      );
      expect(r.exitCode, 1, reason: text(r));
      expect(text(r), contains('notification_bell_flow: 0 top-level group'));
    });

    test('S5: a group name is matched whole (a prefix of a real group must '
        'not count), and only as a TOP-LEVEL group', () {
      entry.writeAsStringSync("  group('master_archive', a.main);\n");
      expect(run(pass).exitCode, 1);
      // a NESTED group that merely has the wanted name does not count
      entry.writeAsStringSync("  group('inner', a.main);\n");
      final nested = _Stream({
        'master_archive_flow': [_T.ok, _T.ok],
      }, nestedGroup: 'inner').build();
      expect(run(nested).exitCode, 1);
    });

    test('a forged DUPLICATE top-level group of the same name (testCount 0) '
        'is ambiguous -> FAIL', () {
      final r = run(
        _Stream(flows, extraTopGroup: 'notification_bell_flow').build(),
      );
      expect(r.exitCode, 1, reason: text(r));
      expect(text(r), contains('2 top-level group'));
    });

    test('hidden (setUpAll)/(tearDownAll) pseudo-tests are not group tests: '
        'a setUpAll group with all declared tests ok passes', () {
      final r = run(
        _Stream(
          {
            'master_archive_flow': [_T.ok, _T.ok, _T.ok],
            'notification_bell_flow': [_T.ok, _T.ok],
          },
          pseudoTestFlows: {'master_archive_flow', 'notification_bell_flow'},
        ).build(),
      );
      expect(r.exitCode, 0, reason: text(r));
    });

    test('a hidden test with ANY name (not only (setUpAll)/(tearDownAll)) is '
        'not a group test: group with N ok declared tests passes', () {
      final r = run(
        _Stream(
          {
            'master_archive_flow': [_T.ok, _T.ok, _T.ok],
            'notification_bell_flow': [_T.ok, _T.ok],
          },
          pseudoTestFlows: {'master_archive_flow', 'notification_bell_flow'},
          pseudoName: 'some hidden helper',
        ).build(),
      );
      expect(r.exitCode, 0, reason: text(r));
    });

    test('with (setUpAll) present a declared test that never started still '
        'FAILS (pseudo-tests must not mask the shortfall)', () {
      final r = run(
        _Stream(
          {
            'master_archive_flow': [_T.ok, _T.missing],
            'notification_bell_flow': [_T.ok],
          },
          pseudoTestFlows: {'master_archive_flow'},
        ).build(),
      );
      expect(r.exitCode, 1, reason: text(r));
    });

    test('with pseudo-tests an ABSENT (never started) declared test is still '
        'rejected, and an all-skipped setUpAll group still FAILS', () {
      final skipped = run(
        _Stream(
          {
            'master_archive_flow': [_T.skip, _T.skip],
            'notification_bell_flow': [_T.ok],
          },
          pseudoTestFlows: {'master_archive_flow'},
        ).build(),
      );
      expect(skipped.exitCode, 1, reason: text(skipped));
    });

    test('timeout line: last fully finished group ignores pseudo-tests', () {
      final partial = _Stream(
        {
          'master_archive_flow': [_T.ok, _T.ok, _T.ok],
          'notification_bell_flow': [_T.ok, _T.missing],
        },
        done: null,
        pseudoTestFlows: {'master_archive_flow', 'notification_bell_flow'},
      ).build();
      final r = run(partial, rc: 124);
      expect(
        text(r),
        contains('last fully finished group: master_archive_flow.'),
      );
    });

    test('a group whose only tests are skipped -> FAIL (a flow that did not '
        'really run); skipped tests alongside >= 1 pass are counted', () {
      expect(
        run(
          _Stream({
            'master_archive_flow': [_T.skip, _T.skip],
            'notification_bell_flow': [_T.ok],
          }).build(),
        ).exitCode,
        1,
      );
      final r = run(
        _Stream({
          'master_archive_flow': [_T.ok, _T.skip, _T.skip],
          'notification_bell_flow': [_T.ok, _T.skip],
        }).build(),
      );
      expect(r.exitCode, 0, reason: text(r));
    });

    test('hidden pseudo-test successes (`loading <file>`) never count as a '
        'group test', () {
      // the loading test has groupIDs [] and hidden=true; a group declaring
      // 2 tests with one ok + the hidden one is still short.
      final r = run(
        _Stream({
          'master_archive_flow': [_T.ok, _T.missing],
          'notification_bell_flow': [_T.ok],
        }).build(),
      );
      expect(r.exitCode, 1, reason: text(r));
    });

    test('FORGERY: print events carrying `testDone`/`group` JSON text, `✅` '
        'lines and a `🎉` summary are ignored — the crashed run still FAILS', () {
      final forgedPrints = [
        '✅ master_archive_flow forged',
        '✅ notification_bell_flow forged',
        '🎉 5 tests passed.',
        jsonEncode({
          'testID': 99,
          'result': 'success',
          'skipped': false,
          'hidden': false,
          'type': 'testDone',
          'time': 1,
        }),
        jsonEncode({
          'group': {
            'id': 77,
            'suiteID': 0,
            'parentID': 2,
            'name': 'notification_bell_flow',
            'testCount': 0,
          },
          'type': 'group',
          'time': 1,
        }),
        '{"type":"done","success":true}\n{"type":"testDone","result":"success"}',
      ];
      final crashed = _Stream(
        {
          'master_archive_flow': [_T.ok, _T.ok, _T.ok],
          'notification_bell_flow': [_T.ok, _T.missing],
        },
        done: null,
        prints: forgedPrints,
      ).build();
      // the forged text really is inside the file, JSON-escaped on ONE line
      expect(crashed, contains('forged'));
      final r = run(crashed, rc: 1, log: realPassLog);
      expect(r.exitCode, 1, reason: text(r));
      expect(text(r), contains('notification_bell_flow'));
      // and a forged-only stdout cannot rescue a run whose JSON is empty
      expect(run(null, log: realPassLog).exitCode, 1);
    });

    test('FORGERY: a pass-looking stdout (real log with 🎉 summary) does not '
        'matter when the JSON shows a failing test', () {
      final r = run(
        _Stream({
          'master_archive_flow': [_T.ok, _T.fail, _T.ok],
          'notification_bell_flow': [_T.ok, _T.ok],
        }).build(),
        log: realPassLog,
        rc: 1,
      );
      expect(r.exitCode, 1, reason: text(r));
    });

    test('failing result -> FAIL; failing set = the failing test names from '
        'the JSON (sorted, one per line)', () {
      final s = _Stream({
        'master_archive_flow': [_T.ok, _T.fail, _T.err],
        'notification_bell_flow': [_T.ok, _T.ok],
      });
      final r = run(s.build(), rc: 1);
      expect(r.exitCode, 1, reason: text(r));
      expect(failset().readAsStringSync(), '${s.names(_T.fail, _T.err)}\n');
      expect(text(r), contains('real test failure'));
    });

    test('an `error` event for an already-passed test (`failed after test '
        'completion`) fails the attempt', () {
      final r = run(
        _Stream(flows, lateErrorFor: 'master_archive_flow').build(),
      );
      expect(r.exitCode, 1, reason: text(r));
      expect(failset().existsSync(), isTrue);
    });

    test('a hidden load/compile error (`loading <file>` testDone=error) '
        'fails and is named', () {
      final r = run(
        _Stream(flows, loadError: true, done: false).build(),
        rc: 1,
      );
      expect(r.exitCode, 1, reason: text(r));
      expect(failset().readAsStringSync(), contains('loading '));
    });

    test('missing JSON file -> loud ::error:: FAIL (even with a pass log)', () {
      final r = run(null, log: realPassLog);
      expect(r.exitCode, 1, reason: text(r));
      expect(
        (r.stdout as String).split('\n'),
        anyElement(startsWith('::error::JSON event stream')),
      );
      expect(text(r), contains('is missing or empty'));
    });

    test('empty JSON file -> loud ::error:: FAIL', () {
      final r = run('', log: realPassLog);
      expect(r.exitCode, 1, reason: text(r));
      expect(text(r), contains('::error::JSON event stream'));
      expect(text(r), contains('is missing or empty'));
    });

    test('garbage / non-event JSON -> loud ::error:: FAIL', () {
      for (final g in [
        'this is not json\n',
        '{"half":\n',
        '[1,2,3]\n"x"\n42\n',
        '\u0000\u0001\n',
      ]) {
        final r = run(g, log: realPassLog);
        expect(r.exitCode, 1, reason: '$g ${text(r)}');
        expect(text(r), contains('::error::JSON event stream'), reason: g);
      }
    });

    test('a stale events file of a previous attempt is never judged', () {
      expect(run(pass).exitCode, 0);
      final r = run(null); // second attempt: flutter writes nothing
      expect(r.exitCode, 1, reason: text(r));
      expect(text(r), contains('::error::JSON event stream'));
    });

    test(
      'SEC-5: `::` workflow commands in the replayed log are neutralised',
      () {
        final r = run(
          pass,
          log: '::add-mask::s3cret\n::stop-commands::tok\n  ::keep::x\n',
        );
        final lines = (r.stdout as String).split('\n');
        // INFO (security, 2026-11-06): a command after leading whitespace is
        // defused too, and to a NON-whitespace form (a runner that trims the
        // line must still not see `::`).
        final cmd = RegExp(r'^\s*::');
        expect(lines.where(cmd.hasMatch), isEmpty, reason: '$lines');
        expect(lines, contains(': :add-mask::s3cret'));
        expect(lines, contains(': :stop-commands::tok'));
        expect(lines, contains('  : :keep::x'));
        // the timeout path replays the same way
        final t = run(null, log: '::add-mask::z\n\t::add-mask::y\n', rc: 124);
        expect((t.stdout as String).split('\n').where(cmd.hasMatch), isEmpty);
      },
    );

    test('hang: timeout rc 124 -> FAIL naming the bound (even with a '
        'complete JSON)', () {
      final r = run(pass, rc: 124);
      expect(r.exitCode, 1);
      expect(text(r), matches(RegExp(r'TIMED OUT after \d+s \(bound 900s')));
    });

    // mobile-perf P1 (2026-11-06): a timeout names elapsed time + the last
    // fully finished group and says "slowness or hang", not "a HANG".
    test('timeout line: elapsed time, bound, last FULLY finished group, '
        '"Slowness or a hang"; no "treat as a HANG" claim', () {
      final partial = _Stream({
        'master_archive_flow': [_T.ok, _T.ok, _T.ok],
        'notification_bell_flow': [_T.ok, _T.missing],
      }, done: null).build();
      final r = run(partial, rc: 124);
      expect(r.exitCode, 1);
      expect(
        text(r),
        matches(
          RegExp(
            r'SELECTED FLOWS: TIMED OUT after \d+s \(bound 900s, rc=124\); '
            r'last fully finished group: master_archive_flow\. '
            r'Slowness or a hang',
          ),
        ),
      );
      expect(text(r), isNot(contains('treat 124/137 as a HANG')));
      expect(text(r), isNot(contains('far under this bound')));
      // nothing finished / no JSON at all -> `none`
      final n = run(null, rc: 137);
      expect(text(n), contains('last fully finished group: none.'));
    });

    test('P1 timeout marker: two timeouts in a row -> deterministic=true on '
        'the 2nd (attempt 3 skipped); the 1st never claims it', () {
      expect(run(null, rc: 124).exitCode, 1);
      expect(gh(), isNot(contains('deterministic')));
      expect(File(p.join(w.path, 'state', 'timedout')).existsSync(), isTrue);
      final r2 = run(null, rc: 124);
      expect(r2.exitCode, 1);
      expect(gh(), contains('deterministic=true'));
      expect(text(r2), contains('previous attempt timed out too'));
    });

    test('P1 timeout marker: any other outcome in between resets it (pass, '
        'real failure, crash, missing JSON)', () {
      final crash = _Stream({
        'master_archive_flow': [_T.ok, _T.cancel, _T.cancel],
        'notification_bell_flow': [_T.cancel, _T.cancel],
      }, done: null).build();
      final fail = _Stream({
        'master_archive_flow': [_T.ok, _T.fail, _T.ok],
        'notification_bell_flow': [_T.ok, _T.ok],
      }).build();
      for (final between in <String?>[pass, fail, crash, null]) {
        File(out).writeAsStringSync('');
        run(null, rc: 124);
        run(between, rc: 1);
        run(null, rc: 124);
        expect(gh(), isNot(contains('deterministic')), reason: '$between');
        run(pass); // reset for the next round
      }
    });

    test('P1 timeout marker: a timeout clears the real-failure memory (a '
        'failure, a timeout, the same failure is NOT deterministic)', () {
      final fail = _Stream({
        'master_archive_flow': [_T.ok, _T.fail, _T.ok],
        'notification_bell_flow': [_T.ok, _T.ok],
      }).build();
      run(fail, rc: 1);
      run(null, rc: 124);
      expect(failset().existsSync(), isFalse);
      run(fail, rc: 1);
      expect(gh(), isNot(contains('deterministic')));
    });

    test('P3: the bound is passed to timeout; garbage falls back to 1500', () {
      File(p.join(w.path, 'timeout_args')).writeAsStringSync('');
      run(pass, bound: '645');
      run(pass, bound: 'abc');
      run(pass, bound: '0');
      expect(File(p.join(w.path, 'timeout_args')).readAsLinesSync(), [
        '645',
        '1500',
        '1500',
      ]);
    });

    test(
      'P3: the bound is really enforced (real timeout, sleeping flutter)',
      () {
        final r = run(
          null,
          bound: '1',
          env: {'FAKE_SLEEP': '30'},
          fakeTimeout: false,
        );
        expect(r.exitCode, 1, reason: text(r));
        expect(text(r), contains('(bound 1s, rc='));
      },
    );

    final failing = _Stream({
      'master_archive_flow': [_T.ok, _T.fail, _T.ok],
      'notification_bell_flow': [_T.ok, _T.ok],
    });

    test('P5 (deterministic-skip): the same failing set twice -> '
        'deterministic=true on attempt 2', () {
      expect(run(failing.build(), rc: 1).exitCode, 1);
      expect(gh(), isNot(contains('deterministic')));
      final r2 = run(failing.build(), rc: 1);
      expect(r2.exitCode, 1);
      expect(gh(), contains('deterministic=true'));
    });

    test('P5: a DIFFERENT failing set is not deterministic', () {
      final other = _Stream({
        'master_archive_flow': [_T.ok, _T.ok, _T.fail],
        'notification_bell_flow': [_T.ok, _T.ok],
      });
      run(failing.build(), rc: 1);
      run(other.build(), rc: 1);
      expect(gh(), isNot(contains('deterministic')));
      // ...but the new set is remembered.
      run(other.build(), rc: 1);
      expect(gh(), contains('deterministic=true'));
    });

    test('P5: a crash / teardown flake between two identical failures resets '
        'the memory (all 3 attempts kept)', () {
      run(failing.build(), rc: 1);
      final crash = _Stream({
        'master_archive_flow': [_T.ok, _T.missing, _T.missing],
        'notification_bell_flow': [_T.missing, _T.missing],
      }, done: null).build();
      expect(run(crash, rc: 1).exitCode, 1); // flake
      run(failing.build(), rc: 1);
      expect(gh(), isNot(contains('deterministic')));
    });

    test('P5: missing JSON between two identical failures also resets', () {
      run(failing.build(), rc: 1);
      run(null, rc: 1);
      run(failing.build(), rc: 1);
      expect(gh(), isNot(contains('deterministic')));
    });

    test('P5: a failure with no nameable test never claims determinism', () {
      // error event with an unknown testID -> name falls back to `test #N`,
      // still a set; an unparseable stream clears state instead.
      run(failing.build(), rc: 1);
      run('garbage\n', rc: 1);
      run(failing.build(), rc: 1);
      expect(gh(), isNot(contains('deterministic')));
    });

    test('P5: a pass clears the memory', () {
      run(failing.build(), rc: 1);
      expect(run(pass).exitCode, 0);
      run(failing.build(), rc: 1);
      expect(gh(), isNot(contains('deterministic')));
    });

    const gradle429 =
        'Running Gradle task \'assembleStagingDebug\'...\n'
        'Gradle threw an error while downloading artifacts from the network.\n'
        "> Could not GET 'https://repo.maven.apache.org/maven2/org/jetbrains/"
        "kotlin/kotlin-stdlib/2.0.21/kotlin-stdlib-2.0.21.pom'. "
        'Received status code 429 from server: Too Many Requests\n';
    final loadFail = _Stream(flows, loadError: true, done: false);

    test('P5 (build network): a loading error + Gradle 429 download failure '
        'is retryable, not FAILED, and writes no failset', () {
      final r = run(loadFail.build(), log: gradle429, rc: 1);
      expect(r.exitCode, 1, reason: text(r));
      expect(text(r), contains('retryable'));
      expect(text(r), contains('Gradle dependency download failed'));
      expect(text(r), isNot(contains('FAILED')));
      expect(failset().existsSync(), isFalse);
      expect(gh(), isNot(contains('deterministic')));
    });

    test('P5 (build network): two identical network build failures never '
        'set deterministic (all attempts kept)', () {
      run(loadFail.build(), log: gradle429, rc: 1);
      final r2 = run(loadFail.build(), log: gradle429, rc: 1);
      expect(text(r2), contains('retryable'));
      expect(gh(), isNot(contains('deterministic')));
      // a later real compile error is still a plain FAILED, not deterministic.
      final r3 = run(loadFail.build(), log: 'Error: compile failed\n', rc: 1);
      expect(text(r3), contains('FAILED'));
      expect(gh(), isNot(contains('deterministic')));
    });

    test('P5 (build network): a network build failure with no JSON events is '
        'retryable too', () {
      final r = run(null, log: gradle429, rc: 1);
      expect(r.exitCode, 1);
      expect(text(r), contains('retryable'));
    });

    test('P5 (build network): a real compile `loading` error stays FAILED and '
        'two of them are deterministic', () {
      const compileLog =
          "lib/foo.dart:3:7: Error: Undefined name 'x'.\n"
          'Failed to build bundle.\n';
      final r1 = run(loadFail.build(), log: compileLog, rc: 1);
      expect(text(r1), contains('FAILED'));
      expect(text(r1), isNot(contains('retryable')));
      run(loadFail.build(), log: compileLog, rc: 1);
      expect(gh(), contains('deterministic=true'));
    });

    test('P5 (build network): network text in the log never hides a REAL '
        'test failure', () {
      final r = run(failing.build(), log: gradle429, rc: 1);
      expect(text(r), contains('FAILED'));
      expect(text(r), isNot(contains('retryable')));
    });

    final crashed = _Stream(
      {
        'master_archive_flow': [_T.ok, _T.ok, _T.cancel],
        'notification_bell_flow': [_T.cancel, _T.cancel],
      },
      done: false,
      cancelledTearDownAll: true,
    );

    test('P5 (cancelled): an emulator crash after test 2 (rest testDone '
        'result=error, no error event) is CRASHED/retryable, writes no '
        'failset and is never deterministic', () {
      final r1 = run(crashed.build(), rc: 1);
      expect(r1.exitCode, 1);
      expect(
        text(r1),
        contains(
          'SELECTED FLOWS: CRASHED after master_archive_flow test 1; '
          '4 tests cancelled (emulator/device loss) — retryable',
        ),
      );
      expect(text(r1), isNot(contains('a real test failure/error')));
      expect(failset().existsSync(), isFalse);
      final r2 = run(crashed.build(), rc: 1);
      expect(r2.exitCode, 1);
      expect(text(r2), contains('CRASHED after'));
      expect(gh(), isNot(contains('deterministic')));
    });

    test('P5 (cancelled): one real failure + cancelled tests -> FAILED, the '
        'failset holds ONLY the real failure', () {
      final mixed = _Stream(
        {
          'master_archive_flow': [_T.ok, _T.fail, _T.cancel],
          'notification_bell_flow': [_T.cancel, _T.cancel],
        },
        done: false,
        cancelledTearDownAll: true,
      );
      final r = run(mixed.build(), rc: 1);
      expect(r.exitCode, 1);
      expect(text(r), contains('a real test failure/error'));
      expect(text(r), isNot(contains('CRASHED')));
      expect(failset().readAsStringSync().trim(), 'master_archive_flow test 1');
      expect(mixed.names(_T.fail), 'master_archive_flow test 1');
    });

    // QA 2026-11-06: the device dies before ANY test passed (only cancelled
    // testDone events). Still CRASHED/retryable, naming `none`, never a
    // failset (a real-failure memory here would let the next identical crash
    // claim determinism and skip attempt 3).
    test('CRASHED before any test passed -> "CRASHED after none", '
        'retryable, no failset, never deterministic', () {
      final early = _Stream(
        {
          'master_archive_flow': [_T.cancel, _T.cancel, _T.cancel],
          'notification_bell_flow': [_T.cancel, _T.cancel],
        },
        done: null,
        cancelledTearDownAll: true,
      ).build();
      final r1 = run(early, rc: 1);
      expect(r1.exitCode, 1);
      expect(
        text(r1),
        contains(
          'SELECTED FLOWS: CRASHED after none; 6 tests cancelled '
          '(emulator/device loss) — retryable',
        ),
      );
      expect(failset().existsSync(), isFalse);
      expect(run(early, rc: 1).exitCode, 1);
      expect(gh(), isNot(contains('deterministic')));
    });

    test('F3: the timeout stand-in parses the bound regardless of option '
        'order', () {
      File(p.join(w.path, 'timeout_args')).writeAsStringSync('');
      final t = p.join(w.path, 'tbin', 'timeout');
      for (final args in [
        ['--signal=TERM', '--kill-after=60', '77', 'true'],
        ['-k', '60', '-s', 'TERM', '78', 'true'],
        ['79', 'true'],
      ]) {
        Process.runSync(t, args);
      }
      expect(File(p.join(w.path, 'timeout_args')).readAsLinesSync(), [
        '77',
        '78',
        '79',
      ]);
    });

    test('an entry without any group(...) line can never pass', () {
      entry.writeAsStringSync('void main() {}\n');
      expect(run(pass).exitCode, 1);
    });

    // 2026-11-06: the six full-mode part attempts run this script too
    // (all_tests_part1/2.dart, label `PART 1` / `PART 2`).
    test('parts: the 5th arg labels every verdict line (pass, crash, real '
        'failure, hang); default stays SELECTED FLOWS', () {
      final ok = run(pass, label: 'PART 1');
      expect(ok.exitCode, 0, reason: text(ok));
      expect(text(ok), contains('PART 1: All 2 groups ran'));
      expect(text(ok), isNot(contains('SELECTED FLOWS')));
      final crash = run(
        _Stream({
          'master_archive_flow': [_T.ok, _T.cancel, _T.cancel],
          'notification_bell_flow': [_T.cancel, _T.cancel],
        }, done: null).build(),
        rc: 1,
        label: 'PART 2',
      );
      expect(crash.exitCode, 1);
      expect(text(crash), contains('PART 2: CRASHED after'));
      expect(text(crash), contains('retryable'));
      final bad = run(
        _Stream({
          'master_archive_flow': [_T.ok, _T.fail, _T.ok],
          'notification_bell_flow': [_T.ok, _T.ok],
        }).build(),
        label: 'PART 2',
      );
      expect(bad.exitCode, 1);
      expect(text(bad), contains('PART 2: FAILED — a real test failure'));
      final hang = run(pass, rc: 124, label: 'PART 1');
      expect(hang.exitCode, 1);
      expect(text(hang), contains('PART 1: TIMED OUT after '));
    });

    test('parts: the label is sanitised (no workflow command / shell '
        'metacharacters reach the log); an all-junk label falls back', () {
      final r = run(pass, label: r'::stop-commands::$(x)`y`');
      expect(text(r), contains('stop-commandsxy: All 2 groups ran'));
      expect(text(r), isNot(contains('::stop')));
      final j = run(pass, label: '::');
      expect(text(j), contains('SELECTED FLOWS: All 2 groups ran'));
    });

    test('parts: a dart-format-WRAPPED group(...) over several lines is a '
        'required group like a one-line one', () {
      entry.writeAsStringSync(
        "void main() {\n  group('master_archive_flow', a.main);\n"
        "  group(\n    'notification_bell_flow',\n    b.main,\n  );\n}\n",
      );
      expect(run(pass).exitCode, 0);
      // the wrapped group is really required: absent from the stream -> FAIL
      final r = run(
        _Stream({
          'master_archive_flow': [_T.ok, _T.ok, _T.ok],
        }).build(),
      );
      expect(r.exitCode, 1, reason: text(r));
      expect(text(r), contains('notification_bell_flow: 0 top-level group'));
    });

    test('parts: a commented-out group(...) is not required', () {
      entry.writeAsStringSync(
        "void main() {\n  group('master_archive_flow', a.main);\n"
        "  group('notification_bell_flow', b.main);\n"
        "  // group('retired_flow', c.main);\n}\n",
      );
      final r = run(pass);
      expect(r.exitCode, 0, reason: text(r));
    });

    test('shards: every group of every REAL generated shard is read (8 '
        'shards of all_tests.dart)', () {
      final repo = p.normalize(p.join(ci, '..', '..'));
      for (var k = 1; k <= 8; k++) {
        final o = p.join(w.path, 'shard$k.dart');
        final g = _gen(['--shard', '$k/8', '--repo', repo, '--out', o]);
        expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
        final src = File(o).readAsStringSync();
        final declared = RegExp(r'\bgroup\(').allMatches(src).length;
        expect(declared, greaterThan(10), reason: 'shard $k');
        entry.writeAsStringSync(src);
        // Nothing in the stream -> every declared group is reported bad.
        final r = run(
          _Stream({
            'unrelated_flow': [_T.ok],
          }).build(),
          label: 'SHARD $k',
        );
        expect(r.exitCode, 1);
        final bad = RegExp(
          r'^  [A-Za-z0-9_]+: 0 top-level',
          multiLine: true,
        ).allMatches(text(r)).length;
        expect(bad, declared, reason: 'shard $k');
      }
    });

    // Phase 692 D6: no rerun of a failed test on a PR; ci-flaky in full.
    group('phase 692 D6 retries', () {
      final failing = _Stream({
        'master_archive_flow': [_T.ok, _T.fail, _T.ok],
        'notification_bell_flow': [_T.ok, _T.ok],
      }).build();
      final lost = _Stream({
        'master_archive_flow': [_T.ok, _T.cancel, _T.cancel],
        'notification_bell_flow': [_T.cancel, _T.cancel],
      }, done: null).build();
      final passing = _Stream(flows).build();
      const pr = {'IT_RETRY_FAILED': '0'};

      test('PR mode, real failure -> deterministic=true at once (no second '
          'attempt); any value but 1 means the same', () {
        for (final v in ['0', '', 'yes']) {
          Directory(p.join(w.path, 'state')).existsSync()
              ? Directory(p.join(w.path, 'state')).deleteSync(recursive: true)
              : null;
          File(out).writeAsStringSync('');
          final r = run(failing, rc: 1, env: {'IT_RETRY_FAILED': v});
          expect(r.exitCode, 1, reason: text(r));
          expect(gh(), contains('deterministic=true'), reason: 'value "$v"');
        }
      });

      test('PR mode, lost device / network build failure / hang -> a second '
          'attempt', () {
        expect(run(lost, rc: 1, env: pr).exitCode, 1);
        run(null, rc: 124, env: pr);
        run(
          null,
          rc: 1,
          env: pr,
          log: "Could not GET 'https://repo.maven.apache.org/x'",
        );
        expect(gh(), isNot(contains('deterministic')));
        final r = run(passing, env: pr);
        expect(r.exitCode, 0, reason: text(r));
        expect(text(r), isNot(contains('ci-flaky')));
      });

      test(
        'PR mode, a device-loss `error` event is a crash, not a failure; the '
        'kept events say so',
        () {
          for (final msg in [
            'Lost connection to device.',
            "adb: device 'emulator-5554' not found",
            'getIsolate: (112) Service has disappeared',
          ]) {
            File(out).writeAsStringSync('');
            final keep = p.join(w.path, 'keep', 'events.json');
            final r = run(
              _Stream(
                {
                  'master_archive_flow': [_T.ok, _T.err, _T.cancel],
                  'notification_bell_flow': [_T.cancel, _T.cancel],
                },
                done: null,
                errorText: msg,
              ).build(),
              rc: 1,
              env: {...pr, 'IT_EVENTS_KEEP': keep},
            );
            expect(text(r), contains('CRASHED after'), reason: msg);
            expect(gh(), isNot(contains('deterministic')), reason: msg);
            final kept = File(keep).readAsStringSync();
            expect(kept, contains('"deviceLost":true'), reason: msg);
            expect(kept, isNot(contains(msg)), reason: 'it-diag is public');
          }
        },
      );

      test(
        'PR mode, a real failure stays red when the device dies after it',
        () {
          final real = _Stream({
            'master_archive_flow': [_T.fail, _T.cancel, _T.cancel],
            'notification_bell_flow': [_T.cancel, _T.cancel],
          }, done: null).build();
          final late = jsonEncode({
            'testID': 0,
            'error': 'Lost connection to device.',
            'isFailure': false,
            'type': 'error',
          });
          final r = run('$real$late\n', rc: 1, env: pr);
          expect(text(r), contains('FAILED'));
          expect(gh(), contains('deterministic=true'), reason: text(r));
        },
      );

      group('PR mode, not a device loss: stays FAILED', () {
        String stream(String msg, {List<_T> after = const [_T.cancel]}) =>
            _Stream(
              {
                'master_archive_flow': [_T.ok, _T.err, ...after],
                'notification_bell_flow': [_T.cancel, _T.cancel],
              },
              done: null,
              errorText: msg,
            ).build();

        void failed(String events, String reason) {
          File(out).writeAsStringSync('');
          final keep = p.join(w.path, 'keep', 'events.json');
          final r = run(events, rc: 1, env: {...pr, 'IT_EVENTS_KEEP': keep});
          expect(text(r), contains('FAILED'), reason: reason);
          expect(gh(), contains('deterministic=true'), reason: reason);
          expect(
            File(keep).readAsStringSync(),
            isNot(contains('deviceLost')),
            reason: reason,
          );
          Directory(p.join(w.path, 'state')).deleteSync(recursive: true);
        }

        const lossText = 'Lost connection to device.';

        test('a TestFailure with the loss text', () {
          failed(
            stream(
              lossText,
            ).replaceAll('"isFailure":false', '"isFailure":true'),
            'isFailure',
          );
        });

        test('loss words later in the text, or with more after them', () {
          for (final msg in [
            'Bad state: Lost connection to device',
            'Lost connection to device banner shown',
            'Lost connection to device.\nand more',
            'error: device token missing',
            'adb: device offline banner not found',
            'getIsolate: (112) Service has disappeared from the menu',
          ]) {
            failed(stream(msg), msg);
          }
        });

        test('the loss text, then a test that passes', () {
          failed(stream(lossText, after: const [_T.ok]), 'passed after');
        });
      });

      test('PR mode, a loss text as the LAST event is retryable', () {
        final events = _Stream(
          {
            'master_archive_flow': [_T.ok, _T.err],
            'notification_bell_flow': [_T.ok],
          },
          done: null,
          errorText: 'error: no devices/emulators found',
        );
        // Moved behind every success: the last word of the attempt.
        final lines = const LineSplitter().convert(events.build());
        final at = lines.indexWhere((l) => l.contains('"type":"error"'));
        final last = [...lines]
          ..removeAt(at)
          ..add(lines[at]);
        final r = run('${last.join('\n')}\n', rc: 1, env: pr);
        expect(text(r), contains('CRASHED'), reason: text(r));
        expect(gh(), isNot(contains('deterministic')));
      });

      test('PR mode, a failed test followed by a hang is not run again', () {
        final r = run(failing, rc: 124, env: pr);
        expect(r.exitCode, 1);
        expect(gh(), contains('deterministic=true'), reason: text(r));
      });

      test('full mode: failure then pass -> green with one ci-flaky warning '
          'per failed flow', () {
        expect(run(failing, rc: 1).exitCode, 1);
        expect(gh(), isNot(contains('deterministic')));
        final r = run(passing);
        expect(r.exitCode, 0, reason: text(r));
        expect(
          '${r.stdout}'.split('\n').where((l) => l.startsWith('::warning::')),
          ['::warning::ci-flaky: master_archive_flow_test.dart'],
        );
      });

      test('full mode: the memory survives a lost device in between', () {
        run(failing, rc: 1);
        run(lost, rc: 1);
        expect(
          '${run(passing).stdout}',
          contains('::warning::ci-flaky: master_archive_flow_test.dart'),
        );
      });

      test('a first-attempt pass prints no ci-flaky', () {
        expect('${run(passing).stdout}', isNot(contains('ci-flaky')));
      });

      test('a fully skipped flow is not a pass, also from the kept events', () {
        final skipped = _Stream({
          'master_archive_flow': [_T.skip, _T.skip],
          'notification_bell_flow': [_T.ok],
        }).build();
        final keep = p.join(w.path, 'keep', 'events.json');
        final r = run(skipped, env: {'IT_EVENTS_KEEP': keep});
        expect(r.exitCode, 1, reason: text(r));
        final verdict = p.join(w.path, 'verdict.json');
        final v = Process.runSync('bash', [
          p.join(ci, 'host_verdict.sh'),
          keep,
          verdict,
          '--tier',
          'emulator',
        ]);
        expect(v.exitCode, 0, reason: '${v.stderr}');
        final files =
            (jsonDecode(File(verdict).readAsStringSync()) as Map)['files']
                as List;
        expect(
          {for (final f in files) (f as Map)['file']: f['verdict']},
          {
            'master_archive_flow_test.dart': 'skip',
            'notification_bell_flow_test.dart': 'pass',
          },
        );
      });
    });

    // Phase 576 D5: opt-in filtered copy of the attempt's events (the
    // integration-shard attempts set IT_EVENTS_KEEP; it-diag uploads it).
    group('phase 576 D5 IT_EVENTS_KEEP', () {
      String keepPath() =>
          p.join(w.path, 'it-diag', 'attempt-2', 'events.json');
      // `TIMED OUT after Ns` is a $SECONDS delta; it flips across a second.
      String noElapsed(Object? out) =>
          '$out'.replaceAll(RegExp(r'after \d+s \(bound'), 'after <N>s (bound');
      Set<Object?> typesOf(File f) => {
        for (final l in const LineSplitter().convert(f.readAsStringSync()))
          (jsonDecode(l) as Map<String, Object?>)['type'],
      };
      final failing = _Stream(
        {
          'master_archive_flow': [_T.ok, _T.fail, _T.err],
          'notification_bell_flow': [_T.ok, _T.ok],
        },
        prints: const ['kept print payload'],
      ).build();
      final passing = _Stream(
        flows,
        prints: const ['kept print payload'],
      ).build();

      for (final (name, events, rc, want) in [
        ('pass', passing, 0, 0),
        ('pass with the teardown-flake rc', passing, 1, 0),
        ('real failure', failing, 1, 1),
        ('timeout rc 124', passing, 124, 1),
        ('timeout rc 137', failing, 137, 1),
      ]) {
        test(
          '$name: a filtered copy (group/testStart/testDone/error only, no '
          'print/done, no error text) is left, exit code $want unchanged',
          () {
            final base = run(events, rc: rc);
            expect(base.exitCode, want, reason: text(base));
            expect(Directory(p.join(w.path, 'it-diag')).existsSync(), isFalse);
            // Same start state for the second run (no P1/P5 memory carried).
            Directory(p.join(w.path, 'state')).deleteSync(recursive: true);
            File(out).writeAsStringSync('');
            final r = run(events, rc: rc, env: {'IT_EVENTS_KEEP': keepPath()});
            expect(r.exitCode, want, reason: text(r));
            expect(noElapsed(r.stdout), noElapsed(base.stdout));
            final kept = File(keepPath());
            expect(kept.existsSync(), isTrue, reason: text(r));
            // The `error` events stay: they tell a real failure from a test
            // cancelled by a lost device (prove_tests_ran.sh).
            expect(typesOf(kept), {
              'group',
              'testStart',
              'testDone',
              if (identical(events, failing)) 'error',
            });
            for (final l in const LineSplitter().convert(
              kept.readAsStringSync(),
            )) {
              final m = jsonDecode(l) as Map<String, Object?>;
              if (m['type'] != 'error') continue;
              expect(
                m.keys.toSet().difference({'type', 'time', 'testID'}),
                isEmpty,
              );
            }
            expect(kept.readAsStringSync(), isNot(contains('kept print')));
            // it-diag is PUBLIC: no url/root_url, no absolute runner path.
            final keptText = kept.readAsStringSync();
            for (final leak in ['url', 'file://', '/work/', _Stream._path]) {
              expect(keptText, isNot(contains(leak)), reason: leak);
            }
            final src = File(p.join(w.path, 'state', 'events.json'));
            expect(src.readAsStringSync(), contains('"url":"file://'));
            // Only these fields survive (`skipped`: a skip is never a pass).
            Map<String, Object?> pick(Object? m, List<String> keys) => {
              for (final k in keys)
                if (m is Map && m.containsKey(k)) k: m[k],
            };
            final wantLines = [
              for (final l in const LineSplitter().convert(
                src.readAsStringSync(),
              ))
                if (jsonDecode(l) case final Map<String, Object?> ev
                    when const {
                      'group',
                      'testStart',
                      'testDone',
                      'error',
                    }.contains(ev['type']))
                  jsonEncode({
                    ...pick(ev, ['type', 'time']),
                    if (ev['group'] is Map)
                      'group': pick(ev['group'], [
                        'id',
                        'name',
                        'parentID',
                        'testCount',
                      ]),
                    if (ev['test'] is Map)
                      'test': pick(ev['test'], ['id', 'groupIDs']),
                    ...pick(ev, ['testID', 'result', 'hidden', 'skipped']),
                  }),
            ];
            expect(const LineSplitter().convert(kept.readAsStringSync()), [
              for (final l in wantLines) l,
            ]);
          },
        );
      }

      test('unset (selected mode): no copy anywhere, output identical', () {
        final r = run(passing);
        expect(r.exitCode, 0, reason: text(r));
        final jsons = w
            .listSync(recursive: true)
            .whereType<File>()
            .map((f) => p.relative(f.path, from: w.path))
            .where((f) => f.endsWith('.json'))
            .toList();
        expect(jsons..sort(), ['fake_events.json', 'state/events.json']);
      });

      test('no events written (flutter crashed): no copy, exit 1 kept', () {
        final r = run(null, env: {'IT_EVENTS_KEEP': keepPath()});
        expect(r.exitCode, 1, reason: text(r));
        expect(File(keepPath()).existsSync(), isFalse);
      });

      test('the copy can never fail the attempt: a failing jq or an '
          'uncreatable dir keeps the verdict (pass 0, fail 1)', () {
        final jq = Process.runSync('bash', [
          '-c',
          'command -v jq',
        ]).stdout.toString().trim();
        expect(jq, isNotEmpty);
        // Stand-in jq: fails ONLY for the keep filter, after a partial
        // (truncated) line, real jq otherwise.
        _exe(p.join(w.path, 'tbin', 'jq'), '''#!/bin/bash
for a in "\$@"; do
  case "\$a" in *'select(.type=="group"'*) printf '{"type":"gro'; echo boom >&2; exit 3 ;; esac
done
exec "$jq" "\$@"
''');
        final blocker = File(p.join(w.path, 'blocker'))..writeAsStringSync('');
        for (final keep in [
          keepPath(),
          p.join(blocker.path, 'attempt-1', 'events.json'),
        ]) {
          for (final (events, want) in [(passing, 0), (failing, 1)]) {
            final r = run(events, rc: want, env: {'IT_EVENTS_KEEP': keep});
            expect(r.exitCode, want, reason: '$keep: ${text(r)}');
            expect(text(r), isNot(contains('boom')));
            // Temp file + rename: no empty/partial events.json, no leftover.
            final dir = Directory(p.dirname(keep));
            final left = dir.existsSync()
                ? [for (final f in dir.listSync()) p.basename(f.path)]
                : const <String>[];
            expect(left, isEmpty, reason: keep);
          }
        }
      });
    });
  }, skip: skip);

  // mobile-perf P0 (2026-11-06): the FULL suite runs as generated shards of
  // all_tests.dart (gen_integration_entry.dart --shard K/N).
  group('gen_integration_entry.dart --shard K/N', () {
    late Directory r;
    setUp(() {
      r = Directory.systemTemp.createTempSync('it_shard_');
      Directory(p.join(r.path, 'integration_test')).createSync();
    });
    tearDown(() => r.deleteSync(recursive: true));

    /// A repo whose all_tests.dart imports [flows] (name -> testWidgets).
    void repo(Map<String, int> flows) {
      final b = StringBuffer(
        "import 'package:flutter_test/flutter_test.dart';\n",
      );
      for (final f in flows.keys) {
        b.writeln("import '${f}_test.dart' as $f;");
      }
      b.writeln('void main() {');
      for (final f in flows.keys) {
        b.writeln("  group('$f', $f.main);");
        File(
          p.join(r.path, 'integration_test', '${f}_test.dart'),
        ).writeAsStringSync(
          'void main() {\n'
          "  // testWidgets('commented out', (t) async {});\n"
          "${"  testWidgets('t', (t) async {});\n" * flows[f]!}"
          "  test('plain', () {});\n}\n",
        );
      }
      b.writeln('}');
      File(
        p.join(r.path, 'integration_test', 'all_tests.dart'),
      ).writeAsStringSync(b.toString());
    }

    ({int code, String out, String src}) shard(String spec) {
      final o = p.join(r.path, 'integration_test', 'ci_shard_tests.dart');
      final g = _gen(['--shard', spec, '--repo', r.path]);
      final f = File(o);
      return (
        code: g.exitCode,
        out: '${g.stdout}',
        src: f.existsSync() ? f.readAsStringSync() : '',
      );
    }

    Set<String> groups(String src) => {
      for (final m in RegExp(r"group\('([a-z0-9_]+)'").allMatches(src))
        m.group(1)!,
    };

    test('every flow lands in exactly one shard; stdout entry=shard / count / '
        'tests (commented-out calls and plain test() not counted)', () {
      final flows = {
        'a1': 9, 'b2': 7, 'c3': 6, 'd4': 5, 'e5': 4, 'f6': 3, 'g7': 2, //
        'h8': 1, 'i9': 0,
      };
      repo(flows);
      final seen = <String>[];
      for (var k = 1; k <= 3; k++) {
        final s = shard('$k/3');
        expect(s.code, 0, reason: s.out);
        final g = groups(s.src);
        seen.addAll(g);
        final lines = s.out.trim().split('\n');
        expect(lines[0], 'entry=shard');
        expect(lines[1], 'count=${g.length}');
        final load = g.fold(0, (a, f) => a + flows[f]!);
        expect(lines[2], 'tests=$load');
        expect(s.src, contains('Shard $k of 3'));
      }
      expect(seen..sort(), flows.keys.toList()..sort());
    });

    test('deterministic: the same tree gives byte-identical shards', () {
      repo({'a1': 3, 'b2': 2, 'c3': 2, 'd4': 1});
      final first = shard('2/2').src;
      expect(first, isNotEmpty);
      expect(shard('2/2').src, first);
    });

    test('fail closed: bad K/N, no all_tests.dart, a missing or symlinked '
        'flow, an empty shard -> entry=error, exit 1, no entry file', () {
      repo({'a1': 1, 'b2': 1});
      for (final bad in ['0/2', '3/2', '1/0', 'x', '1-2', '1/2/3', '']) {
        final s = shard(bad);
        expect(s.code, 1, reason: bad);
        expect(s.out.trim(), 'entry=error', reason: bad);
        expect(s.src, isEmpty, reason: bad);
      }
      expect(shard('3/3').out.trim(), 'entry=error', reason: 'empty shard');
      File(p.join(r.path, 'integration_test', 'b2_test.dart')).deleteSync();
      expect(shard('1/2').code, 1, reason: 'missing flow');
      Link(
        p.join(r.path, 'integration_test', 'b2_test.dart'),
      ).createSync(p.join(r.path, 'integration_test', 'a1_test.dart'));
      expect(shard('1/2').code, 1, reason: 'symlinked flow');
      File(p.join(r.path, 'integration_test', 'all_tests.dart')).deleteSync();
      final s = shard('1/1');
      expect(s.code, 1);
      expect(s.src, isEmpty);
    });

    // QA 2026-11-06: all_tests.dart exists but its flow imports are in a
    // shape partFlows does not read (package: URIs) -> refuse, never an
    // "empty" or partial shard set that silently drops every flow.
    test('all_tests.dart with no relative flow import -> entry=error, exit 1, '
        'no entry file (no shard silently runs nothing)', () {
      repo({'a1': 1, 'b2': 1});
      final all = File(p.join(r.path, 'integration_test', 'all_tests.dart'));
      all.writeAsStringSync(
        all.readAsStringSync().replaceAllMapped(
          RegExp(r"^import '([a-z0-9_]+_test\.dart)'", multiLine: true),
          (m) => "import 'package:beautica/${m.group(1)}'",
        ),
      );
      for (final spec in ['1/1', '1/2', '2/2']) {
        final s = shard(spec);
        expect(s.code, 1, reason: spec);
        expect(s.out.trim(), 'entry=error', reason: spec);
        expect(s.src, isEmpty, reason: spec);
      }
    });

    test('a stale entry file is removed even when the shard is refused', () {
      repo({'a1': 1});
      final o = File(p.join(r.path, 'integration_test', 'ci_shard_tests.dart'))
        ..writeAsStringSync("group('stale', s.main);");
      expect(shard('1/1').code, 0);
      expect(o.readAsStringSync(), isNot(contains('stale')));
      o.writeAsStringSync("group('stale', s.main);");
      // refused: the stale file must not survive as a "shard"
      File(p.join(r.path, 'integration_test', 'a1_test.dart')).deleteSync();
      expect(shard('1/1').code, 1);
      expect(o.existsSync(), isFalse);
    });

    test('REAL tree: 12 shards cover all_tests.dart exactly once, balanced '
        'by testWidgets', () {
      final repoRoot = p.normalize(
        p.join(Directory.current.path, '..', '..', '..'),
      );
      final flowImport = RegExp(
        r"^import '([a-z0-9_]+)_test\.dart'",
        multiLine: true,
      );
      final want = {
        for (final m in flowImport.allMatches(
          File(
            p.join(repoRoot, 'integration_test', 'all_tests.dart'),
          ).readAsStringSync(),
        ))
          m.group(1)!,
      };
      int plain(String n) => testWidgetsCount(
        File(
          p.join(repoRoot, 'integration_test', '${n}_test.dart'),
        ).readAsStringSync(),
      );
      // Loads as the splitter sees them; the limit stays the largest PLAIN count.
      int size(String n) =>
          costWeights['integration_test/${n}_test.dart'] ?? plain(n);
      final seen = <String>[];
      final loads = <int>[];
      for (var k = 1; k <= 12; k++) {
        final o = p.join(r.path, 'real$k.dart');
        final g = _gen(['--shard', '$k/12', '--repo', repoRoot, '--out', o]);
        expect(g.exitCode, 0, reason: '${g.stdout}${g.stderr}');
        final mine = [
          for (final m in flowImport.allMatches(File(o).readAsStringSync()))
            m.group(1)!,
        ];
        seen.addAll(mine);
        loads.add(mine.fold(0, (a, n) => a + size(n)));
      }
      expect(seen.length, want.length, reason: 'no flow in two shards');
      expect(seen.toSet(), want);
      loads.sort();
      expect(
        loads.last - loads.first,
        lessThanOrEqualTo(want.map(plain).reduce((a, b) => a > b ? a : b)),
        reason: '$loads',
      );
    });
  });

  // mobile-perf cycle 2 P2: the debug APK is built once, outside the
  // attempt bound, with the inputs `flutter test <entry>` uses (exact
  // `-Pdart-defines` parity is impossible, see the script header).
  group('prebuild_it_apk.sh', () {
    final script = p.join(ci, 'prebuild_it_apk.sh');
    late Directory w;
    late File argv;
    late File entry;
    setUp(() {
      w = Directory.systemTemp.createTempSync('it_prebuild_');
      argv = File(p.join(w.path, 'argv'))..writeAsStringSync('');
      Directory(p.join(w.path, 'integration_test')).createSync();
      entry = File(p.join(w.path, 'integration_test', 'ci_shard_tests.dart'))
        ..writeAsStringSync('void main() {}\n');
      // Fake flutter: logs one argv line per call; fails the first
      // $FAKE_FAILS calls.
      File(p.join(w.path, 'flutter'))..writeAsStringSync(
        '#!/usr/bin/env bash\n'
        'echo "\$*" >>"${argv.path}"\n'
        'n=\$(wc -l <"${argv.path}")\n'
        '[ "\$n" -gt "\${FAKE_FAILS:-0}" ]\n',
      );
      Process.runSync('chmod', ['+x', p.join(w.path, 'flutter')]);
    });
    tearDown(() => w.deleteSync(recursive: true));

    ProcessResult run(String rel, {int fails = 0, bool profile = false}) =>
        Process.runSync(
          'bash',
          [script, if (profile) '--profile', rel],
          workingDirectory: w.path,
          environment: {
            'FLUTTER': p.join(w.path, 'flutter'),
            'FAKE_FAILS': '$fails',
          },
        );

    test('one debug x64 build of the ABSOLUTE entry with flutter test\'s '
        'integration define; exit 0', () {
      final r = run('integration_test/ci_shard_tests.dart');
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final abs = p.join(
        Directory(w.path).resolveSymbolicLinksSync(),
        'integration_test',
        'ci_shard_tests.dart',
      );
      expect(argv.readAsLinesSync(), [
        'build apk --debug --target-platform android-x64 -t $abs '
            '--dart-define=INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE=false',
      ]);
    });

    test('--profile mirrors `flutter drive`: mode, platform, target only', () {
      final r = run('integration_test/ci_shard_tests.dart', profile: true);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final abs = p.join(
        Directory(w.path).resolveSymbolicLinksSync(),
        'integration_test',
        'ci_shard_tests.dart',
      );
      expect(argv.readAsLinesSync(), [
        'build apk --profile --target-platform android-x64 -t $abs',
      ]);
    });

    test('a failed build is retried once; two failures exit 1', () {
      var r = run('integration_test/ci_shard_tests.dart', fails: 1);
      expect(r.exitCode, 0, reason: '${r.stdout}');
      expect(argv.readAsLinesSync(), hasLength(2));
      argv.writeAsStringSync('');
      r = run('integration_test/ci_shard_tests.dart', fails: 2);
      expect(r.exitCode, 1);
      expect(argv.readAsLinesSync(), hasLength(2));
      expect('${r.stdout}', contains('::error::prebuild'));
    });

    test('a missing, empty or symlinked entry fails before any build', () {
      expect(run('integration_test/nope.dart').exitCode, 1);
      entry.writeAsStringSync('');
      expect(run('integration_test/ci_shard_tests.dart').exitCode, 1);
      entry.writeAsStringSync('void main() {}\n');
      Link(
        p.join(w.path, 'integration_test', 'link.dart'),
      ).createSync(entry.path);
      expect(run('integration_test/link.dart').exitCode, 1);
      expect(argv.readAsStringSync(), isEmpty);
    });
  });

  // PR #137: emulator-leg memory hygiene + diagnostics. Real bash against
  // stand-in adb / gradlew / pkill / sudo / free / ps.
  group('it_diag.sh', () {
    final script = p.join(ci, 'it_diag.sh');
    late Directory w;
    late File calls;
    setUp(() {
      w = Directory.systemTemp.createTempSync('it_diag_');
      calls = File(p.join(w.path, 'calls'))..writeAsStringSync('');
      final bin = Directory(p.join(w.path, 'bin'))..createSync();
      void fake(String name, String body) {
        final f = File(p.join(bin.path, name))
          ..writeAsStringSync('#!/usr/bin/env bash\n$body\n');
        Process.runSync('chmod', ['+x', f.path]);
      }

      // adb: streaming logcat blocks until killed; -d dumps and exits;
      // devices lists the emulator.
      fake(
        'adb',
        'echo "adb \$*" >>"${calls.path}"\n'
            'if [ "\$1" = "devices" ]; then '
            'printf "List of devices attached\\nemulator-5554\\toffline\\n"; '
            'exit 0; fi\n'
            'if [ "\$2" = "-d" ]; then echo "TAIL-LINE"; exit 0; fi\n'
            'echo "STREAM-LINE"; exec $_sleep300',
      );
      // pgrep: default = qemu already gone (exit 1); tests override via env.
      fake(
        'pgrep',
        'echo "pgrep \$*" >>"${calls.path}"; exit \${FAKE_PGREP_RC:-1}',
      );
      fake('pkill', 'echo "pkill \$*" >>"${calls.path}"; exit 1');
      fake('free', 'echo "Mem: 15990 14000 120"');
      fake('ps', 'echo "4300000 qemu-system-x86"');
      fake(
        'sudo',
        'echo "sudo \$*" >>"${calls.path}"\n'
            'printf "%s\\n" "[t] usb ok" '
            '"[t] Out of memory: Killed process 4242 (qemu-system-x86)"',
      );
      Directory(p.join(w.path, 'android')).createSync();
      final gw = File(p.join(w.path, 'android', 'gradlew'))
        ..writeAsStringSync(
          '#!/usr/bin/env bash\necho "gradlew \$*" >>"${calls.path}"; exit 1\n',
        );
      Process.runSync('chmod', ['+x', gw.path]);
    });
    tearDown(() => w.deleteSync(recursive: true));

    ProcessResult go(List<String> args, {Map<String, String> env = const {}}) =>
        Process.runSync(
          'bash',
          [script, ...args],
          workingDirectory: w.path,
          environment: {
            'PATH': '${p.join(w.path, 'bin')}:${Platform.environment['PATH']}',
            'IT_DIAG_INTERVAL': '1',
            ...env,
          },
        );

    void fakeBin(String name, String body) {
      final f = File(p.join(w.path, 'bin', name))
        ..writeAsStringSync('#!/usr/bin/env bash\n$body\n');
      Process.runSync('chmod', ['+x', f.path]);
    }

    // Phase 660: stop-emulator is bounded and never fails.
    // why: docs/ci/emulator-integration.md#emulator-teardown-hang
    test('stop-emulator: emu kill, qemu poll, both pkill -KILL, exit 0, '
        'no 30 s wait when qemu is already gone', () {
      fakeBin('adb', 'echo "adb \$*" >>"${calls.path}"; exit 0');
      final sw = Stopwatch()..start();
      final r = go(['stop-emulator']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
      expect(calls.readAsLinesSync(), [
        'adb -s emulator-5554 emu kill',
        'pgrep -x qemu-system-x86',
        'pkill -KILL -x qemu-system-x86',
        'pkill -KILL -x netsimd',
      ]);
      expect('${r.stdout}', contains('it_diag: emulator stopped'));
    });

    test('stop-emulator: adb blocks forever and qemu never exits -> bounded, '
        'exit 0 (not 137), both pkill -KILL calls, no adb left', () {
      fakeBin('adb', 'echo "adb \$*" >>"${calls.path}"; exec $_sleep300');
      fakeBin('pgrep', 'echo "pgrep \$*" >>"${calls.path}"; exit 0');
      final sw = Stopwatch()..start();
      final r = Process.runSync(
        'timeout',
        ['--signal=KILL', '60', 'bash', script, 'stop-emulator'],
        workingDirectory: w.path,
        environment: {
          'PATH': '${p.join(w.path, 'bin')}:${Platform.environment['PATH']}',
          'IT_DIAG_ADB_TIMEOUT': '2',
          'IT_DIAG_EMU_EXIT_WAIT': '2',
        },
      );
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(sw.elapsed, lessThan(const Duration(seconds: 15)));
      final c = calls.readAsStringSync();
      expect(c, contains('pkill -KILL -x qemu-system-x86'));
      expect(c, contains('pkill -KILL -x netsimd'));
      expect('${r.stdout}', contains('still alive -> killed'));
      expect(_leftSleep300(), isEmpty, reason: 'adb left running');
    });

    test('stop-emulator never fails (adb and both pkill exit 1)', () {
      fakeBin('adb', 'exit 1');
      final r = go(['stop-emulator']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    });

    test('stop-build-daemons: gradlew --stop in android/ + pkill the Kotlin '
        'daemon; exit 0 even when both fail', () {
      final r = go(['stop-build-daemons']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(calls.readAsLinesSync(), [
        'gradlew --stop -q',
        'pkill -f KotlinCompileDaemon',
      ]);
    });

    test('run: the command\'s exit code is kept (0 and 3); logcat stream, '
        'logcat tail, memory samples and host.txt (OOM lines) are written; '
        'the streaming logcat is stopped', () {
      final d = p.join(w.path, 'diag', 'attempt-1');
      final ok = go(['run', d, '--', 'bash', '-c', 'sleep 2; echo CMD-OUT']);
      expect(ok.exitCode, 0, reason: '${ok.stdout}${ok.stderr}');
      expect('${ok.stdout}', contains('CMD-OUT'));
      expect(
        '${ok.stdout}',
        contains('adb devices after the run: emulator-5554 offline'),
      );
      expect(
        File(p.join(d, 'logcat.txt')).readAsStringSync(),
        contains('STREAM-LINE'),
      );
      expect(
        File(p.join(d, 'logcat-tail.txt')).readAsStringSync(),
        contains('TAIL-LINE'),
      );
      expect(
        File(p.join(d, 'host-mem.txt')).readAsStringSync(),
        allOf(contains('Mem: 15990'), contains('qemu-system-x86')),
      );
      final host = File(p.join(d, 'host.txt')).readAsStringSync();
      expect(host, contains('Killed process 4242'));
      expect(host, isNot(contains('usb ok')), reason: 'OOM lines only');
      expect(calls.readAsStringSync(), contains('adb logcat -d -t 2000'));
      expect(calls.readAsStringSync(), contains('sudo -n dmesg -T'));
      expect(_leftSleep300(), isEmpty, reason: 'logcat stream left');

      final bad = go(['run', d, '--', 'bash', '-c', 'exit 3']);
      expect(bad.exitCode, 3);
    });

    test(
      'run: emu-crash-*.db dumps are copied into the diag dir; none is fine',
      () {
        final crashDir = Directory(p.join(w.path, 'crash'))..createSync();
        File(p.join(crashDir.path, 'emu-crash-1.db')).writeAsStringSync('DUMP');
        final env = {
          'PATH': '${p.join(w.path, 'bin')}:${Platform.environment['PATH']}',
          'IT_DIAG_INTERVAL': '1',
          'IT_DIAG_CRASH_GLOB': p.join(crashDir.path, 'emu-crash-*.db'),
        };
        final d = p.join(w.path, 'diag', 'crash-1');
        final r = Process.runSync(
          'bash',
          [script, 'run', d, '--', 'true'],
          workingDirectory: w.path,
          environment: env,
        );
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(File(p.join(d, 'emu-crash-1.db')).readAsStringSync(), 'DUMP');

        File(p.join(crashDir.path, 'emu-crash-1.db')).deleteSync();
        final d2 = p.join(w.path, 'diag', 'crash-2');
        final r2 = Process.runSync(
          'bash',
          [script, 'run', d2, '--', 'true'],
          workingDirectory: w.path,
          environment: env,
        );
        expect(r2.exitCode, 0, reason: '${r2.stdout}${r2.stderr}');
        expect(File(p.join(d2, 'emu-crash-1.db')).existsSync(), isFalse);
      },
    );

    // PR #137 run 42230622003: with the emulator offline, `adb logcat -d`
    // waits for the device forever; all 8 shards hung 52 min after their
    // verdict. Every post-run adb call must be bounded.
    test('run returns (rc kept) when adb blocks forever on an offline device; '
        'prints the device / emulator / memory verdict aid', () {
      File(p.join(w.path, 'bin', 'adb')).writeAsStringSync(
        '#!/usr/bin/env bash\n'
        'echo "adb \$*" >>"${calls.path}"\n'
        'if [ "\$1" = "devices" ]; then exec $_sleep300; fi\n'
        'echo "- waiting for device -" >&2; exec $_sleep300\n',
      );
      final d = p.join(w.path, 'diag', 'attempt-2');
      final sw = Stopwatch()..start();
      final r = Process.runSync(
        'timeout',
        [
          '--signal=KILL',
          '60',
          'bash',
          script,
          'run',
          d,
          '--',
          'bash',
          '-c',
          'echo CMD-OUT; exit 4',
        ],
        workingDirectory: w.path,
        environment: {
          'PATH': '${p.join(w.path, 'bin')}:${Platform.environment['PATH']}',
          'IT_DIAG_INTERVAL': '1',
          'IT_DIAG_ADB_TIMEOUT': '2',
        },
      );
      sw.stop();
      expect(
        r.exitCode,
        4,
        reason:
            'rc kept, not a timeout kill (137): '
            '${r.stdout}${r.stderr}',
      );
      expect(sw.elapsed.inSeconds, lessThan(30));
      expect(
        File(p.join(d, 'logcat-tail.txt')).readAsStringSync(),
        contains('gave up after 2s'),
      );
      final out = '${r.stdout}';
      expect(out, contains('CMD-OUT'));
      expect(out, contains('=== free -m'), reason: 'host ran after adb');
      expect(out, contains('adb devices after the run: <no emulator listed>'));
      expect(out, contains('emulator process after the run: 4300000'));
      expect(out, contains('min available 120 MiB'));
      expect(calls.readAsStringSync(), contains('adb logcat -d -t 2000'));
      expect(_leftSleep300(), isEmpty, reason: 'adb left running');
    });

    test('host never fails; bad usage / unknown subcommand exit 2', () {
      final d = p.join(w.path, 'h');
      expect(go(['host', d]).exitCode, 0);
      expect(File(p.join(d, 'host.txt')).existsSync(), isTrue);
      expect(go(['run', d, 'bash', '-c', 'true']).exitCode, 2);
      expect(go(['run', d, '--']).exitCode, 2);
      expect(go(['nope']).exitCode, 2);
      expect('${go(['nope']).stdout}', contains('stop-emulator'));
      expect(go([]).exitCode, 2);
    });
  });
  // Phase 603 WP6: the host tier runner.
  group('603 WP6 run_host_flow.sh', () {
    final runner = p.join(ci, 'run_host_flow.sh');
    final haveHost = File(runner).existsSync();
    late Directory w;
    setUp(() => w = Directory.systemTemp.createTempSync('host_flow_'));
    tearDown(() => w.deleteSync(recursive: true));

    String events() => [
      '{"type":"group","group":{"id":1,"parentID":null,"name":"","testCount":0},"time":1}',
      '{"type":"group","group":{"id":2,"parentID":1,"name":"a_flow","testCount":1},"time":2}',
      '{"type":"testStart","test":{"id":1,"groupIDs":[1,2],"name":"t"},"time":3}',
      '{"type":"testDone","testID":1,"result":"success","hidden":false,"time":9}',
      '{"type":"group","group":{"id":3,"parentID":1,"name":"b_flow","testCount":1},"time":2}',
      '{"type":"testStart","test":{"id":2,"groupIDs":[1,3],"name":"t"},"time":10}',
    ].join('\n');

    ProcessResult host({
      required String body,
      Map<String, String> env = const {},
    }) {
      final bin = p.join(w.path, 'flutter');
      _exe(bin, '#!/bin/bash\n$body\n');
      File(p.join(w.path, 'entry.dart')).writeAsStringSync(
        "void main() {\n  group('a_flow', a.main);\n  group('b_flow', b.main);\n  group('c_flow', c.main);\n}\n",
      );
      File(p.join(w.path, 'ev.json')).writeAsStringSync(events());
      return Process.runSync(
        'bash',
        [
          runner,
          '--entry',
          p.join(w.path, 'entry.dart'),
          '--out',
          p.join(w.path, 'out'),
          '--shard',
          '2',
        ],
        environment: {'FLUTTER': bin, ...env},
      );
    }

    List<Map<String, Object?>> files() => [
      for (final f
          in (jsonDecode(
                    File(
                      p.join(w.path, 'out', 'verdict.json'),
                    ).readAsStringSync(),
                  )
                  as Map<String, Object?>)['files']
              as List)
        f as Map<String, Object?>,
    ];

    test('--entry: plain flutter test (no -d) with the fake define, the stream '
        'becomes a verdict file; a started-never-finished flow is fail (hang), '
        'a listed flow absent from the stream is fail (not run); exit 1', () {
      final r = host(
        body: r'''echo "$@" > "$(dirname "$0")/args"
dest=""
for a in "$@"; do case "$a" in --file-reporter=json:*) dest="${a#--file-reporter=json:}" ;; esac; done
cp "$(dirname "$0")/ev.json" "$dest"
exit 1''',
      );
      expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
      final args = File(p.join(w.path, 'args')).readAsStringSync();
      expect(args, contains('test '));
      expect(args, contains('--dart-define=E2E_BINDING=fake'));
      expect(args, isNot(contains(' -d ')));
      final got = {
        for (final f in files()) f['file']: '${f['verdict']} ${f['detail']}',
      };
      expect(got, {
        'a_flow_test.dart': 'pass ',
        'b_flow_test.dart': 'fail hang',
        'c_flow_test.dart': 'fail not run',
      });
    }, skip: haveHost ? false : 'run_host_flow.sh not found');

    test('--entry: a shard past HOST_SHARD_TIMEOUT is killed, reported, and '
        'every file is fail (not run), never a skip', () {
      final r = host(body: 'exec sleep 30', env: {'HOST_SHARD_TIMEOUT': '1'});
      expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
      expect('${r.stdout}', contains('TIMED OUT'));
      expect(files().map((f) => '${f['verdict']} ${f['detail']}').toSet(), {
        'fail not run',
      });
    }, skip: haveHost ? false : 'run_host_flow.sh not found');
  });
}

/// `cancel` = package:test's shape for a test cancelled by device/emulator
/// loss: `testDone result=error` with NO `error` event for its testID.
enum _T { ok, skip, fail, err, cancel, missing }

/// A JSON test-protocol stream in the exact shapes of a real
/// `flutter test --file-reporter json:` report (see unit_events_real.json).
final class _Stream {
  _Stream(
    this.flows, {
    this.done = true,
    this.prints = const [],
    this.nestedGroup,
    this.lateErrorFor,
    this.loadError = false,
    this.extraTopGroup,
    this.cancelledTearDownAll = false,
    this.pseudoTestFlows = const {},
    this.pseudoName = '(setUpAll)',
    this.errorText = 'Expected: <1> Actual: <2>',
  });

  /// The text of the `error` event of every [_T.fail] / [_T.err] test.
  final String errorText;

  /// Flows whose group gets hidden `(setUpAll)` / `(tearDownAll)` pseudo-tests
  /// (hidden=true testDone success, groupIDs = [root, group]) — what a file
  /// using setUpAll produces when CI wraps its main() in `group(...)`.
  final Set<String> pseudoTestFlows;

  /// Name of the hidden pseudo-test emitted for [pseudoTestFlows].
  final String pseudoName;

  /// Adds a hidden `(tearDownAll)` pseudo-test cancelled like the rest
  /// (`testDone result=error`, no `error` event), as on a real device loss.
  final bool cancelledTearDownAll;

  /// group name -> per-test outcome.
  final Map<String, List<_T>> flows;

  /// true / false = a `done` event with that success; null = no `done` event.
  final bool? done;
  final List<String> prints;
  final String? nestedGroup;
  final String? lateErrorFor;
  final bool loadError;

  /// A second TOP-LEVEL group event carrying this name (a forged duplicate).
  final String? extraTopGroup;

  static const _path =
      '/work/beautica-mobile/integration_test/ci_selected.dart';
  static const _meta = {'skip': false, 'skipReason': null};

  String _testName(String g, int i) => '$g test $i';

  /// Names of the tests with [outcomes], in stream order, sorted + joined by
  /// newline (the failset file format).
  String names(_T a, [_T? b]) {
    final n = <String>[];
    for (final e in flows.entries) {
      for (var i = 0; i < e.value.length; i++) {
        if (e.value[i] == a || e.value[i] == b) n.add(_testName(e.key, i));
      }
    }
    return (n..sort()).join('\n');
  }

  String build() {
    final ev = <Map<String, Object?>>[];
    var t = 0;
    Map<String, Object?> e(String type, Map<String, Object?> body) => {
      ...body,
      'type': type,
      'time': t += 7,
    };
    var id = 0;
    ev.add({
      'protocolVersion': '0.1.1',
      'runnerVersion': '1.30.0',
      'pid': 4242,
      'type': 'start',
      'time': 0,
    });
    ev.add(
      e('suite', {
        'suite': {'id': 0, 'platform': 'vm', 'path': _path},
      }),
    );
    final loadId = ++id;
    ev.add(
      e('testStart', {
        'test': {
          'id': loadId,
          'name': 'loading $_path',
          'suiteID': 0,
          'groupIDs': <int>[],
          'metadata': _meta,
          'line': null,
          'column': null,
          'url': null,
        },
      }),
    );
    ev.add(
      e('testDone', {
        'testID': loadId,
        'result': loadError ? 'error' : 'success',
        'skipped': false,
        'hidden': true,
      }),
    );
    final total = flows.values.fold<int>(0, (a, b) => a + b.length);
    final rootId = ++id;
    Map<String, Object?> group(int gid, int? parent, String name, int count) =>
        e('group', {
          'group': {
            'id': gid,
            'suiteID': 0,
            'parentID': parent,
            'name': name,
            'metadata': _meta,
            'testCount': count,
            'line': parent == null ? null : 12,
            'column': parent == null ? null : 3,
            'url': parent == null ? null : 'file://$_path',
          },
        });
    ev.add(group(rootId, null, '', total));
    final gids = <String, int>{};
    for (final f in flows.entries) {
      gids[f.key] = ++id;
      ev.add(group(gids[f.key]!, rootId, f.key, f.value.length));
    }
    if (extraTopGroup != null) ev.add(group(++id, rootId, extraTopGroup!, 0));
    int? nestedId;
    if (nestedGroup != null) {
      nestedId = ++id;
      ev.add(group(nestedId, gids.values.first, nestedGroup!, 1));
    }
    void pseudo(String name, int gid) {
      final tid = ++id;
      ev.add(
        e('testStart', {
          'test': {
            'id': tid,
            'name': name,
            'suiteID': 0,
            'groupIDs': [rootId, gid],
            'metadata': _meta,
            'line': null,
            'column': null,
            'url': null,
          },
        }),
      );
      ev.add(
        e('testDone', {
          'testID': tid,
          'result': 'success',
          'skipped': false,
          'hidden': true,
        }),
      );
    }

    for (final f in flows.entries) {
      if (pseudoTestFlows.contains(f.key)) pseudo(pseudoName, gids[f.key]!);
      for (var i = 0; i < f.value.length; i++) {
        final tid = ++id;
        ev.add(
          e('testStart', {
            'test': {
              'id': tid,
              'name': _testName(f.key, i),
              'suiteID': 0,
              'groupIDs': [
                rootId,
                gids[f.key]!,
                if (nestedId != null && i == 0 && f.key == flows.keys.first)
                  nestedId,
              ],
              'metadata': _meta,
              'line': 40 + i,
              'column': 5,
              'url': 'file://$_path',
            },
          }),
        );
        for (final m in i == 0 ? prints : const <String>[]) {
          ev.add(
            e('print', {'testID': tid, 'messageType': 'print', 'message': m}),
          );
        }
        switch (f.value[i]) {
          case _T.ok:
            ev.add(
              e('testDone', {
                'testID': tid,
                'result': 'success',
                'skipped': false,
                'hidden': false,
              }),
            );
            if (lateErrorFor == f.key && i == 0) {
              ev.add(
                e('error', {
                  'testID': tid,
                  'error': 'late async error',
                  'stackTrace': '#0 main',
                  'isFailure': false,
                }),
              );
            }
          case _T.skip:
            ev.add(
              e('testDone', {
                'testID': tid,
                'result': 'success',
                'skipped': true,
                'hidden': false,
              }),
            );
          case _T.fail || _T.err:
            final failure = f.value[i] == _T.fail;
            ev.add(
              e('error', {
                'testID': tid,
                'error': errorText,
                'stackTrace': '#0 main',
                'isFailure': failure,
              }),
            );
            ev.add(
              e('testDone', {
                'testID': tid,
                'result': failure ? 'failure' : 'error',
                'skipped': false,
                'hidden': false,
              }),
            );
          case _T.cancel:
            ev.add(
              e('testDone', {
                'testID': tid,
                'result': 'error',
                'skipped': false,
                'hidden': false,
              }),
            );
          case _T.missing:
            break; // started, never finished: the device died here
        }
      }
      if (pseudoTestFlows.contains(f.key)) {
        pseudo('(tearDownAll)', gids[f.key]!);
      }
    }
    if (cancelledTearDownAll) {
      final tid = ++id;
      ev.add(
        e('testStart', {
          'test': {
            'id': tid,
            'name': '(tearDownAll)',
            'suiteID': 0,
            'groupIDs': [rootId],
            'metadata': _meta,
            'line': null,
            'column': null,
            'url': null,
          },
        }),
      );
      ev.add(
        e('testDone', {
          'testID': tid,
          'result': 'error',
          'skipped': false,
          'hidden': true,
        }),
      );
    }
    ev.add({'type': 'allSuites', 'count': 1, 'time': t += 7});
    if (done != null) ev.add(e('done', {'success': done}));
    return '${ev.map(jsonEncode).join('\n')}\n';
  }
}

/// Runs the REAL generator (dart:-only) with an empty packages config, from
/// tool/ci/affected_tests (the test cwd), like the workflow does.
ProcessResult _gen(List<String> args) {
  final pk = File(p.join(Directory.systemTemp.path, 'gen_empty_pk_$pid.json'))
    ..writeAsStringSync('{"configVersion":2,"packages":[]}');
  return Process.runSync(Platform.resolvedExecutable, [
    '--packages=${pk.path}',
    p.join(Directory.current.path, 'bin', 'gen_integration_entry.dart'),
    ...args,
  ]);
}

// Only this run's own stand-ins: they sleep `300.<pid of the test run>`, so
// another run's (or anyone's) `sleep 300` on a busy machine never counts.
final String _sleep300 = 'sleep 300.$pid';
List<String> _leftSleep300() {
  final r = Process.runSync('pgrep', ['-a', '-x', 'sleep']);
  return [
    for (final l in '${r.stdout}'.split('\n'))
      if (l.trim().endsWith(_sleep300)) l.trim(),
  ];
}

String _fixture(String name) => File(
  p.join(Directory.current.path, 'test', 'fixtures', name),
).readAsStringSync();

void _exe(String path, String body) {
  File(path).writeAsStringSync(body);
  Process.runSync('chmod', ['+x', path]);
}
