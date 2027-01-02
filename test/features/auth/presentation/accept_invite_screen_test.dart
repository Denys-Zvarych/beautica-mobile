// Phase 2.20 — Widget tests for AcceptInviteScreen.
//
// Design source:
//   docs/signup-designs/VelvetTouchDesign/lib/screens/accept_invite_screen.dart
//
// Key finders are ValueKey<String>-based so tests are locale-independent and
// survive localization copy changes without breaking.
//
// Covered scenarios:
//   1. Loading state: acceptInviteProvider in AsyncLoading → CircularProgressIndicator
//      shown; CTA absent.
//   2. Invalid token: notifier emits AsyncError → AuthBanner present; CTA absent.
//   3. Valid token: notifier emits AsyncData(InviteDetails) → salon + masked
//      invited phone shown; phone step first (M521), then SMS code, then the
//      password form with the CTA (invite_accept).
//   4. Password < 8 chars → CTA disabled (PasswordChecklist rules unmet).
//      The invite path shares the SAME 8-char minimum as register/reset —
//      see `passwordRules`'s default (fixed 2026-09-01; it used to override
//      minLength to 12, diverging from the backend's @StrongPassword policy).
//   5. Accept success: after phone + code (M521), fill valid 8+ char
//      password + firstName + lastName →
//      tap CTA → FakeAuthRepository.acceptInviteCalls has 1 entry;
//      router navigates to /.
//   6. Accept failure: repository throws ValidationFailure → inline error shown;
//      user stays on screen; CTA still present.
//
// Override strategy:
//   - acceptInviteProvider(token) overrideWith — controls the validate-step state.
//   - authRepositoryProvider overrideWith  — controls the accept-step result.
//   - secureStorageProvider overrideWith   — prevents FlutterSecureStorage
//     platform-channel access during tests.

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/phone_code_step.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/invite_details.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/accept_invite_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/auth_scaffold.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/password_checklist.dart';
import 'package:beautica_mobile/features/auth/state/accept_invite_notifier.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import '../../../helpers/fakes/fake_social_providers.dart';
import '../../../helpers/fakes/fake_social_ticket_clock.dart';
import 'package:beautica_mobile/core/time/social_ticket_clock.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import '../../../helpers/fakes/fake_social_sign_in_service.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/features/auth/state/login_notice_notifier.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import '../../../helpers/authed_router_harness.dart';
import '../../../helpers/back_router.dart';

const String _kToken = 'test-invite-token';

final _validInvite = InviteDetails(
  phoneMasked: '+380 •• ••• •• 45',
  salonName: 'Salon Lumière',
  role: UserRole.salonMaster,
  expiresAt: DateTime.now().add(const Duration(hours: 48)),
);

// ---------------------------------------------------------------------------
// Router factory
// ---------------------------------------------------------------------------

// Invite-accept post-success failure design (2026-09-01), item 14 — distinct
// marker TYPES (not a shared generic Scaffold+Text('login')) for the home
// and login destinations. go_router's literal-vs-dynamic route shadowing can
// make declaration order alone resolve the wrong builder while still
// rendering matching-looking output; asserting `find.byType(_LoginProbe)`
// pins that the LOGIN route's own builder actually ran, not merely that a
// Text widget with the string 'login' exists somewhere in the tree.
class _LoginProbe extends StatelessWidget {
  const _LoginProbe();
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('login')));
}

class _HomeProbe extends StatelessWidget {
  const _HomeProbe();
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('home')));
}

GoRouter _makeRouter({String token = _kToken}) => GoRouter(
  initialLocation: '${RouteNames.acceptInvite}?token=$token',
  redirect: (context, state) => null,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.acceptInvite,
      builder: (context, state) {
        final t = state.uri.queryParameters['token'] ?? '';
        return AcceptInviteScreen(token: t);
      },
    ),
    GoRoute(
      path: RouteNames.home,
      builder: (context, state) => const _HomeProbe(),
    ),
    GoRoute(
      path: RouteNames.login,
      builder: (context, state) => const _LoginProbe(),
    ),
  ],
);

// ---------------------------------------------------------------------------
// Pump helpers
// ---------------------------------------------------------------------------

/// Pumps the screen with an [AsyncData] invite (the common "valid token" path).
Future<FakeAuthRepository> _pumpValid(
  WidgetTester tester, {
  InviteDetails? invite,
  Object? acceptResult,
  // Phase 443 — tick the required terms-consent box after pumping so the
  // pre-443 tests keep exercising the password/name gate alone.
  bool tickTerms = true,
  // M521 — walk phone → code first (the form lives on the details step).
  bool advanceToDetails = true,
  void Function(FakeAuthRepository repo)? configure,
  // Phase 676 — server-enabled social providers + a scripted provider service.
  Set<SocialProvider> socialEnabled = const <SocialProvider>{},
  FakeSocialSignInService? socialService,
  SocialTicketClock? ticketClock,
  SocialProviders Function()? providers,
  FakeSocialSignInService? appleService,
}) async {
  final repo = FakeAuthRepository()..acceptInviteResult = acceptResult;
  configure?.call(repo);
  final storage = FakeSecureStorage();
  final router = _makeRouter();
  addTearDown(router.dispose);

  final effectiveInvite = invite ?? _validInvite;

  await tester.pumpWidget(
    ProviderScope(
      retry: beauticaProviderRetry,
      overrides: [
        socialProvidersProvider.overrideWith(
          providers ?? FakeSocialProviders.with_(socialEnabled),
        ),
        if (socialService != null)
          socialSignInServiceProvider.overrideWithValue(socialService),
        if (appleService != null)
          appleSocialSignInServiceProvider.overrideWithValue(appleService),
        if (ticketClock != null)
          socialTicketClockProvider.overrideWithValue(ticketClock),
        authRepositoryProvider.overrideWith((_) => repo),
        secureStorageProvider.overrideWithValue(storage),
        acceptInviteProvider(_kToken).overrideWith(
          () => _StubAcceptInviteNotifier(AsyncData(effectiveInvite)),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (advanceToDetails) await _advanceToDetails(tester);
  if (tickTerms && advanceToDetails) await _tickTerms(tester);
  return repo;
}

/// M521 — a phone whose last two digits match [_validInvite]'s mask.
const String _kInvitedPhoneTyped = '0671234545';
const String _kInvitedPhone = '+380671234545';
const String _kCode = '123456';

final Finder _phoneField = find.byKey(const ValueKey<String>('invite_phone'));
final Finder _sendCodeCta = find.byKey(
  const ValueKey<String>('invite_send_code'),
);
final Finder _codeField = find.byKey(
  const ValueKey<String>('phone_code_input'),
);
final Finder _codeSubmit = find.byKey(
  const ValueKey<String>('phone_code_submit'),
);

/// M521 — phone step: types [phone] and taps «Надіслати код».
Future<void> _sendCode(
  WidgetTester tester, {
  String phone = _kInvitedPhoneTyped,
}) async {
  await tester.enterText(_phoneField, phone);
  await tester.pump();
  await tester.tap(_sendCodeCta);
  await tester.pumpAndSettle();
}

/// M521 — code step: enters [code] and taps «Підтвердити».
Future<void> _confirmCode(WidgetTester tester, {String code = _kCode}) async {
  await tester.enterText(_codeField, code);
  await tester.pump();
  await tester.tap(_codeSubmit);
  await tester.pumpAndSettle();
}

/// Fills a valid password + first + last name on the details step.
Future<void> _fillDetails(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const ValueKey<String>('invite_password')),
    'StrongPassword12',
  );
  await tester.ensureVisible(
    find.byKey(const ValueKey<String>('invite_first_name')),
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('invite_first_name')),
    'Марія',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('invite_last_name')),
    'Бондар',
  );
  await tester.pump();
}

/// M521 — walks phone → SMS code → the password / name / consent step.
Future<void> _advanceToDetails(WidgetTester tester) async {
  await _sendCode(tester);
  await _confirmCode(tester);
}

const ValueKey<String> _termsBox = ValueKey<String>('invite_terms_checkbox');

/// Phase 443 — ticks the required terms-consent checkbox (no-op if ticked).
Future<void> _tickTerms(WidgetTester tester) async {
  if (tester.widget<Checkbox>(find.byKey(_termsBox)).value != true) {
    await tester.ensureVisible(find.byKey(_termsBox));
    await tester.tap(find.byKey(_termsBox));
    await tester.pump();
  }
}

