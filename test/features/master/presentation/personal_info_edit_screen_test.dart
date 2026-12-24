// Widget tests for PersonalInfoEditScreen (firstName + lastName + bio).
//
// HIGHEST-VALUE TEST (cached-master-merge): editing ONLY the name must NOT wipe
// the cached contact siblings. updateMyProfile sends firstName/lastName/bio/
// instagram/contactPhone together and an empty string CLEARS the field
// server-side, so the split page MUST overlay name+bio onto the CACHED phone +
// instagram. This file captures the MasterUpdate passed to the repository and
// asserts the cached Instagram / phone survive.
//
// Also covers: pristine→dirty Save enable, required-field validation, the
// save-success path (updateMyProfile called → masterProfileProvider invalidated
// → saved VelvetSnack → navigate to profile when canPop is false), and the
// network-failure VelvetSnack.
//
// Finders use widget Keys (M2). Layer: Widget.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/master/data/master_repository.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/domain/master_update.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/master/presentation/personal_info_edit_screen.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_task_intro.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/section_scaffold.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/pump_app.dart';
import '../../../helpers/velvet_snack_matchers.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'dart:async';
import '../../../helpers/stale_form.dart';

class _MockMasterRepository extends Mock implements MasterRepository {}

const _stubUser = User(
  id: 'user-1',
  email: 'test@beautica.ua',
  role: UserRole.independentMaster,
  firstName: 'Олена',
  lastName: 'Ковальчук',
);

// Cached master with BOTH siblings (phone + instagram) populated — the personal
// page must preserve these even when it does not render them (M679: Instagram
// is OMITTED from the PATCH — a `null` key — unless that field changed).
const _cachedMaster = Master(
  id: 'user-1',
  firstName: 'Олена',
  lastName: 'Ковальчук',
  bio: 'Майстер манікюру.',
  phoneNumber: '+380 50 123 45 67',
  instagram: '@olena_nails',
  avgRating: 4.8,
  reviewCount: 10,
  type: MasterType.independentMaster,
);

class _StubMasterProfileNotifier extends MasterProfile {
  _StubMasterProfileNotifier(this._master);
  final Master _master;

  @override
  Future<Master> build() => Future<Master>.value(_master);
}

class _StubAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: _stubUser,
    accessToken: 'test-token',
  );
}

class _SwitchableAuth extends _StubAuthNotifier {
  void switchTo(User user) => state = AsyncData<AuthSession>(
    AuthSession.authenticated(user: user, accessToken: 'token-2'),
  );
}

GoRouter _buildRouter() => GoRouter(
  initialLocation: RouteNames.masterEditPersonal,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.masterEditPersonal,
      pageBuilder: (_, _) =>
          const NoTransitionPage<void>(child: PersonalInfoEditScreen()),
    ),
    GoRoute(
      path: RouteNames.masterProfile,
      pageBuilder: (_, _) => const NoTransitionPage<void>(
        child: Scaffold(body: SizedBox(key: Key('stub-profile'))),
      ),
    ),
  ],
);

List<Object> _overrides(_MockMasterRepository repo, {Master? master}) =>
    <Object>[
      authProvider.overrideWith(_StubAuthNotifier.new),
      masterProfileProvider.overrideWith(
        () => _StubMasterProfileNotifier(master ?? _cachedMaster),
      ),
      masterRepositoryProvider.overrideWithValue(repo),
    ];

Finder _field(String key) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField));

