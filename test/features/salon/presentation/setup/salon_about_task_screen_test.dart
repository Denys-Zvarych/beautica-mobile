// Phase 671 (D2) — the salon setup hub's «Про салон» task
// (`SalonAboutTaskScreen`): description + Instagram, ONE `PATCH /salons/{id}`.
//
// REAL management-profile notifier over the shared `FakeSalonRepository`, which
// records every `UpdateSalonRequest` — the wire body is what is asserted.
// Finders are Keys / ARB strings, never raw Ukrainian literals.

import 'package:beautica_api/beautica_api.dart' show UpdateSalonRequest;
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_about_task_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/fakes/fake_salon_repository.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/velvet_snack_matchers.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const String _kSalonId = 'salon-1';

const User _owner = User(
  id: 'owner-1',
  email: 'owner@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Оксана',
  lastName: 'Швець',
);

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _owner, accessToken: 'tok');
}

const Salon _bare = Salon(
  id: _kSalonId,
  name: 'Студія Лум’єр',
  cityId: 'city-01',
  city: 'Київ',
  street: 'вул. Велика Васильківська',
  buildingNo: '44',
  phone: '+380501234567',
);

const Key _desc = Key('salon_description');
const Key _insta = Key('salon_instagram');
const Key _save = Key('about-save');

