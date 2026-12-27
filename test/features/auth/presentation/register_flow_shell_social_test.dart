// Phase 676 (D5, D6, D-dev2/2b/2c/3, S-Q1; AUTH-E08, AUTH-123) — the register
// wizard in SOCIAL mode, driven through the REAL step screens.
//
// Mode follows `socialFlowProvider` only (no shell constructor params). The
// account is created on the address step (CLIENT «Далі» / «Пропустити»).

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/login_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/register_code_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/register_flow_shell.dart';
import 'package:beautica_mobile/features/auth/presentation/register_password_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/register_step_1_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/register_step_2_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/register_step_3_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/role_selection_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/social_flow_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/features/auth/state/register_draft_notifier.dart';
import 'package:beautica_mobile/features/location/data/location_repository.dart';
import 'package:beautica_mobile/features/location/domain/city.dart';
import 'package:beautica_mobile/features/location/domain/city_district.dart';
import 'package:beautica_mobile/features/location/domain/oblast.dart';
import 'package:beautica_mobile/features/location/domain/settlement.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/fakes/fake_social_ticket_clock.dart';
import 'package:beautica_mobile/core/time/social_ticket_clock.dart';
import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/fakes/fake_social_providers.dart';
import '../../../helpers/fakes/fake_social_sign_in_service.dart';
import '../../../helpers/pump_app.dart' show PumpUntil;
import '../../../helpers/velvet_snack_matchers.dart';

const String _phone = '+380501112233';
const String _otherPhone = '+380677778899';

class _FakeLocationRepository implements LocationRepository {
  @override
  Future<List<Oblast>> fetchOblasts() async => const <Oblast>[];
  @override
  Future<List<City>> fetchCities(String oblastId) async => const <City>[];
  @override
  Future<List<CityDistrict>> fetchDistricts(String cityId) async =>
      const <CityDistrict>[];
  @override
  Future<List<Settlement>> searchSettlements(
    String query, {
    CancelToken? cancelToken,
  }) async => const <Settlement>[];
}

const SocialSignupRequired _signup = SocialSignupRequired(
  ticket: 't-signup',
  firstName: 'Олена',
  lastName: 'Коваль',
  maskedEmail: 'o***@gmail.com',
);

const SocialSignupRequired _freshSignup = SocialSignupRequired(
  ticket: 't-fresh',
  firstName: 'Олена',
  lastName: 'Коваль',
  maskedEmail: 'o***@gmail.com',
);

const SocialAccountExists _exists = SocialAccountExists(
  ticket: 't-exists',
  maskedEmail: 'o***@gmail.com',
);

User _user({
  String id = 'u1',
  UserRole role = UserRole.client,
  String? phone = _phone,
}) => User(
  id: id,
  email: 'o@gmail.com',
  role: role,
  firstName: 'Олена',
  lastName: 'Коваль',
  phoneNumber: phone,
);

const AuthTokens _tokens = AuthTokens(accessToken: 'a', refreshToken: 'r');

void _lifecycle(AppLifecycleState s) =>
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(s);

final FakeSocialTicketClock _ticketClock = FakeSocialTicketClock();

/// M688 (D1): backgrounding alone keeps the ticket; the drop these tests need
/// is a background that outlives the 15-minute TTL.
void _background() {
  _ticketClock.advance(kSocialTicketTtl);
  _lifecycle(AppLifecycleState.inactive);
  _lifecycle(AppLifecycleState.hidden);
  _lifecycle(AppLifecycleState.paused);
}

void _foreground() {
  _lifecycle(AppLifecycleState.hidden);
  _lifecycle(AppLifecycleState.inactive);
  _lifecycle(AppLifecycleState.resumed);
}

Finder _key(String k) => find.byKey(ValueKey<String>(k));

/// The rendered wizard progress dots.
int _dots() => find
    .byWidgetPredicate((Widget w) => w.runtimeType.toString() == '_StepDot')
    .evaluate()
    .length;

class _H {
  _H(
    this.tester, {
    Set<SocialProvider> enabled = const <SocialProvider>{},
    FakeSocialSignInService? apple,
  }) : repo = FakeAuthRepository(),
       service = FakeSocialSignInService() {
    container = ProviderContainer(
      retry: beauticaProviderRetry,
      overrides: [
        socialTicketClockProvider.overrideWithValue(_ticketClock),
        authRepositoryProvider.overrideWith((_) => repo),
        socialSignInServiceProvider.overrideWithValue(service),
        if (apple != null)
          appleSocialSignInServiceProvider.overrideWithValue(apple),
        socialProvidersProvider.overrideWith(
          FakeSocialProviders.with_(enabled),
        ),
        locationRepositoryProvider.overrideWith(
          (_) => _FakeLocationRepository(),
        ),
        secureStorageProvider.overrideWithValue(FakeSecureStorage()),
      ],
    );
  }

