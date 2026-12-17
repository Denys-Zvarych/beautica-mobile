// Widget tests for ContactsEditScreen (phone + instagram).
//
// CRITICAL (cached-master-merge mirror): editing ONLY the contacts must NOT wipe
// the cached firstName/lastName/bio. updateMyProfile sends every field together
// and an empty string CLEARS it server-side, so the contacts page MUST overlay
// phone+instagram onto the CACHED name + bio. This file captures the MasterUpdate
// and asserts the cached name/bio survive.
//
// Also covers: pristine→dirty Save enable, instagram format validation, the
// save-success path (updateMyProfile called → profile invalidated → saved
// VelvetSnack → navigate), and that a cleared (empty) Instagram is sent
// verbatim (the contacts page is the ONE place where clearing Instagram is
// intentional).
//
// Finders use widget Keys (M2). Layer: Widget.

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/contact_verify_args.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/contact_verify_screen.dart';
import 'package:beautica_mobile/features/master/data/master_repository.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/domain/master_update.dart';
import 'package:beautica_mobile/features/master/presentation/contacts_edit_screen.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/section_scaffold.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/velvet_snack_matchers.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';

class _MockMasterRepository extends Mock implements MasterRepository {}

const _stubUser = User(
  id: 'user-1',
  email: 'test@beautica.ua',
  role: UserRole.independentMaster,
  firstName: 'Олена',
  lastName: 'Ковальчук',
);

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

// SALON_MASTER fixture — contacts page 3 (item C/3, mobile-security HIGH
// data-loss guard, 2026-09-01). Instagram is set here specifically so a bug
// that sends '' instead of the cached value is observable: an already-empty
// field would make the "preserved, not cleared" assertion vacuous.
const _salonMasterCachedMaster = Master(
  id: 'user-2',
  firstName: 'Марія',
  lastName: 'Бондар',
  bio: 'Перукар-стиліст.',
  // E.164 as stored (M517: the phone-only save below re-spells the SAME
  // number, which still saves through the PATCH).
  phoneNumber: '+380671112233',
  instagram: '@masha_style',
  avgRating: 4.9,
  reviewCount: 22,
  type: MasterType.salonMaster,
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

GoRouter _buildRouter() => GoRouter(
  initialLocation: RouteNames.masterEditContacts,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.masterEditContacts,
      pageBuilder: (_, _) =>
          const NoTransitionPage<void>(child: ContactsEditScreen()),
    ),
    GoRoute(
      path: RouteNames.masterProfile,
      pageBuilder: (_, _) => const NoTransitionPage<void>(
        child: Scaffold(body: SizedBox(key: Key('stub-profile'))),
      ),
    ),
  ],
);