void main() {
  late FakeSalonRepository repo;
  late GoRouter router;
  late bool? popResult;
  late bool popped;

  Future<void> pump(WidgetTester tester, {Salon salon = _bare}) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repo = FakeSalonRepository(salon: salon);
    popResult = null;
    popped = false;
    router = GoRouter(
      initialLocation: '/start',
      routes: <RouteBase>[
        GoRoute(
          path: '/start',
          builder: (_, _) => Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                key: const Key('start'),
                onPressed: () async {
                  popResult = await context.push<bool>(
                    RouteNames.ownerSetupAbout,
                  );
                  popped = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: RouteNames.ownerSetupAbout,
          builder: (_, _) => const SalonAboutTaskScreen(salonId: _kSalonId),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        authProvider.overrideWith(_Auth.new),
        salonRepositoryProvider.overrideWithValue(repo),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start')));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, Key field, String text) async {
    await tester.enterText(find.byKey(field), text);
    await tester.pump();
  }

  /// The CTA is live only while a field differs from what the salon has.
  bool saveEnabled(WidgetTester tester) =>
      tester.widget<NeumorphicButton>(find.byKey(_save)).onPressedAsync != null;

  testWidgets('opens with the intro, an empty description + Instagram, and '
      'Save disabled (nothing changed)', (tester) async {
    await pump(tester);

    expect(find.text(_l10n.salonSetupAboutIntroTitle), findsOneWidget);
    expect(find.text(_l10n.salonSetupAboutIntroLead), findsOneWidget);
    expect(find.text(_l10n.salonSetupAboutDescriptionHint), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(_desc)).controller!.text,
      isEmpty,
    );
    expect(find.byKey(const Key('salon_phone')), findsNothing);
    expect(saveEnabled(tester), isFalse);

    await tester.tap(find.byKey(_save), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repo.updateRequests, isEmpty);
    expect(popped, isFalse);
  });

  testWidgets(
    'a stored «@name» reopens as «name» (the field has its own «@»)',
    (tester) async {
      await pump(tester, salon: _bare.copyWith(instagramUrl: '@velvet_salon'));

      expect(
        tester.widget<TextField>(find.byKey(_insta)).controller!.text,
        'velvet_salon',
      );
      expect(saveEnabled(tester), isFalse);
    },
  );

  testWidgets('description + Instagram → ONE PATCH carrying both; name '
      'omitted; pops true', (tester) async {
    await pump(tester);

    await type(tester, _desc, 'Затишна студія манікюру');
    await type(tester, _insta, '@velvet_salon');
    expect(saveEnabled(tester), isTrue);
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    expect(repo.updateRequests, hasLength(1));
    final UpdateSalonRequest sent = repo.updateRequests.single;
    expect(sent.description, 'Затишна студія манікюру');
    // One leading «@» is stripped, as in the master «Про себе».
    expect(sent.instagramUrl, 'velvet_salon');
    expect(sent.name, isNull);
    expect(sent.phone, isNull);
    // The locality echo every salon PATCH carries, unchanged.
    expect(sent.street, _bare.street);
    expect(sent.buildingNo, _bare.buildingNo);
    expect(popped, isTrue);
    expect(popResult, isTrue);
  });

  testWidgets('Instagram alone is a valid save (description omitted)', (
    tester,
  ) async {
    await pump(tester);

    await type(tester, _insta, 'velvet_salon');
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    final UpdateSalonRequest sent = repo.updateRequests.single;
    expect(sent.instagramUrl, 'velvet_salon');
    expect(sent.description, isNull);
    expect(popResult, isTrue);
  });

  testWidgets('an emptied Instagram sends an empty string = clear', (
    tester,
  ) async {
    await pump(tester, salon: _bare.copyWith(instagramUrl: 'velvet_salon'));

    await type(tester, _insta, '');
    expect(saveEnabled(tester), isTrue);
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    expect(repo.updateRequests.single.instagramUrl, '');
    expect(popResult, isTrue);
  });

  testWidgets('an invalid Instagram shows the https copy and blocks the save', (
    tester,
  ) async {
    await pump(tester);

    await type(tester, _desc, 'Опис');
    await type(tester, _insta, 'not a handle!!');
    expect(find.text(_l10n.salonSetupAboutInstagramError), findsOneWidget);
    // The copy names the scheme the validator requires.
    expect(_l10n.salonSetupAboutInstagramError, contains('https://'));

    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    expect(repo.updateRequests, isEmpty);
    expect(popped, isFalse);
    expect(find.text(_l10n.salonSetupAboutInstagramError), findsOneWidget);

    // Fixing it clears the error and lets the save through.
    await type(tester, _insta, 'velvet_salon');
    expect(find.text(_l10n.salonSetupAboutInstagramError), findsNothing);
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();
    expect(repo.updateRequests, hasLength(1));
  });

  testWidgets('R8: with the keyboard open the Instagram error clears the '
      'pinned «Зберегти»', (tester) async {
    await pump(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    await type(tester, _desc, 'Опис');
    await type(tester, _insta, 'not a handle!!');
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    final Rect error = tester.getRect(
      find.text(_l10n.salonSetupAboutInstagramError),
    );
    expect(
      error.bottom,
      lessThanOrEqualTo(tester.getRect(find.byKey(_save)).top),
    );
  });

  testWidgets('the description is capped at 2000 characters', (tester) async {
    await pump(tester);

    await type(tester, _desc, 'а' * 2100);

    expect(
      tester.widget<TextField>(find.byKey(_desc)).controller!.text.length,
      kSalonAboutDescriptionMax,
    );
  });

  testWidgets('a failed save stays on the page with the error', (tester) async {
    await pump(tester);
    repo.updateError = const NetworkFailure();

    await type(tester, _desc, 'Опис');
    await tester.tap(find.byKey(_save));
    await tester.pump();
    await pumpVelvetSnackIn(tester);

    expect(popped, isFalse);
    expect(find.byKey(_desc), findsOneWidget);
    expect(repo.updateRequests, hasLength(1));
    // The typed text survives for a retry.
    expect(
      tester.widget<TextField>(find.byKey(_desc)).controller!.text,
      'Опис',
    );
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('closing without saving pops with no result', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('btn-back-salon-about-task')));
    await tester.pumpAndSettle();

    expect(popped, isTrue);
    expect(popResult, isNull);
    expect(repo.updateRequests, isEmpty);
  });

  // Security INFO (phase 671): a hostile scheme / host never reaches the wire.
  for (final String hostile in <String>[
    'javascript:alert(1)',
    'http://instagram.com/velvet_salon',
    'https://evil.com@instagram.com/velvet_salon',
    'https://instagram.com.evil.com/velvet_salon',
  ]) {
    testWidgets('hostile Instagram «$hostile» shows the error and sends no '
        'PATCH', (tester) async {
      await pump(tester);

      await type(tester, _desc, 'Опис');
      await type(tester, _insta, hostile);
      expect(find.text(_l10n.salonSetupAboutInstagramError), findsOneWidget);
      await tester.tap(find.byKey(_save));
      await tester.pumpAndSettle();

      expect(repo.updateRequests, isEmpty);
      expect(popped, isFalse);
      expect(find.text(_l10n.salonSetupAboutInstagramError), findsOneWidget);
    });
  }

  testWidgets('the dirty gate: editing then restoring the stored values '
      're-disables Save; whitespace alone is not a change', (tester) async {
    await pump(
      tester,
      salon: _bare.copyWith(
        description: 'Стара',
        instagramUrl: '@velvet_salon',
      ),
    );
    expect(saveEnabled(tester), isFalse);

    await type(tester, _desc, 'Нова');
    expect(saveEnabled(tester), isTrue);
    await type(tester, _desc, 'Стара');
    expect(saveEnabled(tester), isFalse);

    await type(tester, _desc, 'Стара   ');
    expect(saveEnabled(tester), isFalse);

    await type(tester, _insta, 'other');
    expect(saveEnabled(tester), isTrue);
    await type(tester, _insta, '@velvet_salon');
    expect(saveEnabled(tester), isFalse);
  });

  testWidgets('editing only the stored description → PATCH carries the '
      'description alone (Instagram omitted)', (tester) async {
    await pump(
      tester,
      salon: _bare.copyWith(description: 'Стара', instagramUrl: 'velvet_salon'),
    );

    await type(tester, _desc, 'Нова');
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    final UpdateSalonRequest sent = repo.updateRequests.single;
    expect(sent.description, 'Нова');
    expect(sent.instagramUrl, isNull);
    expect(sent.name, isNull);
    expect(popResult, isTrue);
  });

  testWidgets('a stored «@handle» with only the description changed is NOT '
      'resent (diffed against the NORMALISED stored value)', (tester) async {
    await pump(
      tester,
      salon: _bare.copyWith(
        description: 'Стара',
        instagramUrl: '@velvet_salon',
      ),
    );

    await type(tester, _desc, 'Нова');
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    final UpdateSalonRequest sent = repo.updateRequests.single;
    expect(sent.description, 'Нова');
    expect(sent.instagramUrl, isNull);
    expect(popResult, isTrue);
  });
}