  final WidgetTester tester;
  final FakeAuthRepository repo;
  final FakeSocialSignInService service;
  late final ProviderContainer container;
  late final GoRouter router;

  SocialFlow get flow => container.read(socialFlowProvider.notifier);
  SocialFlowState get flowState => container.read(socialFlowProvider);
  String get location =>
      // router-location-ok: this harness only ever uses context.go (never push).
      router.routerDelegate.currentConfiguration.uri.toString();

  /// A Google sign-up in progress: [role] chosen, [phone] proven when
  /// [phoneProven], the social ticket live.
  void seedSignup({
    UserRole role = UserRole.client,
    bool phoneProven = true,
    bool names = false,
  }) {
    flow.beginSignup(_signup);
    final RegisterDraftNotifier d = container.read(
      registerDraftProvider.notifier,
    )..start(role);
    d.updatePhone(phone: _phone, termsAccepted: true);
    if (phoneProven) d.setRegistrationTicket('reg-ticket');
    if (names) {
      d.updateStep2(firstName: 'Олена', lastName: 'Коваль', phone: _phone);
    }
  }

  Future<void> pump(String initial) async {
    router = GoRouter(
      initialLocation: initial,
      routes: <RouteBase>[
        GoRoute(
          path: RouteNames.registerRole,
          builder: (_, _) => const RoleSelectionScreen(),
        ),
        ShellRoute(
          builder: (_, _, Widget child) => RegisterFlowShell(child: child),
          routes: <RouteBase>[
            GoRoute(
              path: RouteNames.register,
              builder: (_, _) => const RegisterStep1Screen(),
            ),
            GoRoute(
              path: RouteNames.registerCode,
              builder: (_, _) => const RegisterCodeScreen(),
            ),
            GoRoute(
              path: RouteNames.registerPassword,
              builder: (_, _) => const RegisterPasswordScreen(),
            ),
            GoRoute(
              path: RouteNames.registerStep2,
              builder: (_, _) => const RegisterStep2Screen(),
            ),
            GoRoute(
              path: RouteNames.registerStep3,
              builder: (_, _) => const RegisterStep3Screen(),
            ),
          ],
        ),
        GoRoute(path: RouteNames.login, builder: (_, _) => const LoginScreen()),
        GoRoute(
          path: RouteNames.forgotPassword,
          builder: (_, _) =>
              const Scaffold(body: SizedBox(key: ValueKey<String>('p-forgot'))),
        ),
        GoRoute(
          path: RouteNames.done,
          builder: (_, _) =>
              const Scaffold(body: SizedBox(key: ValueKey<String>('p-done'))),
        ),
        GoRoute(
          path: RouteNames.clientHome,
          builder: (_, _) => const Scaffold(
            body: SizedBox(key: ValueKey<String>('p-client-home')),
          ),
        ),
        GoRoute(
          path: RouteNames.masterProfile,
          builder: (_, _) => const Scaffold(
            body: SizedBox(key: ValueKey<String>('p-master-home')),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Types [code] and confirms. When the handler is expected to park on a
  /// dialog (its button keeps spinning, so the tree never settles), pass
  /// [until] to pump to that finder instead of `pumpAndSettle`.
  Future<void> enterCodeAndConfirm(String code, {Finder? until}) async {
    await tester.enterText(_key('phone_code_input'), code);
    await tester.pump();
    await tester.tap(_key('phone_code_submit'));
    await tester.pump();
    await tester.pump();
    if (until != null) {
      await tester.pumpUntilFound(until);
    } else {
      await tester.pumpAndSettle();
    }
  }

  Future<void> tapAddress(String key) async {
    await tester.ensureVisible(_key(key));
    await tester.tap(_key(key));
    await tester.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _H h;

  setUp(() => _foreground());

  Future<_H> start(
    WidgetTester tester, {
    Set<SocialProvider> enabled = const <SocialProvider>{},
    FakeSocialSignInService? apple,
  }) async {
    h = _H(tester, enabled: enabled, apple: apple);
    addTearDown(h.container.dispose);
    return h;
  }

  group('wizard chrome and steps', () {
    testWidgets('step 1: consent checkbox gates the CTA; 3 progress dots', (
      tester,
    ) async {
      await start(tester);
      h.flow.beginSignup(_signup);
      h.container.read(registerDraftProvider.notifier).start(UserRole.client);
      await h.pump(RouteNames.register);

      expect(_dots(), 3);
      expect(_key('step1_submit'), findsOneWidget);
      // CTA disabled until the consent is ticked: a tap sends nothing.
      await tester.enterText(_key('step1_phone'), '501112233');
      await tester.tap(_key('step1_submit'));
      await tester.pumpAndSettle();
      expect(h.repo.sendRegistrationCodeCalls, isEmpty);
      expect(h.location, RouteNames.register);
    });

    testWidgets('password-mode wizard keeps 4 dots (regression)', (
      tester,
    ) async {
      await start(tester);
      h.container.read(registerDraftProvider.notifier).start(UserRole.client);
      await h.pump(RouteNames.register);

      expect(_dots(), 4);
    });

    testWidgets('/register/password redirects: to the name step once the phone '
        'is proven, else to the phone step', (tester) async {
      await start(tester);
      h.seedSignup();
      await h.pump(RouteNames.registerPassword);
      expect(h.location, RouteNames.registerStep2);
      expect(find.byType(RegisterPasswordScreen), findsNothing);
    });

    testWidgets('/register/password with no proven phone → the phone step', (
      tester,
    ) async {
      await start(tester);
      h.seedSignup(phoneProven: false);
      await h.pump(RouteNames.registerPassword);

      expect(h.location, RouteNames.register);
    });

    testWidgets('password mode: /register/password still renders the password '
        'step', (tester) async {
      await start(tester);
      h.container.read(registerDraftProvider.notifier).start(UserRole.client);
      await h.pump(RouteNames.registerPassword);

      expect(h.location, RouteNames.registerPassword);
      expect(find.byType(RegisterPasswordScreen), findsOneWidget);
    });

    testWidgets('step 2: names pre-filled from Google; no business-name field '
        'for CLIENT', (tester) async {
      await start(tester);
      h.seedSignup();
      await h.pump(RouteNames.registerStep2);

      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: _key('step2_first_name'),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        'Олена',
      );
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: _key('step2_last_name'),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        'Коваль',
      );
      expect(_key('step2_salon_name'), findsNothing);
      expect(_dots(), 3);
    });

    testWidgets('step 2: SALON_OWNER shows the business-name field', (
      tester,
    ) async {
      await start(tester);
      h.seedSignup(role: UserRole.salonOwner);
      await h.pump(RouteNames.registerStep2);

      expect(_key('step2_salon_name'), findsOneWidget);
    });

    testWidgets('step 2 back returns to the SMS code, not the password', (
      tester,
    ) async {
      await start(tester);
      h.seedSignup();
      await h.pump(RouteNames.registerStep2);

      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded).first);
      await tester.pumpAndSettle();

      expect(h.location, RouteNames.registerCode);
      expect(h.flowState.ticket, 't-signup', reason: 'back keeps the ticket');
      expect(h.service.signOutCalls, 0);
    });

    testWidgets('the name step makes NO network call; «Далі» goes to the '
        'address step', (tester) async {
      await start(tester);
      h.seedSignup();
      await h.pump(RouteNames.registerStep2);

      await tester.ensureVisible(_key('step2_submit'));
      await tester.tap(_key('step2_submit'));
      await tester.pumpAndSettle();

      expect(h.repo.socialRegisterCalls, isEmpty);
      expect(h.repo.registerCalls, isEmpty);
      expect(h.location, RouteNames.registerStep3);
    });
  });

  group('SMS code step', () {
    testWidgets('verify sends the socialTicket and continues to the NAME step '
        '(no password)', (tester) async {
      await start(tester);
      h.seedSignup(phoneProven: false);
      await h.pump(RouteNames.registerCode);

      await h.enterCodeAndConfirm('123456');

      expect(h.repo.verifyRegistrationCodeSocialTickets, <String?>['t-signup']);
      expect(h.location, RouteNames.registerStep2);
      expect(
        h.container.read(registerDraftProvider)?.registrationTicket,
        'ticket-1',
      );
      expect(h.service.authenticateCalls, 0);
    });

    testWidgets('password mode: verify sends NO socialTicket and goes to the '
        'password step (regression)', (tester) async {
      await start(tester);
      h.container.read(registerDraftProvider.notifier)
        ..start(UserRole.client)
        ..updatePhone(phone: _phone, termsAccepted: true);
      await h.pump(RouteNames.registerCode);

      await h.enterCodeAndConfirm('123456');

      expect(h.repo.verifyRegistrationCodeSocialTickets, <String?>[null]);
      expect(h.location, RouteNames.registerPassword);
    });

    testWidgets('409 phone → the dialog; «Увійти паролем» → link mode with the '
        'phone locked, and the next link-login uses that phone', (
      tester,
    ) async {
      await start(tester);
      h.seedSignup(phoneProven: false);
      h.repo.verifyRegistrationCodeResult = const PhoneIdentityFailure(
        code: PhoneIdentityErrorCode.phoneAlreadyRegistered,
      );
      await h.pump(RouteNames.registerCode);

      await h.enterCodeAndConfirm(
        '123456',
        until: _key('social-exists-dialog'),
      );

      expect(_key('social-exists-dialog'), findsOneWidget);
      expect(h.flowState.isLink, isTrue);
      expect(h.flowState.isSignup, isFalse);
      expect(h.flowState.ticket, 't-signup');
      expect(h.flowState.linkIdentifier, _phone);

      await tester.tap(_key('social-exists-login'));
      await tester.pumpAndSettle();
      expect(h.location, RouteNames.login);
      final TextField field = tester.widget<TextField>(
        find.descendant(
          of: _key('login_email'),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, _phone);
      expect(field.enabled, isFalse);

      await tester.enterText(_key('login_password'), 'Passw0rd!');
      await tester.ensureVisible(_key('login_submit'));
      await tester.tap(_key('login_submit'));
      await tester.pumpAndSettle();

      expect(h.repo.socialLinkLoginCalls.single['identifier'], _phone);
      expect(h.repo.socialLinkLoginCalls.single['socialTicket'], 't-signup');
    });

    testWidgets('a code step 409 in PASSWORD mode keeps the old redirect '
        '(no dialog)', (tester) async {
      await start(tester);
      h.container.read(registerDraftProvider.notifier)
        ..start(UserRole.client)
        ..updatePhone(phone: _phone, termsAccepted: true);
      h.repo.verifyRegistrationCodeResult = const PhoneIdentityFailure(
        code: PhoneIdentityErrorCode.phoneAlreadyRegistered,
      );
      await h.pump(RouteNames.registerCode);

      await h.enterCodeAndConfirm('123456');

      expect(_key('social-exists-dialog'), findsNothing);
      expect(h.location, RouteNames.register);
    });
  });

  group('paused (D-dev2b, D-dev2c; AUTH-123)', () {
    testWidgets('paused on the SMS-code step: the draft survives; verify '
        're-runs Google EXACTLY once, then sends the NEW ticket', (
      tester,
    ) async {
      await start(tester);
      h.seedSignup(phoneProven: false);
      await h.pump(RouteNames.registerCode);
      _background();
      _foreground();
      expect(h.flowState.ticket, isNull);
      expect(h.flowState.isSignup, isTrue);
      expect(h.container.read(registerDraftProvider)?.phone, _phone);
      h.service.enqueue(googleCredential('tok-rerun'));
      h.repo.socialSignInResult = _freshSignup;

      await h.enterCodeAndConfirm('123456');

      expect(h.service.authenticateCalls, 1);
      expect(h.repo.socialSignInCalls.single.idToken, 'tok-rerun');
      expect(h.repo.verifyRegistrationCodeSocialTickets, <String?>['t-fresh']);
      expect(h.location, RouteNames.registerStep2);
    });

    testWidgets('re-auth cancelled → the same step, draft kept, NO verify '
        'call', (tester) async {
      await start(tester);
      h.seedSignup(phoneProven: false);
      await h.pump(RouteNames.registerCode);
      _background();
      _foreground();
      h.service.enqueue(const SocialSignInCancelled());

      await h.enterCodeAndConfirm('123456');

      expect(h.repo.verifyRegistrationCodeCalls, isEmpty);
      expect(h.location, RouteNames.registerCode);
      expect(h.flowState.isSignup, isTrue);
      expect(h.container.read(registerDraftProvider)?.phone, _phone);
    });

    testWidgets('re-auth ACCOUNT_EXISTS on the code step → link mode '
        '(isSignup false, the NEW ticket held) + dialog; «Увійти паролем» → '
        'login in link mode', (tester) async {
      await start(tester);
      h.seedSignup(phoneProven: false);
      await h.pump(RouteNames.registerCode);
      _background();
      _foreground();
      h.repo.socialSignInResult = _exists;

      await h.enterCodeAndConfirm(
        '123456',
        until: _key('social-exists-dialog'),
      );

      expect(h.repo.verifyRegistrationCodeCalls, isEmpty);
      expect(_key('social-exists-dialog'), findsOneWidget);
      expect(h.flowState.isLink, isTrue);
      expect(h.flowState.isSignup, isFalse);
      expect(h.flowState.ticket, 't-exists');

      await tester.tap(_key('social-exists-login'));
      await tester.pumpAndSettle();

      expect(h.location, RouteNames.login);
      expect(_key('login-link-banner'), findsOneWidget);
      expect(h.flowState.isLink, isTrue);
      expect(h.service.signOutCalls, 0);
    });

    testWidgets('re-auth ACCOUNT_EXISTS → «Скасувати» → abandon() (signOut '
        'ONCE) → login, not in link mode', (tester) async {
      await start(tester);
      h.seedSignup(phoneProven: false);
      await h.pump(RouteNames.registerCode);
      _background();
      _foreground();
      h.repo.socialSignInResult = _exists;

      await h.enterCodeAndConfirm(
        '123456',
        until: _key('social-exists-dialog'),
      );
      await tester.tap(_key('social-exists-cancel'));
      await tester.pumpAndSettle();

      expect(h.service.signOutCalls, 1);
      expect(h.flowState.isIdle, isTrue);
      expect(h.location, RouteNames.login);
      expect(_key('login-link-banner'), findsNothing);
    });

    testWidgets('re-auth ACCOUNT_EXISTS → «Забули пароль?» → login with '
        'forgot-password on top, still link mode', (tester) async {
      await start(tester);
      h.seedSignup(phoneProven: false);
      await h.pump(RouteNames.registerCode);
      _background();
      _foreground();
      h.repo.socialSignInResult = _exists;

      await h.enterCodeAndConfirm(
        '123456',
        until: _key('social-exists-dialog'),
      );
      await tester.tap(_key('social-exists-forgot'));
      await tester.pumpAndSettle();

      expect(_key('p-forgot'), findsOneWidget);
      expect(h.flowState.isLink, isTrue);
      expect(h.service.signOutCalls, 0);
    });

    testWidgets('re-auth SIGNED_IN on the code step → the signed-in path, '
        'draft dropped', (tester) async {
      await start(tester);
      h.seedSignup(phoneProven: false);
      await h.pump(RouteNames.registerCode);
      _background();
      _foreground();
      h.repo.meResult = _user();
      h.repo.socialSignInResult = SocialSignInResult.signedIn(
        user: _user(),
        tokens: _tokens,
      );

      await h.enterCodeAndConfirm('123456');

      expect(h.repo.verifyRegistrationCodeCalls, isEmpty);
      expect(h.container.read(registerDraftProvider), isNull);
      expect(h.flowState.isIdle, isTrue);
      expect(h.container.read(authProvider).value, isA<Authenticated>());
      expect(h.location, RouteNames.clientHome);
    });

    testWidgets('paused on the ROLE screen, then a role tap: STAYS social '
        '(3 dots, no password step) and abandon() is NOT called', (
      tester,
    ) async {
      await start(tester);
      h.flow.beginSignup(_signup);
      await h.pump(RouteNames.registerRole);
      _background();
      _foreground();
      expect(h.flowState.ticket, isNull);
      expect(h.flowState.isSignup, isTrue);

      await tester.tap(_key('role_client'));
      await tester.pumpAndSettle();
      await tester.tap(_key('role_continue'));
      await tester.pumpAndSettle();

      expect(h.location, RouteNames.register);
      expect(h.flowState.isSignup, isTrue);
      expect(h.service.signOutCalls, 0);
      expect(_dots(), 3);
      // Social mode: /register/password skips the password step.
      h.router.go(RouteNames.registerPassword);
      await tester.pumpAndSettle();
      expect(find.byType(RegisterPasswordScreen), findsNothing);
    });
  });

  group('role screen mode (D-dev2, D-dev2b)', () {
    testWidgets('an abandoned social flow followed by a plain role tap renders '
        'PASSWORD mode (4 dots, password step present)', (tester) async {
      await start(tester);
      h.flow.beginSignup(_signup);
      await h.flow.abandon();
      await h.pump(RouteNames.registerRole);

      await tester.tap(_key('role_client'));
      await tester.pumpAndSettle();
      await tester.tap(_key('role_continue'));
      await tester.pumpAndSettle();

      expect(h.location, RouteNames.register);
      expect(_dots(), 4);
      h.router.go(RouteNames.registerPassword);
      await tester.pumpAndSettle();
      expect(find.byType(RegisterPasswordScreen), findsOneWidget);
    });

    testWidgets('a link-mode leftover (isSignup false, ticket held) + a role '
        'tap → abandon() → password mode', (tester) async {
      await start(tester);
      h.flow.beginLink(_exists);
      await h.pump(RouteNames.registerRole);

      await tester.tap(_key('role_client'));
      await tester.pumpAndSettle();
      expect(h.flowState.isIdle, isTrue);
      expect(h.flowState.ticket, isNull);
      expect(h.service.signOutCalls, 1);
      await tester.tap(_key('role_continue'));
      await tester.pumpAndSettle();

      expect(_dots(), 4);
    });

    testWidgets('back out of the role screen in social mode clears the ticket '
        'and signs out ONCE', (tester) async {
      await start(tester);
      h.flow.beginSignup(_signup);
      await h.pump(RouteNames.registerRole);

      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded).first);
      await tester.pumpAndSettle();

      expect(h.flowState.isIdle, isTrue);
      expect(h.flowState.ticket, isNull);
      expect(h.service.signOutCalls, 1);
      expect(h.location, RouteNames.login);
    });

    testWidgets('a Google sign-up from the role screen clears a STALE draft '
        'password', (tester) async {
      await start(tester);
      h.container.read(registerDraftProvider.notifier)
        ..start(UserRole.client)
        ..updateStep1(
          email: 'a@b.com',
          password: 'Stale-Passw0rd!',
          confirmPassword: 'Stale-Passw0rd!',
        );
      h.flow.beginSignup(_signup);
      h.container.read(registerDraftProvider.notifier).start(UserRole.client);

      expect(h.container.read(registerDraftProvider)?.password, isEmpty);
      expect(h.container.read(registerDraftProvider)?.confirmPassword, isEmpty);
    });
  });

  group('leaving the shell (D5: every exit abandons)', () {
    testWidgets('step 1 «Увійдіть» link in social mode ends the social flow '
        '(no stale isSignup / ticket)', (tester) async {
      await start(tester);
      h.seedSignup(phoneProven: false);
      await h.pump(RouteNames.register);

      await tester.ensureVisible(_key('step1_login_link'));
      await tester.tap(_key('step1_login_link'));
      await tester.pumpAndSettle();

      expect(h.location, RouteNames.login);
      expect(h.flowState.isIdle, isTrue);
      expect(h.service.signOutCalls, 1);
    });
  });

  group('address step — the account is created here (D-dev3)', () {
    Future<void> pumpStep3(
      WidgetTester tester, {
      UserRole role = UserRole.client,
      Set<SocialProvider> enabled = const <SocialProvider>{},
    }) async {
      await start(tester, enabled: enabled);
      h.seedSignup(role: role, names: true);
      await h.pump(RouteNames.registerStep3);
    }

    testWidgets('CLIENT «Пропустити» → POST /auth/social/register ONCE with '
        'the draft, then /done and the flow ends', (tester) async {
      await pumpStep3(tester);
      h.repo.meResult = _user();

      await h.tapAddress('address_skip');

      expect(h.repo.socialRegisterCalls, hasLength(1));
      final Map<String, Object?> call = h.repo.socialRegisterCalls.single;
      expect(call['socialTicket'], 't-signup');
      expect(call['registrationTicket'], 'reg-ticket');
      expect(call['role'], UserRole.client);
      expect(call['firstName'], 'Олена');
      expect(call['lastName'], 'Коваль');
      expect(call['termsAccepted'], isTrue);
      expect(h.repo.registerCalls, isEmpty);
      expect(h.location, RouteNames.done);
      expect(h.flowState.isIdle, isTrue);
    });

    testWidgets('CLIENT «Далі» → POST /auth/social/register ONCE, then /done', (
      tester,
    ) async {
      await pumpStep3(tester);
      h.repo.meResult = _user();

      await h.tapAddress('address_submit');

      expect(h.repo.socialRegisterCalls, hasLength(1));
      expect(h.location, RouteNames.done);
    });

    testWidgets('SALON_OWNER submits the business name', (tester) async {
      await start(tester);
      h.seedSignup(role: UserRole.salonOwner, names: true);
      h.container
          .read(registerDraftProvider.notifier)
          .updateStep2(
            firstName: 'Олена',
            lastName: 'Коваль',
            salonName: 'Beauty Lab',
            phone: _phone,
          );
      await h.pump(RouteNames.registerStep3);
      h.repo.socialRegisterResult = (_user(role: UserRole.salonOwner), _tokens);

      // The owner's address validation blocks an empty form, so drive the
      // notifier exactly as step 3 does after validation.
      final SocialRegisterOutcome? out = await h.container
          .read(authProvider.notifier)
          .socialRegister(
            registrationTicket: 'reg-ticket',
            draftPhone: _phone,
            role: UserRole.salonOwner,
            firstName: 'Олена',
            lastName: 'Коваль',
            businessName: 'Beauty Lab',
            termsAccepted: true,
          );

      expect(out, isA<SocialRegisterSameAccount>());
      expect(h.repo.socialRegisterCalls.single['businessName'], 'Beauty Lab');
    });

    testWidgets('a non-ticket backend failure → stays on the step, flow and '
        'draft kept, no done', (tester) async {
      await pumpStep3(tester);
      h.repo.socialRegisterResult = const NetworkFailure();

      await h.tapAddress('address_skip');

      expect(h.location, RouteNames.registerStep3);
      expect(h.flowState.isSignup, isTrue);
      expect(
        h.container.read(registerDraftProvider)?.registrationTicket,
        'reg-ticket',
      );
    });

    testWidgets(
      'SOCIAL_TICKET_INVALID at submit → Google re-runs IN PLACE, the '
      'draft and the registration ticket are kept, ONE retry succeeds',
      (tester) async {
        await pumpStep3(tester);
        h.repo.meResult = _user();
        h.repo.socialRegisterResult = const SocialAuthFailure(
          code: SocialAuthErrorCode.ticketInvalid,
        );
        h.repo.socialSignInResult = _freshSignup;
        h.service
          ..enqueue(googleCredential('tok-rerun'))
          // Once Google is re-run the backend accepts the fresh ticket.
          ..onAuthenticate = () =>
              h.repo.socialRegisterResult = (_user(), _tokens);

        await h.tapAddress('address_skip');

        expect(h.service.authenticateCalls, 1);
        expect(h.repo.socialRegisterCalls, hasLength(2));
        expect(h.repo.socialRegisterCalls[0]['socialTicket'], 't-signup');
        expect(h.repo.socialRegisterCalls[1]['socialTicket'], 't-fresh');
        expect(
          h.repo.socialRegisterCalls[1]['registrationTicket'],
          'reg-ticket',
        );
        expect(h.repo.socialRegisterCalls[1]['firstName'], 'Олена');
        expect(h.location, RouteNames.done);
      },
    );

    final AppLocalizations l10n = lookupAppLocalizations(const Locale('uk'));

    /// The wizard was ended for good: sign-in, nothing left behind.
    void expectEndedOnLogin() {
      expect(h.location, RouteNames.login);
      expect(h.container.read(registerDraftProvider), isNull);
      expect(h.flowState.isIdle, isTrue);
      expect(h.service.signOutCalls, 1);
    }

    testWidgets('SOCIAL_TICKET_INVALID right after a FRESH ticket ends the '
        'sign-up: abandoned, draft wiped, message, sign-in screen', (
      tester,
    ) async {
      await pumpStep3(
        tester,
        enabled: const <SocialProvider>{SocialProvider.google},
      );
      h.repo.socialRegisterResult = const SocialAuthFailure(
        code: SocialAuthErrorCode.ticketInvalid,
      );
      h.repo.socialSignInResult = _freshSignup;
      h.service.enqueue(googleCredential('tok-rerun'));

      await h.tapAddress('address_skip');

      // One re-run, then the retry is rejected too: no second re-run.
      expect(h.service.authenticateCalls, 1);
      expect(h.repo.socialRegisterCalls, hasLength(2));
      expectEndedOnLogin();
      expect(find.text(l10n.socialErrTicketExpired('Google')), findsOneWidget);
      expect(_key('login-google'), findsOneWidget);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('M691 D3: 409 IDENTITY_IN_USE with no masked email ends the '
        'sign-up, no second sheet', (tester) async {
      await pumpStep3(tester);
      h.repo.socialRegisterResult = const SocialAuthFailure(
        code: SocialAuthErrorCode.identityInUse,
      );

      await h.tapAddress('address_skip');

      expect(h.repo.socialRegisterCalls, hasLength(1));
      expect(h.service.authenticateCalls, 0);
      expectEndedOnLogin();
      expect(find.text(l10n.socialErrFailed('Google')), findsOneWidget);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('M691 D3: the same refusal in an Apple sign-up names Apple', (
      tester,
    ) async {
      final FakeSocialSignInService apple = FakeSocialSignInService()
        ..fallback = const SocialCredential(
          provider: SocialProvider.apple,
          token: 'apple-id-token',
          rawNonce: 'raw',
        );
      await start(tester, apple: apple);
      // The exchange sets the flow's provider.
      await h.flow.exchange(provider: SocialProvider.apple);
      h.seedSignup(names: true);
      expect(h.flowState.provider, SocialProvider.apple);
      await h.pump(RouteNames.registerStep3);
      h.repo.socialRegisterResult = const SocialAuthFailure(
        code: SocialAuthErrorCode.identityInUse,
      );

      await h.tapAddress('address_skip');

      expect(h.location, RouteNames.login);
      expect(find.text(l10n.socialErrFailed('Apple')), findsOneWidget);
      expect(find.text(l10n.socialErrFailed('Google')), findsNothing);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('M691 D10: no leaving step 3 while it submits (arrow and '
        'system back), also during the retry', (tester) async {
      await pumpStep3(tester);
      final Completer<void> gate = Completer<void>();
      final Completer<void> sheet = Completer<void>();
      h.repo.socialRegisterHold = gate.future;
      h.repo.socialRegisterResult = const SocialAuthFailure(
        code: SocialAuthErrorCode.ticketInvalid,
      );
      h.repo.socialSignInResult = _freshSignup;
      h.service
        ..hold = sheet
        ..enqueue(googleCredential('tok-rerun'));

      Future<void> tryToLeave() async {
        await tester.tap(_key('auth_scaffold_back'));
        await tester.pump();
        // Handled by the screen: `false` would hand system back to Android,
        // which closes the app while the submit is in flight.
        expect(await h.router.routerDelegate.popRoute(), isTrue);
        // fixed-wait-ok: a pop, if one started, would finish within this.
        await tester.pump(const Duration(milliseconds: 400));
        expect(h.location, RouteNames.registerStep3);
        expect(find.byType(RegisterStep3Screen), findsOneWidget);
      }

      await tester.ensureVisible(_key('address_skip'));
      await tester.tap(_key('address_skip'));
      await tester.pump();
      await tryToLeave();
      expect(h.repo.socialRegisterCalls, hasLength(1));

      // The first answer is a refused ticket: the sheet re-runs, then retries.
      h.repo.socialRegisterHold = null;
      gate.complete();
      await tester.pump();
      await tryToLeave();

      h.repo.socialRegisterResult = const NetworkFailure();
      // The retry's answer: a network error, after which back works again.
      h.service.onAuthenticate = null;
      sheet.complete();
      await tester.pumpAndSettle();
      expect(h.repo.socialRegisterCalls, hasLength(2));
      expect(h.location, RouteNames.registerStep3);
      await pumpPastVelvetSnack(tester);

      await tester.tap(_key('auth_scaffold_back'));
      await tester.pumpAndSettle();
      expect(h.location, RouteNames.registerStep2);
    });

    for (final (String key, bool link) in <(String, bool)>[
      ('social-exists-login', true),
      ('social-exists-forgot', true),
      ('social-exists-cancel', false),
    ]) {
      testWidgets('M691 D12: the step 3 account-exists dialog, «$key», wipes '
          'the draft', (tester) async {
        await pumpStep3(tester);
        _background();
        _foreground();
        h.repo.socialSignInResult = _exists;

        await tester.ensureVisible(_key('address_skip'));
        await tester.tap(_key('address_skip'));
        await tester.pumpUntilFound(_key('social-exists-dialog'));
        await tester.tap(_key(key));
        await tester.pumpAndSettle();

        expect(h.container.read(registerDraftProvider), isNull);
        expect(h.flowState.isLink, link);
      });
    }

    testWidgets('a paused ticket drop before submit: Google re-runs once, '
        'then the register call carries the new ticket', (tester) async {
      await pumpStep3(tester);
      h.repo.meResult = _user();
      _background();
      _foreground();
      expect(h.flowState.ticket, isNull);
      h.repo.socialSignInResult = _freshSignup;
      h.service.enqueue(googleCredential('tok-rerun'));

      await h.tapAddress('address_skip');

      expect(h.service.authenticateCalls, 1);
      expect(h.repo.socialRegisterCalls.single['socialTicket'], 't-fresh');
      expect(h.location, RouteNames.done);
    });

    testWidgets('paused + re-auth cancelled → stays on the address step, '
        'draft kept, no register call', (tester) async {
      await pumpStep3(tester);
      _background();
      _foreground();
      h.service.enqueue(const SocialSignInCancelled());

      await h.tapAddress('address_skip');

      expect(h.repo.socialRegisterCalls, isEmpty);
      expect(h.location, RouteNames.registerStep3);
      expect(h.flowState.isSignup, isTrue);
    });

    testWidgets('paused + re-auth refused → the error, the address step and '
        'the draft kept, no register call (M698)', (tester) async {
      await pumpStep3(tester);
      _background();
      _foreground();
      h.service.enqueue(const SocialSignInFailed('refused'));

      await h.tapAddress('address_skip');

      expect(find.text(l10n.socialErrFailed('Google')), findsOneWidget);
      expect(h.repo.socialRegisterCalls, isEmpty);
      expect(h.location, RouteNames.registerStep3);
      expect(h.flowState.isSignup, isTrue);
      expect(h.container.read(registerDraftProvider), isNotNull);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('paused + re-auth ACCOUNT_EXISTS at submit → link mode + the '
        'account-exists dialog; «Увійти паролем» → link-mode login', (
      tester,
    ) async {
      await pumpStep3(tester);
      _background();
      _foreground();
      h.repo.socialSignInResult = _exists;

      await tester.ensureVisible(_key('address_skip'));
      await tester.tap(_key('address_skip'));
      await tester.pumpUntilFound(_key('social-exists-dialog'));

      expect(h.repo.socialRegisterCalls, isEmpty);
      expect(h.flowState.isLink, isTrue);
      expect(h.flowState.isSignup, isFalse);
      expect(h.flowState.ticket, 't-exists');

      await tester.tap(_key('social-exists-login'));
      await tester.pumpAndSettle();
      expect(h.location, RouteNames.login);
      expect(_key('login-link-banner'), findsOneWidget);
    });

    testWidgets('paused + re-auth SIGNED_IN at submit with a foreign account '
        '→ NO address save, draft reset, flow cleared, role home', (
      tester,
    ) async {
      await pumpStep3(tester);
      _background();
      _foreground();
      // /users/me answers a DIFFERENT phone than the draft's.
      h.repo.meResult = _user(phone: _otherPhone);
      h.repo.socialSignInResult = SocialSignInResult.signedIn(
        user: _user(phone: _otherPhone),
        tokens: _tokens,
      );

      await h.tapAddress('address_submit');

      expect(h.repo.socialRegisterCalls, isEmpty);
      expect(h.container.read(registerDraftProvider), isNull);
      expect(h.flowState.isIdle, isTrue);
      expect(h.service.signOutCalls, 0, reason: 'clear(), not abandon()');
      expect(h.location, RouteNames.clientHome);
    });

    testWidgets('paused + re-auth SIGNED_IN with the draft phone and role → '
        'the SAME account: /done', (tester) async {
      await pumpStep3(tester);
      _background();
      _foreground();
      h.repo.meResult = _user();
      h.repo.socialSignInResult = SocialSignInResult.signedIn(
        user: _user(phone: null),
        tokens: _tokens,
      );

      await h.tapAddress('address_skip');

      expect(h.repo.socialRegisterCalls, isEmpty);
      expect(h.location, RouteNames.done);
    });
  });
}
