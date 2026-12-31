// Phase 1.5 — Unit tests for the `Failure` sealed hierarchy.
//
// Strategy: pump a minimal `MaterialApp` with `AppLocalizations` configured
// for the Ukrainian locale, then call `failure.userMessage(ctx)` from inside
// a `Builder` that captures the live `BuildContext`. This tests the exact
// string that the UI would display without depending on any Riverpod or Dio
// infrastructure.
//
// Test count: 6 `testWidgets` (one per concrete `Failure` subtype) + 1 unit
// test for `ValidationFailure.fieldErrors` storage.

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pumps a `MaterialApp` with UA locale + `AppLocalizations` delegates and
/// returns the `AppLocalizations` instance resolved inside the widget tree.
///
/// The pump also triggers the test to process any pending timers/microtasks
/// so localization loading completes before the caller uses the returned
/// instance.
Future<AppLocalizations> _pumpAndGetL10n(WidgetTester tester) async {
  late AppLocalizations captured;

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('uk', 'UA'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (ctx) {
          captured = AppLocalizations.of(ctx);
          return const SizedBox.shrink();
        },
      ),
    ),
  );

  // Let the localizations delegate complete its `SynchronousFuture` load.
  await tester.pumpAndSettle();

  return captured;
}

/// Pumps the widget tree and resolves [failure.userMessage] inside the live
/// `BuildContext`. Returns the resolved string.
Future<String> _resolveMessage(WidgetTester tester, Failure failure) async {
  late String resolved;

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('uk', 'UA'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (ctx) {
          resolved = failure.userMessage(ctx);
          return const SizedBox.shrink();
        },
      ),
    ),
  );

  await tester.pumpAndSettle();

  return resolved;
}

