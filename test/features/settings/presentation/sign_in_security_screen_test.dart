// M679 (R-a, R-c, R-e, D3) — «Вхід і безпека»: the «Контакти» group (phone row,
// email row «Email», caption) above «Способи входу», for every role.
//
// The sign-in methods section itself is covered by
// `sign_in_methods_section_test.dart` / `sign_in_methods_unlink_entry_test.dart`.
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/contact_verify_args.dart';
import 'package:beautica_mobile/features/auth/domain/linked_identity.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/contact_verify_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/features/settings/presentation/sign_in_security_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/fakes/fake_social_providers.dart';
import '../../../helpers/pump_app.dart';

class _Auth extends AuthNotifier {
  _Auth(this.role, {this.email, this.emailVerified, this.hasPassword = true});

  final UserRole role;
  final String? email;
  final bool? emailVerified;
  final bool hasPassword;

  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(
      id: 'u1',
      email: email,
      role: role,
      phoneNumber: '+380501234567',
      emailVerified: emailVerified,
      hasPassword: hasPassword,
    ),
    accessToken: 'tok',
  );
}

const LinkedIdentity _google = LinkedIdentity(
  provider: SocialProvider.google,
  maskedEmail: 'o***@gmail.com',
);

Future<FakeAuthRepository> _pump(
  WidgetTester tester, {
  UserRole role = UserRole.client,
  String? email,
  bool? emailVerified,
  bool hasPassword = true,
  ScreenProtectionManager? protection,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final FakeAuthRepository repo = FakeAuthRepository()
    ..identitiesList = const <LinkedIdentity>[_google];
  final GoRouter router = GoRouter(
    initialLocation: RouteNames.settingsSignInMethods,
    routes: <RouteBase>[
      GoRoute(
        path: RouteNames.settingsSignInMethods,
        builder: (_, _) => const SignInSecurityScreen(),
      ),
      GoRoute(
        path: RouteNames.notificationEmail,
        builder: (_, _) =>
            const Scaffold(body: SizedBox(key: Key('stub-email'))),
      ),
      GoRoute(
        path: RouteNames.phoneChangeVerify,
        builder: (_, state) =>
            ContactVerifyScreen(args: state.extra! as ContactVerifyArgs),
      ),
    ],
  );
  await tester.pumpRoutedApp(
    router,
    overrides: <Object>[
      authProvider.overrideWith(
        () => _Auth(
          role,
          email: email,
          emailVerified: emailVerified,
          hasPassword: hasPassword,
        ),
      ),
      authRepositoryProvider.overrideWith((_) => repo),
      secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
      if (protection != null)
        screenProtectionProvider.overrideWithValue(protection),
      socialProvidersProvider.overrideWith(
        FakeSocialProviders.with_(<SocialProvider>{SocialProvider.google}),
      ),
    ],
  );
  await tester.pumpAndSettle();
  return repo;
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(SignInSecurityScreen)));

