// Phase 679 (R-b, MAS-51, AUTH-126) — E2E: an INDEPENDENT_MASTER edits the
// Instagram handle in Settings «Особисті дані» (it left «Контакти»).
//
//   own profile → burger → hub (no «Контакти» row) → «Особисті дані» → the
//   Instagram field sits under the professional title and above the bio,
//   pre-filled → edit ONLY Instagram → save → the PATCH carries the new
//   handle and no `bio` key (the stored bio stays), the profile shows the new
//   handle and so does the shared master detail the public profile reads.
//
// A second pass clears the handle (an emptied field sends the cleared value),
// and a third edits the bio only (no Instagram edit → the handle is intact).

import 'dart:async';

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/personal_info_edit_screen.dart';
import 'package:beautica_mobile/features/master/presentation/public_master_profile_screen.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

/// User-typed fixture handle (locale-invariant data, not UI copy).
const String _kNewHandle = 'olena_nails_kyiv';
const String _kBio = 'Майстер манікюру, 5 років досвіду.';

const Key _kInstagramField = Key('field-instagram');
const Key _kSave = Key('btn-save-personal');

Finder _fieldInput(Key field) =>
    find.descendant(of: find.byKey(field), matching: find.byType(EditableText));

String _text(WidgetTester tester, Key field) =>
    tester.widget<EditableText>(_fieldInput(field)).controller.text;

/// Boots as INDEPENDENT_MASTER and opens Settings «Особисті дані» through the
/// burger and the hub row.
Future<GoRouter> _openPersonal(WidgetTester tester, FakeBackend fb) async {
  final GoRouter router = await AppHarness.boot(tester, fb);
  await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
  await AppHarness.settle(tester);
  expect(find.byType(MasterProfileScreen), findsOneWidget);

  await AppHarness.tapVisible(tester, find.byKey(const Key('btn-menu-master')));
  await AppHarness.settle(tester);
  AppHarness.expectLocation(router, RouteNames.masterMenu);
  expect(find.byKey(const Key('row-contacts')), findsNothing);
  expect(find.byKey(const Key('row-notification-email')), findsNothing);

  await AppHarness.tapVisible(tester, find.byKey(const Key('row-personal')));
  await AppHarness.settle(tester);
  AppHarness.expectLocation(router, RouteNames.masterEditPersonal);
  expect(find.byType(PersonalInfoEditScreen), findsOneWidget);
  return router;
}

