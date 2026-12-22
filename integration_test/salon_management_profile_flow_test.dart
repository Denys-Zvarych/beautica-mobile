// Phase 21.2 QA follow-up — E2E: SALON_OWNER editable salon-profile journey.
//
// WHY THIS FILE EXISTS (Step 2.7 Rule 3b)
// ----------------------------------------
// `salon_management_profile_screen_test.dart` /
// `salon_settings_screen_test.dart` prove the screens in isolation with
// [salonRepositoryProvider] STUBBED — every read/write is an in-memory fake,
// never a real HTTP round trip. That cannot catch:
//   • the real [salonRepositoryProvider] -> [HttpSalonRepository] ->
//     `SalonControllerApi.updateSalon`/`.deactivateSalon` wired against a real
//     (fake) HTTP backend — a contract drift on either would be invisible to
//     the widget tier, which never touches a real (de)serializer;
//   • the notifier's dirty-field diff surviving an ACTUAL wire round-trip —
//     the mobile-qa MANDATE 3 pin (an untouched `phone` field must never
//     PATCH over a real phone number) proven only at the unit tier so far,
//     never against a real serialized request body;
//   • `salonManageGuard` admitting a REAL, fully-authenticated SALON_OWNER
//     session (not a stubbed `AuthNotifier`) end to end.
//
// This flow ENTERS `/salons/:salonId/manage` by driving the router directly
// via `router.go(...)` after a REAL login — exactly like
// `edit_profile_flow_test.dart`'s `professionalTitle` case does for
// `RouteNames.masterEditPersonal` — rather than walking the Phase 21.1
// «Мої салони» hub that now reaches it in the app. That keeps this file
// scoped to the management surface itself; the hub's own entry path is
// covered by `salon_owner_landing_flow_test.dart`.
//
// From `/manage` onward, both the phone-edit and delete journeys below drive
// the REAL Phase 21.9/21.10/21.13 UI path (settings hub -> dedicated edit
// screen / -> «Загальне» -> account page), not a synthetic key. The Phase
// 21.2 shape they replaced — an inline «Редагувати профіль» edit mode and a
// 2-row settings hub carrying its own «Видалити салон» — is GONE as of commit
// `209cea0`, and so are all of its keys; see `salon_settings_screen.dart`'s
// own header doc for the full shape of that rebuild.
//
// NO PATROL FLOW: nothing here touches an OS permission dialog, deep link,
// notification, WebView, or biometric — this is a pure screen/route/
// provider/PATCH-DELETE surface, so Step 2.7 Rule 3b's `integration_test/
// patrol/` requirement does not apply (mobile-qa explicit statement).
//
// Fixture: `salon-xyz`, the SAME salon `public_salon_profile_flow_test.dart`
// already exercises — `FakeBackend`'s PATCH/DELETE handlers for
// `/api/v1/salons/salon-xyz` are new (Phase 21.2 QA follow-up; the GET was
// already wired for the public-profile flow).

import 'dart:async';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/salon/presentation/admin_own_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/invite_staff_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_contacts_edit_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_management_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_profile_edit_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_settings_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_shell_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_staff_profile_screen.dart';
import 'package:beautica_mobile/features/schedule/presentation/master_schedule_screen.dart';
import 'package:beautica_mobile/features/services/presentation/services_list_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/contact_tile.dart';
import 'package:beautica_mobile/shared/widgets/profile_tab_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import '../test/helpers/asset_star_finder.dart';

const String _kSalonId = 'salon-xyz';

/// The phone `FakeBackend` serves on the PUBLIC `GET /salons/salon-xyz`
/// ([FakeBackend.salonPhone]'s seed) — the value the read path must surface
/// with no PATCH of any kind.
const String _kSeededPhone = '+380 44 500 10 20';

/// A DIFFERENT number, typed into the contacts form, so an edit produces a
/// genuine dirty diff against [_kSeededPhone] and the post-save read view can
/// be told apart from the pre-save one.
const String _kEditedPhone = '+380 67 111 22 33';

/// Matches `fake_backend.dart`'s `_adminUserJson.salonId`. `salonManageGuard`'s
/// admin arm is an exact `session.user.salonId == :salonId` check, so this is
/// the ONLY salon a SALON_ADMIN can reach — `salon-xyz`'s fixtures cannot be
/// borrowed for an admin scenario.
const String _kAdminSalonId = 'salon-admin-1';