void main() {
  for (final UserRole role in <UserRole>[
    UserRole.client,
    UserRole.salonOwner,
    UserRole.salonAdmin,
    UserRole.salonMaster,
    UserRole.independentMaster,
  ]) {
    testWidgets('$role: «Контакти» (phone, email, caption) sits above '
        '«Способи входу»', (tester) async {
      await _pump(tester, role: role);
      final AppLocalizations l10n = _l10n(tester);

      final Finder contacts = find.text(l10n.contactsTitle);
      final Finder methods = find.text(l10n.signInMethodsHeader);
      expect(contacts, findsOneWidget);
      expect(methods, findsOneWidget);
      expect(find.byKey(const Key('row-contact-phone')), findsOneWidget);
      expect(find.byKey(const Key('row-notification-email')), findsOneWidget);
      expect(find.byKey(const Key('contacts-caption')), findsOneWidget);

      final double phoneY = tester
          .getTopLeft(find.byKey(const Key('row-contact-phone')))
          .dy;
      final double emailY = tester
          .getTopLeft(find.byKey(const Key('row-notification-email')))
          .dy;
      final double captionY = tester
          .getTopLeft(find.byKey(const Key('contacts-caption')))
          .dy;
      expect(tester.getTopLeft(contacts).dy, lessThan(phoneY));
      expect(phoneY, lessThan(emailY));
      expect(emailY, lessThan(captionY));
      expect(captionY, lessThan(tester.getTopLeft(methods).dy));
    });
  }

  testWidgets('the caption copy and the verified phone are shown', (
    tester,
  ) async {
    await _pump(tester);
    final AppLocalizations l10n = _l10n(tester);

    expect(find.text(l10n.settingsContactsCaption), findsOneWidget);
    expect(find.text(l10n.settingsContactsCaption), findsOneWidget);
    expect(find.text(l10n.phoneLabel), findsOneWidget);
    expect(find.text('+380 50 123 45 67'), findsOneWidget);
  });

  testWidgets('R-e: the email row reads «Email», not «Email для сповіщень»', (
    tester,
  ) async {
    await _pump(tester);
    final AppLocalizations l10n = _l10n(tester);

    final Finder row = find.byKey(const Key('row-notification-email'));
    expect(
      find.descendant(
        of: row,
        matching: find.text(l10n.settingsContactsEmailLabel),
      ),
      findsOneWidget,
    );
    expect(find.text(l10n.profileNotificationEmailTitle), findsNothing);
  });

  testWidgets('no confirmed email → «Додати»; confirmed → the address', (
    tester,
  ) async {
    await _pump(tester, email: 'o@beautica.ua', emailVerified: false);
    expect(find.text(_l10n(tester).emailPromptAdd), findsOneWidget);
  });

  testWidgets('a confirmed email is the row value', (tester) async {
    await _pump(tester, email: 'o@beautica.ua', emailVerified: true);
    final Finder row = find.byKey(const Key('row-notification-email'));
    expect(
      find.descendant(of: row, matching: find.text('o@beautica.ua')),
      findsOneWidget,
    );
  });

  testWidgets('holds screen protection while mounted, releases on dispose '
      '(phone + email are PII)', (tester) async {
    final ScreenProtectionManager manager = ScreenProtectionManager();
    await _pump(tester, protection: manager);
    expect(manager.acquirerCount, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(manager.acquirerCount, 0);
  });

  testWidgets('the email row opens the email flow', (tester) async {
    await _pump(tester);

    await tester.tap(find.byKey(const Key('row-notification-email')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('stub-email')), findsOneWidget);
  });

  testWidgets('the phone row opens the phone-change sheet', (tester) async {
    await _pump(tester);

    await tester.tap(find.byKey(const Key('row-contact-phone')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('field-phone')), findsOneWidget);
    expect(find.byKey(const Key('btn-phone-change-submit')), findsOneWidget);
  });

  testWidgets('a password account is asked for the current password on the '
      'code step', (tester) async {
    final FakeAuthRepository repo = await _pump(tester);

    await tester.tap(find.byKey(const Key('row-contact-phone')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('field-phone')),
      '067 000 11 22',
    );
    await tester.tap(find.byKey(const Key('btn-phone-change-submit')));
    await tester.pumpAndSettle();

    expect(repo.sendPhoneCodeCalls, <String>['+380670001122']);
    expect(
      find.byKey(const ValueKey<String>('phone_code_current_password')),
      findsOneWidget,
    );
  });

  testWidgets('a no-password account changes the phone through the step-up '
      '(no current-password field)', (tester) async {
    final FakeAuthRepository repo = await _pump(tester, hasPassword: false);

    await tester.tap(find.byKey(const Key('row-contact-phone')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('field-phone')),
      '067 000 11 22',
    );
    await tester.tap(find.byKey(const Key('btn-phone-change-submit')));
    await tester.pumpAndSettle();

    expect(repo.sendPhoneCodeCalls, <String>['+380670001122']);
    expect(
      find.byKey(const ValueKey<String>('phone_code_input')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('phone_code_current_password')),
      findsNothing,
    );
  });
}