void main() {
  testWidgets('a client conflict in another year names it (778 D1)', (
    tester,
  ) async {
    late String message;
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 6, 15, 12)),
        ],
        child: MaterialApp(
          locale: const Locale('uk', 'UA'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (ctx) {
              message = ClientBookingConflictFailure(
                providerView: true,
                startsAt: DateTime.utc(2027, 3, 9, 8),
                endsAt: DateTime.utc(2027, 3, 9, 8, 25),
              ).userMessage(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(message, contains('вт, 9 бер 2027 · 10:00–10:25'));
  });

  group('Failure.userMessage — Ukrainian locale', () {
    testWidgets('NetworkFailure returns errNetwork', (tester) async {
      final l10n = await _pumpAndGetL10n(tester);
      final msg = await _resolveMessage(tester, const NetworkFailure());
      expect(msg, equals(l10n.errNetwork));
    });

    testWidgets('NotFoundFailure returns errNotFound', (tester) async {
      final l10n = await _pumpAndGetL10n(tester);
      final msg = await _resolveMessage(tester, const NotFoundFailure());
      expect(msg, equals(l10n.errNotFound));
    });

    testWidgets('UnauthorizedFailure returns errUnauthorized', (tester) async {
      final l10n = await _pumpAndGetL10n(tester);
      final msg = await _resolveMessage(tester, const UnauthorizedFailure());
      expect(msg, equals(l10n.errUnauthorized));
    });

    testWidgets('ValidationFailure returns errValidation', (tester) async {
      final l10n = await _pumpAndGetL10n(tester);
      final msg = await _resolveMessage(
        tester,
        const ValidationFailure(fieldErrors: {'email': 'Invalid format'}),
      );
      expect(msg, equals(l10n.errValidation));
    });

    testWidgets('ServerFailure returns errServer', (tester) async {
      final l10n = await _pumpAndGetL10n(tester);
      final msg = await _resolveMessage(
        tester,
        const ServerFailure(statusCode: 503),
      );
      expect(msg, equals(l10n.errServer));
    });

    testWidgets('UnknownFailure returns errUnknown', (tester) async {
      final l10n = await _pumpAndGetL10n(tester);
      final msg = await _resolveMessage(tester, const UnknownFailure());
      expect(msg, equals(l10n.errUnknown));
    });

    testWidgets(
      'EmailAlreadyRegisteredFailure.userMessage returns errEmailAlreadyRegistered',
      (tester) async {
        final l10n = await _pumpAndGetL10n(tester);
        final msg = await _resolveMessage(
          tester,
          const EmailAlreadyRegisteredFailure(),
        );
        expect(
          msg,
          equals(l10n.errEmailAlreadyRegistered),
          reason:
              'EmailAlreadyRegisteredFailure.userMessage must return the '
              'errEmailAlreadyRegistered l10n key so the UI shows the correct '
              '"email already registered" message.',
        );
      },
    );

    testWidgets(
      'ConflictFailure.userMessage returns errConflict (Phase 14.0 — booking '
      'slot-taken / not-reschedulable)',
      (tester) async {
        final l10n = await _pumpAndGetL10n(tester);
        final msg = await _resolveMessage(tester, const ConflictFailure());
        expect(
          msg,
          equals(l10n.errConflict),
          reason:
              'ConflictFailure.userMessage must return the errConflict l10n '
              'key so createBooking/rescheduleBooking 409s show the '
              '"slot no longer available" copy, not a generic server error.',
        );
      },
    );

    // Beautica OTP task Phase A3/B2 — PasswordResetOtpFailure.
    testWidgets(
      'PasswordResetOtpFailure.invalidCode returns resetOtpErrInvalidCode',
      (tester) async {
        final l10n = await _pumpAndGetL10n(tester);
        final msg = await _resolveMessage(
          tester,
          const PasswordResetOtpFailure(
            code: PasswordResetOtpErrorCode.invalidCode,
          ),
        );
        expect(
          msg,
          equals(l10n.resetOtpErrInvalidCode),
          reason:
              'PasswordResetOtpFailure.invalidCode must return the '
              'resetOtpErrInvalidCode l10n key — NEVER the email-verification '
              '"already verified" copy from VerificationFailure, which does '
              'not apply to a password reset.',
        );
      },
    );

    testWidgets(
      'PasswordResetOtpFailure.codeExpired returns resetOtpErrCodeExpired',
      (tester) async {
        final l10n = await _pumpAndGetL10n(tester);
        final msg = await _resolveMessage(
          tester,
          const PasswordResetOtpFailure(
            code: PasswordResetOtpErrorCode.codeExpired,
          ),
        );
        expect(msg, equals(l10n.resetOtpErrCodeExpired));
      },
    );
  });

  group('ValidationFailure — fieldErrors storage', () {
    test('stores fieldErrors map correctly', () {
      const failure = ValidationFailure(
        fieldErrors: {
          'email': 'Must be a valid email address',
          'phone': 'Phone number is required',
        },
      );

      expect(failure.fieldErrors['email'], 'Must be a valid email address');
      expect(failure.fieldErrors['phone'], 'Phone number is required');
      expect(failure.fieldErrors, hasLength(2));
    });

    test('fieldErrors is empty when no field errors supplied', () {
      const failure = ValidationFailure(fieldErrors: {});
      expect(failure.fieldErrors, isEmpty);
    });
  });

  group('ProviderMissingCityFailure.userMessage', () {
    testWidgets('returns verificationErrProviderMissingCity l10n string', (
      tester,
    ) async {
      final l10n = await _pumpAndGetL10n(tester);
      final msg = await _resolveMessage(
        tester,
        const ProviderMissingCityFailure(),
      );
      expect(
        msg,
        equals(l10n.verificationErrProviderMissingCity),
        reason:
            'ProviderMissingCityFailure.userMessage must return the '
            'verificationErrProviderMissingCity l10n key so the UI shows the '
            '"go back to step 3" recovery message.',
      );
    });

    test('cause is nullable and defaults to null', () {
      const failure = ProviderMissingCityFailure();
      expect(failure.cause, isNull);
    });

    test('cause is preserved when supplied', () {
      final underlying = Exception('draft cleared');
      final failure = ProviderMissingCityFailure(cause: underlying);
      expect(failure.cause, same(underlying));
    });
  });

  group('Failure — cause storage', () {
    test('cause is preserved on NetworkFailure', () {
      final underlying = Exception('socket closed');
      final failure = NetworkFailure(cause: underlying);
      expect(failure.cause, same(underlying));
    });

    test('ServerFailure stores statusCode', () {
      const failure = ServerFailure(statusCode: 502);
      expect(failure.statusCode, 502);
    });

    test('ServerFailure statusCode is nullable', () {
      const failure = ServerFailure();
      expect(failure.statusCode, isNull);
    });

    test('cause is preserved on ConflictFailure', () {
      final underlying = Exception('409 slot conflict');
      final failure = ConflictFailure(cause: underlying);
      expect(failure.cause, same(underlying));
    });
  });

  test('should_notLeakResponseBody_when_failureToString', () {
    final opts = RequestOptions(path: '/api/v1/notifications');
    final err = DioException(
      requestOptions: opts,
      response: Response<dynamic>(
        requestOptions: opts,
        statusCode: 500,
        data: <String, Object?>{'message': 'Олена Коваленко +380501234567'},
      ),
      type: DioExceptionType.badResponse,
    );
    final text = ServerFailure(statusCode: 500, cause: err).toString();
    expect(text, isNot(contains('Олена')));
    expect(text, isNot(contains('380501234567')));
    expect(text, contains('ServerFailure'));
    expect(text, contains('500'));
    expect(const NetworkFailure().toString(), 'NetworkFailure()');
  });

  group(
    'PhoneIdentityFailure appCheckFailed names the platform store (639)',
    () {
      const PhoneIdentityFailure failure = PhoneIdentityFailure(
        code: PhoneIdentityErrorCode.appCheckFailed,
      );

      testWidgets('iPhone → the App Store copy', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final AppLocalizations l10n = await _pumpAndGetL10n(tester);
        final String text = await _resolveMessage(tester, failure);
        // testWidgets checks foundation vars before tearDown: reset in the body.
        debugDefaultTargetPlatformOverride = null;
        expect(text, l10n.errAppCheckFailedAppStore);
        expect(text, contains('App Store'));
        expect(text, isNot(contains('Google Play')));
      });

      testWidgets('Android → the Google Play copy (unchanged)', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final AppLocalizations l10n = await _pumpAndGetL10n(tester);
        final String text = await _resolveMessage(tester, failure);
        debugDefaultTargetPlatformOverride = null;
        expect(text, l10n.errAppCheckFailed);
        expect(text, contains('Google Play'));
      });
    },
  );
}