/// mobile-qa fixture-drift fix (2026-08-28) — `salonManageGuard`'s owner arm
/// (`app_router.dart`) now authorizes `SALON_OWNER` against the REAL
/// `mySalonsProvider` list (`GET /salons/mine`, keepAlive, resolved during
/// [AppHarness.loginAs]'s post-login landing on `SalonHomeResolverScreen`),
/// bouncing any `:salonId` absent from it — the exact ownership check Phase
/// 21.2 left as a TODO. `FakeBackend.mySalons` defaults to ONLY
/// `salon-owner-1` (see its own doc), while this flow drives `router.go`
/// straight at `salon-xyz` (the public-detail fixture this file's PATCH/
/// DELETE handlers target — see the file header). Without this seed the
/// guard correctly (per its own contract) bounces `salon-xyz` to
/// `/salons/salon-owner-1/shell` — this is fixture drift, not a guard bug;
/// the guard is doing real authorization work and must keep bouncing salons
/// the owner does not own. `isPrimary: false` deliberately — `salon-owner-1`
/// stays the primary so widening the list doesn't shift any unrelated
/// "primary salon" behaviour.
///
/// mobile-qa fixture-drift fix (2026-08-30, discovered while re-authoring
/// this file's phone-edit journey onto the Phase 21.10 dedicated edit
/// screens) — this row used to omit `cityId`/`oblastId`. `SalonResponse
/// .cityId`/`.oblastId` are non-null on the wire as of backend `ec22d91`
/// (`salons.city_id` DB-level `NOT NULL`), so `GET /salons/mine`
/// deserializing THIS row throws `BuiltValueNullFieldError` inside
/// `mySalonsProvider.build()` — invisible to the OLDER `/manage` and
/// `/manage/invite` routes this file already exercised, since
/// `salonManageGuard`'s SALON_OWNER arm ADMITS while `mySalonsProvider` has
/// not resolved (its documented cold-deep-link fallback), but FATAL to
/// `salonManageOwnerOnlyGuard` — the guard on the three Phase 21.10 dedicated
/// edit routes (`profile-edit`/`address-edit`/`contacts-edit`) — which
/// deliberately does NOT inherit that tolerance and fails closed, bouncing
/// to `roleHomePath` (`/salons/home`) whenever `mySalonsProvider` is not a
/// genuinely resolved `AsyncData`. `salon_edit_forms_flow_test.dart` hit and
/// fixed this identical gap first; seeded here to the SAME `city-kyiv`/
/// `oblast-kyiv` pair for consistency.
void _seedSalonXyzIntoMySalons(FakeBackend fb) {
  fb.mySalons.add(<String, dynamic>{
    'id': _kSalonId,
    'ownerId': 'user-owner-1',
    'name': 'Студія Краси «Камелія»',
    'city': 'Київ',
    'cityId': 'city-kyiv',
    'oblastId': 'oblast-kyiv',
    'street': 'вул. Хрещатик',
    'buildingNo': '12',
    'isActive': true,
    'isPrimary': false,
  });
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'phase 684: pages reached by a real `go` back to their parent — staff '
    'removal to the salon, settings close to the staff page to the salon',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        _seedSalonXyzIntoMySalons(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);
        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        await AppHarness.settle(tester);

        // A lone staff page (deep link), then remove the master: settings
        // pops, nothing is left to pop, so the app `go`es to management.
        router.go(
          RouteNames.salonManageStaffMember(_kSalonId, 'user-master-removable'),
        );
        await AppHarness.settle(tester);
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('btn-master-settings')),
        );
        await AppHarness.settle(tester);
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('row-master-remove')),
        );
        await AppHarness.settle(tester);
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('btn-confirm-remove-master')),
        );
        await AppHarness.settle(tester);
        expect(fb.removeMasterCalls, 1);
        AppHarness.expectLocation(router, '/salons/$_kSalonId/manage');

        await tester.tap(find.byKey(const Key('salon-manage-back')));
        await AppHarness.settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(SalonShellScreen), findsOneWidget);
        AppHarness.expectLocation(router, RouteNames.salonShell(_kSalonId));

        // Lone staff settings: its close button `go`es to the staff page,
        // which is then lone too.
        router.go(RouteNames.salonManageStaffSettings(_kSalonId, 'admin-zzz'));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(const Key('btn-close-admin-settings')));
        await AppHarness.settle(tester);
        expect(find.byType(SalonStaffProfileScreen), findsOneWidget);

        await tester.tap(find.byKey(const Key('salon-staff-profile-back')));
        await AppHarness.settle(tester);
        expect(tester.takeException(), isNull);
        AppHarness.expectLocation(router, '/salons/$_kSalonId/manage');
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
      });
    },
  );

  testWidgets(
    'SALON_OWNER logs in, opens the management profile, edits ONLY the '
    'phone, and the PATCH omits every untouched field',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        _seedSalonXyzIntoMySalons(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        // fixed-wait-ok: settles the real async login/route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        // No UI entry point yet — navigate directly (see file header).
        router.go(RouteNames.salonManage(_kSalonId));
        // fixed-wait-ok: settles the real async route-push step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        AppHarness.expectLocation(router, '/salons/$_kSalonId/manage');
        expect(
          find.byType(SalonManagementProfileScreen),
          findsOneWidget,
          reason: 'salonManageGuard must ADMIT a real SALON_OWNER session',
        );

        // The REAL repository fired the salon-detail + staff-roster reads.
        // Phase 21.5 — the management profile now reads the staff roster
        // (`getSalonStaff`, masters + admins), not the public masters rail
        // (`getSalonMasters`) — see `salon_management_profile_notifier.dart`.
        expect(fb.getSalonByIdCalls, greaterThanOrEqualTo(1));
        expect(fb.lastGetSalonId, _kSalonId);
        expect(fb.getSalonStaffCalls, greaterThanOrEqualTo(1));

        // Hero card renders the real fixture name.
        // i18n-finder-ok: fixture data, not UI copy.
        expect(find.text('Студія Краси «Камелія»'), findsOneWidget);

        // ── Cover control -> settings -> «Контакти» -> dedicated edit screen
        // Phase 21.10 replaced the old single «Редагувати профіль» inline
        // edit mode with three dedicated edit screens — «Контакти»
        // (`SalonContactsEditScreen`) is the one that owns phone + Instagram,
        // exactly the fields the old inline form used to combine with
        // name/description (see `salon_settings_screen.dart`'s header doc).
        await tester.tap(find.byKey(const Key('salon-manage-settings')));
        await tester.pumpAndSettle();
        expect(find.byType(SalonSettingsScreen), findsOneWidget);

        // Phase 21.9 close-out — the context subheading's ONE claim no widget
        // test can reach. `salon_settings_screen_test.dart` OVERRIDES
        // `salonManagementProfileProvider`, so it proves the row renders
        // GIVEN a resolved family; it cannot prove the family is genuinely
        // warm when the real cover control opens the hub against the real
        // repository. The screen's own header doc rests entirely on that
        // ("on every real entry path the family is already warm"), and if it
        // were false the user would land on a silently blank subheading with
        // every widget test still green — the degradation path is deliberate,
        // so nothing else would flag it.
        //
        // Mutation-probed (2026-08-30): forcing the widget onto the absent
        // path, and separately onto a DIFFERENT (cold) family key, each turn
        // this pair RED.
        final Finder subheading = find.byKey(
          const Key('salon-settings-context'),
        );
        expect(
          subheading,
          findsOneWidget,
          reason:
              'the family is warm on the REAL entry path, so the subheading '
              'resolves immediately — never the degraded absent path',
        );
        expect(
          find.descendant(
            of: subheading,
            // i18n-finder-ok: fixture data, not UI copy.
            matching: find.text('Студія Краси «Камелія»'),
          ),
          findsOneWidget,
          reason: 'and it names THIS salon, off the real repository read',
        );

        final Finder contactsRow = find.byKey(const Key('row-salon-contacts'));
        await tester.ensureVisible(contactsRow);
        await tester.pumpAndSettle();
        await tester.tap(contactsRow);
        await tester.pumpAndSettle();
        expect(find.byType(SalonContactsEditScreen), findsOneWidget);

        expect(find.byKey(const Key('salon_phone')), findsOneWidget);
        // The form PRE-POPULATES from the phone the public `GET` already
        // returned. This assertion is the inverse of what it used to be
        // (`controller.text, isEmpty`, with a comment calling the empty field
        // "the real Phase 21.2 gap"): the gap is closed, so an empty field
        // here is now a REGRESSION, not the contract.
        final phoneField = tester.widget<TextField>(
          find.byKey(const Key('salon_phone')),
        );
        expect(
          phoneField.controller!.text,
          _kSeededPhone,
          reason:
              'SalonContactsEditScreen seeds from `salon.phone`, which the '
              'PUBLIC GET now carries — an empty field would mean the read '
              'path dropped it again',
        );

        // Edit ONLY the phone — name/description/instagram stay untouched.
        // [UaPhoneInputFormatter] masks as-typed (proven by
        // `ua_phone_input_formatter_test.dart`); the wire value is the
        // masked text verbatim (no strip step), same as every other
        // masked-phone flow (`client_profile_settings_flow_test.dart`).
        await tester.enterText(
          find.byKey(const Key('salon_phone')),
          _kEditedPhone,
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('save_salon_contacts')));
        await tester.pumpAndSettle();
        // fixed-wait-ok: settles the real async PATCH round-trip + the
        // notifier's state-merge/pop sequence before the next assertion.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        // ── MANDATE 3, proven against a REAL serialized wire body ──────────
        expect(fb.updateSalonCalls, 1);
        expect(fb.lastUpdateSalonBody, isNotNull);
        final body = fb.lastUpdateSalonBody!;
        expect(
          body['phone'],
          _kEditedPhone,
          reason: 'the EDITED field must reach the wire',
        );
        expect(
          body['name'],
          isNull,
          reason:
              'an UNTOUCHED name must be OMITTED from the real PATCH body — '
              'not re-sent verbatim',
        );
        expect(body['description'], isNull, reason: 'untouched — omitted');
        expect(body['instagramUrl'], isNull, reason: 'untouched — omitted');
        // street/buildingNo are backend-required on every partial update —
        // always threaded through, even on the real wire body.
        expect(body['street'], isNotNull);
        expect(body['buildingNo'], isNotNull);

        // A successful save pops back to the settings hub — not the manage
        // screen directly (`SalonContactsEditScreen._save` calls
        // `context.pop()`, mirroring every other Phase 21.10 edit screen).
        expect(find.byKey(const Key('salon_phone')), findsNothing);
        expect(find.byType(SalonSettingsScreen), findsOneWidget);

        // Close the settings hub and confirm the read view shows the NEWLY
        // SAVED phone — proves the notifier's merged state actually reached
        // the still-mounted (offstage) [SalonManagementProfileScreen], not
        // just the edit screen's own local form state.
        //
        // The row's mere PRESENCE is no longer the interesting half (it is
        // asserted on FIRST LOAD, before any PATCH, by the dedicated test
        // below) — the VALUE is: it must be the edited number, not the
        // seeded one that was already on screen before the save.
        await tester.tap(find.byKey(const Key('btn-close-salon-settings')));
        await tester.pumpAndSettle();
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
        expect(
          find.byKey(const Key('salon-manage-contact-phone')),
          findsOneWidget,
        );
        // i18n-finder-ok: the number just typed into the form, not UI copy.
        expect(find.text(_kEditedPhone), findsOneWidget);
        expect(
          find.text(_kSeededPhone),
          findsNothing,
          reason: 'the read view must show the SAVED value, not the stale one',
        );
      });
    },
  );

  testWidgets(
    'SALON_OWNER deletes the salon via the REAL DELETE endpoint and is '
    'navigated away',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        _seedSalonXyzIntoMySalons(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        // fixed-wait-ok: settles the real async login/route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        // Go to the manage screen FIRST, then PUSH settings on top — mirrors
        // the real navigation `salon_management_profile_screen.dart:269`
        // uses (`context.push`, not `.go`). This keeps
        // `SalonManagementProfileScreen` mounted (offstage) underneath, so
        // `salonManagementProfileProvider(salonId)` — an autoDispose family
        // with NO other watcher in this fixture-only flow — stays alive
        // across the `deleteSalon()` await. A single `router.go` straight to
        // `.../manage/settings` (the original shape of this test) never
        // mounts the manage screen, so the provider is watcher-less and gets
        // torn down mid-flight, throwing `UnmountedRefException` out of
        // `deleteSalon()`'s `ref.invalidate(mySalonsProvider)` — a TEST
        // fixture bug (this file skipping the real push-based navigation),
        // not a production one.
        router.go(RouteNames.salonManage(_kSalonId));
        // fixed-wait-ok: settles the real async route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));
        unawaited(router.push(RouteNames.salonManageSettings(_kSalonId)));
        // fixed-wait-ok: settles the real async route-push step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        // Phase 21.13 moved «Видалити салон» OFF the settings hub and onto
        // the bottom of the shared account page («Загальне» ->
        // [SettingsScreen], `showDeleteSalon: isOwner`) — see
        // `salon_settings_screen.dart`'s own header doc. Drive the REAL
        // «Загальне» tap (not `router.go`) so the settings hub's own
        // `context.push(RouteNames.settings, extra: AccountSettingsExtras(...))`
        // wiring — the thing that actually threads `showDeleteSalon: true`
        // through — is exercised end to end, not bypassed.
        await tester.tap(find.byKey(const Key('row-salon-general')));
        await tester.pumpAndSettle();

        final Finder deleteSalonRow = find.byKey(const Key('row-delete-salon'));
        expect(deleteSalonRow, findsOneWidget);
        // The «Правова інформація» section pushes this row below the
        // 800x600 test window's fold — scroll it into view before tapping.
        await tester.ensureVisible(deleteSalonRow);
        await tester.pumpAndSettle();
        await tester.tap(deleteSalonRow);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('delete-salon-dialog')), findsOneWidget);
        await tester.tap(find.byKey(const Key('btn-confirm-delete-salon')));
        await tester.pumpAndSettle();
        // fixed-wait-ok: settles the real async DELETE round-trip + the
        // success-snackbar/navigate-away sequence before the next assertion.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(
          fb.deleteSalonCalls,
          1,
          reason: 'confirming must fire the REAL DELETE /salons/{salonId}',
        );

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        expect(find.text(l10n.deleteSalonSuccess), findsOneWidget);

        // Post-delete landing: `runDeleteSalonFlow` now navigates to
        // `roleHomePath(SALON_OWNER)` == `RouteNames.salonHome`
        // (`/salons/home`), a transient stopover — `SalonHomeResolverScreen`
        // re-watches the (invalidated-then-refetched) `mySalonsProvider` and
        // forwards from a `postFrame` callback to whichever salon resolves as
        // primary.
        //
        // NOT the empty-list branch: `FakeBackend`'s `mySalons` list ships
        // with its OWN default entry (`salon-owner-1`, `isPrimary: true`,
        // see `fake_backend.dart` around line 411) even before
        // `_seedSalonXyzIntoMySalons` appends `_kSalonId` on top — so this
        // fixture always carries 2 salons, not 1. `salon-owner-1` stays
        // primary throughout, so this case alone CANNOT tell a resolver that
        // correctly re-derives "remaining primary" apart from one that just
        // never noticed the delete at all — the DELETE handler now DOES
        // mutate `mySalons` (mobile-qa gap-closure, 2026-09-02, see
        // `fake_backend.dart`'s DELETE handler doc), but this fixture can't
        // prove that mutation happened. The two cases below it
        // ("primary-salon-deleted" / "single-salon owner") are the ones that
        // actually depend on the mutation — see their own docs. One extra
        // `pumpAndSettle` settles past the resolver's forward hop so the
        // assertion below lands on the FINAL location, not mid-forward. The
        // pumpUntilCondition below is pinned by
        // test/integration_support/emulator_flaky_waits_no_settle_test.dart.
        await AppHarness.pumpUntilCondition(
          tester,
          () =>
              AppHarness.location(router) ==
              RouteNames.salonShell('salon-owner-1'),
          description: 'resolver forwarded to remaining salon',
        );
        await tester.pumpAndSettle();
        expect(
          AppHarness.location(router),
          equals(RouteNames.salonShell('salon-owner-1')),
        );
        expect(find.byType(SalonShellScreen), findsOneWidget);
      });
    },
  );

  /// Drives the settings hub -> «Загальне» -> delete-confirm sequence for
  /// [_kSalonId] against an already-booted+logged-in [router]/[fb] — shared
  /// by the two mobile-qa gap-closure variants below so each test body reads
  /// as "seed a fixture, then assert the landing", not a copy of the whole
  /// navigation dance.
  Future<void> confirmDeleteSalon(WidgetTester tester, GoRouter router) async {
    router.go(RouteNames.salonManage(_kSalonId));
    // fixed-wait-ok: settles the real async route-transition step.
    await tester.pumpAndSettle(const Duration(seconds: 1));
    unawaited(router.push(RouteNames.salonManageSettings(_kSalonId)));
    // fixed-wait-ok: settles the real async route-push step.
    await tester.pumpAndSettle(const Duration(seconds: 1));

    await tester.tap(find.byKey(const Key('row-salon-general')));
    await tester.pumpAndSettle();
    final Finder deleteSalonRow = find.byKey(const Key('row-delete-salon'));
    await tester.ensureVisible(deleteSalonRow);
    await tester.pumpAndSettle();
    await tester.tap(deleteSalonRow);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-confirm-delete-salon')));
    await tester.pumpAndSettle();
    // fixed-wait-ok: settles the real async DELETE round-trip + the
    // success-snackbar/navigate-away sequence before the next assertion.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'mobile-qa gap-closure: deleting the PRIMARY salon out of a 2-salon '
    'owner lands on the REMAINING salon, never the one just deleted — the '
    'real 2+-salon repro',
    (tester) async {
      await mockNetworkImagesFor(() async {
        // The existing delete test above always keeps `salon-owner-1`
        // primary, so it cannot tell "the DELETE mutated mySalons" apart
        // from "the resolver never noticed the delete at all" (both land on
        // `salon-owner-1` either way). This fixture flips that: the salon
        // being DELETED (`salon-xyz`) is the PRIMARY one, and the surviving
        // `salon-owner-1` is not. If the fake DELETE handler regresses back
        // to a pure counter (never mutating `mySalons`), the resolver's
        // `firstWhere(isPrimary)` would still find `salon-xyz` marked
        // primary in the list and forward BACK to the just-deleted salon's
        // shell — the exact bug this test exists to catch.
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        fb.mySalons[0]['isPrimary'] = false;
        _seedSalonXyzIntoMySalons(fb);
        fb.mySalons.last['isPrimary'] = true;

        final GoRouter router = await AppHarness.boot(tester, fb);
        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        // fixed-wait-ok: settles the real async login/route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        await confirmDeleteSalon(tester, router);

        expect(fb.deleteSalonCalls, 1);
        expect(
          fb.mySalons.any((Map<String, dynamic> s) => s['id'] == _kSalonId),
          isFalse,
          reason:
              'the fake DELETE handler must actually remove the row — a '
              'no-op handler would leave the deleted salon still resolvable',
        );

        await AppHarness.pumpUntilCondition(
          tester,
          () =>
              AppHarness.location(router) ==
              RouteNames.salonShell('salon-owner-1'),
          description: 'resolver forwarded to remaining salon',
        );
        await tester.pumpAndSettle();
        expect(
          AppHarness.location(router),
          equals(RouteNames.salonShell('salon-owner-1')),
          reason:
              'the deleted salon was primary; the resolver must forward to '
              'the REMAINING salon (falls back to "first" since no row is '
              'primary any more), never re-resolve to the deleted one',
        );
        expect(find.byType(SalonShellScreen), findsOneWidget);
      });
    },
  );

  testWidgets(
    'mobile-qa gap-closure: a single-salon owner deleting their ONLY salon '
    'lands on the My Salons hub, not a shell with no salonId — the '
    'empty-list branch no prior fixture ever reached',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        // Replace the default 1-salon seed with `_kSalonId` alone, so the
        // list is provably empty (not just "down to one other salon") once
        // the delete succeeds — `SalonHomeResolverScreen`'s
        // `salons.isEmpty` branch (`salon_home_resolver_screen.dart:116`)
        // was, before this test, unreachable from any fixture in this repo.
        fb.mySalons
          ..clear()
          ..add(<String, dynamic>{
            'id': _kSalonId,
            'ownerId': 'user-owner-1',
            'name': 'Студія Краси «Камелія»',
            'city': 'Київ',
            'cityId': 'city-kyiv',
            'oblastId': 'oblast-kyiv',
            'street': 'вул. Хрещатик',
            'buildingNo': '12',
            'isActive': true,
            'isPrimary': true,
          });

        final GoRouter router = await AppHarness.boot(tester, fb);
        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        // fixed-wait-ok: settles the real async login/route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        await confirmDeleteSalon(tester, router);

        expect(fb.deleteSalonCalls, 1);
        expect(
          fb.mySalons,
          isEmpty,
          reason: 'the fake DELETE handler must remove the only row',
        );

        await AppHarness.pumpUntilCondition(
          tester,
          () => AppHarness.location(router) == RouteNames.mySalons,
          description: 'resolver landed on the My Salons hub',
        );
        await tester.pumpAndSettle();
        expect(
          AppHarness.location(router),
          equals(RouteNames.mySalons),
          reason:
              'zero remaining salons must land on the «Мої салони» hub — '
              'the resolver must never forward to a shell with no salonId',
        );
      });
    },
  );

  // ── Phase 21.4 QA follow-up (2026-08-29) — Invite Staff (Step 2.7 Rule 3b)
  //
  // The widget tier (`invite_staff_screen_test.dart`) proves the form/role-
  // toggle/error-copy/re-entry-guard/PopScope contract against a mocked
  // `salonRepositoryProvider`. It CANNOT catch a contract drift between
  // `HttpSalonRepository.inviteStaff` -> `SalonControllerApi.inviteMaster`
  // and a real (fake) HTTP round trip, nor that `salonManageGuard` admits a
  // REAL authenticated SALON_OWNER on `/salons/{salonId}/manage/invite`
  // specifically (a standalone top-level route, not nested under `/manage`
  // — see `app_router.dart`'s own Phase 21.4 doc on why). This flow drives
  // the REAL UI path (Персонал tab -> add-staff tile), not `router.go`, so
  // the tile's own `context.push(RouteNames.salonInviteStaff(...))` wiring
  // is exercised end to end too.
  testWidgets(
    'SALON_OWNER opens the Персонал tab, invites a new admin via the REAL '
    'POST endpoint, and pops back to the management profile',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        _seedSalonXyzIntoMySalons(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        // fixed-wait-ok: settles the real async login/route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        router.go(RouteNames.salonManage(_kSalonId));
        // fixed-wait-ok: settles the real async route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        await tester.tap(find.text(l10n.salonManageTabStaff));
        await tester.pumpAndSettle();

        // The add-staff tile sits below the fold on the default flutter_test
        // surface (below the master cards) — scroll it into view before
        // tapping, mirroring `TapCalendarDay`'s own reasoning
        // (`test/helpers/pump_app.dart`): a blind tap at an off-screen offset
        // does not fail loudly, it silently mis-hits.
        //
        // mobile-perf LOW fix (2026-09-13) — the roster grid is now a
        // genuinely lazy `SliverGrid.builder`, so the tile is not just
        // scrolled-past but genuinely un-inflated at boot; a plain
        // `ensureVisible` (which needs the target Element to already exist)
        // now throws `Bad state: No element` instead of scrolling it in.
        // Reuses [AppHarness.scrollFilterFieldIntoView] — the shared
        // jump-to-0 + `scrollUntilVisible` recipe for exactly this shape.
        final Finder addStaffTile = find.byKey(
          const Key('salon-manage-add-staff'),
        );
        await AppHarness.scrollFilterFieldIntoView(
          tester,
          const Key('salon-manage-add-staff'),
        );
        await tester.tap(addStaffTile);
        await tester.pumpAndSettle();

        AppHarness.expectLocation(router, '/salons/$_kSalonId/manage/invite');
        expect(
          find.byType(InviteStaffScreen),
          findsOneWidget,
          reason:
              'salonManageGuard must ADMIT a real SALON_OWNER session on '
              'the standalone /invite route too',
        );

        // Switch to Адміністратор — proves the SELECTED role (not just the
        // default) reaches the real wire body. Addressed by KEY, not by the
        // segment's glyph: `Icons.admin_panel_settings_outlined` is also the
        // `PendingInviteRow` admin role-chip glyph, so a `find.byIcon` here
        // goes ambiguous the moment this screen's pending block renders a
        // single admin invitation.
        await tester.tap(find.byKey(kInviteRoleAdminKey));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_phone')),
          '0501234567',
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('send_invite')));
        await tester.pumpAndSettle();
        // fixed-wait-ok: settles the real async POST round-trip + the
        // success-snack/pop sequence before the next assertion.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(
          fb.inviteStaffCalls,
          1,
          reason: 'submit must fire the REAL POST /salons/{salonId}/invite',
        );
        final body = fb.lastInviteStaffBody!;
        expect(body['phone'], '+380501234567');
        expect(body['role'], 'SALON_ADMIN');

        expect(find.text(l10n.inviteStaffSuccess), findsOneWidget);
        AppHarness.expectLocation(router, '/salons/$_kSalonId/manage');
        expect(find.byType(InviteStaffScreen), findsNothing);
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
      });
    },
  );

  testWidgets(
    'a REAL 403 from POST /invite surfaces the forbidden-specific copy and '
    'does NOT pop',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        _seedSalonXyzIntoMySalons(fb);
        fb.forceInviteStaffFailure(403);
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        // fixed-wait-ok: settles the real async login/route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        // `.go` to the manage screen FIRST, then PUSH the invite route on
        // top — mirrors the delete-salon test's own reasoning above: a bare
        // `router.go` straight to `.../invite` leaves NOTHING on the stack
        // beneath it, so if this test's own premise (submit must NOT pop on
        // failure) were ever violated, `context.pop()` would crash the
        // harness with a `GoError` instead of just failing this test's own
        // assertions — this is also the realistic path (the tile always
        // pushes on top of the manage screen).
        router.go(RouteNames.salonManage(_kSalonId));
        // fixed-wait-ok: settles the real async route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));
        unawaited(router.push(RouteNames.salonInviteStaff(_kSalonId)));
        // fixed-wait-ok: settles the real async route-push step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_phone')),
          '0501234568',
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('send_invite')));
        await tester.pumpAndSettle();
        // fixed-wait-ok: settles the real async POST round-trip before the
        // next assertion.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(fb.inviteStaffCalls, 1);
        expect(find.text(l10n.inviteStaffErrorForbidden), findsOneWidget);
        // A failed submit must NOT pop the form.
        AppHarness.expectLocation(router, '/salons/$_kSalonId/manage/invite');
      });
    },
  );

  // M521 (B520, AUTH-18) — `POST /invite` answers 409
  // `PHONE_ALREADY_REGISTERED` when the invited phone is verified on any
  // account. Uses `forceInviteStaffFailure`'s `errorCode` param so the REAL
  // `data.code` envelope goes through `ErrorMapperInterceptor`.
  testWidgets(
    'a REAL 409 PHONE_ALREADY_REGISTERED from POST /invite renders the '
    'dedicated inline error on the phone field and does NOT pop',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        _seedSalonXyzIntoMySalons(fb);
        fb.forceInviteStaffFailure(409, errorCode: 'PHONE_ALREADY_REGISTERED');
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        // fixed-wait-ok: settles the real async login/route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        router.go(RouteNames.salonManage(_kSalonId));
        // fixed-wait-ok: settles the real async route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));
        unawaited(router.push(RouteNames.salonInviteStaff(_kSalonId)));
        // fixed-wait-ok: settles the real async route-push step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_phone')),
          '0501234569',
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('send_invite')));
        await tester.pumpAndSettle();
        // fixed-wait-ok: settles the real async POST round-trip before the
        // next assertion.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(fb.inviteStaffCalls, 1);
        expect(
          find.text(l10n.inviteStaffErrorPhoneAlreadyRegistered),
          findsOneWidget,
          reason:
              'the REAL 409 PHONE_ALREADY_REGISTERED envelope must map to '
              'PhoneIdentityFailure end to end and render inline on the '
              'phone field, not the generic copy',
        );
        expect(find.text(l10n.inviteStaffErrorGeneric), findsNothing);
        // A failed submit must NOT pop the form.
        AppHarness.expectLocation(router, '/salons/$_kSalonId/manage/invite');
      });
    },
  );

  // ── mobile-qa gap-closure (Phase 21.5, Step 2.7 Rule 3b) ─────────────────
  //
  // `salon_staff_profile_screen_test.dart` (widget tier) proves the MASTER-
  // vs-ADMIN render contract against a mocked `salonStaffMemberProfileProvider`
  // directly. It CANNOT catch:
  //   • the real Персонал-tab card tap -> `context.push(RouteNames
  //     .salonManageStaffMember(...))` -> `salonManageGuard` -> the REAL
  //     `SalonRepository.getSalonStaff` -> `SalonStaffMemberMapper` chain
  //     deserializing a REAL (fake) wire envelope end to end;
  //   • that `salonStaffMemberProfileProvider` genuinely reads the
  //     ALREADY-CACHED roster (`salonManagementProfileProvider`) instead of
  //     re-fetching — the mobile-perf INFO follow-up this test pins: a
  //     future refactor could silently reintroduce a redundant
  //     `GET /salons/{salonId}/staff` per staff-profile navigation, and
  //     nothing at the widget tier (which stubs the provider directly)
  //     would ever observe that regression.
  //
  // Drills into BOTH roster roles from the fixture's real staff list
  // (`master-aaa` + `admin-zzz`, `fake_backend.dart`'s `_salonStaff`), via
  // the REAL "Персонал" tab -> card tap path, not `router.go`.
  testWidgets(
    'SALON_OWNER opens the Персонал tab and drills into a MASTER and an '
    'ADMIN staff profile via the REAL roster — no redundant GET /staff '
    '(mobile-perf INFO follow-up)',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        _seedSalonXyzIntoMySalons(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        // fixed-wait-ok: settles the real async login/route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        router.go(RouteNames.salonManage(_kSalonId));
        // fixed-wait-ok: settles the real async route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        // PER-SALON, not aggregate. `fb.getSalonStaffCalls` is one counter
        // shared by three route registrations, and a SALON_OWNER session
        // legitimately fetches a SECOND salon's roster before this point:
        // `loginAs` lands on `/salons/home` -> `SalonShellScreen(kOwnerSalonId)`
        // -> slot 0 mounts the management profile for THAT salon. A different
        // family element, a different salon, one fetch each — so the aggregate
        // reads 2 while `salon-xyz`, the salon this test is about, was fetched
        // exactly once. See `getSalonStaffCallsById`'s doc in fake_backend.dart.
        expect(
          fb.getSalonStaffCallsById[_kSalonId],
          1,
          reason:
              'entering /manage must fetch THIS salon roster exactly once — '
              'an exact count, not >=1, so a reintroduced redundant fetch '
              'fails loudly',
        );
        expect(fb.lastGetSalonStaffId, _kSalonId);
        // The DELTA baseline. The absolute `== 1` above still passes
        // vacuously if the entry fetch were ever removed and a per-drill-in
        // fetch added in its place; only a delta across the drill-ins pins
        // "reaching a staff profile from the cached roster adds NOTHING".
        final int staffCallsAfterManageEntry =
            fb.getSalonStaffCallsById[_kSalonId] ?? 0;

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        await tester.tap(find.text(l10n.salonManageTabStaff));
        await tester.pumpAndSettle();

        // ── MASTER branch: master-aaa ──────────────────────────────────────
        final Finder masterCard = find.byKey(
          const Key('salon-manage-staff-card-master-aaa'),
        );
        // Single shared roster-card reveal — no-ops for this row-0 target.
        await AppHarness.revealRosterCard(tester, masterCard);
        await tester.ensureVisible(masterCard);
        await tester.pumpAndSettle();
        await tester.tap(masterCard);
        await tester.pumpAndSettle();

        AppHarness.expectLocation(
          router,
          '/salons/$_kSalonId/manage/staff/master-aaa',
        );
        expect(
          find.byType(SalonStaffProfileScreen),
          findsOneWidget,
          reason: 'salonManageGuard must ADMIT a real SALON_OWNER session',
        );
        expect(find.text(l10n.salonStaffProfileMasterTitle), findsOneWidget);
        // i18n-finder-ok: fixture name, not UI copy.
        expect(find.text('Софія Бондар'), findsOneWidget);
        expect(
          find.byKey(const Key('salon-staff-profile-contact-phone')),
          findsOneWidget,
        );
        // Phase 354 — the read-only ServiceCategoryCardList section now sits
        // behind the «Послуги» tab; it renders from the REAL
        // `GET /masters/master-aaa/services` fetch — the fixture's
        // master-aaa carries two active NAILS-category services.
        await tester.ensureVisible(
          find.byKey(const Key('salon-staff-profile-tab-1')),
        );
        await tester.tap(find.byKey(const Key('salon-staff-profile-tab-1')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('salon-staff-profile-service-categories')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('staff-profile-category-NAILS')),
          findsOneWidget,
        );

        // mobile-perf INFO follow-up — reaching a MASTER's profile from the
        // ALREADY-cached «Персонал» roster must NOT re-fetch GET /staff.
        expect(
          fb.getSalonStaffCallsById[_kSalonId],
          staffCallsAfterManageEntry,
          reason:
              'the MASTER drill-in must add ZERO GET /staff for this salon — '
              'salonStaffMemberProfileProvider watches the already-cached '
              'salonManagementProfileProvider roster, not a fresh '
              'GET /staff round trip',
        );
        expect(
          fb.getSalonStaffCallsById[_kSalonId],
          1,
          reason: 'and the absolute count is still the single entry fetch',
        );
        expect(
          fb.getPublicMasterServicesCalls,
          greaterThanOrEqualTo(1),
          reason: 'a MASTER entry additionally fetches its active services',
        );

        router.pop();
        await tester.pumpAndSettle();
        AppHarness.expectLocation(router, '/salons/$_kSalonId/manage');

        // ── ADMIN branch: admin-zzz ─────────────────────────────────────────
        final Finder adminCard = find.byKey(
          const Key('salon-manage-staff-card-admin-zzz'),
        );
        // Single shared roster-card reveal — no-ops for this row-0 target.
        await AppHarness.revealRosterCard(tester, adminCard);
        await tester.ensureVisible(adminCard);
        await tester.pumpAndSettle();
        await tester.tap(adminCard);
        await tester.pumpAndSettle();

        AppHarness.expectLocation(
          router,
          '/salons/$_kSalonId/manage/staff/admin-zzz',
        );
        expect(find.byType(SalonStaffProfileScreen), findsOneWidget);
        expect(find.text(l10n.salonStaffProfileAdminTitle), findsOneWidget);
        // i18n-finder-ok: fixture name, not UI copy.
        expect(find.text('Ірина Ковальська'), findsOneWidget);
        expect(
          find.byKey(const Key('salon-staff-profile-contact-phone')),
          findsOneWidget,
        );
        // The admin contract is largely ABSENCE — no stats, no bio, no
        // service categories — asserted explicitly, not inferred from the
        // master branch above.
        expect(
          find.byKey(const Key('salon-staff-profile-rating-value')),
          findsNothing,
        );
        expect(find.byKey(const Key('salon-staff-profile-bio')), findsNothing);
        expect(
          find.byKey(const Key('salon-staff-profile-service-categories')),
          findsNothing,
        );

        // Still no second GET /staff, and the admin branch never calls
        // getMasterServices — so master-aaa's own services call count is
        // unchanged from the master branch above.
        expect(
          fb.getSalonStaffCallsById[_kSalonId],
          staffCallsAfterManageEntry,
          reason:
              'the ADMIN drill-in must likewise add ZERO GET /staff for this '
              'salon',
        );
        expect(
          fb.getSalonStaffCallsById[_kSalonId],
          1,
          reason: 'and the absolute count is still the single entry fetch',
        );
      });
    },
  );

  // ── mobile-qa (2026-08-30) — PART A: the phone read-path bug, end to end ──
  //
  // THE BUG: after registering a salon the owner's «Контакти» block showed no
  // phone at all; saving ANYTHING on the contacts screen made it appear. The
  // public `GET /salons/{id}` DTO carried no `phone`, so `salon_mapper.dart`
  // hard-coded `null`; the PATCH response (`SalonResponse`, which DOES carry
  // it) merged the real value in afterwards and masked the read-path hole.
  //
  // THIS FILE ENCODED THAT BUG AS THE CONTRACT. The phone-edit journey above
  // used to assert `salon-manage-contact-phone` only AFTER the PATCH
  // round-trip, and asserted the edit form's phone field started EMPTY with a
  // comment calling that "the real Phase 21.2 gap". Both are inverted now;
  // this test is the one that pins the actual fix, and the ONLY thing it
  // touches is a first load.
  testWidgets(
    'PART A — the «Контакти» phone renders on FIRST LOAD of the management '
    'profile, with ZERO PATCH round-trips',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        _seedSalonXyzIntoMySalons(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        await AppHarness.settle(tester);

        router.go(RouteNames.salonManage(_kSalonId));
        await AppHarness.settle(tester);

        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
        expect(
          fb.getSalonByIdCalls,
          greaterThanOrEqualTo(1),
          reason: 'the value below must come from a REAL public GET',
        );

        expect(
          find.byKey(const Key('salon-manage-contact-phone')),
          findsOneWidget,
          reason:
              'PublicSalonResponse.phone now ships and SalonMapper.fromDto '
              'maps it — the row must be there before any write happens',
        );
        // i18n-finder-ok: the fixture's wire value, not UI copy. Asserting the
        // VALUE (not just the row key) is what proves the number travelled the
        // whole GET -> mapper -> domain -> tile path rather than a row being
        // rendered from some other source.
        expect(find.text(_kSeededPhone), findsOneWidget);

        // THE LOAD-BEARING HALF: no write of any kind has happened. Before the
        // fix this could only have been satisfied by a PATCH.
        expect(
          fb.updateSalonCalls,
          0,
          reason:
              'the whole point of the fix — the phone must NOT require a '
              'PATCH round-trip to become visible',
        );
      });
    },
  );

  // The `""`-vs-null wire contract `SalonMapper._blankToNull` exists to
  // absorb, proven against a REAL (fake) wire response rather than a
  // hand-built domain fixture: the backend serves an empty STRING verbatim
  // when an owner clears a contact field, and a raw pass-through would render
  // a present-but-empty tile under a real «Контакти» heading.
  testWidgets(
    'PART A — a BLANK phone on the wire renders NO contact row (not an empty '
    'one), and with no Instagram either the whole section is hidden',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()
          ..currentRole = UserRole.salonOwner
          // Pre-boot knobs — see `FakeBackend.salonPhone`'s own doc.
          ..salonPhone = ''
          ..salonInstagramUrl = '';
        _seedSalonXyzIntoMySalons(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        await AppHarness.settle(tester);

        router.go(RouteNames.salonManage(_kSalonId));
        await AppHarness.settle(tester);

        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
        expect(
          find.byKey(const Key('salon-manage-contact-phone')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('salon-manage-contact-instagram')),
          findsNothing,
        );

        // A blank Instagram normalising to ABSENT is observable here in a
        // stronger way than "the heading is gone": for an OWNER it flips the
        // empty-state branch on, so the add-link renders. If `""` had reached
        // the domain as a present value, this link could not exist and an
        // empty `ContactTile` would have rendered in its place.
        expect(
          find.byKey(const Key('salon-manage-add-instagram')),
          findsOneWidget,
        );
        // The "neither contact, no add-link, whole section hidden"
        // combination is covered end to end by the SALON_ADMIN test below —
        // an owner always has the add-link, so it is unobservable here.
      });
    },
  );

  // ── mobile-qa (2026-08-30) — PART B: the add-link guard seam ─────────────
  //
  // mobile-security flagged that the new widget-tier push tests assert against
  // a STUB `profile-edit-marker` route with no guard attached, while guard
  // enforcement is pinned separately in
  // `test/routing/salon_manage_route_guard_test.dart`. Neither tier proves the
  // two halves meet: that the link's `context.push` target is the REAL,
  // `salonManageOwnerOnlyGuard`-protected route and that the guard ADMITS the
  // owner who was offered the link. This test drives the REAL router and the
  // REAL screens end to end.
  //
  // Fixture: description AND Instagram blanked BEFORE boot, which is the only
  // state in which either link renders at all.
  testWidgets(
    'PART B — a SALON_OWNER taps «Додати посилання» / «Додати опис» and lands '
    'on the REAL owner-only edit screens through the REAL guard',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()
          ..currentRole = UserRole.salonOwner
          ..salonDescription = null
          ..salonInstagramUrl = null;
        _seedSalonXyzIntoMySalons(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        await AppHarness.settle(tester);

        router.go(RouteNames.salonManage(_kSalonId));
        await AppHarness.settle(tester);
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);

        // The empty-description placeholder is REPLACED by the link for an
        // owner — asserting the placeholder's absence is what makes this a
        // test of the new branch rather than of the link merely existing
        // somewhere on screen.
        expect(find.byKey(const Key('salon-manage-about-text')), findsNothing);

        // ── «Додати посилання» -> /manage/settings/contacts-edit ───────────
        final Finder addInstagram = find.byKey(
          const Key('salon-manage-add-instagram'),
        );
        await tester.ensureVisible(addInstagram);
        await tester.pumpAndSettle();

        // mobile-qa (2026-08-31): the empty-state Instagram row now renders
        // as the SAME ContactTile row shape the populated tile uses, not the
        // old bare `_AddLink`. Pin the resolved type here too — this drives
        // the REAL router/screens end to end, so it is the one place that
        // proves the tap target the user actually sees (not a widget-tier
        // fake) is the new tile, and that the tap still lands and navigates.
        expect(tester.widget(addInstagram), isA<ContactTile>());
        expect(
          tester.widget<ContactTile>(addInstagram).valueIsPlaceholder,
          isTrue,
        );

        await tester.tap(addInstagram);
        await tester.pumpAndSettle();

        AppHarness.expectLocation(
          router,
          '/salons/$_kSalonId/manage/settings/contacts-edit',
        );
        expect(
          find.byType(SalonContactsEditScreen),
          findsOneWidget,
          reason:
              'the link must reach the REAL guarded screen — the widget tier '
              'only ever proved it reached an unguarded stub route',
        );

        router.pop();
        await tester.pumpAndSettle();
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);

        // ── «Додати опис» -> /manage/settings/profile-edit ─────────────────
        final Finder addDescription = find.byKey(
          const Key('salon-manage-add-description'),
        );
        await tester.ensureVisible(addDescription);
        await tester.pumpAndSettle();
        await tester.tap(addDescription);
        await tester.pumpAndSettle();

        AppHarness.expectLocation(
          router,
          '/salons/$_kSalonId/manage/settings/profile-edit',
        );
        expect(find.byType(SalonProfileEditScreen), findsOneWidget);
      });
    },
  );

  // The other half of the same seam. NOTE (mobile-qa, stated deliberately):
  // the brief asked for "tapping `salon-manage-add-instagram` as a
  // SALON_ADMIN" — that tap is UNREACHABLE by construction, because
  // `_AddLink` is gated on `isOwner` and never renders for an admin. The
  // honest end-to-end closure is therefore both layers of the defence:
  //   1. the admin is never OFFERED the link (the UI gate), and
  //   2. the route it would have pushed BOUNCES the admin anyway (the
  //      `salonManageOwnerOnlyGuard` gate) — reached here by direct
  //      navigation, the exact deep-link/back-stack path mobile-security's
  //      finding is about.
  //
  // `salon-admin-1` (the admin persona's OWN salon — `salonManageGuard`'s
  // admin arm admits no other id) is fixtured with a null description AND
  // null contacts, so both links WOULD render here for an owner. Without that
  // shaping this would be a vacuous negative assertion (M14): "no link" would
  // pass simply because the salon had a description and an Instagram.
  testWidgets(
    'PART B — a SALON_ADMIN is offered NEITHER add-link, and the owner-only '
    'edit route bounces them even by direct navigation',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonAdmin;
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonAdmin);
        await AppHarness.settle(tester);

        router.go(RouteNames.salonManage(_kAdminSalonId));
        await AppHarness.settle(tester);
        expect(
          find.byType(SalonManagementProfileScreen),
          findsOneWidget,
          reason: 'salonManageGuard ADMITS an admin on their own salon',
        );

        expect(
          find.byKey(const Key('salon-manage-add-description')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('salon-manage-add-instagram')),
          findsNothing,
        );
        // POSITIVE control for the two absences above: the admin gets the
        // muted placeholder the owner's link replaces. Without this, both
        // `findsNothing`s would also pass on a screen that failed to render
        // the About tab at all.
        expect(
          find.byKey(const Key('salon-manage-about-text')),
          findsOneWidget,
        );

        // The "neither contact on file, and no owner add-link to host" case:
        // the whole «Контакти» section — heading included — must be gone.
        // This is the fourth combination of the contacts block, unobservable
        // in the owner flows above (an owner always gets the add-link).
        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        expect(
          find.byKey(const Key('salon-manage-contact-phone')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('salon-manage-contact-instagram')),
          findsNothing,
        );
        expect(
          find.text(l10n.masterContactsLabel),
          findsNothing,
          reason: 'no bare «Контакти» heading standing over nothing',
        );

        // Deep-link straight at the route the link would have pushed.
        router.go(RouteNames.salonContactsEdit(_kAdminSalonId));
        await AppHarness.settle(tester);

        expect(
          find.byType(SalonContactsEditScreen),
          findsNothing,
          reason:
              'salonManageOwnerOnlyGuard must bounce a SALON_ADMIN who '
              'already passed the ownership check — owner-only by locked '
              'design',
        );
        expect(
          AppHarness.location(router),
          isNot(
            equals('/salons/$_kAdminSalonId/manage/settings/contacts-edit'),
          ),
        );
      });
    },
  );

  // Phase 327 — the only end-to-end proof of D4 over the REAL wire, and
  // also the FIRST test to prove `/profile/admin` is reachable in-app at
  // all (the route's own comment in `app_router.dart` says nothing links
  // there today). `salon-admin-1`'s `salonAdminOneStaff` fixture already
  // seeds the logged-in admin's OWN row (`user-admin-1`, ==
  // `_adminUserJson.id`) — see that fixture's own doc.
  testWidgets(
    'a SALON_ADMIN tapping their OWN «Команда» roster row opens their '
    'PERSONAL profile, not the staff-management view of themselves',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonAdmin;
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonAdmin);
        await AppHarness.settle(tester);

        router.go(RouteNames.salonManage(_kAdminSalonId));
        await AppHarness.settle(tester);

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        await tester.tap(find.text(l10n.salonManageTabStaff));
        await tester.pumpAndSettle();

        // mobile-perf LOW fix (2026-09-13) — the roster grid is a genuinely
        // lazy `SliverGrid.builder` (`_StaffTab`), and the self row is row 2
        // of this fixture's 2-column grid — not yet inflated at boot, so a
        // plain `ensureVisible` (which needs the target Element to already
        // exist) throws. [AppHarness.revealRosterCard] is the single shared
        // reveal for exactly this shape; it additionally gates on the grid
        // having LOADED, so a genuinely missing roster reports a clean,
        // attributed timeout instead of failing opaquely inside the scroll.
        final Finder ownCard = find.byKey(
          const Key('salon-manage-staff-card-user-admin-1'),
        );
        await AppHarness.revealRosterCard(tester, ownCard);
        await tester.tap(ownCard);
        await tester.pumpAndSettle();

        expect(
          find.byType(AdminOwnProfileScreen),
          findsOneWidget,
          reason:
              "the admin's OWN roster row must open their PERSONAL "
              'profile (D4), never SalonStaffProfileScreen',
        );
        expect(find.byType(SalonStaffProfileScreen), findsNothing);

        // A working back chevron returns to the roster (D6) — no
        // navigation-loop, one back-stack entry.
        router.pop();
        await tester.pumpAndSettle();
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
      });
    },
  );

  // ── mobile-qa (2026-09-14), Step 2.7 Rule 3b for the tab-gutter fix ─────
  //
  // WHAT THIS DOES *NOT* DO: it does not assert the 24 dp gutter. That number
  // is pinned at the widget tier, twice over, on BOTH consumers of the shared
  // padding widgets — `salon_management_profile_screen_test.dart` and
  // `public_salon_profile_screen_test.dart`, group `tab-body horizontal
  // gutter (360 dp)`. Re-measuring it here would add no signal: a fake HTTP
  // backend contributes nothing to a padding computation, and this tier runs
  // on an 800x600 `flutter-tester` surface, so the assertion would have to
  // force `tester.view.physicalSize` to the SAME synthetic 360 dp viewport
  // the widget tests already use. Same measurement, same fake viewport,
  // slower — that is coverage theater, and mobile-qa declines it explicitly.
  //
  // WHAT IT DOES DO, and why Rule 3b is genuinely owed here: the fix changed
  // BOTH the «Послуги» and «Відгуки» tab bodies' sliver shape — tab 2 went
  // from `SliverPadding(sliver: _ServicesTab(...))` to a bare `_ServicesTab`
  // contributing its own slivers, tab 3 from `SliverPadding(sliver:
  // SliverToBoxAdapter(...))` to a bare `SliverToBoxAdapter`. Before today
  // NEITHER tab had ever been opened in ANY integration flow: this file taps
  // «Команда» three times and stops there, and the only E2E coverage of the
  // services catalogue at all is on the CLIENT-facing
  // `public_salon_profile_flow_test.dart` / `salon_service_filter_flow_test
  // .dart`, a different screen with a different sliver tree. So the two tab
  // bodies this change restructured had zero proof that their real
  // `salonServiceCatalogProvider` / `salonReviewSummaryProvider` ->
  // `HttpSalonRepository` -> generated-client path renders anything at all
  // over a real wire. That is the gap, and it is what this leg closes.
  //
  // NO PATROL FLOW: no OS dialog, deep link, notification, WebView or
  // biometric is involved — same rationale as this file's header.
  testWidgets(
    'a SALON_OWNER opens «Послуги» and «Відгуки» on their own salon and both '
    'tab bodies render from a REAL wire fetch',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        // REQUIRED before `router.go(salonManage(...))`: `salonManageGuard`'s
        // owner arm authorizes against the REAL `mySalonsProvider` list, so
        // an unseeded `/salons/mine` bounces this navigation and the tab bar
        // never mounts. (First draft of this test omitted it and failed on
        // the «Послуги» tap with an empty finder — worth the comment.)
        _seedSalonXyzIntoMySalons(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        // fixed-wait-ok: settles the real async login/route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        router.go(RouteNames.salonManage(_kSalonId));
        // fixed-wait-ok: settles the real async route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));

        // ── «Послуги» ──────────────────────────────────────────────────
        await tester.tap(find.text(l10n.salonTabServices));
        await tester.pumpAndSettle();

        expect(
          fb.getSalonServiceCatalogCalls,
          1,
          reason:
              'opening «Послуги» must fetch the catalogue over the real wire '
              'exactly once — 0 means the tab rendered without ever reaching '
              'ServiceControllerApi.getSalonServiceCatalog',
        );
        expect(fb.lastGetSalonServiceCatalogId, _kSalonId);

        // The accordion is the data branch. `salon-svc-shared` is a
        // `_salonServiceCategories` fixture row, so finding its ROW key
        // proves the wire payload was deserialized and rendered, not merely
        // that some placeholder occupies the tab.
        //
        // REVEAL FIRST. `_ServicesTab` contributes a genuinely lazy
        // `SliverList.builder` (`SalonServicesAccordion.sliver`) to the
        // screen's ONE `CustomScrollView`, and `-d flutter-tester`'s window
        // is 800x600 — below the cover + hero card + tab bar, the first
        // category group is not merely scrolled past but NOT BUILT, so a
        // bare `find.byKey` reports `findsNothing` for a tab that is in fact
        // rendering correctly. Reuses the shared jump-to-0 +
        // `scrollUntilVisible` recipe, same as the roster tile above.
        await AppHarness.scrollFilterFieldIntoView(
          tester,
          const Key('salon-service-row-salon-svc-shared'),
        );
        expect(
          find.byKey(const Key('salon-service-row-salon-svc-shared')),
          findsOneWidget,
          reason:
              'the fetched catalogue must reach SalonServicesAccordion. Note '
              'the sliver shape this asserts: `_ServicesTab` contributes '
              'SLIVERS directly to the screen\'s CustomScrollView now, with '
              'no SliverPadding wrapper — a box widget spliced in where a '
              'sliver is expected throws at layout, which this catches.',
        );
        expect(
          find.byKey(const Key('salon-services-empty')),
          findsNothing,
          reason: 'a non-empty catalogue must not render the empty branch',
        );

        // ── «Відгуки» ──────────────────────────────────────────────────
        await tester.tap(find.text(l10n.salonTabReviews));
        await tester.pumpAndSettle();

        expect(
          fb.getSalonReviewSummaryCalls,
          1,
          reason:
              'opening «Відгуки» must fetch the rating summary over the real '
              'wire exactly once',
        );
        expect(fb.lastGetSalonReviewSummaryId, _kSalonId);
        // Same reveal, same reason — the tab switch leaves the scroll offset
        // where «Послуги» left it, so jump back to 0 before looking.
        await AppHarness.scrollFilterFieldIntoView(
          tester,
          const Key('salon-review-summary-average'),
        );
        expect(
          find.byKey(const Key('salon-review-summary-average')),
          findsOneWidget,
          reason:
              'the fetched summary must reach SalonReviewsSection\'s '
              'RatingSummaryCard, now mounted in a bare SliverToBoxAdapter',
        );
      });
    },
  );

  // ── 2026-09-26 (mobile-qa, Phase 355 gap-closure) ───────────────────────
  //
  // `salon_staff_profile_screen_test.dart` proves the management pair is a
  // SIBLING of `ProfileTabSection`, never a child (group "tabs (Phase
  // 354)"), against a stubbed provider that never actually switches through
  // real navigation more than once. What NO existing test drives: a REAL
  // owner session opening a REAL master profile, cycling through every real
  // tab via real taps, and the management pair's REAL routes (schedule +
  // services editors) still resolving afterward — proving the placement
  // decision (bottom of page, sibling of the tabs) holds up under the REAL
  // `ProfileTabSelection` state object surviving a push/pop round trip, not
  // merely under a directly-set `ValueNotifier`.
  testWidgets(
    'SALON_OWNER opens master-aaa from «Команда», cycles through all three '
    'Phase 354 tabs, and the management pair stays mounted and opens its '
    'REAL editors from a non-default tab; a stat-tile tap never switches '
    'the active tab',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        _seedSalonXyzIntoMySalons(fb);
        final GoRouter router = await AppHarness.boot(tester, fb);

        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        // fixed-wait-ok: settles the real async login/route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        router.go(RouteNames.salonManage(_kSalonId));
        // fixed-wait-ok: settles the real async route-transition step.
        await tester.pumpAndSettle(const Duration(seconds: 1));

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        await tester.tap(find.text(l10n.salonManageTabStaff));
        await tester.pumpAndSettle();

        final Finder masterCard = find.byKey(
          const Key('salon-manage-staff-card-master-aaa'),
        );
        await AppHarness.revealRosterCard(tester, masterCard);
        await tester.ensureVisible(masterCard);
        await tester.pumpAndSettle();
        await tester.tap(masterCard);
        await tester.pumpAndSettle();

        expect(find.byType(SalonStaffProfileScreen), findsOneWidget);

        final Finder scheduleRow = find.byKey(
          const Key('salon-staff-profile-schedule-row'),
        );
        final Finder servicesRow = find.byKey(
          const Key('salon-staff-profile-services-row'),
        );
        await AppHarness.pumpUntilFound(
          tester,
          scheduleRow,
          timeout: const Duration(seconds: 20),
        );
        // Drain the staggered RevealTransitions off this screen's one 950ms
        // AnimationController.
        // fixed-wait-ok: see `salon_owner_edit_master_schedule_flow_test
        // .dart`'s identical lockstep pumps and their TIMING header note —
        // same screen, same rationale: `pumpAndSettle`/`AppHarness.settle`
        // were found during authoring to stall reproducibly on this
        // journey, so this is a deliberate bounded pump advancing in step
        // with the transition's known 950ms duration, not an arbitrary
        // sleep.
        await tester.pump(const Duration(milliseconds: 300));
        // fixed-wait-ok: second of three lockstep pumps — see the
        // annotation immediately above.
        await tester.pump(const Duration(milliseconds: 300));
        // fixed-wait-ok: third of three lockstep pumps — see the
        // annotation two above.
        await tester.pump(const Duration(milliseconds: 300));

        // ── a stat-tile tap is a no-op — never switches the active tab ──
        final Finder servicesStat = find.byKey(
          const Key('salon-staff-profile-services-value'),
        );
        try {
          await tester.ensureVisible(servicesStat);
        } catch (_) {}
        await tester.tap(servicesStat);
        await tester.pumpAndSettle();
        expect(
          tester.widget<ProfileTabBar>(find.byType(ProfileTabBar)).selected,
          0,
          reason:
              'a stat-tile tap must never switch the active tab — only '
              'ProfileTabBar itself may',
        );

        // ── the management pair stays mounted across every tab ──────────
        for (final int tabIndex in <int>[1, 2, 0]) {
          final Finder tab = find.byKey(
            Key('salon-staff-profile-tab-$tabIndex'),
          );
          try {
            await tester.ensureVisible(tab);
          } catch (_) {}
          await tester.tap(tab);
          await tester.pumpAndSettle();

          try {
            await tester.ensureVisible(scheduleRow);
          } catch (_) {}
          try {
            await tester.ensureVisible(servicesRow);
          } catch (_) {}
          expect(
            scheduleRow,
            findsOneWidget,
            reason:
                'tab $tabIndex: the schedule card is a SIBLING of '
                'ProfileTabSection, not a child — it must stay mounted '
                'regardless of which tab is active',
          );
          expect(
            servicesRow,
            findsOneWidget,
            reason: 'tab $tabIndex: the services card must stay mounted too',
          );
        }

        // The loop above ends on tab 0 by construction ([1, 2, 0]). Move to
        // tab 2 («Відгуки») — the FARTHEST non-default tab — before opening
        // an editor, so reachability is not an artifact of tab 0 still
        // being active underneath.
        final Finder tab2 = find.byKey(const Key('salon-staff-profile-tab-2'));
        try {
          await tester.ensureVisible(tab2);
        } catch (_) {}
        await tester.tap(tab2);
        await tester.pumpAndSettle();
        expect(
          tester.widget<ProfileTabBar>(find.byType(ProfileTabBar)).selected,
          2,
        );

        // -- open the REAL schedule editor with tab 2 active --
        try {
          await tester.ensureVisible(scheduleRow);
        } catch (_) {}
        await AppHarness.pumpUntilFound(
          tester,
          scheduleRow.hitTestable(),
          timeout: const Duration(seconds: 20),
        );
        await tester.tap(scheduleRow);
        await tester.pump();
        for (var i = 0; i < 100; i++) {
          // fixed-wait-ok: bounded settle loop standing in for
          // `pumpAndSettle`, which this screen pair's sibling files record
          // as unreliable on this journey. See their TIMING header notes.
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.byType(MasterScheduleScreen), findsOneWidget);
        expect(fb.getScheduleCalls, greaterThanOrEqualTo(1));

        router.pop();
        for (var i = 0; i < 60; i++) {
          // fixed-wait-ok: bounded pop-settle loop, same rationale.
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(SalonStaffProfileScreen), findsOneWidget);
        expect(
          tester.widget<ProfileTabBar>(find.byType(ProfileTabBar)).selected,
          2,
          reason:
              'the SAME ProfileTabSelection State object survives the '
              'push/pop round trip — it is never rebuilt, so tab 2 stays '
              'active on return',
        );

        // -- open the REAL services editor, still with tab 2 active --
        final Finder servicesRowAfterPop = find.byKey(
          const Key('salon-staff-profile-services-row'),
        );
        try {
          await tester.ensureVisible(servicesRowAfterPop);
        } catch (_) {}
        await AppHarness.pumpUntilFound(
          tester,
          servicesRowAfterPop.hitTestable(),
          timeout: const Duration(seconds: 20),
        );
        await tester.tap(servicesRowAfterPop);
        await tester.pump();
        for (var i = 0; i < 100; i++) {
          // fixed-wait-ok: same bounded-settle rationale as above.
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.byType(ServicesListScreen), findsOneWidget);
        expect(
          fb.getSalonMasterAaaServicesCalls,
          greaterThanOrEqualTo(1),
          reason:
              'the services editor reached from tab 2 must still resolve '
              'against the REAL salon-scoped master-aaa catalogue',
        );
      });
    },
  );

  // ── mobile-qa (2026-10-05) — «Команда» team-tab fixes, end to end ─────────
  //
  // Phase 367 follow-up. Two of the four team-tab fixes had widget coverage
  // only (`salon_management_profile_screen_test.dart`); these pin them through
  // the REAL router + guard + `GET /salons/{id}/staff` wire mapping.
  group('«Команда» team-tab fixes (2026-10-05)', () {
    Future<AppLocalizations> openStaffTab(
      WidgetTester tester,
      FakeBackend fb,
    ) async {
      _seedSalonXyzIntoMySalons(fb);
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
      // fixed-wait-ok: settles the real async login/route-transition step.
      await tester.pumpAndSettle(const Duration(seconds: 1));
      router.go(RouteNames.salonManage(_kSalonId));
      // fixed-wait-ok: settles the real async route-transition step.
      await tester.pumpAndSettle(const Duration(seconds: 1));
      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
      await tester.tap(find.text(l10n.salonManageTabStaff));
      await tester.pumpAndSettle();
      return l10n;
    }

    testWidgets(
      'an ADMIN card renders no ★ rating row; a MASTER card keeps it',
      (tester) async {
        await mockNetworkImagesFor(() async {
          final fb = FakeBackend()..currentRole = UserRole.salonOwner;
          final l10n = await openStaffTab(tester, fb);

          final Finder master = find.byKey(
            const Key('salon-manage-staff-card-master-aaa'),
          );
          final Finder admin = find.byKey(
            const Key('salon-manage-staff-card-admin-zzz'),
          );
          await AppHarness.revealRosterCard(tester, admin);
          await tester.ensureVisible(admin);
          await tester.pumpAndSettle();
          expect(master, findsOneWidget);
          expect(admin, findsOneWidget);

          // Positive control — the master's ★ row renders the wire rating.
          expect(
            find.descendant(of: master, matching: findAssetStar()),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: master,
              matching: find.text(
                FakeBackend.kPublicMasterAvgRatingBeforeReview.toStringAsFixed(
                  1,
                ),
              ),
            ),
            findsOneWidget,
          );
          // The admin card: no glyph, no `—` placeholder, no spoken rating.
          expect(
            find.descendant(of: admin, matching: findAssetStar()),
            findsNothing,
          );
          expect(
            find.descendant(of: admin, matching: find.text('—')),
            findsNothing,
          );
          expect(
            tester.getSemantics(admin).label,
            contains(
              l10n.salonMasterCardSemanticLabelNoRating(
                'Ірина',
                l10n.salonStaffRoleAdmin,
              ),
            ),
          );
          expect(tester.takeException(), isNull);
        });
      },
    );

    testWidgets(
      'pull-to-refresh refetches GET /salons/{id}/staff exactly once and the '
      'card renders the photo another member changed meanwhile',
      (tester) async {
        await mockNetworkImagesFor(() async {
          const String newPhoto =
              'https://media.test/avatars/master-aaa-changed.png';
          final fb = FakeBackend()..currentRole = UserRole.salonOwner;
          await openStaffTab(tester, fb);

          final Finder master = find.byKey(
            const Key('salon-manage-staff-card-master-aaa'),
          );
          Finder photo(String url) => find.descendant(
            of: master,
            matching: find.byWidgetPredicate(
              (Widget w) => w is RemoteImage && w.url == url,
            ),
          );
          expect(master, findsOneWidget);
          expect(photo(newPhoto), findsNothing);
          final int before = fb.getSalonStaffCallsById[_kSalonId] ?? 0;
          expect(before, greaterThan(0));

          // Another member changes their photo server-side; nothing local
          // knows. The fake reads `salonStaff` at REQUEST time.
          final int row = fb.salonStaff.indexWhere(
            (Map<String, dynamic> r) => r['userId'] == 'master-aaa',
          );
          expect(row, isNonNegative);
          fb.salonStaff[row] = <String, dynamic>{
            ...fb.salonStaff[row],
            'avatarUrl': newPhoto,
          };

          await tester.fling(
            find.descendant(
              of: find.byKey(const Key('salon-manage-refresh')),
              matching: find.byType(CustomScrollView),
            ),
            const Offset(0, 500),
            1500,
          );
          await AppHarness.pumpUntilFound(
            tester,
            photo(newPhoto),
            timeout: const Duration(seconds: 15),
          );
          await tester.pumpAndSettle();

          expect(photo(newPhoto), findsOneWidget);
          expect(
            fb.getSalonStaffCallsById[_kSalonId],
            before + 1,
            reason: 'one pull = exactly one roster refetch',
          );
          expect(tester.takeException(), isNull);
        });
      },
    );
  });
}
