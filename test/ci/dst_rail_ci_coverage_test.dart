// Pins the CI steps that run zone-sensitive tests under a zone other than UTC:
//   1. "DST rail guards (market zone)": TZ=Europe/Kyiv, the three files whose
//      DST tests skip on any host whose offset does not shift (every UTC shard).
//      prove_tests_ran.sh is red on any skip in that stream.
//   2. "Third-timezone sweep (host-clock leak detector)": TZ=Asia/Tokyo.
//   3. "Fourth-timezone sweep (west-of-Kyiv day-boundary detector)":
//      TZ=Pacific/Honolulu. Tokyo is EAST of Kyiv and can only push a
//      host-local fixture BACKWARD over the Kyiv day boundary (hours < 06:00);
//      Honolulu covers the disjoint band >= 11:00. Neither subsumes the other,
//      so both are pinned, on SEPARATE steps with identical scopes.
//
// A skipped test is silent and the steps are invisible to `dart analyze`: the
// step IS the coverage. Boundaries are found by splitting on `- name:` at step
// indentation, so "one step holds X and Y" means adjacency, not co-occurrence
// (backlog :369).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The workflow, resolved from the package root (`flutter test`'s cwd).
final File _workflow = File('.github/workflows/pr-validate.yml');

/// The files with DST tests (phase 692 P5: this list is pinned HERE).
const List<String> _kDstFiles = [
  'test/features/booking/presentation/bookings_day_rail_test.dart',
  'test/shared/formatters/relative_date_test.dart',
  'test/shared/time/kyiv_day_test.dart',
];

List<String> _steps(String yaml) =>
    yaml.split(RegExp(r'^      - name:', multiLine: true));

