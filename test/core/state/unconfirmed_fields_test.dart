// Phase 694 (D6 + D7) — the rules of the unconfirmed fields, outcome by outcome.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/state/unconfirmed_fields.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late UnconfirmedFields fields;
  setUp(() => fields = UnconfirmedFields());

  const ValidationFailure rejected = ValidationFailure(
    fieldErrors: <String, String>{},
  );

  String? sent(String field) => fields.changed(field, 'start', 'start');

  test('a confirmed field is sent only when it differs from its start', () {
    expect(sent('name'), isNull);
    expect(fields.changed('name', 'new', 'start'), 'new');
    expect(fields.changed('name', '', 'start'), '', reason: 'clear');
    expect(fields.isNotEmpty, isFalse);
  });

  test('an unknown outcome marks the sent fields and only them', () {
    fields.settle(const NetworkFailure(), <String>['name']);
    expect(fields.isNotEmpty, isTrue);
    expect(sent('name'), 'start');
    expect(sent('bio'), isNull);
  });

  test('a rejected save marks nothing and keeps an earlier mark', () {
    fields.settle(rejected, <String>['name']);
    expect(fields.isNotEmpty, isFalse);

    fields.settle(const ServerFailure(statusCode: 500), <String>['name']);
    fields.settle(rejected, <String>['bio']);
    expect(sent('name'), 'start');
    expect(sent('bio'), isNull);
  });

  test('a successful save clears every mark', () {
    fields.settle(const NetworkFailure(), <String>['name', 'bio']);
    fields.settle(null, <String>['name']);
    expect(fields.isNotEmpty, isFalse);
    expect(sent('bio'), isNull);
  });

  group('track', () {
    test('success returns the result and clears', () async {
      fields.settle(const NetworkFailure(), <String>['name']);
      expect(await fields.track(<String>['name'], () async => 7), 7);
      expect(fields.isNotEmpty, isFalse);
    });

    for (final (String name, Object error, bool marks)
        in <(String, Object, bool)>[
          ('a Failure', const NetworkFailure(), true),
          ('a rejection', rejected, false),
          ('a non-Failure', StateError('boom'), true),
        ]) {
      test('$name is rethrown, marks: $marks', () async {
        await expectLater(
          fields.track<void>(<String>['name'], () async => throw error),
          throwsA(same(error)),
        );
        expect(fields.isNotEmpty, marks);
      });
    }
  });
}