Future<void> _save(WidgetTester tester) async {
  await AppHarness.tapVisible(tester, find.byKey(_kSave));
  await AppHarness.settle(tester);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'INDEPENDENT_MASTER: «Особисті дані» → edit Instagram only → save → the '
    'profile shows the new handle, the bio is unchanged',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = FakeBackend()
          ..currentRole = UserRole.independentMaster
          ..masterBio = _kBio
          ..masterInstagram = '@old_handle';
        final GoRouter router = await _openPersonal(tester, fb);

        // The field is there, pre-filled (without the «@» the field renders),
        // directly under the professional title and above the bio.
        expect(find.byKey(_kInstagramField), findsOneWidget);
        expect(_text(tester, _kInstagramField), 'old_handle');
        final double titleY = tester
            .getTopLeft(find.byKey(const Key('field-professionalTitle')))
            .dy;
        final double instagramY = tester
            .getTopLeft(find.byKey(_kInstagramField))
            .dy;
        final double bioY = tester
            .getTopLeft(find.byKey(const Key('field-bio')))
            .dy;
        expect(titleY, lessThan(instagramY));
        expect(instagramY, lessThan(bioY));

        // Edit ONLY Instagram.
        final int patchesBefore = fb.patchProfileCalls;
        await tester.ensureVisible(find.byKey(_kInstagramField));
        await tester.enterText(_fieldInput(_kInstagramField), _kNewHandle);
        await tester.pump();
        await _save(tester);

        expect(fb.patchProfileCalls, patchesBefore + 1);
        expect(fb.lastPatchBody?['instagram'], _kNewHandle);
        expect(fb.masterInstagram, _kNewHandle);
        expect(fb.masterBio, _kBio, reason: 'the bio is not touched');
        expect(fb.lastPatchBody?.containsKey('bio'), isFalse);

        // Back on the profile, which shows the new handle without a restart.
        expect(find.byType(PersonalInfoEditScreen), findsNothing);
        expect(find.byType(MasterProfileScreen), findsOneWidget);
        AppHarness.expectLocation(router, RouteNames.masterProfile);
        expect(
          find.descendant(
            of: find.byKey(const Key('master-contact-instagram')),
            // i18n-finder-ok: user-typed fixture handle, locale-invariant data
            matching: find.textContaining(_kNewHandle),
          ),
          findsOneWidget,
          reason: 'the profile shows the saved handle',
        );
        expect(
          find.byKey(const Key('master-profile-bio')),
          findsOneWidget,
          reason: 'the bio card is still shown',
        );
        expect(find.textContaining(_kBio), findsOneWidget);

        // ── Client side: the SAME handle on the public master profile ──────
        // The master signs out through the real menu → «Вийти» → confirm, a
        // CLIENT signs in and opens that master's public profile by its real
        // route (`/masters/:id`, `clientOnlyGuard` admits the CLIENT).
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('btn-menu-master')),
        );
        await AppHarness.settle(tester);
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('row-logout')),
        );
        await AppHarness.settle(tester);
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('btn-logout-confirm')),
        );
        await AppHarness.settle(tester);
        AppHarness.expectLocation(router, RouteNames.login);

        await AppHarness.loginAs(tester, fb, UserRole.client);
        await AppHarness.settle(tester);

        final int publicCallsBefore = fb.getPublicMasterCalls;
        final int ownCallsBefore = fb.getMasterCalls;
        unawaited(router.push(RouteNames.masterPublicProfile(fb.masterRowId)));
        await AppHarness.settle(tester);
        expect(find.byType(PublicMasterProfileScreen), findsOneWidget);
        expect(fb.getPublicMasterCalls, greaterThan(publicCallsBefore));
        expect(
          fb.getMasterCalls,
          ownCallsBefore,
          reason: 'a CLIENT never reads /masters/me',
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('public-master-contact-instagram')),
            // i18n-finder-ok: user-typed fixture handle, locale-invariant data
            matching: find.textContaining(_kNewHandle),
          ),
          findsOneWidget,
          reason: 'the client sees the handle the master just saved',
        );
      });
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'INDEPENDENT_MASTER: emptying Instagram sends the cleared value; a bio-only '
    'edit never sends or clears it',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = FakeBackend()
          ..currentRole = UserRole.independentMaster
          ..masterBio = _kBio
          ..masterInstagram = '@keep_me';
        await _openPersonal(tester, fb);

        // Bio-only edit: no `instagram` key, the stored handle survives.
        await tester.ensureVisible(find.byKey(const Key('field-bio')));
        await tester.enterText(
          _fieldInput(const Key('field-bio')),
          'Нове біо без змін в Instagram.',
        );
        await tester.pump();
        await _save(tester);
        expect(fb.lastPatchBody, isNotNull);
        expect(fb.lastPatchBody!.containsKey('instagram'), isFalse);
        expect(fb.masterInstagram, '@keep_me');

        // Reopen and EMPTY the field: the cleared value is sent.
        final GoRouter router = GoRouter.of(
          tester.element(find.byType(MasterProfileScreen)),
        );
        router.go(RouteNames.masterEditPersonal);
        await AppHarness.settle(tester);
        expect(_text(tester, _kInstagramField), 'keep_me');
        await tester.ensureVisible(find.byKey(_kInstagramField));
        await tester.enterText(_fieldInput(_kInstagramField), '');
        await tester.pump();
        await _save(tester);

        expect(fb.lastPatchBody?.containsKey('instagram'), isTrue);
        expect(fb.lastPatchBody?['instagram'], '');
        expect(fb.masterInstagram, '');
      });
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