/// Pumps the screen with an [AsyncLoading] state (token validation in-flight).
Future<void> _pumpLoading(WidgetTester tester) async {
  final repo = FakeAuthRepository();
  final storage = FakeSecureStorage();
  final router = _makeRouter();
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      retry: beauticaProviderRetry,
      overrides: [
        socialProvidersProvider.overrideWith(FakeSocialProviders.new),
        authRepositoryProvider.overrideWith((_) => repo),
        secureStorageProvider.overrideWithValue(storage),
        acceptInviteProvider(
          _kToken,
        ).overrideWith(() => _StubAcceptInviteNotifier(const AsyncLoading())),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pump(); // single pump — do not settle (stays loading)
}

/// Pumps the screen with an [AsyncError] state (invalid / expired token).
Future<void> _pumpError(
  WidgetTester tester, {
  Failure failure = const ValidationFailure(fieldErrors: <String, String>{}),
}) async {
  final repo = FakeAuthRepository();
  final storage = FakeSecureStorage();
  final router = _makeRouter();
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      retry: beauticaProviderRetry,
      overrides: [
        socialProvidersProvider.overrideWith(FakeSocialProviders.new),
        authRepositoryProvider.overrideWith((_) => repo),
        secureStorageProvider.overrideWithValue(storage),
        acceptInviteProvider(_kToken).overrideWith(
          () => _StubAcceptInviteNotifier(
            AsyncError<InviteDetails>(failure, StackTrace.empty),
          ),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

// ---------------------------------------------------------------------------
// Stub notifier
// ---------------------------------------------------------------------------

/// Synchronously-resolving stub that bypasses the real validate-invite HTTP call.
class _StubAcceptInviteNotifier extends AcceptInviteNotifier {
  _StubAcceptInviteNotifier(this._value);

  final AsyncValue<InviteDetails> _value;

  // Completer used for the loading state — kept in memory so the pending
  // future is never garbage-collected while the test is running. It is never
  // completed, which leaves the provider in AsyncLoading for the test's
  // lifetime WITHOUT creating a timer (unlike Future.delayed).
  static final Completer<InviteDetails> _pendingCompleter =
      Completer<InviteDetails>();

  @override
  FutureOr<InviteDetails> build(String token) {
    // Synchronously return the value (or throw for error) so tests are
    // deterministic without async gaps.
    final v = _value;
    return switch (v) {
      AsyncData(:final value) => value,
      AsyncError(:final error, :final stackTrace) => Error.throwWithStackTrace(
        error,
        stackTrace,
      ),
      _ => _pendingCompleter.future,
    };
  }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('AcceptInviteScreen', () {
    // ── 1. Loading state ─────────────────────────────────────────────────
    testWidgets(
      '1. loading state shows CircularProgressIndicator, CTA absent',
      (WidgetTester tester) async {
        await _pumpLoading(tester);

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('invite_accept')),
          findsNothing,
        );
      },
    );

    // ── 2. Error state ───────────────────────────────────────────────────
    testWidgets(
      '2. invalid token: AsyncError → AuthBanner present, CTA absent',
      (WidgetTester tester) async {
        await _pumpError(tester);

        expect(find.byType(AuthBanner), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('invite_accept')),
          findsNothing,
        );
      },
    );

    // ── 3. Valid token shows the phone step (M521) ──────────────────────
    testWidgets('3. valid token: preview shows salon + MASKED invited phone; '
        'the phone step comes first, the password form only after the code', (
      WidgetTester tester,
    ) async {
      await _pumpValid(tester, advanceToDetails: false);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );

      expect(find.text(_validInvite.phoneMasked), findsOneWidget);
      expect(find.text(_validInvite.salonName), findsOneWidget);
      expect(find.text(l10n.inviteSalonLabel), findsOneWidget);
      expect(find.text(l10n.invitePhoneMaskedLabel), findsOneWidget);
      expect(find.text(l10n.invitePhoneHelper), findsOneWidget);
      expect(_phoneField, findsOneWidget);
      expect(_sendCodeCta, findsOneWidget);
      expect(find.byKey(const ValueKey<String>('invite_accept')), findsNothing);
      expect(find.byType(PasswordChecklist), findsNothing);

      // After phone + code: the details step with the same preview card.
      await _advanceToDetails(tester);
      expect(find.text(_validInvite.phoneMasked), findsOneWidget);
      expect(find.text(l10n.inviteDetailsSubtitle), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('invite_accept')),
        findsOneWidget,
      );
      expect(find.byType(PasswordChecklist), findsOneWidget);
      expect(_phoneField, findsNothing);
    });

    // ── 4. Short password disables CTA ───────────────────────────────────
    testWidgets(
      '4. password < 8 chars → PasswordChecklist shows unmet rules, CTA disabled',
      (WidgetTester tester) async {
        await _pumpValid(tester);

        // 7-char password — below the shared 8-char minimum (passwordRules'
        // default, matching register/reset and the backend's @StrongPassword
        // policy).
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_password')),
          'Short1A',
        );
        await tester.pump();

        // At least the length rule is unmet — radio_button_unchecked present.
        expect(find.byIcon(Icons.radio_button_unchecked), findsWidgets);

        // Tap CTA — it is disabled so no calls should be made.
        final repo = await _pumpValid(tester);
        await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
        await tester.pumpAndSettle();
        expect(repo.acceptInviteCalls, isEmpty);
      },
    );

    // ── 5. Accept success — repository called, auth state transitions ────
    testWidgets(
      '5. valid form + accept success → acceptInviteCalls has 1 entry',
      (WidgetTester tester) async {
        final repo = await _pumpValid(tester);

        // Fill all required fields.
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_password')),
          'StrongPassword12',
        );
        await tester.pump();

        // Scroll so the name fields are visible before tapping.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_first_name')),
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_first_name')),
          'Марія',
        );
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_last_name')),
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_last_name')),
          'Бондар',
        );
        await tester.pump();

        await tester.pump();

        // Tap the CTA.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));

        // pump enough frames for the async acceptInvite() + snackbar to settle.
        // We use explicit pump calls rather than pumpAndSettle so the snackbar
        // animation timer does not block indefinitely.
        await tester.pump(); // begin async
        await tester.pump(const Duration(milliseconds: 100)); // repo completes
        await tester.pump(const Duration(milliseconds: 100)); // state update

        // Repository was called exactly once with the correct arguments.
        expect(repo.acceptInviteCalls.length, 1);
        expect(repo.acceptInviteCalls.first.token, _kToken);
        expect(repo.acceptInviteCalls.first.password, 'StrongPassword12');
        expect(repo.acceptInviteCalls.first.firstName, 'Марія');
        expect(repo.acceptInviteCalls.first.lastName, 'Бондар');

        // Navigation to / is triggered by the router redirect reacting to the
        // AuthSession becoming Authenticated. In this test router the redirect
        // is stubbed to null (the full redirect path is covered by NL-22).
        //
        // The observable proxy here is the success snackbar that the screen
        // shows immediately before the router fires — its presence confirms
        // the success branch (data state) was reached and that the screen
        // *would* navigate to / in the production router.
        await tester.pump(const Duration(milliseconds: 50));
        final l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );
        expect(
          find.text(l10n.inviteSuccessSnackbar),
          findsOneWidget,
          reason:
              'Successful invite accept must show the success snackbar, '
              'which is the on-screen indicator that the screen is about '
              'to navigate to home (/)',
        );
      },
    );

    // ── 7. Password rules partially unmet → CTA disabled ────────────────
    //
    // The invite path enforces the same 3 rules as register/reset: length >= 8,
    // has digit, has uppercase. A 13-char lowercase-only string with a digit
    // meets the length rule but fails the uppercase rule — the PasswordChecklist
    // must show at least one
    // unmet row, the _formValid getter returns false, and the CTA stays
    // disabled (onPressed == null), so no acceptInvite call is made.
    //
    // This replaces the originally-planned "confirm-password mismatch" test:
    // AcceptInviteScreen has no confirm-password field — password policy rules
    // are the sole pre-submit gate. Testing a password that satisfies length but
    // not all rules is the equivalent "partial input" coverage for this screen.
    testWidgets(
      '7. password meets length but not all rules → checklist unmet row shown, '
      'CTA disabled, no submit call',
      (WidgetTester tester) async {
        final repo = await _pumpValid(tester);

        // 13 chars (well over the 8-char minimum), has a digit, but ALL
        // LOWERCASE — fails the uppercase rule.
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_password')),
          'weakpassword1',
        );
        await tester.pump();

        // At least one unmet rule must be visible (radio_button_unchecked).
        expect(find.byIcon(Icons.radio_button_unchecked), findsWidgets);

        // Fill first + last name so those fields are not blocking the gate.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_first_name')),
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_first_name')),
          'Марія',
        );
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_last_name')),
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_last_name')),
          'Бондар',
        );
        await tester.pump();

        // Attempt to tap the CTA — it is disabled (onPressed == null on the
        // NeumorphicButton). A tap on a disabled GestureDetector is a no-op.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('invite_accept')),
          warnIfMissed: false,
        );
        await tester.pump(const Duration(milliseconds: 100));

        // The repository must not have been called.
        expect(repo.acceptInviteCalls, isEmpty);
      },
    );

    // ── 8. Phone step → code step (M521) ─────────────────────────────────
    testWidgets(
      '8. the phone field masks input; «Надіслати код» sends the +380 number '
      'and the code step shows it formatted; the code is verified for it',
      (WidgetTester tester) async {
        final repo = await _pumpValid(tester, advanceToDetails: false);

        await tester.enterText(_phoneField, _kInvitedPhoneTyped);
        await tester.pump();
        expect(find.text('+380 67 123 45 45'), findsOneWidget);

        await tester.tap(_sendCodeCta);
        await tester.pumpAndSettle();
        expect(repo.sendRegistrationCodeCalls, <String>[_kInvitedPhone]);
        expect(_codeField, findsOneWidget);
        expect(find.textContaining('+380 67 123 45 45'), findsOneWidget);

        await _confirmCode(tester);
        expect(repo.verifyRegistrationCodeCalls, hasLength(1));
        expect(repo.verifyRegistrationCodeCalls.single.phone, _kInvitedPhone);
        expect(repo.verifyRegistrationCodeCalls.single.code, _kCode);
      },
    );

    testWidgets('8a. a non-UA-mobile number is refused inline, no SMS', (
      WidgetTester tester,
    ) async {
      final repo = await _pumpValid(tester, advanceToDetails: false);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );
      await _sendCode(tester, phone: '0441234545');
      expect(repo.sendRegistrationCodeCalls, isEmpty);
      expect(
        find.descendant(
          of: _phoneField,
          matching: find.text(l10n.errPhoneNotUaMobile),
        ),
        findsOneWidget,
      );
    });

    testWidgets('8b. a number whose tail contradicts the masked invite phone '
        'is refused with the mismatch copy BEFORE any SMS', (
      WidgetTester tester,
    ) async {
      final repo = await _pumpValid(tester, advanceToDetails: false);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );
      await _sendCode(tester, phone: '0671234599');
      expect(repo.sendRegistrationCodeCalls, isEmpty);
      expect(
        find.descendant(
          of: _phoneField,
          matching: find.text(l10n.errInvitePhoneMismatch),
        ),
        findsOneWidget,
      );
      // Editing clears it.
      await tester.enterText(_phoneField, _kInvitedPhoneTyped);
      await tester.pump();
      expect(find.text(l10n.errInvitePhoneMismatch), findsNothing);
    });

    testWidgets('8c. a wrong SMS code stays on the code step with the M515 '
        'inline banner', (WidgetTester tester) async {
      await _pumpValid(
        tester,
        advanceToDetails: false,
        configure: (repo) =>
            repo.verifyRegistrationCodeResult = const PhoneIdentityFailure(
              code: PhoneIdentityErrorCode.invalidCode,
            ),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );
      await _sendCode(tester);
      await _confirmCode(tester);
      expect(
        find.byKey(const ValueKey<String>('phone_code_error')),
        findsOneWidget,
      );
      expect(find.text(l10n.errPhoneCodeInvalid), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('invite_accept')), findsNothing);
    });

    // ── 9. Accept carries the registration ticket (B520, AUTH-52) ────────
    testWidgets(
      '9. accept sends the registration ticket from the code step and no '
      'phoneNumber',
      (WidgetTester tester) async {
        final repo = await _pumpValid(tester);
        await _fillDetails(tester);
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(repo.acceptInviteCalls, hasLength(1));
        expect(repo.acceptInviteTicketCalls, <String?>['ticket-1']);
        expect(repo.acceptInviteCalls.single.phoneNumber, isNull);
      },
    );

    testWidgets(
      '9a. 400 INVITE_PHONE_MISMATCH on accept returns to the phone step with '
      '«Номер не збігається з номером у запрошенні»; no hand-off to /login',
      (WidgetTester tester) async {
        final repo = await _pumpValid(
          tester,
          acceptResult: const PhoneIdentityFailure(
            code: PhoneIdentityErrorCode.invitePhoneMismatch,
          ),
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );
        await _fillDetails(tester);
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
        await tester.pumpAndSettle();

        expect(repo.acceptInviteCalls, hasLength(1));
        expect(find.byType(_LoginProbe), findsNothing);
        expect(
          find.descendant(
            of: _phoneField,
            matching: find.text(l10n.errInvitePhoneMismatch),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('invite_accept')),
          findsNothing,
        );
      },
    );

    testWidgets('9b. system back on the code step returns to the phone step '
        'instead of leaving the invite', (WidgetTester tester) async {
      await _pumpValid(tester, advanceToDetails: false);
      await _sendCode(tester);
      expect(_codeField, findsOneWidget);

      final bool handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(handled, isTrue);
      expect(_phoneField, findsOneWidget);
      expect(_codeField, findsNothing);
    });

    // ── 6. Accept failure shows inline error ─────────────────────────────
    testWidgets('6. accept failure → inline error shown, user stays on form', (
      WidgetTester tester,
    ) async {
      final repo = await _pumpValid(
        tester,
        acceptResult: const ValidationFailure(
          fieldErrors: <String, String>{'password': 'Too common'},
        ),
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_password')),
        'StrongPassword12',
      );
      await tester.pump();

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('invite_first_name')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_first_name')),
        'Марія',
      );
      await tester.pump();

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('invite_last_name')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_last_name')),
        'Бондар',
      );
      await tester.pump();

      await tester.pump();

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('invite_accept')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));

      // Explicit pump frames — the failure sets _inlineError synchronously
      // after the awaited acceptInvite() returns.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // Repository was called.
      expect(repo.acceptInviteCalls.length, 1);

      // A ValidationFailure with a non-empty fieldErrors map maps each message
      // onto the matching field's inline errorText — no generic banner.
      // The 'password' field error surfaces inline as 'Too common'.
      expect(find.text('Too common'), findsOneWidget);

      // The generic validation banner must NOT appear in this path.
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );
      expect(find.text(l10n.errValidation), findsNothing);

      // Screen is still on the form (CTA still present).
      expect(
        find.byKey(const ValueKey<String>('invite_accept')),
        findsOneWidget,
      );
      // Not navigated to /home.
      expect(find.text('home'), findsNothing);
    });

    // ── 11. Multi-field server errors map inline under each field ────────────
    testWidgets(
      '11. ValidationFailure{firstName, lastName} maps each message inline under '
      'its OWN field (no generic banner)',
      (WidgetTester tester) async {
        const firstNameMsg = 'Імʼя недопустиме';
        const lastNameMsg = 'Прізвище недопустиме';
        final repo = await _pumpValid(
          tester,
          acceptResult: const ValidationFailure(
            fieldErrors: <String, String>{
              'firstName': firstNameMsg,
              'lastName': lastNameMsg,
            },
          ),
        );

        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_password')),
          'StrongPassword12',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_first_name')),
          'Марія',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_last_name')),
          'Бондар',
        );
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));

        expect(repo.acceptInviteCalls.length, 1);

        // firstName error renders inline under the first-name field.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('invite_first_name')),
            matching: find.text(firstNameMsg),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('invite_last_name')),
            matching: find.text(lastNameMsg),
          ),
          findsOneWidget,
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );
        expect(find.text(l10n.errValidation), findsNothing);
      },
    );

    // ── 12. Empty fieldErrors + serverMessage → LOCALIZED banner, never raw ──
    // mobile-security, 2026-08: the inline banner must never render the raw
    // backend serverMessage — it's untrusted/untranslated text on a
    // `Semantics(liveRegion: true)` surface.
    //
    // SUPERSEDED by the invite-accept post-success design (2026-09-01): a
    // 400 with an EMPTY fieldErrors map is, on this endpoint, the backend's
    // generic "invite already used / expired / not found" BusinessException
    // — exactly the case that used to dead-end on a "try again" banner even
    // though the single-use token can never succeed on retry (the reported
    // incident). It is now mapped to InviteHandoffReason.inviteNoLongerValid
    // and the screen hands off to /login instead of showing any banner here
    // — see `AuthNotifier._inviteHandoffReason` and
    // `accept_invite_screen.dart`'s `error:` branch. The raw serverMessage
    // guarantee still holds (it is never shown, on either surface).
    testWidgets(
      '12. ValidationFailure with empty fieldErrors hands off to /login '
      'instead of a dead-end banner, and never leaks the raw serverMessage',
      (WidgetTester tester) async {
        const serverMsg = 'Запрошення недійсне';
        final repo = await _pumpValid(
          tester,
          acceptResult: const ValidationFailure(
            fieldErrors: <String, String>{},
            serverMessage: serverMsg,
          ),
        );

        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_password')),
          'StrongPassword12',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_first_name')),
          'Марія',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_last_name')),
          'Бондар',
        );
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        expect(repo.acceptInviteCalls.length, 1);

        // The screen hands off to /login — pin the resolved page TYPE
        // (_LoginProbe), not just matching text, per the go_router
        // literal-vs-dynamic shadowing trap.
        expect(find.byType(_LoginProbe), findsOneWidget);
        expect(find.byType(_HomeProbe), findsNothing);
        expect(find.byType(AcceptInviteScreen), findsNothing);

        // item 14: loginNoticeProvider holds the matching reason AND the
        // phone the invitee confirmed (M521 — the login identifier accepts
        // it; the invite itself only carries a masked phone).
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        final notice = container.read(loginNoticeProvider);
        expect(notice, isNotNull);
        expect(notice!.reason, InviteHandoffReason.inviteNoLongerValid);
        expect(notice.email, _kInvitedPhone);

        // item 15: the generic banner never renders on any invite-terminal
        // path — neither errUnknown nor errValidation copy anywhere.
        final l10n = lookupAppLocalizations(const Locale('uk'));
        expect(find.text(l10n.errUnknown), findsNothing);
        expect(find.text(l10n.errValidation), findsNothing);

        // Never leak the raw backend serverMessage, on either surface.
        expect(find.text(serverMsg), findsNothing);
      },
    );

    // ── 14b. ResponseUnusableFailure → hand-off (accountReady reason) ────
    //
    // Distinct from test 12 (ValidationFailure/inviteNoLongerValid): a 2xx
    // response the client could not parse must hand off with reason
    // accountReady — the account WAS created, only the mapping failed.
    testWidgets('14b. ResponseUnusableFailure hands off to /login with reason '
        'accountReady and the confirmed phone', (WidgetTester tester) async {
      final repo = await _pumpValid(
        tester,
        acceptResult: const ResponseUnusableFailure(),
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_password')),
        'StrongPassword12',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_first_name')),
        'Марія',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_last_name')),
        'Бондар',
      );
      await tester.pump();

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('invite_accept')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(repo.acceptInviteCalls.length, 1);
      expect(find.byType(_LoginProbe), findsOneWidget);
      expect(find.byType(AcceptInviteScreen), findsNothing);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      final notice = container.read(loginNoticeProvider);
      expect(notice, isNotNull);
      expect(notice!.reason, InviteHandoffReason.accountReady);
      expect(notice.email, _kInvitedPhone);
    });

    // ── 16. Preview error branch: loginSubmit action on the invite-invalid
    //        banner hands off with reason inviteNoLongerValid ──────────────
    //
    // This is the OTHER hand-off entry point: acceptInviteProvider's OWN
    // error: branch (invalid/expired token discovered on screen load, before
    // any form submit), not AuthNotifier.acceptInvite's. No email is known
    // here — the invite was never successfully loaded.
    testWidgets(
      '16. tapping the invite-invalid banner\'s loginSubmit action navigates '
      'to /login with inviteNoLongerValid set',
      (WidgetTester tester) async {
        await _pumpError(tester);

        expect(find.byType(AuthBanner), findsOneWidget);
        final actionFinder = find.byKey(
          const ValueKey<String>('auth_banner_action'),
        );
        expect(actionFinder, findsOneWidget);

        await tester.tap(actionFinder);
        await tester.pumpAndSettle();

        expect(find.byType(_LoginProbe), findsOneWidget);
        expect(find.byType(AcceptInviteScreen), findsNothing);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        final notice = container.read(loginNoticeProvider);
        expect(notice, isNotNull);
        expect(notice!.reason, InviteHandoffReason.inviteNoLongerValid);
        expect(
          notice.email,
          isNull,
          reason:
              'no invite was ever successfully loaded on this path, so no '
              'email can be prefilled',
        );
      },
    );

    // ── Validation alignment (2026-09-01 pass, beyond the 18-item plan) ──
    //
    // The invite path shares the register/reset password policy
    // (min 8, ≥1 digit, ≥1 uppercase, AUTH-11 max 72 UTF-8 bytes —
    // validateNewPassword) instead of its old 12-char-minimum override (M521:
    // the phone moved to its own SMS-confirmed step). These pin the behaviour
    // at the SCREEN level (the shared validator functions themselves are
    // unit-tested in test/shared/validators/).

    /// Types [password] + valid names, taps accept, settles, returns the repo.
    Future<FakeAuthRepository> submitWithPassword(
      WidgetTester tester,
      String password,
    ) async {
      final repo = await _pumpValid(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_password')),
        password,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_first_name')),
        'Марія',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_last_name')),
        'Бондар',
      );
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('invite_accept')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      return repo;
    }

    group('validation alignment (password 8 / 72 bytes)', () {
      testWidgets(
        'exactly 8-char password (the new minimum) is ACCEPTED — would have '
        'been rejected under the old 12-char minimum',
        (WidgetTester tester) async {
          final repo = await _pumpValid(tester);

          // Exactly 8 chars, 1 digit, 1 uppercase — meets validateNewPassword
          // AND the checklist's 3 rules.
          await tester.enterText(
            find.byKey(const ValueKey<String>('invite_password')),
            'Passwo1d',
          );
          // The checklist row icon crossfades via AnimatedSwitcher (180ms) —
          // settle so the outgoing "unmet" icon has fully left the tree
          // before asserting on it.
          await tester.pumpAndSettle();

          // No unmet-rule icon should remain.
          expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);

          await tester.enterText(
            find.byKey(const ValueKey<String>('invite_first_name')),
            'Марія',
          );
          await tester.enterText(
            find.byKey(const ValueKey<String>('invite_last_name')),
            'Бондар',
          );
          await tester.pump();

          await tester.ensureVisible(
            find.byKey(const ValueKey<String>('invite_accept')),
          );
          await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 100));

          expect(
            repo.acceptInviteCalls.length,
            1,
            reason: 'an exactly-8-char strong password must be accepted',
          );
        },
      );

      testWidgets(
        'invite_password field still caps typed input at 128 chars (its own '
        'maxLength) — a 129-char value is truncated to 128 before any '
        'validator runs; that 128-char value is then rejected by the AUTH-11 '
        '72-byte cap (errPasswordTooLongBytes), not accepted',
        (WidgetTester tester) async {
          final repo = await submitWithPassword(
            tester,
            'Aa1${'x' * 126}', // 129 chars
          );

          final field = tester.widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey<String>('invite_password')),
              matching: find.byType(TextField),
            ),
          );
          expect(field.controller!.text.length, 128);
          final l10n = AppLocalizations.of(
            tester.element(find.byType(AcceptInviteScreen)),
          );
          expect(find.text(l10n.errPasswordTooLongBytes), findsOneWidget);
          expect(repo.acceptInviteCalls, isEmpty);
        },
      );

      testWidgets('AUTH-11: exactly 72 ASCII bytes is ACCEPTED', (
        WidgetTester tester,
      ) async {
        final repo = await submitWithPassword(
          tester,
          'Aa1${'x' * 69}', // 72 bytes
        );
        expect(repo.acceptInviteCalls.length, 1);
      });

      testWidgets('AUTH-11: 73 ASCII bytes is rejected inline with '
          'errPasswordTooLongBytes and blocks the accept call', (
        WidgetTester tester,
      ) async {
        final repo = await submitWithPassword(
          tester,
          'Aa1${'x' * 70}', // 73 bytes
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );
        expect(find.text(l10n.errPasswordTooLongBytes), findsOneWidget);
        expect(repo.acceptInviteCalls, isEmpty);
      });

      testWidgets(
        'AUTH-11: 37 × «ї» (37 chars, 74 UTF-8 bytes) is rejected although '
        'under 128 chars',
        (WidgetTester tester) async {
          final repo = await submitWithPassword(
            tester,
            'A1${'ї' * 36}', // 38 chars, 2 + 72 = 74 bytes
          );
          final l10n = AppLocalizations.of(
            tester.element(find.byType(AcceptInviteScreen)),
          );
          expect(find.text(l10n.errPasswordTooLongBytes), findsOneWidget);
          expect(repo.acceptInviteCalls, isEmpty);
        },
      );
    });

    // ── 10. Name no-digit validation (Step 2.7 Rule 3 regression) ────────────
    //
    // The first/last name fields delegate to the shared validateName, which
    // now rejects any Unicode decimal digit (mirrors backend @NoDigits). The
    // inline errorText is computed live from validateName, and _clientSideValid
    // gates the accept call on validateName(...) == null, so a digit blocks the
    // network request entirely. A hyphen / apostrophe name is accepted.
    testWidgets(
      '10a. first name with a digit shows errNameHasDigit inline and blocks the '
      'accept call client-side',
      (WidgetTester tester) async {
        final repo = await _pumpValid(tester);

        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_password')),
          'StrongPassword12',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_first_name')),
          'John2',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_last_name')),
          'Бондар',
        );
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );
        // Inline digit error under the first-name field.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('invite_first_name')),
            matching: find.text(l10n.errNameHasDigit),
          ),
          findsOneWidget,
        );
        // The digit blocked the network call client-side.
        expect(
          repo.acceptInviteCalls,
          isEmpty,
          reason: 'a digit in the name must block the accept call client-side',
        );
        expect(find.text('home'), findsNothing);
      },
    );

    testWidgets(
      '10b. last name with a digit shows errNameHasDigit inline and blocks the '
      'accept call client-side',
      (WidgetTester tester) async {
        final repo = await _pumpValid(tester);

        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_password')),
          'StrongPassword12',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_first_name')),
          'Марія',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_last_name')),
          'Kov4l',
        );
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('invite_last_name')),
            matching: find.text(l10n.errNameHasDigit),
          ),
          findsOneWidget,
        );
        expect(
          repo.acceptInviteCalls,
          isEmpty,
          reason: 'a digit in the name must block the accept call client-side',
        );
      },
    );

    testWidgets(
      '10c. hyphen / apostrophe names are accepted → no digit error, accept '
      'call fires',
      (WidgetTester tester) async {
        final repo = await _pumpValid(tester);

        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_password')),
          'StrongPassword12',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_first_name')),
          'Anne-Marie',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_last_name')),
          "O'Brien",
        );
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));

        final l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );
        expect(find.text(l10n.errNameHasDigit), findsNothing);
        expect(
          repo.acceptInviteCalls.length,
          1,
          reason: 'a hyphen/apostrophe name must pass the no-digit guard',
        );
        expect(repo.acceptInviteCalls.first.firstName, 'Anne-Marie');
        expect(repo.acceptInviteCalls.first.lastName, "O'Brien");
      },
    );
  });

  // ─────────────────────────────────────────────────────────────────────────
  // REGRESSION: 'accept_invite_screen' mount-key (patrol CI-hang guard)
  // ─────────────────────────────────────────────────────────────────────────
  //
  // Headless pre-push mirror of the CI-only native patrol test
  // (integration_test/patrol/deep_link_patrol_test.dart). Patrol cannot run on
  // the dev VM (no emulator), so this widget/router tier is the pre-push guard.
  //
  // THE BUG (fixed on feat/master-my-bookings-data-layer): the native deep-link
  // patrol test fired /reset-password, which NO manifest intent-filter matches →
  // Android opened it in the browser → the app backgrounded → the Flutter engine
  // stopped producing frames → `pumpUntilFound` hung for the full 900s CI
  // timeout. The fix retargets the patrol test to /invite/accept (the ONLY
  // approved App Link) and wraps AcceptInviteScreen.build() in a
  // KeyedSubtree(key: ValueKey('accept_invite_screen')) so the screen-container
  // key mounts on the FIRST FRAME in every async state — independent of the
  // token-validation network call.
  //
  // The load-bearing property that prevents the hang is: the mount-key renders
  // in the LOADING state, before (and without) any network completion. A fake
  // token settles loading→error and never reaches the `data` form, so the
  // patrol test asserts the CONTAINER key, not the form 'invite_accept' key.
  // These tests pin exactly that property at the Dart level.
  group('accept_invite_screen mount-key (patrol CI-hang regression)', () {
    const ValueKey<String> mountKey = ValueKey<String>('accept_invite_screen');

    // ── LOADING: key mounts on the first frame with NO network dependency ────
    // This is THE anti-regression assertion. The provider is left in a pending
    // (never-completing) future — the network never resolves — yet the
    // screen-container key must already be present. This is the exact property
    // that keeps the patrol `pumpUntilFound` from hanging: the key it polls is
    // available the instant go_router mounts the screen, no round-trip required.
    testWidgets(
      'R1. LOADING (pending future, no network) → accept_invite_screen key '
      'present on first frame',
      (WidgetTester tester) async {
        await _pumpLoading(tester);

        expect(
          find.byKey(mountKey),
          findsOneWidget,
          reason:
              'The mount-key MUST render on the loading frame, before any '
              'network completion — this is the property that prevents the '
              'patrol pumpUntilFound CI hang.',
        );
        // Proves we are genuinely in the loading state (not data): spinner
        // present, form CTA absent.
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('invite_accept')),
          findsNothing,
        );
      },
    );

    // ── ERROR: a fake/invalid token keeps the screen mounted (never data) ────
    testWidgets(
      'R2. ERROR (invalid token → AsyncError) → accept_invite_screen key still '
      'present; never reaches the data form',
      (WidgetTester tester) async {
        await _pumpError(tester);

        expect(
          find.byKey(mountKey),
          findsOneWidget,
          reason:
              'A fake token settles loading→error but the screen-container key '
              'must stay mounted; the patrol test targets this key precisely '
              'because a fake token never reaches the data form.',
        );
        // Error branch rendered, not the data form.
        expect(find.byType(AuthBanner), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('invite_accept')),
          findsNothing,
        );
      },
    );

    // ── PRECONDITION: key absent on a non-/invite/accept route ───────────────
    // Mirrors the patrol precondition (cold start settles to /login → the key
    // is findsNothing before the deep link fires). Guards against the key
    // leaking onto unrelated routes, which would make the patrol precondition
    // and destination assertions indistinguishable.
    testWidgets(
      'R3. PRECONDITION: on /login cold start the accept_invite_screen key is '
      'absent',
      (WidgetTester tester) async {
        final FakeAuthRepository repo = FakeAuthRepository();
        final FakeSecureStorage storage = FakeSecureStorage();
        final GoRouter router = GoRouter(
          initialLocation: RouteNames.login,
          redirect: (BuildContext context, GoRouterState state) => null,
          routes: <RouteBase>[
            GoRoute(
              path: RouteNames.acceptInvite,
              builder: (BuildContext context, GoRouterState state) =>
                  AcceptInviteScreen(
                    token: state.uri.queryParameters['token'] ?? '',
                  ),
            ),
            GoRoute(
              path: RouteNames.login,
              builder: (BuildContext context, GoRouterState state) =>
                  const Scaffold(body: Center(child: Text('login'))),
            ),
            GoRoute(
              path: RouteNames.home,
              builder: (BuildContext context, GoRouterState state) =>
                  const Scaffold(body: Center(child: Text('home'))),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            overrides: [
              socialProvidersProvider.overrideWith(FakeSocialProviders.new),
              authRepositoryProvider.overrideWith((_) => repo),
              secureStorageProvider.overrideWithValue(storage),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(mountKey),
          findsNothing,
          reason:
              'Before the deep link fires (cold start on /login) the '
              'accept_invite_screen key must be absent — this is the patrol '
              'precondition that makes the post-openUrl assertion meaningful.',
        );
      },
    );
  });

  group('AcceptInviteScreen — terms consent gate (phase 443)', () {
    NeumorphicButton cta(WidgetTester tester) =>
        tester.widget<NeumorphicButton>(
          find.byKey(const ValueKey<String>('invite_accept')),
        );

    Future<void> fillValidForm(WidgetTester tester) async {
      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_password')),
        'Password1',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_first_name')),
        'Олена',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('invite_last_name')),
        'Коваль',
      );
      await tester.pump();
    }

    testWidgets('T1. valid form but unticked box → CTA disabled; ticking '
        'enables, unticking disables again', (WidgetTester tester) async {
      final repo = await _pumpValid(tester, tickTerms: false);
      await fillValidForm(tester);

      expect(cta(tester).onPressed, isNull);
      await tester.tap(
        find.byKey(const ValueKey<String>('invite_accept')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(repo.acceptInviteCalls, isEmpty);

      await _tickTerms(tester);
      expect(cta(tester).onPressed, isNotNull);

      await tester.tap(find.byKey(_termsBox));
      await tester.pump();
      expect(cta(tester).onPressed, isNull);
    });

    testWidgets('T2. accepting forwards termsAccepted: true to the '
        'repository', (WidgetTester tester) async {
      final repo = await _pumpValid(tester, tickTerms: false);
      await fillValidForm(tester);
      await _tickTerms(tester);

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('invite_accept')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
      // Explicit pumps — the success snackbar's timer blocks pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(repo.acceptInviteCalls, hasLength(1));
      expect(repo.acceptInviteTermsAcceptedCalls, <bool>[true]);
    });

    testWidgets('T3. disabled CTA carries the consent-required semantics '
        'hint until ticked', (WidgetTester tester) async {
      await _pumpValid(tester, tickTerms: false);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );
      final Finder hint = find.byWidgetPredicate(
        (Widget w) =>
            w is Semantics &&
            w.properties.hint == l10n.termsConsentRequiredHint,
      );

      expect(hint, findsOneWidget);
      await _tickTerms(tester);
      expect(hint, findsNothing);
    });
  });

  // ── M521 QA — reachable phone-identity failures (AUTH-17/18/52) ────────
  group('AcceptInviteScreen — M521 QA: failures a real invitee can hit', () {
    final Finder acceptCta = find.byKey(
      const ValueKey<String>('invite_accept'),
    );

    Future<void> tapAccept(WidgetTester tester) async {
      await _fillDetails(tester);
      await tester.ensureVisible(acceptCta);
      await tester.tap(acceptCta);
      await tester.pumpAndSettle();
    }

    String phoneError(WidgetTester tester) =>
        tester.widget<NeumorphicTextField>(_phoneField).errorText ?? '';

    for (final (Failure failure, String name) in <(Failure, String)>[
      (const ValidationFailure(fieldErrors: <String, String>{}), '400 EXPIRED'),
      (const NotFoundFailure(), '404 INVITE_NOT_FOUND'),
    ]) {
      testWidgets('Q1. an expired / used / revoked / unknown invite ($name) '
          'shows the invalid-invite copy with a way to log in, never a form', (
        WidgetTester tester,
      ) async {
        await _pumpError(tester, failure: failure);
        final l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );

        expect(find.text(l10n.inviteInvalidError), findsOneWidget);
        expect(find.text(l10n.loginSubmit), findsOneWidget);
        expect(_phoneField, findsNothing);
        expect(acceptCta, findsNothing);
      });
    }

    testWidgets('Q2. a send-code failure keeps the invitee on the phone step '
        'with the copy under the field and the send button usable again', (
      WidgetTester tester,
    ) async {
      final repo = await _pumpValid(
        tester,
        advanceToDetails: false,
        configure: (r) =>
            r.sendRegistrationCodeFailure = const PhoneIdentityFailure(
              code: PhoneIdentityErrorCode.rateLimited,
            ),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );

      await _sendCode(tester);

      expect(repo.sendRegistrationCodeCalls, <String>[_kInvitedPhone]);
      expect(_codeField, findsNothing);
      expect(phoneError(tester), l10n.errPhoneCodeRateLimited);
      expect(
        tester.widget<NeumorphicButton>(_sendCodeCta).onPressed,
        isNotNull,
      );
    });

    // Phase 797 (D3).
    testWidgets('Q2b. 403 APP_CHECK_FAILED on send code shows the App Check '
        'copy on the phone step', (WidgetTester tester) async {
      final repo = await _pumpValid(
        tester,
        advanceToDetails: false,
        configure: (r) =>
            r.sendRegistrationCodeFailure = const PhoneIdentityFailure(
              code: PhoneIdentityErrorCode.appCheckFailed,
            ),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );

      await _sendCode(tester);

      expect(repo.sendRegistrationCodeCalls, <String>[_kInvitedPhone]);
      expect(_codeField, findsNothing);
      expect(find.text(l10n.errAppCheckFailed), findsOneWidget);
    });

    testWidgets('Q3. 409 PHONE_ALREADY_REGISTERED on the code step returns '
        'to the phone step with the copy; no password form', (
      WidgetTester tester,
    ) async {
      await _pumpValid(
        tester,
        advanceToDetails: false,
        configure: (r) =>
            r.verifyRegistrationCodeResult = const PhoneIdentityFailure(
              code: PhoneIdentityErrorCode.phoneAlreadyRegistered,
            ),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );

      await _advanceToDetails(tester);

      expect(_codeField, findsNothing);
      expect(phoneError(tester), l10n.errPhoneAlreadyRegistered);
      expect(acceptCta, findsNothing);
    });

    for (final (PhoneIdentityErrorCode code, String wire)
        in <(PhoneIdentityErrorCode, String)>[
          (
            PhoneIdentityErrorCode.registrationTicketInvalid,
            '400 REGISTRATION_TICKET_INVALID',
          ),
          (
            PhoneIdentityErrorCode.phoneAlreadyRegistered,
            '409 PHONE_ALREADY_REGISTERED',
          ),
        ]) {
      testWidgets('Q4. $wire on accept returns to the phone step with the '
          'copy, no /login hand-off, no inline banner', (
        WidgetTester tester,
      ) async {
        final repo = await _pumpValid(
          tester,
          acceptResult: PhoneIdentityFailure(code: code),
        );
        final String expected = PhoneIdentityFailure(
          code: code,
        ).userMessage(tester.element(find.byType(AcceptInviteScreen)));

        await tapAccept(tester);

        expect(repo.acceptInviteCalls, hasLength(1));
        expect(find.byType(_LoginProbe), findsNothing);
        expect(acceptCta, findsNothing);
        expect(phoneError(tester), expected);
      });
    }

    testWidgets('Q5. after a rejected ticket the invitee must confirm the '
        'phone by a NEW code; the retry carries the new ticket', (
      WidgetTester tester,
    ) async {
      final repo = await _pumpValid(
        tester,
        acceptResult: const PhoneIdentityFailure(
          code: PhoneIdentityErrorCode.registrationTicketInvalid,
        ),
      );
      await tapAccept(tester);
      expect(_phoneField, findsOneWidget);

      repo
        ..acceptInviteResult = null
        ..verifyRegistrationCodeResult = 'ticket-2';
      await _advanceToDetails(tester);
      await _tickTerms(tester);
      await _fillDetails(tester);
      await tester.ensureVisible(acceptCta);
      await tester.tap(acceptCta);
      // Success shows a snack — explicit pumps, not pumpAndSettle (test 5).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(repo.sendRegistrationCodeCalls, hasLength(2));
      expect(repo.verifyRegistrationCodeCalls, hasLength(2));
      expect(repo.acceptInviteTicketCalls, <String?>['ticket-1', 'ticket-2']);
    });

    testWidgets('Q6. system back on the password step returns to the phone '
        'step instead of leaving the invite', (WidgetTester tester) async {
      await _pumpValid(tester, tickTerms: false);
      expect(acceptCta, findsOneWidget);

      final bool handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(handled, isTrue);
      expect(find.byType(AcceptInviteScreen), findsOneWidget);
      expect(_phoneField, findsOneWidget);
      expect(acceptCta, findsNothing);
    });

    testWidgets('Q7. 409 INVITE_SALON_INACTIVE on accept hands off to /login '
        'with the inactive-salon copy, never the account-exists copy', (
      WidgetTester tester,
    ) async {
      final RequestOptions options = RequestOptions(
        path: '/auth/invite/accept',
      );
      final repo = await _pumpValid(
        tester,
        acceptResult: ServerFailure(
          statusCode: 409,
          cause: DioException(
            requestOptions: options,
            response: Response<Object?>(
              requestOptions: options,
              statusCode: 409,
              data: <String, dynamic>{
                'success': false,
                'data': <String, dynamic>{'code': 'INVITE_SALON_INACTIVE'},
              },
            ),
          ),
        ),
      );

      await tapAccept(tester);

      expect(repo.acceptInviteCalls, hasLength(1));
      expect(find.byType(_LoginProbe), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      final notice = container.read(loginNoticeProvider);
      expect(notice, isNotNull);
      expect(notice!.reason, InviteHandoffReason.salonInactive);

      // The copy the login screen renders for this notice.
      final BuildContext ctx = tester.element(find.byType(_LoginProbe));
      final AppLocalizations l10n = AppLocalizations.of(ctx);
      final String shown = InviteHandoffFailure(
        reason: notice.reason,
      ).userMessage(ctx);
      expect(shown, l10n.inviteHandoffSalonInactive);
      expect(shown, isNot(l10n.inviteHandoffPhoneAlreadyRegistered));
    });

    testWidgets('Q8. resend on the code step sends a new code to the same '
        'phone and restarts the countdown', (WidgetTester tester) async {
      final repo = await _pumpValid(tester, advanceToDetails: false);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );
      await _sendCode(tester);
      expect(repo.sendRegistrationCodeCalls, <String>[_kInvitedPhone]);

      // Mirrors PhoneCodeStep.resendTimerLabel (the unit suffix is code, not
      // an ARB string).
      final String fullCooldownLabel = l10n.resetOtpResendTimer(
        '$kPhoneCodeResendCooldownSeconds с',
      );
      final Finder resend = find.byKey(
        const ValueKey<String>('phone_code_resend'),
      );
      expect(find.textContaining(fullCooldownLabel), findsOneWidget);

      // pumpAndSettle fires no Timer — advance the countdown explicitly.
      // fixed-wait-ok: TTL crossing — the resend cooldown must fully elapse.
      await tester.pump(
        const Duration(seconds: kPhoneCodeResendCooldownSeconds),
      );
      expect(find.textContaining(fullCooldownLabel), findsNothing);

      await tester.ensureVisible(resend);
      await tester.tap(resend);
      await tester.pump();
      await tester.pump();

      expect(repo.sendRegistrationCodeCalls, <String>[
        _kInvitedPhone,
        _kInvitedPhone,
      ]);
      expect(_codeField, findsOneWidget);
      expect(find.textContaining(fullCooldownLabel), findsOneWidget);

      // Unmount so the fresh cooldown Timer is cancelled by dispose.
      await tester.pumpWidget(const SizedBox());
    });
  });

  // =========================================================================
  // Phase 676 (D7) — Google on the details step
  // =========================================================================
  group('AcceptInviteScreen — Google (phase 676)', () {
    const Key google = ValueKey<String>('invite-google');
    const Key chosen = ValueKey<String>('invite-google-chosen');
    const Key chosenCancel = ValueKey<String>('invite-google-cancel');
    const Key inUse = ValueKey<String>('invite-google-in-use');
    const Key accept = ValueKey<String>('invite_accept');
    const Key password = ValueKey<String>('invite_password');
    const Set<SocialProvider> on = <SocialProvider>{SocialProvider.google};

    const SocialSignupRequired signup = SocialSignupRequired(
      ticket: 't-invite',
      firstName: 'Марія',
      lastName: 'Бондар',
      maskedEmail: 'm***@gmail.com',
    );

    Future<void> tapGoogle(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(google));
      await tester.tap(find.byKey(google));
      await tester.pumpAndSettle();
    }

    Future<void> tapAccept(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(accept));
      await tester.tap(find.byKey(accept));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('hidden without GOOGLE; the password path is unchanged', (
      tester,
    ) async {
      final repo = await _pumpValid(tester);

      expect(find.byKey(google), findsNothing);
      expect(find.byKey(password), findsOneWidget);
      await _fillDetails(tester);
      await tapAccept(tester);
      expect(repo.acceptInviteCalls.single.password, 'StrongPassword12');
      expect(repo.acceptInviteSocialTickets, <String?>[null]);
    });

    testWidgets('shown with GOOGLE, placed ABOVE the password field', (
      tester,
    ) async {
      await _pumpValid(tester, socialEnabled: on);

      expect(find.byKey(google), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(google)).dy,
        lessThan(tester.getTopLeft(find.byKey(password)).dy),
      );
    });

    testWidgets('Google path: SIGNUP_REQUIRED → chosen card, password block '
        'replaced, names pre-filled', (tester) async {
      final svc = FakeSocialSignInService();
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
      );
      repo.socialSignInResult = signup;

      await tapGoogle(tester);

      expect(find.byKey(chosen), findsOneWidget);
      expect(find.byKey(password), findsNothing);
      expect(find.byKey(google), findsNothing);
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const ValueKey<String>('invite_first_name')),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        'Марія',
      );
    });

    testWidgets('Google path sends socialTicket and NO password', (
      tester,
    ) async {
      final svc = FakeSocialSignInService();
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
      );
      repo.socialSignInResult = signup;
      await tapGoogle(tester);

      await tapAccept(tester);

      expect(repo.acceptInviteCalls, hasLength(1));
      expect(repo.acceptInviteCalls.single.password, isNull);
      expect(repo.acceptInviteSocialTickets, <String?>['t-invite']);
      expect(repo.acceptInviteCalls.single.token, _kToken);
    });

    for (final (String, SocialSignInResult) c in <(String, SocialSignInResult)>[
      (
        'SIGNED_IN',
        const SocialSignInResult.signedIn(
          user: User(id: 'x', role: UserRole.client),
          tokens: AuthTokens(accessToken: 'a', refreshToken: 'r'),
        ),
      ),
      (
        'ACCOUNT_EXISTS',
        const SocialSignInResult.accountExists(
          ticket: 't-x',
          maskedEmail: 'm***@gmail.com',
        ),
      ),
    ]) {
      testWidgets('${c.$1} → «already used» message + signOut, no accept', (
        tester,
      ) async {
        final svc = FakeSocialSignInService();
        final repo = await _pumpValid(
          tester,
          socialEnabled: on,
          socialService: svc,
        );
        repo.socialSignInResult = c.$2;
        final l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );

        await tapGoogle(tester);

        expect(find.byKey(inUse), findsOneWidget);
        expect(
          find.text(l10n.socialInviteAccountInUse('Google')),
          findsOneWidget,
        );
        expect(svc.signOutCalls, 1);
        expect(find.byKey(chosen), findsNothing);
        expect(find.byKey(password), findsOneWidget);
        expect(repo.acceptInviteCalls, isEmpty);
        // M688 (M-S1): a SIGNED_IN answer's session is revoked, once.
        final SocialSignInResult answer = c.$2;
        expect(repo.revokedSessions, <AuthTokens>[
          if (answer is SocialSignedIn) answer.tokens,
        ]);
      });
    }

    // ── M688 ────────────────────────────────────────────────────────────
    testWidgets('M-E3: while the Google exchange runs, neither the password '
        'keyboard «done» nor the CTA accepts', (tester) async {
      final svc = FakeSocialSignInService()..hold = Completer<void>();
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
      );
      svc.fallback = const SocialSignInCancelled();
      await _fillDetails(tester);
      await tester.ensureVisible(find.byKey(google));
      await tester.tap(find.byKey(google));
      await tester.pump();

      await tester.ensureVisible(find.byKey(password));
      await tester.showKeyboard(find.byKey(password));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.ensureVisible(find.byKey(accept));
      await tester.tap(find.byKey(accept), warnIfMissed: false);
      await tester.pump();

      expect(repo.acceptInviteCalls, isEmpty);
      svc.hold!.complete();
      await tester.pumpAndSettle();
      // Released: the same form now accepts.
      await tapAccept(tester);
      expect(repo.acceptInviteCalls, hasLength(1));
    });

    testWidgets('M-Q4: a network error on the Google exchange shows its copy; '
        'the password path stays, nothing accepted', (tester) async {
      final svc = FakeSocialSignInService();
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
      );
      repo.socialSignInResult = const NetworkFailure();
      final BuildContext context = tester.element(
        find.byType(AcceptInviteScreen),
      );

      await tapGoogle(tester);

      expect(
        find.text(const NetworkFailure().userMessage(context)),
        findsOneWidget,
      );
      expect(find.byKey(password), findsOneWidget);
      expect(find.byKey(chosen), findsNothing);
      expect(repo.acceptInviteCalls, isEmpty);
    });

    testWidgets('M-Q4: 409 IDENTITY_IN_USE on accept shows the failed copy '
        'and keeps the screen', (tester) async {
      final svc = FakeSocialSignInService();
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
      );
      repo.socialSignInResult = signup;
      await tapGoogle(tester);
      repo.acceptInviteResult = const SocialAuthFailure(
        code: SocialAuthErrorCode.identityInUse,
      );
      final BuildContext context = tester.element(
        find.byType(AcceptInviteScreen),
      );

      await tapAccept(tester);

      expect(
        find.text(
          const SocialAuthFailure(
            code: SocialAuthErrorCode.identityInUse,
          ).userMessage(context),
        ),
        findsOneWidget,
      );
      expect(find.byType(AcceptInviteScreen), findsOneWidget);
    });

    for (final (String where, bool onAccept) in <(String, bool)>[
      ('on the exchange', false),
      ('on accept', true),
    ]) {
      testWidgets('M-E11: 403 SOCIAL_PROVIDER_DISABLED $where → flags re-read '
          'once, short copy, no Google button', (tester) async {
        final svc = FakeSocialSignInService();
        late FlippingSocialProviders flags;
        final repo = await _pumpValid(
          tester,
          socialService: svc,
          providers: () => flags = FlippingSocialProviders(on),
        );
        const SocialAuthFailure disabled = SocialAuthFailure(
          code: SocialAuthErrorCode.providerDisabled,
        );
        repo.socialSignInResult = onAccept ? signup : disabled;
        final l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );

        await tapGoogle(tester);
        if (onAccept) {
          repo.acceptInviteResult = disabled;
          await tapAccept(tester);
          await tester.pumpAndSettle();
        }

        expect(flags.refreshCalls, 1);
        // The copy survives the flags refresh that hides the button.
        expect(
          find.text(l10n.socialProviderUnavailableShort('Google')),
          findsOneWidget,
        );
        expect(find.byKey(google), findsNothing);
        expect(find.byKey(password), findsOneWidget);
      });
    }

    testWidgets('M-S1: the issued session is revoked once, with no logout or '
        'change on screen', (tester) async {
      final svc = FakeSocialSignInService();
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
      );
      repo.socialSignInResult = const SocialSignInResult.signedIn(
        user: User(id: 'x', role: UserRole.client),
        tokens: AuthTokens(accessToken: 'a', refreshToken: 'r'),
      );

      await tapGoogle(tester);
      await tester.pumpAndSettle();

      expect(repo.revokedSessions, hasLength(1));
      expect(repo.logoutTokens, isEmpty, reason: 'no local session to end');
      expect(find.byKey(inUse), findsOneWidget);
    });

    testWidgets('M-E10: a Google accept asks autofill NOT to save', (
      tester,
    ) async {
      final svc = FakeSocialSignInService();
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
      );
      repo.socialSignInResult = signup;
      await tapGoogle(tester);
      tester.testTextInput.log.clear();

      await tapAccept(tester);

      expect(
        tester.testTextInput.log
            .where(
              (MethodCall c) => c.method == 'TextInput.finishAutofillContext',
            )
            .map((MethodCall c) => c.arguments)
            .first,
        isFalse,
      );
    });

    testWidgets('M-Q11: on iOS the live Apple button starts the Apple sheet', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final apple = FakeSocialSignInService()
        ..fallback = const SocialSignInCancelled();
      final repo = await _pumpValid(
        tester,
        socialEnabled: const <SocialProvider>{SocialProvider.apple},
        appleService: apple,
      );

      final Finder button = find.byKey(const ValueKey<String>('invite-apple'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(apple.authenticateCalls, 1);
      expect(repo.acceptInviteCalls, isEmpty);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Google off: no Google button on the details step', (
      tester,
    ) async {
      await _pumpValid(tester);

      expect(find.byKey(google), findsNothing);
    });

    testWidgets('«Скасувати» on the chosen card → password again, ticket '
        'dropped, signOut once', (tester) async {
      final svc = FakeSocialSignInService();
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
      );
      repo.socialSignInResult = signup;
      await tapGoogle(tester);

      await tester.tap(find.byKey(chosenCancel));
      await tester.pumpAndSettle();

      expect(find.byKey(chosen), findsNothing);
      expect(find.byKey(password), findsOneWidget);
      expect(svc.signOutCalls, 1);
      // A later password accept carries no stale ticket.
      await _fillDetails(tester);
      await tapAccept(tester);
      expect(repo.acceptInviteSocialTickets, <String?>[null]);
    });

    testWidgets('SOCIAL_TICKET_INVALID on accept → back to the password path '
        'with the error; the dead ticket is NOT resent', (tester) async {
      final svc = FakeSocialSignInService();
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
        acceptResult: const SocialAuthFailure(
          code: SocialAuthErrorCode.ticketInvalid,
        ),
      );
      repo.socialSignInResult = signup;
      await tapGoogle(tester);

      await tapAccept(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(chosen), findsNothing);
      expect(find.byKey(password), findsOneWidget);
      expect(
        find.text(
          AppLocalizations.of(
            tester.element(find.byType(AcceptInviteScreen)),
          ).socialErrTicketExpired('Google'),
        ),
        findsOneWidget,
      );
      expect(repo.acceptInviteCalls, hasLength(1));
      expect(svc.signOutCalls, 1);
    });

    for (final (String name, Duration away, bool kept)
        in <(String, Duration, bool)>[
          ('within', kSocialTicketTtl - const Duration(seconds: 1), true),
          ('past', kSocialTicketTtl, false),
        ]) {
      testWidgets('a background $name the TTL ${kept ? 'keeps' : 'drops'} the '
          'chosen ticket (M688 D1)', (tester) async {
        final svc = FakeSocialSignInService();
        final clock = FakeSocialTicketClock();
        final repo = await _pumpValid(
          tester,
          socialEnabled: on,
          socialService: svc,
          ticketClock: clock,
        );
        repo.socialSignInResult = signup;
        await tapGoogle(tester);
        expect(find.byKey(chosen), findsOneWidget);

        final b = tester.binding;
        b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        b.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        clock.advance(away);
        b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        b.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();

        expect(find.byKey(chosen), kept ? findsOneWidget : findsNothing);
        expect(find.byKey(password), kept ? findsNothing : findsOneWidget);
        expect(svc.signOutCalls, kept ? 0 : 1);
      });
    }

    testWidgets('a reply that lands while PAUSED keeps the ticket (M688 D1)', (
      tester,
    ) async {
      final svc = FakeSocialSignInService()..hold = Completer<void>();
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
      );
      repo.socialSignInResult = signup;
      await tester.ensureVisible(find.byKey(google));
      await tester.tap(find.byKey(google));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);

      svc.hold!.complete();
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.byKey(chosen), findsOneWidget);
      expect(svc.signOutCalls, 0);
    });

    testWidgets('cancel / no Play Services at the sheet: nothing / the device '
        'copy, no accept', (tester) async {
      final svc = FakeSocialSignInService()
        ..enqueue(const SocialSignInCancelled())
        ..enqueue(const SocialSignInUnavailable());
      final repo = await _pumpValid(
        tester,
        socialEnabled: on,
        socialService: svc,
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AcceptInviteScreen)),
      );

      await tapGoogle(tester);
      expect(
        find.byKey(const ValueKey<String>('social_error_banner')),
        findsNothing,
      );

      await tapGoogle(tester);
      expect(
        find.text(l10n.socialErrUnavailableDevice('Google')),
        findsOneWidget,
      );
      expect(repo.acceptInviteCalls, isEmpty);
      expect(repo.socialSignInCalls, isEmpty);
    });
  });

  group('phase 684 — back on the invalid-invite state', () {
    const String location = '${RouteNames.acceptInvite}?token=$_kToken';
    final Finder back = find.byKey(
      const ValueKey<String>('auth_scaffold_back'),
    );

    Future<GoRouter> pumpError(WidgetTester tester, {bool lone = true}) async {
      final GoRouter router = backRouter(
        location: location,
        path: RouteNames.acceptInvite,
        lone: lone,
        fallbacks: const <String>[RouteNames.login],
        builder: (context, state) =>
            AcceptInviteScreen(token: state.uri.queryParameters['token'] ?? ''),
      );
      await tester.pumpWithRouter(
        router,
        push: lone ? null : location,
        overrides: <Object>[
          authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
          secureStorageProvider.overrideWithValue(FakeSecureStorage()),
          acceptInviteProvider(_kToken).overrideWith(
            () => _StubAcceptInviteNotifier(
              const AsyncError<InviteDetails>(
                ValidationFailure(fieldErrors: <String, String>{}),
                StackTrace.empty,
              ),
            ),
          ),
        ],
      );
      return router;
    }

    void expectInviteGone(GoRouter router) {
      expect(router.canPop(), isFalse);
      for (final match in router.routerDelegate.currentConfiguration.matches) {
        expect(match.matchedLocation, isNot(contains('/invite/accept')));
      }
      expect(locationOf(router), isNot(contains('token=')));
    }

    testWidgets('I1 lone: tap back opens sign-in', (tester) async {
      final GoRouter router = await pumpError(tester);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(locationOf(router), RouteNames.login);
      expectInviteGone(router);
    });

    testWidgets('I2 lone: system back opens sign-in', (tester) async {
      final GoRouter router = await pumpError(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(locationOf(router), RouteNames.login);
      expectInviteGone(router);
    });

    testWidgets('I3 pushed: tap back pops', (tester) async {
      final GoRouter router = await pumpError(tester, lone: false);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(locationOf(router), kBackStub);
    });

    // I5 — a signed-in user, on the REAL router and redirect.
    Future<GoRouter> pumpReal(WidgetTester tester, SettableAuthNotifier auth) =>
        pumpAuthedRouter(
          tester,
          auth,
          overrides: <Object>[
            acceptInviteProvider(_kToken).overrideWith(
              () => _StubAcceptInviteNotifier(
                const AsyncError<InviteDetails>(
                  ValidationFailure(fieldErrors: <String, String>{}),
                  StackTrace.empty,
                ),
              ),
            ),
          ],
        );

    Future<void> drain(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      // fixed-wait-ok: fires the providers' keepAlive window, nothing to await.
      await tester.pump(const Duration(minutes: 40));
    }

    testWidgets('I5 signed in: a lone invalid invite never strands, the user '
        'is on role home', (tester) async {
      final SettableAuthNotifier auth = SettableAuthNotifier(harnessUser());
      final GoRouter router = await pumpReal(tester, auth);

      router.go(location);
      await settleRouter(tester);

      expect(router.state.uri.toString(), RouteNames.clientHome);
      expect(router.canPop(), isFalse);
      expect(tester.takeException(), isNull);
      await drain(tester);
    });

    testWidgets('I5 signed in while on the lone error page: back → /login → '
        'role home', (tester) async {
      final SettableAuthNotifier auth = SettableAuthNotifier(harnessUser());
      final GoRouter router = await pumpReal(tester, auth);
      auth.signOut();
      await settleRouter(tester);
      router.go(location);
      await settleRouter(tester);
      expect(back, findsOneWidget);
      expect(router.canPop(), isFalse);

      // No pump between sign-in and tap: the error page is still mounted.
      auth.emit(harnessUser());
      await tester.tap(back);
      await settleRouter(tester);

      expect(router.state.uri.toString(), RouteNames.clientHome);
      expect(tester.takeException(), isNull);
      await drain(tester);
    });

    testWidgets('I4 data state: system back on the code step still returns to '
        'the phone step', (tester) async {
      await _pumpValid(tester, advanceToDetails: false);
      await _sendCode(tester);
      await tester.pumpAndSettle();
      expect(_codeField, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_codeField, findsNothing);
      expect(_phoneField, findsOneWidget);
    });
  });
}
