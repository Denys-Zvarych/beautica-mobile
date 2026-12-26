// mobile-qa (2026-09-06) — E2E regression for the invite-accept → salon-home
// landing, the exact path a real user walked and hit a dead end on.
//
// THE INCIDENT
// ------------
// An owner invited an admin; the invitee opened the emailed link, saw the
// invite screen with their own address on it, typed name + surname + phone,
// pressed the CTA — and got a blank screen carrying «Щось пішло не так.
// Спробуйте ще раз.» with no way forward.
//
// Cause: `UserMapper.fromAuthResponse` did not carry `salonId`, which the
// backend DOES return on `POST /api/v1/auth/invite/accept` (verified live:
// HTTP 201 with a populated `salonId`). The session therefore reached
// `roleHomePath(salonAdmin)` → `/salons/home` with `user.salonId == null`, and
// `SalonHomeResolverScreen` fell into its "admin with no bound salon" arm.
//
// WHY ONLY THIS PATH BROKE — and why only an E2E can hold it
// -----------------------------------------------------------
// `acceptInvite` is the ONLY session-establishing flow that does not AWAIT
// `repo.me()` before the session exists. `login`, `verifyEmail` and the
// cold-start `build()` all do, and the `GET /users/me` profile DTO carries
// `salonId` — so all three REPAIRED the dropped binding and none of them can
// express the defect. The accept path builds its session from the
// `AuthResponse` envelope alone; since AUTH-D17 c it then fires a background
// `refreshUser()` (for `emailVerified`), which WOULD repair the binding on a
// 200. This file therefore runs with `FakeBackend(meServerError: true)`: the
// refresh fails, `refreshUser` keeps the session, and the envelope stays the
// session's ONLY source for the binding — the mapper the only thing carrying it.
//
// What the two existing tiers can and cannot say:
//   • `test/features/auth/data/user_mapper_test.dart` pins the mapper against a
//     Dart-constructed DTO. It cannot testify that the field survives the
//     built_value DECODE of the real `ApiResponse<AuthResponse>` wire shape, and
//     it says nothing about where the value then goes.
//   • `test/features/salon/presentation/salon_home_resolver_screen_test.dart`
//     pins the resolver's incomplete-session arm and its retry — by HANDING the
//     screen a session with a null `salonId`. It is the arm the user should
//     never have reached; it cannot say which flows reach it.
//   Neither tier joins them. This file is the only place where an invite
//   accepted over the wire has to produce a session that actually lands.
//
// NO PATROL FLOW IS WARRANTED (explicit mobile-qa verdict)
// --------------------------------------------------------
// Step 2.7 Rule 3b calls for an `integration_test/patrol/` flow only when a
// NATIVE interaction is involved — an OS permission dialog, a platform-handed
// deep link, FCM / a local notification, a WebView, or biometrics. The DEFECT
// here has none: it is a pure Dart JSON→domain mapping fault whose blast radius
// is a go_router redirect, and it reproduces identically however the screen was
// reached. The platform hand-off half of the invite link (Android App Link →
// `/invite/accept?token=…` mounting the screen) IS native, and it is ALREADY
// covered by `integration_test/patrol/deep_link_patrol_test.dart`, which asserts
// the `accept_invite_screen` key the instant go_router mounts it. Duplicating
// that here in patrol would re-run a covered native hand-off to reach a
// non-native bug: coverage theatre, and slower.
//
// FAKE-BACKEND ADDITIONS THIS FILE NEEDED
// ---------------------------------------
// `GET /api/v1/auth/invite/validate` did not exist in `fake_backend.dart` at
// all, so the screen's `acceptInviteProvider(token)` resolved to an AsyncError
// and rendered the invalid-invite banner — the form was UNREACHABLE from
// `integration_test/`, which is why this whole flow had never been testable.
// The route (plus `lastAcceptInviteBody` / `lastValidateInviteToken`) is added
// in that file, branching on `currentRole` like login/accept already do.

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/accept_invite_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/user_role_l10n.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_home_resolver_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_shell_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/utils/legal_versions.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

/// `_adminUserJson.salonId` — the salon the invite binds the new admin to, and
/// deliberately NOT the owner fixture's `salon-owner-1`: the admin landing must
/// resolve off the session alone, never off `mySalonsProvider`.
const String _kAdminSalonId = 'salon-admin-1';

/// `_adminUserJson.phoneNumber` (`+380663334455`) masked the way the backend's
/// `ContactMask.invitePhone` masks it (B520 `InvitePreviewResponse.phoneMasked`)
/// — the INVITEE the preview shows; the accept envelope signs in as the same
/// persona. Asserted on-screen by value so a preview wired to the wrong
/// `InvitePreviewResponse` key cannot pass.
const String _kInvitedPhoneMasked = '+380 •• ••• •• 55';