void main() {
  group('CI runs zone-scoped tests in DST-observing / third-party zones', () {
    late final String yaml;
    late final List<String> steps;

    setUpAll(() {
      expect(
        _workflow.existsSync(),
        isTrue,
        reason: '${_workflow.path} not found — run from the package root.',
      );
      yaml = _workflow.readAsStringSync();
      steps = _steps(yaml);
    });

    test('the base list prove_tests_ran.sh reads names the same files', () {
      final listed = File(
        'tool/ci/dst_files.txt',
      ).readAsLinesSync().where((l) => l.isNotEmpty && !l.startsWith('#'));
      expect(listed, _kDstFiles);
    });

    test('ONE step sets TZ=Europe/Kyiv AND runs all three DST files', () {
      final kyiv = steps.where((s) => s.contains('TZ: Europe/Kyiv')).toList();
      expect(kyiv, hasLength(1), reason: 'exactly one market-zone step');
      for (final file in _kDstFiles) {
        expect(
          kyiv.single,
          contains(file),
          reason:
              'The market-zone step must run $file: its DST tests skip on the '
              'UTC shards, so this step is their only real run.',
        );
      }
      expect(kyiv.single, contains('run_list.sh'));
      expect(kyiv.single, contains(' kyiv\n'), reason: 'stream kyiv.json');
    });

    test('every test file with a zone-shift skip is in that list', () {
      final found = [
        for (final f in Directory('test').listSync(recursive: true))
          if (f is File &&
              f.path.endsWith('_test.dart') &&
              !f.path.startsWith('test/ci/') &&
              RegExp(
                r'skip: (_skipUnlessHostShifts\(|!(spring|autumn)Observed)',
              ).hasMatch(f.readAsStringSync()))
            f.path,
      ]..sort();
      expect(found, _kDstFiles);
    });

    test('the Europe/Kyiv override is scoped to a step, never the whole job '
        '— the main suite must stay UTC', () {
      // Under a job-wide TZ=Europe/Kyiv a regression to `.toLocal()` passes
      // slot_time_tz_regression_test.dart silently. A job-level env block sits
      // at exactly 4 spaces.
      expect(
        yaml,
        isNot(contains(RegExp(r'^    env:', multiLine: true))),
        reason:
            'A job-level `env:` block appeared in pr-validate.yml. If it '
            'carries TZ, the whole suite leaves UTC.',
      );
    });

    test('ONE step sets TZ=Asia/Tokyo AND runs the booking + home suites — the '
        'third-timezone host-clock leak detector', () {
      final bool hasAdjacentStep = steps.any(
        (step) =>
            step.contains('TZ: Asia/Tokyo') &&
            step.contains('test/features/booking/') &&
            step.contains('test/features/home/'),
      );
      expect(
        hasAdjacentStep,
        isTrue,
        reason:
            'No SINGLE step sets TZ=Asia/Tokyo and runs both '
            'test/features/booking/ and test/features/home/. This step is '
            'the only CI coverage that exercises those suites under a zone '
            'with no relationship to Europe/Kyiv, which is what catches a '
            'host-local-clock leak that happens to agree with the correct '
            'Kyiv-derived value on both UTC (the main suite) and '
            'Europe/Kyiv (the DST rail step) — see '
            'scripts/forbid_host_local_instant_anchor.sh. Restore the '
            '"Third-timezone sweep (host-clock leak detector)" step.',
      );
    });

    test('the SAME Asia/Tokyo step also runs test/features/calendar/ — '
        '`working_hours_repository.dart` became zone-critical alongside '
        'scripts/forbid_raw_clock_read.sh (2026-08-02)', () {
      final bool hasAdjacentStep = steps.any(
        (step) =>
            step.contains('TZ: Asia/Tokyo') &&
            step.contains('test/features/calendar/'),
      );
      expect(
        hasAdjacentStep,
        isTrue,
        reason:
            'No SINGLE step sets TZ=Asia/Tokyo and runs '
            'test/features/calendar/. `HttpWorkingHoursRepository._todayKyiv`'
            ' now derives "today" through the Kyiv-anchored clock seam '
            '(shared/time/kyiv_day.dart), so this directory needs the same '
            'third-timezone host-clock-leak coverage as booking/home/'
            'schedule. Add test/features/calendar/ back to the '
            '"Third-timezone sweep (host-clock leak detector)" step.',
      );
    });

    test('ONE step sets TZ=Pacific/Honolulu AND runs the booking + home + '
        'calendar suites — the WEST-of-Kyiv mirror of the Tokyo sweep', () {
      final bool hasAdjacentStep = steps.any(
        (step) =>
            step.contains('TZ: Pacific/Honolulu') &&
            step.contains('test/features/booking/') &&
            step.contains('test/features/home/') &&
            step.contains('test/features/calendar/'),
      );
      expect(
        hasAdjacentStep,
        isTrue,
        reason:
            'No SINGLE step sets TZ=Pacific/Honolulu and runs '
            'test/features/booking/, test/features/home/ and '
            'test/features/calendar/. Asia/Tokyo (UTC+9) is EAST of Kyiv, so '
            'it can only push a host-local `DateTime(Y,M,D,H)` fixture '
            'BACKWARD across the Kyiv day boundary — measured, only for '
            'H < 6. Pacific/Honolulu (UTC-10) is the only step covering the '
            'mirror band, H >= 11, which is where most booking fixtures '
            'actually sit. Reintroducing the pre-030ddb18 host-local '
            '`_kStartAt` in booking_confirm_test.dart turns THIS step red '
            'and the Tokyo step green (probe A); the early-morning variant '
            'does the opposite (probe B). Restore the "Fourth-timezone sweep '
            '(west-of-Kyiv day-boundary detector)" step.',
      );
    });

    test('the Tokyo and Honolulu sweeps are SEPARATE steps covering the SAME '
        'directory list — a directory added to one is never silently '
        'uncovered in the other direction', () {
      // Only the `run:` block's continuation lines look like
      // `<indent>test/some/dir/ \` — a comment line always starts with `#`
      // after its indent, so this can never pick a path out of prose.
      final RegExp pathLine = RegExp(
        r'^ +(test/[A-Za-z0-9_/]+/) \\$',
        multiLine: true,
      );
      Set<String> scopeOf(String zone) {
        final Iterable<String> matching = steps.where(
          (String step) => step.contains('TZ: $zone'),
        );
        expect(
          matching,
          hasLength(1),
          reason:
              'Expected exactly ONE step carrying `TZ: $zone`; found '
              '${matching.length}. Two steps in the same zone means one of '
              'the two sweep directions was duplicated instead of mirrored.',
        );
        return pathLine
            .allMatches(matching.single)
            .map((m) => m.group(1)!)
            .toSet();
      }

      final Set<String> tokyo = scopeOf('Asia/Tokyo');
      final Set<String> honolulu = scopeOf('Pacific/Honolulu');

      expect(
        tokyo,
        isNotEmpty,
        reason:
            'Parsed an EMPTY scope for the Asia/Tokyo sweep. If that step '
            'stopped using a `run: |` block with one `test/dir/ \\` per '
            'line, this parity check silently compares two empty sets and '
            'proves nothing — fix the parser, do not delete the test.',
      );
      expect(
        honolulu,
        equals(tokyo),
        reason:
            'The Asia/Tokyo and Pacific/Honolulu sweeps cover DIFFERENT '
            'directories. They are mirror halves of one gate: Tokyo catches '
            'host-local fixture hours < 06:00, Honolulu catches >= 11:00. A '
            'directory present in only one of them is covered in only one '
            'day-boundary direction, which is exactly the half-coverage the '
            'Honolulu step was added to end. Keep the two lists identical.',
      );
    });
  });
}