void main() {
  late _MockMasterRepository repo;

  setUpAll(() {
    registerFallbackValue(
      const MasterUpdate(
        firstName: '',
        lastName: '',
        bio: '',
        contactPhone: '',
        instagram: '',
        professionalTitle: '',
      ),
    );
  });

  setUp(() {
    repo = _MockMasterRepository();
  });

  testWidgets('pre-populates firstName, lastName, bio from the cached master', (
    tester,
  ) async {
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    expect(
      tester.widget<TextField>(_field('field-firstName')).controller?.text,
      'Олена',
    );
    expect(
      tester.widget<TextField>(_field('field-lastName')).controller?.text,
      'Ковальчук',
    );
    expect(
      tester.widget<TextField>(_field('field-bio')).controller?.text,
      'Майстер манікюру.',
    );
  });

  testWidgets('Save is disabled when pristine and enables when dirty', (
    tester,
  ) async {
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    expect(
      tester
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-personal')))
          .onPressedAsync,
      isNull,
      reason: 'pristine form must leave Save disabled',
    );

    await tester.enterText(_field('field-firstName'), 'Оксана');
    await tester.pump();

    expect(
      tester
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-personal')))
          .onPressedAsync,
      isNotNull,
      reason: 'editing firstName must enable Save',
    );
  });

  // ── PERF (P2): typing must NOT re-run the screen-level build ───────────────
  //
  // The dirty-state that gates the Save button is now driven by a
  // ValueNotifier<bool> + ValueListenableBuilder around the footer, NOT a
  // setState(() {}) on the whole screen State. So a keystroke must leave the
  // screen-level widget tree (the SectionScaffold chrome + its reveal animation
  // wrappers) untouched — same widget object identity before and after.
  //
  // Under the OLD setState-per-keystroke code, the screen's build() re-ran on
  // every character and produced a brand-new SectionScaffold (rebuilding the
  // app-bar / back-button / footer chrome each keystroke). The identity check
  // below fails on that old behaviour and passes on the ValueNotifier fix.
  //
  // (The typed field itself still rebuilds via FormState — that is inherent to
  // FormField and is NOT the jank this fix targets.)
  testWidgets('typing a valid name does NOT re-run the screen build '
      '(SectionScaffold chrome preserved) yet still enables Save', (
    tester,
  ) async {
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pumpAndSettle();

    SectionScaffold scaffold() =>
        tester.widget<SectionScaffold>(find.byType(SectionScaffold));

    final before = scaffold();

    // A valid name (no digit) → no per-field error change; the only screen
    // listener that fires is the dirty-notifier, which must NOT setState the
    // screen.
    await tester.enterText(_field('field-firstName'), 'Оксана');
    await tester.pump();

    expect(
      identical(before, scaffold()),
      isTrue,
      reason:
          'a keystroke must not re-run the screen build — the old '
          'setState(() {}) recreated the whole SectionScaffold (P2 jank).',
    );

    // Behaviour preserved: the dirty flip still enables Save.
    expect(
      tester
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-personal')))
          .onPressedAsync,
      isNotNull,
      reason: 'the ValueListenableBuilder footer must still enable Save',
    );
  });

  // ── Save re-disables when the form is reverted back to pristine ────────────
  //
  // Guards that the ValueNotifier-driven dirty path tracks BOTH directions:
  // dirty on edit, clean again on revert — preserving the old getter behaviour.
  testWidgets('reverting an edit back to the original value re-disables Save', (
    tester,
  ) async {
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    await tester.enterText(_field('field-firstName'), 'Оксана');
    await tester.pump();
    expect(
      tester
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-personal')))
          .onPressedAsync,
      isNotNull,
      reason: 'editing enables Save',
    );

    // Revert to the cached original — the form is pristine again.
    await tester.enterText(_field('field-firstName'), 'Олена');
    await tester.pump();
    expect(
      tester
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-personal')))
          .onPressedAsync,
      isNull,
      reason: 'reverting to the original value must disable Save again',
    );
  });

  // ── CRITICAL: cached-master-merge — Instagram + phone NOT wiped ────────────
  testWidgets(
    'editing only the name sends only the name: no untouched field, no phone '
    '(694 D4/D7)',
    (tester) async {
      MasterUpdate? captured;
      when(() => repo.updateMyProfile(any())).thenAnswer((invocation) async {
        captured = invocation.positionalArguments.first as MasterUpdate;
      });

      await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
      await tester.pump();
      await tester.pump();

      // Edit ONLY the firstName — never touch phone/instagram (the page does
      // not even render them).
      await tester.enterText(_field('field-firstName'), 'Оксана');
      await tester.pump();

      await tester.tap(find.byKey(const Key('btn-save-personal')));
      await tester.pumpAndSettle();

      expect(captured, isNotNull, reason: 'updateMyProfile must be called');
      expect(captured!.firstName, 'Оксана');
      expect(captured!.lastName, isNull);
      expect(captured!.bio, isNull);
      expect(captured!.professionalTitle, isNull);
      // THE REGRESSION GUARD: siblings never blanked. M679 (R-b): an
      // untouched Instagram is not sent at all (null = key omitted, the
      // backend leaves an absent key alone), so it can never be cleared.
      expect(
        captured!.instagram,
        isNull,
        reason:
            'Instagram is sent only when that field changed — an empty '
            'string here would CLEAR the user\'s Instagram server-side.',
      );
      expect(
        captured!.contactPhone,
        isNull,
        reason: 'the page does not edit the phone, so it never sends it.',
      );
    },
  );

  testWidgets(
    'save success invalidates the profile, shows the saved VelvetSnack '
    'and navigates to the profile when canPop is false',
    (tester) async {
      when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});

      final states = <AsyncValue<Object?>>[];

      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          overrides: _overrides(repo).cast(),
          child: _InvalidationWatcher(
            states: states,
            child: MaterialApp.router(
              routerConfig: _buildRouter(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('uk'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final before = states.length;

      await tester.enterText(_field('field-firstName'), 'Оксана');
      await tester.pump();
      await tester.tap(find.byKey(const Key('btn-save-personal')));
      await tester.pumpAndSettle();

      verify(() => repo.updateMyProfile(any())).called(1);
      // Navigated to the profile sentinel (canPop was false at the root).
      expect(find.byKey(const Key('stub-profile')), findsOneWidget);
      // Provider invalidation produced at least one extra emission.
      expect(
        states.length,
        greaterThan(before),
        reason: 'masterProfileProvider must be invalidated after a save',
      );
    },
  );

  testWidgets('empty firstName blocks save and shows the validation summary', (
    tester,
  ) async {
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    await tester.enterText(_field('field-firstName'), '');
    await tester.pump();

    await tester.tap(find.byKey(const Key('btn-save-personal')));
    await pumpVelvetSnackIn(tester);

    final l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('field-firstName'))),
    );
    expectVelvetSnack(
      l10n.editValidationSummary,
      variant: VelvetSnackVariant.error,
    );
    verifyNever(() => repo.updateMyProfile(any()));

    await pumpPastVelvetSnack(tester); // drain the dwell Timer
  });

  // ── Name no-digit validation (Step 2.7 Rule 3 regression) ────────────────
  //
  // _validateFirstName / _validateLastName reject any Unicode decimal digit
  // (nameContainsDigit) and return FIELD-SPECIFIC messages: errFirstNameHasDigit
  // for the first-name field, errLastNameHasDigit for the last-name field. On
  // save the Form validator renders the message inline and the save is blocked
  // (updateMyProfile never called). The default test locale is 'uk', where the
  // two messages differ, so the field-specific assertion is meaningful.
  testWidgets(
    'digit in firstName blocks save and renders the FIRST-name-specific '
    'digit error inline',
    (tester) async {
      await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
      await tester.pump();
      await tester.pump();

      final l10n = AppLocalizations.of(
        tester.element(find.byKey(const Key('field-firstName'))),
      );

      await tester.enterText(_field('field-firstName'), 'John2');
      await tester.pump();

      await tester.tap(find.byKey(const Key('btn-save-personal')));
      await tester.pump();

      // Field-specific message under the first-name field.
      expect(
        find.descendant(
          of: find.byKey(const Key('field-firstName')),
          matching: find.text(l10n.errFirstNameHasDigit),
        ),
        findsOneWidget,
      );
      // The last-name-specific message must NOT be the one shown here.
      expect(find.text(l10n.errLastNameHasDigit), findsNothing);
      verifyNever(() => repo.updateMyProfile(any()));
    },
  );

  testWidgets(
    'digit in lastName blocks save and renders the LAST-name-specific '
    'digit error inline',
    (tester) async {
      await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
      await tester.pump();
      await tester.pump();

      final l10n = AppLocalizations.of(
        tester.element(find.byKey(const Key('field-lastName'))),
      );

      await tester.enterText(_field('field-lastName'), 'Kov4l');
      await tester.pump();

      await tester.tap(find.byKey(const Key('btn-save-personal')));
      await tester.pump();

      expect(
        find.descendant(
          of: find.byKey(const Key('field-lastName')),
          matching: find.text(l10n.errLastNameHasDigit),
        ),
        findsOneWidget,
      );
      verifyNever(() => repo.updateMyProfile(any()));
    },
  );

  testWidgets('hyphen / apostrophe names save successfully (no digit error)', (
    tester,
  ) async {
    when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});

    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    final l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('field-firstName'))),
    );

    await tester.enterText(_field('field-firstName'), 'Anne-Marie');
    await tester.enterText(_field('field-lastName'), "O'Brien");
    await tester.pump();

    await tester.tap(find.byKey(const Key('btn-save-personal')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.errFirstNameHasDigit), findsNothing);
    expect(find.text(l10n.errLastNameHasDigit), findsNothing);
    final captured =
        verify(() => repo.updateMyProfile(captureAny())).captured.single
            as MasterUpdate;
    expect(captured.firstName, 'Anne-Marie');
    expect(captured.lastName, "O'Brien");
  });

  // ── professionalTitle field (feat/provider-professional-title) ─────────────

  testWidgets(
    'pre-populates the professionalTitle field from the cached master',
    (tester) async {
      const masterWithTitle = Master(
        id: 'user-1',
        firstName: 'Олена',
        lastName: 'Ковальчук',
        bio: 'Майстер манікюру.',
        phoneNumber: '+380 50 123 45 67',
        instagram: '@olena_nails',
        professionalTitle: 'Майстер манікюру',
        avgRating: 4.8,
        reviewCount: 10,
        type: MasterType.independentMaster,
      );

      await tester.pumpRoutedApp(
        _buildRouter(),
        overrides: _overrides(repo, master: masterWithTitle),
      );
      await tester.pump();
      await tester.pump();

      expect(
        tester
            .widget<TextField>(_field('field-professionalTitle'))
            .controller
            ?.text,
        'Майстер манікюру',
        reason:
            'the professionalTitle field must be pre-populated from the cached '
            'master, mirroring the firstName/lastName/bio pre-population',
      );
    },
  );

  testWidgets('typing in professionalTitle enables Save (dirty tracking)', (
    tester,
  ) async {
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    // Pristine — Save disabled.
    expect(
      tester
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-personal')))
          .onPressedAsync,
      isNull,
      reason: 'Save must be disabled on a pristine form',
    );

    await tester.enterText(_field('field-professionalTitle'), 'Стиліст');
    await tester.pump();

    expect(
      tester
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-personal')))
          .onPressedAsync,
      isNotNull,
      reason: 'entering text in professionalTitle must enable Save',
    );
  });

  testWidgets('professionalTitle field enforces 100-char limit via formatter — '
      'entering 101 chars results in exactly 100 chars in the controller', (
    tester,
  ) async {
    // WHY THIS TEST FORM
    // ------------------
    // VelvetField applies LengthLimitingTextInputFormatter(100) which clips
    // input BEFORE the FormField validator sees it. The validator guard
    // (v.trim().length > 100 → professionalTitleMaxLength) is a
    // belt-and-suspenders backstop that is unreachable through normal widget
    // interaction. The reachable UX contract is that the formatter caps the
    // text at 100 chars; this test pins that contract.
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    // 101-character input — one over the 100-char cap.
    final longTitle = 'А' * 101;
    await tester.enterText(_field('field-professionalTitle'), longTitle);
    await tester.pump();

    final controller = tester
        .widget<TextField>(_field('field-professionalTitle'))
        .controller;
    expect(
      controller?.text.characters.length,
      100,
      reason:
          'LengthLimitingTextInputFormatter must cap professionalTitle at '
          'exactly 100 characters — the 101st character must be dropped',
    );
  });

  testWidgets('a 100-character professionalTitle is accepted and forwarded in '
      'the MasterUpdate (boundary value)', (tester) async {
    when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});

    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    // Exactly 100 characters — must pass validation.
    final maxTitle = 'Б' * 100;
    await tester.enterText(_field('field-professionalTitle'), maxTitle);
    await tester.pump();

    await tester.tap(find.byKey(const Key('btn-save-personal')));
    await tester.pumpAndSettle();

    final captured =
        verify(() => repo.updateMyProfile(captureAny())).captured.single
            as MasterUpdate;
    expect(
      captured.professionalTitle,
      maxTitle,
      reason:
          'a 100-char professionalTitle is at the limit and must be forwarded '
          'to the repository without rejection',
    );
  });

  testWidgets(
    'professionalTitle is forwarded in the MasterUpdate on save (non-empty case)',
    (tester) async {
      MasterUpdate? captured;
      when(() => repo.updateMyProfile(any())).thenAnswer((invocation) async {
        captured = invocation.positionalArguments.first as MasterUpdate;
      });

      await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
      await tester.pump();
      await tester.pump();

      await tester.enterText(
        _field('field-professionalTitle'),
        'Стиліст-колорист',
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('btn-save-personal')));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(
        captured!.professionalTitle,
        'Стиліст-колорист',
        reason:
            'the entered professionalTitle must be forwarded in the MasterUpdate',
      );
      // Regression guard: the sibling fields must NOT be wiped.
      expect(captured!.instagram, isNull);
      expect(captured!.contactPhone, isNull);
    },
  );

  testWidgets('network failure shows an error VelvetSnack and re-enables Save', (
    tester,
  ) async {
    // ASYNCHRONOUS throw — how a Dio-backed repository actually fails. No retry
    // curve is reachable here (this is an imperative save handler, and
    // Riverpod's retry predicate governs failed provider *builds* only), so the
    // conversion costs nothing in run time. It buys fidelity: a synchronous
    // throw would still be caught by the handler's `try`/`await`, so the old
    // stub would have kept passing if the save were ever refactored onto a
    // non-awaited future chain — the exact shape that drops the error on the
    // floor and leaves Save stuck disabled.
    when(
      () => repo.updateMyProfile(any()),
    ).thenAnswer((_) async => throw const NetworkFailure());

    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    await tester.enterText(_field('field-firstName'), 'Оксана');
    await tester.pump();
    await tester.tap(find.byKey(const Key('btn-save-personal')));
    await tester.pumpAndSettle();

    // The localized NetworkFailure message (errNetwork) renders in a
    // root-overlay VelvetSnack — NOT a SnackBar/ScaffoldMessenger
    // descendant (see test/helpers/velvet_snack_matchers.dart header).
    final l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('field-firstName'))),
    );
    expectVelvetSnack(l10n.errNetwork, variant: VelvetSnackVariant.error);
    // Still on the edit screen (no navigation on failure).
    expect(find.byKey(const Key('field-firstName')), findsOneWidget);
    expect(
      tester
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-personal')))
          .onPressedAsync,
      isNotNull,
      reason: '_saving must clear after a failure so Save is interactive again',
    );
    // pumpAndSettle above already drained the dwell Timer.
  });

  // ===========================================================================
  // mobile-qa (2026-09-01) — role-aware routing (`_homeRouteFor`/
  // `_menuRouteFor`, `personal_info_edit_screen.dart:77-89`). This screen is
  // pushed by BOTH the INDEPENDENT_MASTER hub (`/master/edit/personal`) and
  // the SALON_MASTER one (`/staff/edit/personal`) — same widget. Only the
  // INDEPENDENT_MASTER arm of `_homeRouteFor` was covered before this file
  // (the save-success test above, which caches `MasterType.independentMaster`
  // and asserts `stub-profile`); the SALON_MASTER arm of `_homeRouteFor` and
  // BOTH arms of `_menuRouteFor` (the onBack no-pop fallback) had no test at
  // all.
  // ===========================================================================
  group('role-aware routing (_homeRouteFor / _menuRouteFor)', () {
    const salonMasterCached = Master(
      id: 'user-2',
      firstName: 'Ірина',
      lastName: 'Бондар',
      reviewCount: 0,
      type: MasterType.salonMaster,
    );

    GoRouter buildStaffRouter() => GoRouter(
      initialLocation: RouteNames.salonMasterEditPersonal,
      routes: <RouteBase>[
        GoRoute(
          path: RouteNames.salonMasterEditPersonal,
          pageBuilder: (_, _) =>
              const NoTransitionPage<void>(child: PersonalInfoEditScreen()),
        ),
        GoRoute(
          path: RouteNames.salonMasterProfile,
          pageBuilder: (_, _) => const NoTransitionPage<void>(
            child: Scaffold(body: SizedBox(key: Key('stub-staff-profile'))),
          ),
        ),
        GoRoute(
          path: RouteNames.salonMasterSettings,
          pageBuilder: (_, _) => const NoTransitionPage<void>(
            child: Scaffold(body: SizedBox(key: Key('stub-staff-settings'))),
          ),
        ),
      ],
    );

    testWidgets('_homeRouteFor(salonMaster): save success navigates to '
        'salonMasterProfile, NOT masterProfile', (tester) async {
      when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});

      await tester.pumpRoutedApp(
        buildStaffRouter(),
        overrides: _overrides(repo, master: salonMasterCached),
      );
      await tester.pump();
      await tester.pump();

      await tester.enterText(_field('field-firstName'), 'Марія');
      await tester.pump();
      await tester.tap(find.byKey(const Key('btn-save-personal')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('stub-staff-profile')),
        findsOneWidget,
        reason:
            'MasterType.salonMaster must resolve _homeRouteFor to '
            'RouteNames.salonMasterProfile (/staff/profile)',
      );
    });

    testWidgets(
      '_menuRouteFor(salonMaster): onBack with no prior history goes to '
      'salonMasterSettings, NOT masterMenu',
      (tester) async {
        await tester.pumpRoutedApp(
          buildStaffRouter(),
          overrides: _overrides(repo, master: salonMasterCached),
        );
        await tester.pump();
        await tester.pump();

        await tester.tap(find.byKey(const Key('btn-back-personal')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('stub-staff-settings')),
          findsOneWidget,
          reason:
              'canPop is false at the root of this router — onBack must '
              'context.go(_menuRouteFor(cached.type)), which for '
              'MasterType.salonMaster is RouteNames.salonMasterSettings '
              '(/staff/settings), not the INDEPENDENT_MASTER default '
              'masterMenu',
        );
      },
    );

    testWidgets(
      '_menuRouteFor(independentMaster): onBack with no prior history goes '
      'to masterMenu — the default arm is unchanged',
      (tester) async {
        final GoRouter router = GoRouter(
          initialLocation: RouteNames.masterEditPersonal,
          routes: <RouteBase>[
            GoRoute(
              path: RouteNames.masterEditPersonal,
              pageBuilder: (_, _) =>
                  const NoTransitionPage<void>(child: PersonalInfoEditScreen()),
            ),
            GoRoute(
              path: RouteNames.masterMenu,
              pageBuilder: (_, _) => const NoTransitionPage<void>(
                child: Scaffold(body: SizedBox(key: Key('stub-menu'))),
              ),
            ),
          ],
        );

        await tester.pumpRoutedApp(router, overrides: _overrides(repo));
        await tester.pump();
        await tester.pump();

        await tester.tap(find.byKey(const Key('btn-back-personal')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('stub-menu')), findsOneWidget);
      },
    );
  });

  // Phase 399 — the owner settings hub reuses this screen via the additive
  // doneRoute / backFallbackRoute params.
  group('owner reuse (phase 399)', () {
    const ownerCached = Master(
      id: 'owner-1',
      firstName: 'Оксана',
      lastName: 'Власник',
      bio: 'Стара біографія.',
      professionalTitle: 'Стара посада',
      phoneNumber: '+380 50 222 22 22',
      instagram: '@oksana_salon',
      reviewCount: 0,
      type: MasterType.salonOwner,
    );

    GoRouter ownerRouter({
      String? doneRoute,
      String? backFallbackRoute,
      List<AsyncValue<Object?>>? identityStates,
    }) => GoRouter(
      initialLocation: RouteNames.ownerEditPersonal,
      routes: <RouteBase>[
        GoRoute(
          path: RouteNames.ownerEditPersonal,
          pageBuilder: (_, _) => NoTransitionPage<void>(
            child: Stack(
              children: <Widget>[
                PersonalInfoEditScreen(
                  doneRoute: doneRoute,
                  backFallbackRoute: backFallbackRoute,
                ),
                if (identityStates != null)
                  _IdentityWatcher(states: identityStates),
              ],
            ),
          ),
        ),
        GoRoute(
          path: RouteNames.ownerMasterProfile,
          pageBuilder: (_, _) => const NoTransitionPage<void>(
            child: Scaffold(body: SizedBox(key: Key('stub-owner-profile'))),
          ),
        ),
        GoRoute(
          path: RouteNames.ownerSettings,
          pageBuilder: (_, _) => const NoTransitionPage<void>(
            child: Scaffold(body: SizedBox(key: Key('stub-owner-settings'))),
          ),
        ),
        GoRoute(
          path: RouteNames.masterProfile,
          pageBuilder: (_, _) => const NoTransitionPage<void>(
            child: Scaffold(body: SizedBox(key: Key('stub-master-profile'))),
          ),
        ),
        GoRoute(
          path: RouteNames.masterMenu,
          pageBuilder: (_, _) => const NoTransitionPage<void>(
            child: Scaffold(body: SizedBox(key: Key('stub-master-menu'))),
          ),
        ),
      ],
    );

    Future<void> editTitleAndSave(WidgetTester tester) async {
      await tester.enterText(
        _field('field-professionalTitle'),
        'Майстер манікюру',
      );
      await tester.enterText(_field('field-bio'), 'Нова біографія.');
      await tester.pump();
      await tester.tap(find.byKey(const Key('btn-save-personal')));
      await tester.pumpAndSettle();
    }

    testWidgets('owner save: sends title + bio with masterType salonOwner, '
        'sends no phone and no instagram, lands on doneRoute', (tester) async {
      MasterUpdate? captured;
      when(() => repo.updateMyProfile(any())).thenAnswer((i) async {
        captured = i.positionalArguments.first as MasterUpdate;
      });
      await tester.pumpRoutedApp(
        ownerRouter(doneRoute: RouteNames.ownerMasterProfile),
        overrides: _overrides(repo, master: ownerCached),
      );
      await tester.pump();
      await tester.pump();

      await editTitleAndSave(tester);

      expect(captured, isNotNull);
      expect(captured!.masterType, MasterType.salonOwner);
      expect(captured!.professionalTitle, 'Майстер манікюру');
      expect(captured!.bio, 'Нова біографія.');
      expect(captured!.instagram, isNull);
      expect(captured!.contactPhone, isNull);
      expect(find.byKey(const Key('stub-owner-profile')), findsOneWidget);
      expect(find.byKey(const Key('stub-master-profile')), findsNothing);
    });

    testWidgets('owner clears label + bio: sends empty strings (acceptance: '
        '"clears")', (tester) async {
      MasterUpdate? captured;
      when(() => repo.updateMyProfile(any())).thenAnswer((i) async {
        captured = i.positionalArguments.first as MasterUpdate;
      });
      await tester.pumpRoutedApp(
        ownerRouter(doneRoute: RouteNames.ownerMasterProfile),
        overrides: _overrides(repo, master: ownerCached),
      );
      await tester.pump();
      await tester.pump();

      await tester.enterText(_field('field-professionalTitle'), '');
      await tester.enterText(_field('field-bio'), '');
      await tester.pump();
      await tester.tap(find.byKey(const Key('btn-save-personal')));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(captured!.professionalTitle, isEmpty);
      expect(captured!.bio, isEmpty);
      expect(captured!.masterType, MasterType.salonOwner);
      expect(find.byKey(const Key('stub-owner-profile')), findsOneWidget);
    });

    testWidgets('doneRoute null keeps masterHomeRouteFor (default unchanged)', (
      tester,
    ) async {
      when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});
      await tester.pumpRoutedApp(
        ownerRouter(),
        overrides: _overrides(repo, master: ownerCached),
      );
      await tester.pump();
      await tester.pump();

      await editTitleAndSave(tester);

      expect(find.byKey(const Key('stub-master-profile')), findsOneWidget);
      expect(find.byKey(const Key('stub-owner-profile')), findsNothing);
    });

    testWidgets('backFallbackRoute is honoured on back with no history', (
      tester,
    ) async {
      await tester.pumpRoutedApp(
        ownerRouter(backFallbackRoute: RouteNames.ownerSettings),
        overrides: _overrides(repo, master: ownerCached),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('btn-back-personal')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('stub-owner-settings')), findsOneWidget);
      expect(find.byKey(const Key('stub-master-menu')), findsNothing);
    });

    testWidgets('backFallbackRoute null keeps masterMenuRouteFor', (
      tester,
    ) async {
      await tester.pumpRoutedApp(
        ownerRouter(),
        overrides: _overrides(repo, master: ownerCached),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('btn-back-personal')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('stub-master-menu')), findsOneWidget);
    });

    testWidgets('save invalidates the /users/me identity provider too', (
      tester,
    ) async {
      when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});
      _CountingIdentity.builds = 0;
      final List<AsyncValue<Object?>> states = <AsyncValue<Object?>>[];
      await tester.pumpRoutedApp(
        ownerRouter(
          doneRoute: RouteNames.ownerMasterProfile,
          identityStates: states,
        ),
        overrides: <Object>[
          ..._overrides(repo, master: ownerCached),
          clientEditProfileProvider.overrideWith(_CountingIdentity.new),
        ],
      );
      await tester.pump();
      await tester.pump();
      final int before = _CountingIdentity.builds;
      expect(before, greaterThan(0), reason: 'the watcher built it once');

      await editTitleAndSave(tester);

      expect(
        _CountingIdentity.builds,
        greaterThan(before),
        reason: 'invalidateOwnIdentity must rebuild clientEditProfileProvider',
      );
    });

    testWidgets('save button is inert with nothing changed (no PATCH, so no '
        'identity refetch)', (tester) async {
      when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});
      _CountingIdentity.builds = 0;
      await tester.pumpRoutedApp(
        ownerRouter(
          doneRoute: RouteNames.ownerMasterProfile,
          identityStates: <AsyncValue<Object?>>[],
        ),
        overrides: <Object>[
          ..._overrides(repo, master: ownerCached),
          clientEditProfileProvider.overrideWith(_CountingIdentity.new),
        ],
      );
      await tester.pump();
      await tester.pump();
      final int before = _CountingIdentity.builds;
      expect(before, greaterThan(0), reason: 'the watcher built it once');

      await tester.tap(find.byKey(const Key('btn-save-personal')));
      await tester.pumpAndSettle();

      verifyNever(() => repo.updateMyProfile(any()));
      expect(_CountingIdentity.builds, before);
    });

    testWidgets('name change invalidates /users/me identity', (tester) async {
      when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});
      _CountingIdentity.builds = 0;
      await tester.pumpRoutedApp(
        ownerRouter(
          doneRoute: RouteNames.ownerMasterProfile,
          identityStates: <AsyncValue<Object?>>[],
        ),
        overrides: <Object>[
          ..._overrides(repo, master: ownerCached),
          clientEditProfileProvider.overrideWith(_CountingIdentity.new),
        ],
      );
      await tester.pump();
      await tester.pump();
      final int before = _CountingIdentity.builds;

      await tester.enterText(_field('field-firstName'), 'Олена');
      await tester.pump();
      await tester.tap(find.byKey(const Key('btn-save-personal')));
      await tester.pumpAndSettle();

      expect(_CountingIdentity.builds, greaterThan(before));
    });
  });

  // ── Phase 489 fix (b) — /masters/me 404 renders an error state ───────────
  //
  // An owner with no salons opens «Особисті дані» from the owner settings hub
  // (`RouteNames.ownerEditPersonal` → this screen). `GET /masters/me` answers
  // 404 (no active SALON_OWNER master row), so [masterProfileProvider] settles
  // to AsyncError — and the screen's `!_initialized || cached == null` branch
  // used to render a bare spinner FOREVER, with no back button.
  //
  // Assertion chosen: ERROR STATE with back + retry (not "row hidden"). Neither
  // phase-489 doc nor docs/specs says to hide the row; M3 requires every
  // screen to render an error state with retry; and hiding the row would also
  // hide it for a transient failure. Uses the shared [ErrorState]
  // (`error_state_retry_button`) and the screen's existing `btn-back-personal`.
  // ── Phase 664 — setup-hub tasks «Фото профілю» / «Про себе» ───────────────
  group('setup tasks (phase 664)', () {
    bool? popped;

    // The hub stand-in pushes the task route so `pop(true)` is observable.
    Future<void> pumpTask(
      WidgetTester tester,
      PersonalInfoSection section, {
      Master? master,
      bool fromSetup = true,
      bool showInstagram = false,
    }) async {
      popped = null;
      final GoRouter router = GoRouter(
        initialLocation: '/hub',
        routes: <RouteBase>[
          GoRoute(
            path: '/hub',
            builder: (_, _) => Scaffold(
              body: Builder(
                builder: (BuildContext context) => TextButton(
                  key: const Key('open-task'),
                  onPressed: () async {
                    popped = await context.push<bool>('/task');
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/task',
            builder: (_, _) => PersonalInfoEditScreen(
              section: section,
              fromSetup: fromSetup,
              showInstagram: showInstagram,
              intro: section == PersonalInfoSection.all
                  ? null
                  : const SetupTaskIntro(title: 'intro-title', lead: 'lead'),
            ),
          ),
          GoRoute(
            path: RouteNames.masterProfile,
            builder: (_, _) => const Scaffold(body: SizedBox()),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: _overrides(repo, master: master),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-task')));
      await tester.pumpAndSettle();
    }

    Finder saveButton() => find.byKey(const Key('btn-save-personal'));

    testWidgets('section all, no intro: today\'s full form (no intro, all '
        'four fields, no «Змінити ім\'я»)', (tester) async {
      await pumpTask(tester, PersonalInfoSection.all, fromSetup: false);

      expect(find.byKey(const Key('field-firstName')), findsOneWidget);
      expect(find.byKey(const Key('field-lastName')), findsOneWidget);
      expect(find.byKey(const Key('field-professionalTitle')), findsOneWidget);
      expect(find.byKey(const Key('field-bio')), findsOneWidget);
      expect(find.byKey(const Key('avatar-editor')), findsOneWidget);
      expect(find.byKey(const Key('btn-change-name')), findsNothing);
      expect(find.byKey(const Key('setup-task-intro')), findsNothing);
      expect(
        tester.widget<NeumorphicButton>(saveButton()).onPressedAsync,
        isNull,
        reason: 'pristine `all` keeps Save disabled',
      );
    });

    testWidgets('there is no `photo` section: «Фото» is its own page (666)', (
      tester,
    ) async {
      expect(PersonalInfoSection.values, <PersonalInfoSection>[
        PersonalInfoSection.all,
        PersonalInfoSection.about,
      ]);
    });

    testWidgets('about: only title + bio (optional tags, 2000 counter); no '
        'avatar, no name fields', (tester) async {
      await pumpTask(tester, PersonalInfoSection.about);

      expect(find.byKey(const Key('field-professionalTitle')), findsOneWidget);
      expect(find.byKey(const Key('field-bio')), findsOneWidget);
      expect(find.byKey(const Key('field-firstName')), findsNothing);
      expect(find.byKey(const Key('field-lastName')), findsNothing);
      expect(find.byKey(const Key('avatar-editor')), findsNothing);
      expect(find.byKey(const Key('btn-change-name')), findsNothing);
      expect(find.textContaining('/ 2000'), findsOneWidget);
      // i18n-finder-ok: VelvetField's own hard-coded optional tag (not an ARB string)
      expect(find.text('необов’язково'), findsNWidgets(3));
    });

    testWidgets('about: the bio is saved in the PATCH and pops true; EMPTY '
        'names never block it', (tester) async {
      MasterUpdate? captured;
      when(() => repo.updateMyProfile(any())).thenAnswer((inv) async {
        captured = inv.positionalArguments.first as MasterUpdate;
      });
      await pumpTask(
        tester,
        PersonalInfoSection.about,
        master: _cachedMaster.copyWith(firstName: '', lastName: ''),
      );

      await tester.enterText(_field('field-bio'), 'Десять років досвіду');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(captured?.bio, 'Десять років досвіду');
      expect(find.byType(VelvetSnack), findsOneWidget);
      expect(popped, isTrue);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('about: Save with nothing typed sends NO PATCH and pops true', (
      tester,
    ) async {
      await pumpTask(tester, PersonalInfoSection.about);

      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      verifyNever(() => repo.updateMyProfile(any()));
      expect(popped, isTrue);
    });

    // ── Phase 667 / M679 — Instagram under the title, above the bio (MAS-51) ─
    testWidgets('about: order is title, field-instagram, bio; prefilled from '
        'the cache', (tester) async {
      await pumpTask(tester, PersonalInfoSection.about);

      final Finder ig = find.byKey(const Key('field-instagram'));
      expect(ig, findsOneWidget);
      expect(
        tester.getTopLeft(ig).dy,
        greaterThan(
          tester
              .getBottomLeft(find.byKey(const Key('field-professionalTitle')))
              .dy,
        ),
      );
      expect(
        tester.getTopLeft(find.byKey(const Key('field-bio'))).dy,
        greaterThan(tester.getBottomLeft(ig).dy),
      );
      expect(
        tester.widget<TextField>(_field('field-instagram')).controller?.text,
        // Stored «@olena_nails»: prefill strips the leading «@» (the field
        // renders its own prefix) — no «@ @olena_nails».
        'olena_nails',
      );
    });

    testWidgets('all: no field-instagram; payload keeps the cached value', (
      tester,
    ) async {
      MasterUpdate? captured;
      when(() => repo.updateMyProfile(any())).thenAnswer((inv) async {
        captured = inv.positionalArguments.first as MasterUpdate;
      });
      await pumpTask(tester, PersonalInfoSection.all, fromSetup: false);

      expect(find.byKey(const Key('field-instagram')), findsNothing);
      await tester.enterText(_field('field-bio'), 'Нове біо');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      // M679: showInstagram false (default; SALON_MASTER) → no key at all.
      expect(captured?.instagram, isNull);
      await pumpPastVelvetSnack(tester);
    });

    // ── M679 (R-b) — Instagram in Settings «Особисті дані» (`all`) ──────────
    group('all + showInstagram (M679)', () {
      Future<MasterUpdate?> saveWith(
        WidgetTester tester,
        Future<void> Function() edit, {
        bool showInstagram = true,
      }) async {
        MasterUpdate? captured;
        when(() => repo.updateMyProfile(any())).thenAnswer((inv) async {
          captured = inv.positionalArguments.first as MasterUpdate;
        });
        await pumpTask(
          tester,
          PersonalInfoSection.all,
          fromSetup: false,
          showInstagram: showInstagram,
        );
        await edit();
        await tester.pump();
        await tester.tap(saveButton());
        await tester.pumpAndSettle();
        return captured;
      }

      testWidgets('the field sits directly under the title, above the bio, '
          'and is pre-filled', (tester) async {
        await pumpTask(
          tester,
          PersonalInfoSection.all,
          fromSetup: false,
          showInstagram: true,
        );

        final Finder ig = find.byKey(const Key('field-instagram'));
        expect(ig, findsOneWidget);
        expect(
          tester.getTopLeft(ig).dy,
          greaterThan(
            tester
                .getBottomLeft(find.byKey(const Key('field-professionalTitle')))
                .dy,
          ),
        );
        expect(
          tester.getTopLeft(find.byKey(const Key('field-bio'))).dy,
          greaterThan(tester.getBottomLeft(ig).dy),
        );
        expect(
          tester.widget<TextField>(_field('field-instagram')).controller?.text,
          'olena_nails',
        );
      });

      testWidgets('an Instagram-only edit sends one PATCH carrying the new '
          'handle and no name / bio', (tester) async {
        final MasterUpdate? sent = await saveWith(
          tester,
          () => tester.enterText(_field('field-instagram'), '  new_handle '),
        );

        verify(() => repo.updateMyProfile(any())).called(1);
        expect(sent?.instagram, 'new_handle');
        expect(sent?.firstName, isNull);
        expect(sent?.lastName, isNull);
        expect(sent?.bio, isNull);
        await pumpPastVelvetSnack(tester);
      });

      testWidgets('a name edit sends NO instagram key', (tester) async {
        final MasterUpdate? sent = await saveWith(
          tester,
          () => tester.enterText(_field('field-firstName'), 'Оксана'),
        );

        expect(sent?.firstName, 'Оксана');
        expect(sent?.instagram, isNull);
        await pumpPastVelvetSnack(tester);
      });

      testWidgets('a bio edit sends NO instagram key', (tester) async {
        final MasterUpdate? sent = await saveWith(
          tester,
          () => tester.enterText(_field('field-bio'), 'Нове біо'),
        );

        expect(sent?.bio, 'Нове біо');
        expect(sent?.instagram, isNull);
        await pumpPastVelvetSnack(tester);
      });

      testWidgets('clearing the handle sends the cleared value', (
        tester,
      ) async {
        final MasterUpdate? sent = await saveWith(
          tester,
          () => tester.enterText(_field('field-instagram'), ''),
        );

        expect(sent, isNotNull, reason: 'an Instagram-only change saves');
        expect(sent?.instagram, '');
        await pumpPastVelvetSnack(tester);
      });

      testWidgets('an Instagram-only edit does NOT invalidate /users/me', (
        tester,
      ) async {
        when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});
        _CountingIdentity.builds = 0;
        final GoRouter router = GoRouter(
          initialLocation: '/task',
          routes: <RouteBase>[
            GoRoute(
              path: '/task',
              builder: (_, _) =>
                  const PersonalInfoEditScreen(showInstagram: true),
            ),
            GoRoute(
              path: RouteNames.masterProfile,
              builder: (_, _) => const Scaffold(body: SizedBox()),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._overrides(repo),
            clientEditProfileProvider.overrideWith(_CountingIdentity.new),
          ],
        );
        await tester.pumpAndSettle();
        final int before = _CountingIdentity.builds;

        await tester.enterText(_field('field-instagram'), 'other_handle');
        await tester.pump();
        await tester.tap(saveButton());
        await tester.pumpAndSettle();

        verify(() => repo.updateMyProfile(any())).called(1);
        expect(_CountingIdentity.builds, before);
        await pumpPastVelvetSnack(tester);
      });

      testWidgets('an invalid handle shows the same error as «Про себе» and '
          'sends no PATCH', (tester) async {
        final MasterUpdate? sent = await saveWith(
          tester,
          () => tester.enterText(_field('field-instagram'), 'bad handle!'),
        );

        expect(sent, isNull);
        verifyNever(() => repo.updateMyProfile(any()));
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byKey(const Key('field-instagram'))),
        );
        expect(find.text(l10n.masterEditInstagramError), findsOneWidget);
        await pumpPastVelvetSnack(tester);
      });

      testWidgets('a server instagram error shows on the field', (
        tester,
      ) async {
        when(() => repo.updateMyProfile(any())).thenAnswer(
          (_) async => throw const ValidationFailure(
            fieldErrors: <String, String>{'instagram': 'server-ig-error'},
          ),
        );
        await pumpTask(
          tester,
          PersonalInfoSection.all,
          fromSetup: false,
          showInstagram: true,
        );

        await tester.enterText(_field('field-instagram'), 'fine_handle');
        await tester.pump();
        await tester.tap(saveButton());
        await tester.pumpAndSettle();

        expect(find.text('server-ig-error'), findsOneWidget);
        await pumpPastVelvetSnack(tester);
      });

      testWidgets('showInstagram: false shows no field and sends no key', (
        tester,
      ) async {
        final MasterUpdate? sent = await saveWith(
          tester,
          () => tester.enterText(_field('field-firstName'), 'Оксана'),
          showInstagram: false,
        );

        expect(find.byKey(const Key('field-instagram')), findsNothing);
        expect(sent?.instagram, isNull);
        await pumpPastVelvetSnack(tester);
      });

      testWidgets('the about section sends no untouched Instagram (694 D7)', (
        tester,
      ) async {
        MasterUpdate? sent;
        when(() => repo.updateMyProfile(any())).thenAnswer((inv) async {
          sent = inv.positionalArguments.first as MasterUpdate;
        });
        await pumpTask(tester, PersonalInfoSection.about);

        await tester.enterText(_field('field-bio'), 'Нове біо');
        await tester.pump();
        await tester.tap(saveButton());
        await tester.pumpAndSettle();

        expect(sent?.bio, 'Нове біо');
        expect(sent?.instagram, isNull);
        await pumpPastVelvetSnack(tester);
      });
    });

    testWidgets('about: a typed handle is saved (trimmed), bio as typed', (
      tester,
    ) async {
      MasterUpdate? captured;
      when(() => repo.updateMyProfile(any())).thenAnswer((inv) async {
        captured = inv.positionalArguments.first as MasterUpdate;
      });
      await pumpTask(tester, PersonalInfoSection.about);

      await tester.enterText(_field('field-bio'), 'Нове біо');
      await tester.enterText(_field('field-instagram'), '  new_handle ');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(captured?.instagram, 'new_handle');
      expect(captured?.bio, 'Нове біо');
      expect(popped, isTrue);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('about: a typed «@handle» is sent without the leading @', (
      tester,
    ) async {
      MasterUpdate? captured;
      when(() => repo.updateMyProfile(any())).thenAnswer((inv) async {
        captured = inv.positionalArguments.first as MasterUpdate;
      });
      await pumpTask(tester, PersonalInfoSection.about);

      await tester.enterText(_field('field-instagram'), '@iryna_test');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(captured?.instagram, 'iryna_test');
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('about: clearing the cached handle sends an empty instagram', (
      tester,
    ) async {
      MasterUpdate? captured;
      when(() => repo.updateMyProfile(any())).thenAnswer((inv) async {
        captured = inv.positionalArguments.first as MasterUpdate;
      });
      await pumpTask(tester, PersonalInfoSection.about);

      await tester.enterText(_field('field-instagram'), '');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(captured, isNotNull, reason: 'an Instagram-only change saves');
      expect(captured?.instagram, '');
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('about: an Instagram-only change PATCHes but does NOT '
        'invalidate /users/me (R6)', (tester) async {
      when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});
      _CountingIdentity.builds = 0;
      final List<AsyncValue<Object?>> identityStates = <AsyncValue<Object?>>[];
      final GoRouter router = GoRouter(
        initialLocation: '/task',
        routes: <RouteBase>[
          GoRoute(
            path: '/task',
            builder: (_, _) => Stack(
              children: <Widget>[
                const PersonalInfoEditScreen(
                  section: PersonalInfoSection.about,
                  fromSetup: true,
                  intro: SetupTaskIntro(title: 'intro-title', lead: 'lead'),
                ),
                _IdentityWatcher(states: identityStates),
              ],
            ),
          ),
          GoRoute(
            path: RouteNames.masterProfile,
            builder: (_, _) => const Scaffold(body: SizedBox()),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          ..._overrides(repo),
          clientEditProfileProvider.overrideWith(_CountingIdentity.new),
        ],
      );
      await tester.pumpAndSettle();
      final int before = _CountingIdentity.builds;
      expect(before, greaterThan(0));

      await tester.enterText(_field('field-instagram'), 'other_handle');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      verify(() => repo.updateMyProfile(any())).called(1);
      expect(_CountingIdentity.builds, before);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('about: an invalid handle shows the error and sends no PATCH', (
      tester,
    ) async {
      await pumpTask(tester, PersonalInfoSection.about);

      await tester.enterText(_field('field-instagram'), 'bad handle!');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      verifyNever(() => repo.updateMyProfile(any()));
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byKey(const Key('field-instagram'))),
      );
      expect(find.text(l10n.masterEditInstagramError), findsOneWidget);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('about: a failed save scrolls the off-screen Instagram error '
        'into the viewport (scrollFirstFormErrorIntoView wiring)', (
      tester,
    ) async {
      // M679 moved Instagram up under the title, so the viewport is shorter
      // than before to keep the field off-screen until the scroll.
      tester.view.physicalSize = const Size(360, 260);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpTask(tester, PersonalInfoSection.about);

      await tester.enterText(_field('field-instagram'), 'bad handle!');
      await tester.pump();
      // Precondition: the field is NOT on screen yet, so the scroll is the
      // only way the error can become visible.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 800));
      await tester.pumpAndSettle();
      final Finder ig = find.byKey(const Key('field-instagram'));
      expect(tester.getTopLeft(ig).dy, greaterThan(260), reason: 'off-screen');

      await tester.dragUntilVisible(
        saveButton(),
        find.byType(Scrollable).first,
        const Offset(0, -80),
      );
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      final AppLocalizations l10n = AppLocalizations.of(tester.element(ig));
      final Rect err = tester.getRect(find.text(l10n.masterEditInstagramError));
      expect(err.top, greaterThanOrEqualTo(0));
      expect(err.bottom, lessThanOrEqualTo(260), reason: 'error is visible');
      verifyNever(() => repo.updateMyProfile(any()));
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('about: a server instagram field error shows on the field', (
      tester,
    ) async {
      when(() => repo.updateMyProfile(any())).thenAnswer(
        (_) async => throw const ValidationFailure(
          fieldErrors: <String, String>{'instagram': 'server-ig-error'},
        ),
      );
      await pumpTask(tester, PersonalInfoSection.about);

      await tester.enterText(_field('field-instagram'), 'fine_handle');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(find.text('server-ig-error'), findsOneWidget);
      expect(popped, isNull);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('about: a server error for a field the section does not '
        'render (firstName) shows the snack and does not pop', (tester) async {
      when(() => repo.updateMyProfile(any())).thenAnswer(
        (_) async => throw const ValidationFailure(
          fieldErrors: <String, String>{'firstName': 'server-name-error'},
        ),
      );
      await pumpTask(tester, PersonalInfoSection.about);

      // Dirty, so the save actually reaches the repository.
      await tester.enterText(_field('field-bio'), 'Нова біографія');
      await tester.pump();
      await tester.tap(saveButton());
      await pumpVelvetSnackIn(tester);

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(_field('field-instagram')),
      );
      expectVelvetSnack(l10n.errValidation, variant: VelvetSnackVariant.error);
      expect(find.text('server-name-error'), findsNothing);
      expect(popped, isNull);
      await pumpPastVelvetSnack(tester);
    });
  });

  group('/masters/me 404 for an owner (phase 489)', () {
    GoRouter ownerErrorRouter() => GoRouter(
      initialLocation: RouteNames.ownerEditPersonal,
      routes: <RouteBase>[
        GoRoute(
          path: RouteNames.ownerEditPersonal,
          pageBuilder: (_, _) => const NoTransitionPage<void>(
            child: PersonalInfoEditScreen(
              doneRoute: RouteNames.ownerMasterProfile,
              backFallbackRoute: RouteNames.ownerSettings,
            ),
          ),
        ),
        GoRoute(
          path: RouteNames.ownerSettings,
          pageBuilder: (_, _) => const NoTransitionPage<void>(
            child: Scaffold(body: SizedBox(key: Key('stub-owner-settings'))),
          ),
        ),
      ],
    );

    Future<void> pumpNotFound(WidgetTester tester) async {
      _NotFoundMasterProfile.builds = 0;
      await tester.pumpRoutedApp(
        ownerErrorRouter(),
        overrides: <Object>[
          authProvider.overrideWith(_StubAuthNotifier.new),
          masterProfileProvider.overrideWith(_NotFoundMasterProfile.new),
          masterRepositoryProvider.overrideWithValue(repo),
        ],
      );
      // The 404 resolves in microtasks; NotFoundFailure is non-transient
      // (no retry curve), so two frames reach the terminal AsyncError.
      await tester.pump();
      await tester.pump();
    }

    testWidgets('renders an error state with back — no endless spinner', (
      tester,
    ) async {
      await pumpNotFound(tester);

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(ErrorState), findsOneWidget);
      expect(find.byKey(const Key('btn-back-personal')), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn-back-personal')));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('stub-owner-settings')), findsOneWidget);
    });

    testWidgets('retry re-fetches the profile', (tester) async {
      await pumpNotFound(tester);
      expect(_NotFoundMasterProfile.builds, 1);

      await tester.tap(find.byKey(const Key('error_state_retry_button')));
      await tester.pump();
      await tester.pump();

      expect(_NotFoundMasterProfile.builds, 2);
    });
  });

  group('694 — fresh data only', () {
    const Master a = _cachedMaster;
    final Master b = _cachedMaster.copyWith(
      firstName: 'Ірина',
      lastName: 'Нова',
    );
    final Finder back = find.byKey(const Key('btn-back-personal'));
    final Finder save = find.byKey(const Key('btn-save-personal'));
    late HeldRead<Master> read;

    Future<StaleForm> start(WidgetTester tester, {AuthNotifier? auth}) async {
      read = HeldRead<Master>(a);
      when(() => repo.getMyProfile(any())).thenAnswer((_) => read());
      final StaleForm form = StaleForm(
        tester,
        form: () => const PersonalInfoEditScreen(),
        provider: masterProfileProvider,
        overrides: <Object>[
          authProvider.overrideWith(() => auth ?? _StubAuthNotifier()),
          masterRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await form.start();
      return form;
    }

    Future<void> hold(WidgetTester tester, StaleForm form) async {
      read.hold();
      form.container.invalidate(masterProfileProvider);
      await tester.pump();
    }

    testWidgets('a held reload: spinner, then only the edited field is sent', (
      tester,
    ) async {
      final StaleForm form = await start(tester);
      when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});
      await hold(tester, form);
      form.expectReloading();

      await form.open(settle: false);
      form.expectSpinnerWithBack(back);
      expect(
        find.text('Олена'), // i18n-finder-ok: fixture user data
        findsNothing,
      );

      read.release(b);
      await tester.pumpAndSettle();
      expect(form.text('field-firstName'), 'Ірина');
      await form.type('field-bio', 'Нове біо');
      await form.tap(save);
      final MasterUpdate sent =
          verify(() => repo.updateMyProfile(captureAny())).captured.single
              as MasterUpdate;
      expect(sent.bio, 'Нове біо');
      expect(sent.firstName, isNull);
      expect(sent.lastName, isNull);
      expect(sent.professionalTitle, isNull);
      expect(sent.instagram, isNull);
      expect(sent.contactPhone, isNull);
      await form.drainSnack();
    });

    testWidgets('a failed reload with an old value: error, back, retry', (
      tester,
    ) async {
      final StaleForm form = await start(tester);
      await hold(tester, form);
      await form.failHeld(read);
      form.expectFailedWithOldValue();

      await form.open();
      expect(find.byType(ErrorState), findsOneWidget);
      expect(form.field('field-firstName'), findsNothing);
      expect(back, findsOneWidget);
      read.value = b;
      await form.retry();
      expect(form.text('field-firstName'), 'Ірина');
    });

    testWidgets('a filled form keeps the typed text through a later reload '
        'and a later failure', (tester) async {
      final StaleForm form = await start(tester);
      await form.open();
      await form.type('field-firstName', 'Моє');
      await hold(tester, form);
      read.release(b);
      await tester.pumpAndSettle();
      expect(form.text('field-firstName'), 'Моє');
      await hold(tester, form);
      await form.failHeld(read);
      expect(form.text('field-firstName'), 'Моє');
      expect(find.byType(ErrorState), findsNothing);
    });

    testWidgets('back during the PATCH: the reload still runs', (tester) async {
      final StaleForm form = await start(tester);
      final Completer<void> patch = Completer<void>();
      when(() => repo.updateMyProfile(any())).thenAnswer((_) => patch.future);
      await form.open();
      await form.type('field-firstName', 'Ірина');
      await form.tap(save);
      // Back falls back to the account's home (nothing to pop to is a stub).
      await form.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(PersonalInfoEditScreen), findsNothing);

      read.value = b;
      patch.complete();
      await tester.pumpAndSettle();
      await form.open();
      expect(form.text('field-firstName'), 'Ірина');
    });

    testWidgets('an unknown outcome (timeout): one reload, the typed text '
        'stays', (tester) async {
      final StaleForm form = await start(tester);
      when(
        () => repo.updateMyProfile(any()),
      ).thenAnswer((_) async => throw const NetworkFailure());
      await form.open();
      await form.type('field-firstName', 'Моє');
      final int before = read.calls;
      await form.tap(save);
      await tester.pumpAndSettle();
      expect(read.calls, before + 1);
      expect(form.text('field-firstName'), 'Моє');
      await form.drainSnack();
    });

    testWidgets('session switch: nothing of account A while B loads; the saved '
        'type is the one of the fill', (tester) async {
      final _SwitchableAuth auth = _SwitchableAuth();
      final StaleForm form = await start(tester, auth: auth);
      when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});
      read.hold();
      auth.switchTo(_stubUser.copyWith(id: 'user-2'));
      await tester.pump();

      await form.open(settle: false);
      form.expectSpinnerWithBack(back);
      expect(
        find.text('Олена'), // i18n-finder-ok: fixture user data
        findsNothing,
      );
      expect(save, findsNothing);

      read.release(b.copyWith(id: 'user-2', type: MasterType.salonMaster));
      await tester.pumpAndSettle();
      expect(form.text('field-firstName'), 'Ірина');
      await form.type('field-firstName', 'Моє');
      await form.tap(save);
      final MasterUpdate sent =
          verify(() => repo.updateMyProfile(captureAny())).captured.single
              as MasterUpdate;
      expect(sent.masterType, MasterType.salonMaster);
      await form.drainSnack();
    });

    testWidgets('audit S1: after an unknown outcome the restored old name is '
        'sent', (tester) async {
      final StaleForm form = await start(tester);
      final List<MasterUpdate> sent = <MasterUpdate>[];
      when(() => repo.updateMyProfile(any())).thenAnswer((inv) async {
        sent.add(inv.positionalArguments.first as MasterUpdate);
        if (sent.length == 1) throw const NetworkFailure();
      });
      await form.open();
      final String old = form.text('field-firstName');
      await form.type('field-firstName', 'Ірина');
      await form.tap(save);
      await tester.pumpAndSettle();
      await form.drainSnack();

      await form.type('field-firstName', old);
      await form.tap(save);
      await tester.pumpAndSettle();

      expect(sent, hasLength(2));
      expect(sent.last.firstName, old);
      expect(sent.last.lastName, isNull, reason: 'never sent');
      await form.drainSnack();
    });

    testWidgets('audit S6: stored surrounding spaces are not a change', (
      tester,
    ) async {
      final StaleForm form = await start(tester);
      read.value = a.copyWith(firstName: ' ${a.firstName} ');
      form.container.invalidate(masterProfileProvider);
      await tester.pumpAndSettle();
      MasterUpdate? sent;
      when(() => repo.updateMyProfile(any())).thenAnswer((inv) async {
        sent = inv.positionalArguments.first as MasterUpdate;
      });
      await form.open();

      await form.type('field-lastName', 'Нова');
      await form.tap(save);
      await tester.pumpAndSettle();

      expect(sent?.lastName, 'Нова');
      expect(sent?.firstName, isNull);
      await form.drainSnack();
    });
  });
}

/// Phase 489 fix (b) — [masterProfileProvider] as `GET /masters/me` 404
/// for an owner with no master row: fails ASYNCHRONOUSLY (M13 shape) with
/// [NotFoundFailure]; counts builds so retry can be asserted.
class _NotFoundMasterProfile extends MasterProfile {
  static int builds = 0;

  @override
  Future<Master> build() async {
    builds++;
    throw const NotFoundFailure();
  }
}

/// Watches [masterProfileProvider] and records each emission so a test can
/// assert the provider was invalidated after a successful save.
class _InvalidationWatcher extends ConsumerWidget {
  const _InvalidationWatcher({required this.child, required this.states});

  final Widget child;
  final List<AsyncValue<Object?>> states;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    states.add(ref.watch(masterProfileProvider));
    return child;
  }
}

class _CountingIdentity extends ClientEditProfile {
  static int builds = 0;

  @override
  Future<User> build() async {
    builds++;
    return _stubUser;
  }
}

/// Keeps [clientEditProfileProvider] alive so an invalidation rebuilds it.
class _IdentityWatcher extends ConsumerWidget {
  const _IdentityWatcher({required this.states});

  final List<AsyncValue<Object?>> states;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    states.add(ref.watch(clientEditProfileProvider));
    return const SizedBox.shrink();
  }
}