/// The single-use token the deep link carries. Asserted to have reached the
/// wire — a screen reading the wrong query key would still render a normal form
/// off an empty token.
const String _kToken = 'invite-token-e2e';

const String _kPassword = 'StrongPassword12';
const String _kFirstName = 'Ірина';
const String _kLastName = 'Адміністратор';

/// Typed raw on the M521 phone step; the classifier normalises it, so the
/// value asserted on the SMS-send wire below is the `+380` one — that
/// difference is what makes the wire assertion prove the real field was
/// driven.
const String _kPhoneTyped = '0663334455';
const String _kPhoneOnWire = '+380663334455';

Future<void> _fill(WidgetTester tester, String fieldKey, String value) async {
  final Finder field = find.byKey(ValueKey<String>(fieldKey));
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pump();
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'an invited SALON_ADMIN accepting the invite lands on their salon shell, '
    'with the invited salonId carried by the accept envelope alone',
    (tester) async {
      await mockNetworkImagesFor(() async {
        // `meServerError`: every `GET /users/me` answers 500, so the
        // background profile read `acceptInvite` fires (AUTH-D17 c) cannot
        // REPAIR a dropped salonId — see step 8.
        final fb = FakeBackend(meServerError: true)
          ..currentRole = UserRole.salonAdmin;
        final GoRouter router = await AppHarness.boot(tester, fb);

        // 1 ── Unauthenticated cold start, exactly as the invitee arrives:
        //      they had logged OUT of the salon before opening the link.
        expect(
          find.byKey(const ValueKey<String>('login_email')),
          findsOneWidget,
          reason: 'cold start with no stored token must show the login form',
        );

        // 2 ── Open the invite link. `go`, not `push`: an emailed App Link
        //      REPLACES the stack, and `/invite/accept` is an unauth-only route
        //      (`auth_redirect.dart:103`) which a push from /login would leave
        //      underneath.
        router.go('${RouteNames.acceptInvite}?token=$_kToken');
        await AppHarness.settle(tester);

        expect(
          find.byType(AcceptInviteScreen),
          findsOneWidget,
          reason:
              'the resolved PAGE TYPE, not a location string — `/invite/accept` '
              'is a literal sibling of `/invite/...` paths and go_router '
              'declaration order alone can hand the URI to another builder '
              'while the location keeps reporting it verbatim.',
        );

        // The preview is rendered from `GET /auth/invite/validate`. Asserting
        // the values proves the decode, not merely that a card appeared.
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );
        expect(
          find.text(_kInvitedPhoneMasked),
          findsOneWidget,
          reason: 'the masked invitee phone (B520 phoneMasked), by VALUE',
        );
        expect(
          find.text(UserRole.salonAdmin.label(l10n)),
          findsOneWidget,
          reason:
              'the wire role must decode to SALON_ADMIN — the whole defect is '
              'role-specific, and a preview that silently fell back to another '
              'role would make the landing assertion below prove nothing.',
        );
        expect(
          find.text(l10n.inviteExpiresValue(48)),
          findsOneWidget,
          reason:
              'expiry is computed against the INJECTED clock (kFixedNow), and '
              'the fixture is anchored to the same one — M15 clock coherence, '
              'asserted rather than assumed.',
        );
        expect(
          fb.lastValidateInviteToken,
          _kToken,
          reason:
              'the deep link\'s `token` query param must reach the network '
              'call; an empty token would still render a normal-looking form.',
        );

        // Copy captured BEFORE submitting: if the regression returns, the
        // resolver replaces this screen and there is no element left to read
        // AppLocalizations from.
        final String incompleteCopy = l10n.errSessionIncomplete;
        final String genericCopy = l10n.errUnknown;

        // 3 ── M521: confirm the invited phone by SMS code first (B514 ticket,
        //      B520 accept), then fill the form the user filled, and submit.
        await _fill(tester, 'invite_phone', _kPhoneTyped);
        await tester.tap(
          find.byKey(const ValueKey<String>('invite_send_code')),
        );
        await AppHarness.settle(tester);
        expect(fb.registrationCodeSendCalls, 1);
        expect(fb.lastRegistrationCodePhone, _kPhoneOnWire);
        await _fill(tester, 'phone_code_input', '123456');
        await tester.tap(
          find.byKey(const ValueKey<String>('phone_code_submit')),
        );
        await AppHarness.settle(tester);
        expect(fb.registrationCodeVerifyCalls, 1);
        expect(
          find.text(_kInvitedPhoneMasked),
          findsOneWidget,
          reason: 'the details step keeps the same invite card',
        );

        await _fill(tester, 'invite_password', _kPassword);
        await _fill(tester, 'invite_first_name', _kFirstName);
        await _fill(tester, 'invite_last_name', _kLastName);

        // Phase 443 D3 — every field is valid, yet the CTA is DISABLED until
        // the consent box is ticked, and a tap reaches nothing on the wire.
        final Finder ctaKey = find.byKey(
          const ValueKey<String>('invite_accept'),
        );
        expect(
          tester
              .widget<Checkbox>(
                find.byKey(const ValueKey<String>('invite_terms_checkbox')),
              )
              .value,
          isFalse,
        );
        expect(
          tester.widget<NeumorphicButton>(ctaKey).onPressed,
          isNull,
          reason:
              'invite_accept must be disabled (onPressed: null) until ticked',
        );
        await tester.ensureVisible(ctaKey);
        await tester.tap(ctaKey, warnIfMissed: false);
        await AppHarness.settle(tester);
        expect(fb.acceptInviteCalls, 0);
        expect(find.byType(AcceptInviteScreen), findsOneWidget);

        // Phase 443 — the required terms-consent box gates the submit.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_terms_checkbox')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('invite_terms_checkbox')),
        );
        await tester.pump();
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_accept')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('invite_accept')));
        await AppHarness.settle(tester);

        // 4 ── The form's own values reached the wire. Without this the tap
        //      could have been swallowed by a route barrier and the fake would
        //      still have been asked nothing.
        expect(fb.acceptInviteCalls, 1);
        final Map<String, dynamic> sent = fb.lastAcceptInviteBody!;
        expect(sent['token'], _kToken);
        expect(sent['firstName'], _kFirstName);
        expect(sent['lastName'], _kLastName);
        expect(
          sent['registrationTicket'],
          FakeBackend.kFakeTicket,
          reason:
              'B520 (AUTH-52) — the ticket the code step minted proves the '
              'invited phone; the number itself is not resent',
        );
        expect(sent['phoneNumber'], isNull);
        // Phase 443 D5 — the FULL consent triple, versions = app constants.
        expect(sent['termsAccepted'], isTrue);
        expect(sent['termsVersion'], kTermsVersion);
        expect(sent['privacyPolicyVersion'], kPrivacyPolicyVersion);

        // 5 ── The reported symptom is GONE. Both strings: the generic copy the
        //      user actually saw, and the specific one that replaced it.
        expect(
          find.byType(ErrorState),
          findsNothing,
          reason:
              'THE BUG: the invitee got an error screen with no way forward '
              'right after a successful HTTP 201.',
        );
        expect(find.text(incompleteCopy), findsNothing);
        expect(
          find.text(genericCopy),
          findsNothing,
          reason: 'the literal «Щось пішло не так…» the user reported',
        );
        expect(
          find.byType(SalonHomeResolverScreen),
          findsNothing,
          reason:
              'the resolver is a stopover, never a destination — still being '
              'on it after settle means it never resolved',
        );

        // 6 ── It landed, and it landed on the INVITED salon.
        expect(
          find.byType(SalonShellScreen),
          findsOneWidget,
          reason: 'the resolved PAGE TYPE of the destination',
        );
        expect(
          AppHarness.location(router),
          equals(RouteNames.salonShell(_kAdminSalonId)),
          reason:
              'exact equality, not a prefix: the salonId is IN the path, so a '
              'session that resolved to another salon would still satisfy a '
              'startsWith(\'/salons\') match.',
        );

        // 7 ── The wire value itself, off the live session — the assertion the
        //      screen-presence checks above cannot make. `Authenticated` is
        //      pinned as a concrete type so a `copyWithPrevious` stale value
        //      cannot stand in for a resolved one.
        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(SalonShellScreen)),
        );
        final AsyncValue<AuthSession> auth = container.read(authProvider);
        expect(auth, isA<AsyncData<AuthSession>>());
        final AuthSession session = auth.value!;
        expect(session, isA<Authenticated>());
        expect(
          (session as Authenticated).user.salonId,
          _kAdminSalonId,
          reason:
              'THE REGRESSION ASSERTION: `UserMapper.fromAuthResponse` must '
              'carry `salonId` off the accept envelope. Nothing else can put '
              'it here on this path.',
        );
        expect(
          session.user.role,
          UserRole.salonAdmin,
          reason:
              'same envelope, same decode — a role that fell back would route '
              'somewhere else entirely and defang the landing assertions.',
        );

        // 8 ── …and it came from the ENVELOPE, not from a repair read. This is
        //      the discriminator that makes the whole file load-bearing: every
        //      OTHER session-establishing flow hides this defect precisely by
        //      calling `GET /users/me` afterwards. Since AUTH-D17 c the accept
        //      path ALSO fires a background `refreshUser()` (so the email card
        //      sees a concrete `emailVerified`) — allowed. The fake answers
        //      every such read with 500 (`meServerError`), so it cannot supply
        //      a salonId; `refreshUser` swallows the failure and keeps the
        //      session. The salonId asserted in step 7 can therefore only have
        //      come from the accept envelope.
        expect(
          fb.getMeCalls,
          greaterThanOrEqualTo(1),
          reason:
              'GET /users/me IS read after accept (AUTH-D17 c refresh) and '
              'every read 500s here — so the salonId above survived a failed '
              'refresh and cannot have come from a profile read. Were this '
              'read ever a 200, it would REPAIR a dropped salonId and every '
              'assertion above would pass with the mapper binding deleted.',
        );
      });
    },
  );

  // M521 (B520, AUTH-52) — the phone is no longer a form field: it is the
  // first step, confirmed by SMS code. An empty number never sends an SMS;
  // a server 400 INVITE_PHONE_MISMATCH on accept returns the invitee to the
  // phone step with «Номер не збігається з номером у запрошенні», creates no
  // session, and never hands off to /login.
  testWidgets(
    'an empty phone sends no SMS; a phone the server rejects as not the '
    'invited one returns to the phone step with the mismatch copy',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend(
          acceptInviteFailure: (400, 'INVITE_PHONE_MISMATCH'),
        )..currentRole = UserRole.salonAdmin;
        final GoRouter router = await AppHarness.boot(tester, fb);

        router.go('${RouteNames.acceptInvite}?token=$_kToken');
        await AppHarness.settle(tester);
        expect(find.byType(AcceptInviteScreen), findsOneWidget);
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );
        final Finder phone = find.byKey(const ValueKey<String>('invite_phone'));
        final Finder sendCode = find.byKey(
          const ValueKey<String>('invite_send_code'),
        );

        await tester.tap(sendCode);
        await AppHarness.settle(tester);
        expect(fb.registrationCodeSendCalls, 0);
        expect(
          find.descendant(
            of: phone,
            matching: find.text(l10n.errPhoneNotUaMobile),
          ),
          findsOneWidget,
        );

        await _fill(tester, 'invite_phone', _kPhoneTyped);
        await tester.tap(sendCode);
        await AppHarness.settle(tester);
        await _fill(tester, 'phone_code_input', '123456');
        await tester.tap(
          find.byKey(const ValueKey<String>('phone_code_submit')),
        );
        await AppHarness.settle(tester);

        await _fill(tester, 'invite_password', _kPassword);
        await _fill(tester, 'invite_first_name', _kFirstName);
        await _fill(tester, 'invite_last_name', _kLastName);
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_terms_checkbox')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('invite_terms_checkbox')),
        );
        await tester.pump();
        final Finder cta = find.byKey(const ValueKey<String>('invite_accept'));
        await tester.ensureVisible(cta);
        await tester.tap(cta);
        await AppHarness.settle(tester);

        expect(fb.acceptInviteCalls, 1);
        expect(
          fb.lastAcceptInviteBody!['registrationTicket'],
          FakeBackend.kFakeTicket,
        );
        expect(find.byType(AcceptInviteScreen), findsOneWidget);
        expect(
          AppHarness.location(router),
          startsWith(RouteNames.acceptInvite),
          reason: 'a mismatch is not a spent invite — no /login hand-off',
        );
        expect(
          find.descendant(
            of: phone,
            matching: find.text(l10n.errInvitePhoneMismatch),
          ),
          findsOneWidget,
        );
        expect(cta, findsNothing, reason: 'back on the phone step');
        expect(find.byType(SalonShellScreen), findsNothing);
      });
    },
  );

  testWidgets(
    'phase 684: a consumed invite link is the only page — back (arrow and '
    'system) opens sign-in',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend(
          validateInviteFailure: (400, 'INVITE_ALREADY_USED'),
        );
        final GoRouter router = await AppHarness.boot(tester, fb);
        final Finder back = find.byKey(
          const ValueKey<String>('auth_scaffold_back'),
        );
        final Finder loginField = find.byKey(
          const ValueKey<String>('login_email'),
        );

        router.go('${RouteNames.acceptInvite}?token=$_kToken');
        await AppHarness.settle(tester);
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(AcceptInviteScreen)),
        );
        expect(find.text(l10n.inviteInvalidError), findsOneWidget);

        await tester.tap(back);
        await AppHarness.settle(tester);
        expect(tester.takeException(), isNull);
        AppHarness.expectLocation(router, RouteNames.login);
        expect(loginField, findsOneWidget);

        router.go('${RouteNames.acceptInvite}?token=$_kToken');
        await AppHarness.settle(tester);
        expect(find.text(l10n.inviteInvalidError), findsOneWidget);

        await tester.binding.handlePopRoute();
        await AppHarness.settle(tester);
        expect(tester.takeException(), isNull);
        AppHarness.expectLocation(router, RouteNames.login);
        expect(loginField, findsOneWidget);
      });
    },
  );
}