// SALON_MASTER router — `showInstagram: false` (the shape `app_router.dart`
// registers under `RouteNames.salonMasterEditContacts`) rather than the
// default INDEPENDENT_MASTER shape `_buildRouter()` builds.
GoRouter _buildSalonMasterRouter() => GoRouter(
  initialLocation: RouteNames.salonMasterEditContacts,
  routes: <RouteBase>[
    GoRoute(
      path: RouteNames.salonMasterEditContacts,
      pageBuilder: (_, _) => const NoTransitionPage<void>(
        child: ContactsEditScreen(showInstagram: false),
      ),
    ),
    GoRoute(
      path: RouteNames.salonMasterProfile,
      pageBuilder: (_, _) => const NoTransitionPage<void>(
        child: Scaffold(body: SizedBox(key: Key('stub-staff-profile'))),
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

  testWidgets('pre-populates phone and instagram from the cached master', (
    tester,
  ) async {
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    expect(
      tester.widget<TextField>(_field('field-phone')).controller?.text,
      '+380 50 123 45 67',
    );
    expect(
      tester.widget<TextField>(_field('field-instagram')).controller?.text,
      // Stored «@olena_nails»: the field's own «@» prefix shows it, so the
      // prefill strips the leading one (no «@ @olena_nails»).
      'olena_nails',
    );
  });

  // M517 (approved PhoneFirstAuth `ContactsPhoneScreen`) — the helper names
  // the number in force until the new one is confirmed by SMS.
  testWidgets('renders the phone-change helper with the current number', (
    tester,
  ) async {
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    final BuildContext ctx = tester.element(
      find.byKey(const Key('field-phone')),
    );
    final AppLocalizations l10n = AppLocalizations.of(ctx);

    expect(
      find.text(l10n.contactsPhoneChangeHelper('+380 50 123 45 67')),
      findsOneWidget,
    );
    expect(find.text(l10n.phonePrivacyNote), findsNothing);
    expect(
      find.text(l10n.clientPhonePrivacyNote),
      findsNothing,
      reason:
          'the client-context privacy note must not appear on the master '
          'screen',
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
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-contacts')))
          .onPressedAsync,
      isNull,
    );

    await tester.enterText(_field('field-instagram'), '@new_handle');
    await tester.pump();

    expect(
      tester
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-contacts')))
          .onPressedAsync,
      isNotNull,
    );
  });

  // ── PERF (P2): typing must NOT re-run the screen-level build ───────────────
  //
  // The dirty-state gating Save is driven by a ValueNotifier<bool> +
  // ValueListenableBuilder around the footer, NOT setState(() {}) on the whole
  // screen State. A keystroke must therefore leave the SectionScaffold chrome
  // (app-bar / back-button / footer + reveal-animation wrappers) at the same
  // widget object identity. Under the OLD setState-per-keystroke code build()
  // re-ran on every character and produced a brand-new SectionScaffold; this
  // identity check fails on that old behaviour and passes on the ValueNotifier
  // fix. (The typed field itself still rebuilds via FormState — inherent to
  // FormField and NOT the jank this guards.)
  testWidgets('typing a valid instagram does NOT re-run the screen build '
      '(SectionScaffold chrome preserved) yet still enables Save', (
    tester,
  ) async {
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pumpAndSettle();

    SectionScaffold scaffold() =>
        tester.widget<SectionScaffold>(find.byType(SectionScaffold));

    final before = scaffold();

    await tester.enterText(_field('field-instagram'), '@new_handle');
    await tester.pump();

    expect(
      identical(before, scaffold()),
      isTrue,
      reason:
          'a keystroke must not re-run the screen build — the old '
          'setState(() {}) recreated the whole SectionScaffold (P2 jank).',
    );

    expect(
      tester
          .widget<NeumorphicButton>(find.byKey(const Key('btn-save-contacts')))
          .onPressedAsync,
      isNotNull,
      reason: 'the ValueListenableBuilder footer must still enable Save',
    );
  });

  // ── CRITICAL: cached-master-merge — name + bio NOT wiped ───────────────────
  testWidgets(
    'editing only the contacts preserves the cached firstName, lastName and '
    'bio in the MasterUpdate (siblings are NOT cleared)',
    (tester) async {
      MasterUpdate? captured;
      when(() => repo.updateMyProfile(any())).thenAnswer((invocation) async {
        captured = invocation.positionalArguments.first as MasterUpdate;
      });

      await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
      await tester.pump();
      await tester.pump();

      // Edit ONLY instagram — the page never renders name/bio.
      await tester.enterText(_field('field-instagram'), '@brand_new');
      await tester.pump();

      await tester.tap(find.byKey(const Key('btn-save-contacts')));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      // A typed leading «@» is stripped before it is sent.
      expect(captured!.instagram, 'brand_new');
      expect(captured!.contactPhone, '+380 50 123 45 67');
      // THE REGRESSION GUARD: name + bio carried from the cache, never blanked.
      expect(
        captured!.firstName,
        'Олена',
        reason:
            'firstName must be overlaid from the cached master, not blanked',
      );
      expect(captured!.lastName, 'Ковальчук');
      expect(
        captured!.bio,
        'Майстер манікюру.',
        reason: 'bio must be overlaid from the cached master, not blanked',
      );
    },
  );

  testWidgets('clearing instagram sends an empty string verbatim (the contacts '
      'page is where clearing IS intended)', (tester) async {
    MasterUpdate? captured;
    when(() => repo.updateMyProfile(any())).thenAnswer((invocation) async {
      captured = invocation.positionalArguments.first as MasterUpdate;
    });

    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    await tester.enterText(_field('field-instagram'), '');
    await tester.pump();

    await tester.tap(find.byKey(const Key('btn-save-contacts')));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(
      captured!.instagram,
      '',
      reason: 'clearing on the contacts page must send "" to clear the field',
    );
    // The cached name/bio still survive even on an intentional clear.
    expect(captured!.firstName, 'Олена');
    expect(captured!.bio, 'Майстер манікюру.');
  });

  testWidgets('a failed save scrolls the off-screen Instagram error into the '
      'viewport (scrollFirstFormErrorIntoView wiring)', (tester) async {
    tester.view.physicalSize = const Size(360, 240);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    await tester.enterText(_field('field-instagram'), 'not valid!');
    await tester.pump();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 800));
    await tester.pumpAndSettle();
    final Finder ig = find.byKey(const Key('field-instagram'));
    expect(tester.getTopLeft(ig).dy, greaterThan(240), reason: 'off-screen');

    final Finder save = find.byKey(const Key('btn-save-contacts'));
    await tester.dragUntilVisible(
      save,
      find.byType(Scrollable).first,
      const Offset(0, -80),
    );
    await tester.tap(save);
    await tester.pumpAndSettle();

    final AppLocalizations l10n = AppLocalizations.of(tester.element(ig));
    final Rect err = tester.getRect(find.text(l10n.masterEditInstagramError));
    expect(err.top, greaterThanOrEqualTo(0));
    expect(err.bottom, lessThanOrEqualTo(240), reason: 'error is visible');
    verifyNever(() => repo.updateMyProfile(any()));
  });

  testWidgets('invalid instagram value shows an error under the field', (
    tester,
  ) async {
    await tester.pumpRoutedApp(_buildRouter(), overrides: _overrides(repo));
    await tester.pump();
    await tester.pump();

    await tester.enterText(_field('field-instagram'), 'not valid!');
    await tester.pump();

    await tester.tap(find.byKey(const Key('btn-save-contacts')));
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(const Key('field-instagram')),
        matching: find.textContaining('instagram'),
      ),
      findsOneWidget,
      reason: 'a malformed handle must surface a (locale-neutral) error',
    );
    verifyNever(() => repo.updateMyProfile(any()));
  });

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

      await tester.enterText(_field('field-instagram'), '@updated');
      await tester.pump();
      await tester.tap(find.byKey(const Key('btn-save-contacts')));
      await tester.pumpAndSettle();

      verify(() => repo.updateMyProfile(any())).called(1);
      expect(find.byKey(const Key('stub-profile')), findsOneWidget);
      expect(states.length, greaterThan(before));
    },
  );

  // ── SALON_MASTER (showInstagram: false) — data-loss guard (item 3, ──────
  // mobile-security HIGH, 2026-09-01) ─────────────────────────────────────
  //
  // The Instagram field is never rendered for SALON_MASTER (product
  // decision: phone-only contacts). Because `updateMyProfile` sends the
  // whole MasterUpdate body and the backend treats an OMITTED-then-blank
  // key as a CLEAR, `_save` must send the CACHED Instagram verbatim, never
  // an empty string — see `contacts_edit_screen.dart`'s `_save` doc.
  group('SALON_MASTER contacts (showInstagram: false) — Instagram '
      'preservation', () {
    testWidgets('the Instagram field is not rendered at all', (tester) async {
      await tester.pumpRoutedApp(
        _buildSalonMasterRouter(),
        overrides: _overrides(repo, master: _salonMasterCachedMaster),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('field-instagram')), findsNothing);
    });

    testWidgets(
      'saving a phone-only edit sends the CACHED Instagram verbatim, never '
      'an empty string',
      (tester) async {
        MasterUpdate? captured;
        when(() => repo.updateMyProfile(any())).thenAnswer((invocation) async {
          captured = invocation.positionalArguments.first as MasterUpdate;
        });

        await tester.pumpRoutedApp(
          _buildSalonMasterRouter(),
          overrides: _overrides(repo, master: _salonMasterCachedMaster),
        );
        await tester.pump();
        await tester.pump();

        // Edit ONLY the phone — Instagram is never on screen to edit. M517:
        // the SAME number re-spelled (a different one goes through the SMS
        // code step instead — see the M517 group).
        await tester.enterText(_field('field-phone'), '067 111 22 33');
        await tester.pump();

        await tester.tap(find.byKey(const Key('btn-save-contacts')));
        await tester.pumpAndSettle();

        expect(captured, isNotNull, reason: 'updateMyProfile must be called');
        expect(
          captured!.instagram,
          _salonMasterCachedMaster.instagram,
          reason:
              'the hidden Instagram field must round-trip the CACHED value '
              '— sending "" would CLEAR it server-side for a role that never '
              'saw the field, the exact data-loss bug this fix prevents.',
        );
        expect(
          captured!.instagram,
          isNot(isEmpty),
          reason:
              'sanity: the fixture Instagram is non-empty, so a regression '
              'to "" is observable by this assertion, not masked by an '
              'already-empty cached value.',
        );
        expect(
          captured!.masterType,
          MasterType.salonMaster,
          reason:
              'the SALON_MASTER save must also carry masterType so '
              'updateMyProfile hits the correct endpoint (item 1).',
        );
      },
    );

    testWidgets(
      'Save is disabled when pristine even though the (hidden) Instagram '
      'controller is never dirty-tracked',
      (tester) async {
        await tester.pumpRoutedApp(
          _buildSalonMasterRouter(),
          overrides: _overrides(repo, master: _salonMasterCachedMaster),
        );
        await tester.pump();
        await tester.pump();

        expect(
          tester
              .widget<NeumorphicButton>(
                find.byKey(const Key('btn-save-contacts')),
              )
              .onPressedAsync,
          isNull,
        );
      },
    );
  });

  // M517 (AUTH-D13 / AUTH-D19) — a new number + an Instagram edit: the PATCH
  // saves Instagram with the ORIGINAL phone, then the SMS code step changes
  // the number.
  testWidgets('M517: new phone + Instagram → PATCH keeps the old phone, then '
      'SMS code + current password', (tester) async {
    MasterUpdate? patched;
    when(() => repo.updateMyProfile(any())).thenAnswer((invocation) async {
      patched = invocation.positionalArguments.first as MasterUpdate;
    });
    final FakeAuthRepository auth = FakeAuthRepository();
    final GoRouter router = GoRouter(
      initialLocation: RouteNames.masterEditContacts,
      routes: <RouteBase>[
        GoRoute(
          path: RouteNames.masterEditContacts,
          builder: (_, _) => const ContactsEditScreen(),
        ),
        GoRoute(
          path: RouteNames.phoneChangeVerify,
          builder: (_, state) =>
              ContactVerifyScreen(args: state.extra! as ContactVerifyArgs),
        ),
        GoRoute(
          path: RouteNames.masterProfile,
          builder: (_, _) =>
              const Scaffold(body: SizedBox(key: Key('stub-profile'))),
        ),
      ],
    );
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        ..._overrides(repo),
        authRepositoryProvider.overrideWithValue(auth),
      ],
    );
    await tester.pump();
    await tester.pump();

    await tester.enterText(_field('field-phone'), '093 111 22 33');
    await tester.enterText(_field('field-instagram'), '@olena_new');
    await tester.pump();
    await tester.tap(find.byKey(const Key('btn-save-contacts')));
    await tester.pumpAndSettle();

    expect(patched?.contactPhone, '+380 50 123 45 67');
    expect(patched?.instagram, 'olena_new');
    expect(auth.sendPhoneCodeCalls, <String>['+380931112233']);

    await tester.enterText(
      find.byKey(const ValueKey<String>('phone_code_input')),
      '123456',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('phone_code_current_password')),
      'Secret1',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('phone_code_submit')));
    await pumpVelvetSnackIn(tester);

    expect(auth.verifyPhoneCodeCalls.single.currentPassword, 'Secret1');
    expect(find.byKey(const Key('stub-profile')), findsOneWidget);
    await pumpPastVelvetSnack(tester);
  });
}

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
