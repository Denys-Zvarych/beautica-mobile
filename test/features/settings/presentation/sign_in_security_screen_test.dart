// M679 (R-a, R-c, R-e, D3) — «Вхід і безпека»: the «Контакти» group (phone row,
// email row «Email») above «Способи входу», for every role.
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
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import '../../../helpers/fakes/fake_social_sign_in_service.dart';
import '../../../helpers/velvet_snack_matchers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/fakes/fake_social_providers.dart';
import '../../../helpers/pump_app.dart';

class _Auth extends AuthNotifier {
  _Auth(
    this.role, {
    this.email,
    this.emailVerified,
    this.hasPassword = true,
    this.managedBy = EmailManagedBy.none,
  });

  final EmailManagedBy managedBy;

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
      emailManagedBy: managedBy,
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
  EmailManagedBy managedBy = EmailManagedBy.none,
  List<LinkedIdentity> identities = const <LinkedIdentity>[_google],
  double width = 800,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final FakeAuthRepository repo = FakeAuthRepository()
    ..identitiesList = identities;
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
          managedBy: managedBy,
        ),
      ),
      socialSignInServiceProvider.overrideWithValue(FakeSocialSignInService()),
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
    testWidgets('$role: «Контакти» (phone, email, no hint) sits above '
        '«Способи входу»', (tester) async {
      await _pump(tester, role: role);
      final AppLocalizations l10n = _l10n(tester);

      final Finder contacts = find.text(l10n.contactsTitle);
      final Finder methods = find.text(l10n.signInMethodsHeader);
      expect(contacts, findsOneWidget);
      expect(methods, findsOneWidget);
      expect(find.byKey(const Key('row-contact-phone')), findsOneWidget);
      expect(find.byKey(const Key('row-notification-email')), findsOneWidget);
      expect(find.byKey(const Key('contacts-caption')), findsNothing);

      final double phoneY = tester
          .getTopLeft(find.byKey(const Key('row-contact-phone')))
          .dy;
      final double emailY = tester
          .getTopLeft(find.byKey(const Key('row-notification-email')))
          .dy;
      expect(tester.getTopLeft(contacts).dy, lessThan(phoneY));
      expect(phoneY, lessThan(emailY));
      expect(emailY, lessThan(tester.getTopLeft(methods).dy));
    });
  }

  testWidgets('the verified phone is shown', (tester) async {
    await _pump(tester);
    final AppLocalizations l10n = _l10n(tester);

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

  // ── M690 (D4 / D5 / D11) — the provider-managed «Email» row ──────────────

  const Key emailRow = Key('row-notification-email');
  User me({
    String? email = 'y@gmail.com',
    EmailManagedBy by = EmailManagedBy.google,
  }) => User(
    id: 'u1',
    role: UserRole.client,
    phoneNumber: '+380501234567',
    email: email,
    emailVerified: email != null,
    emailManagedBy: by,
  );
  Finder inRow(Finder f) =>
      find.descendant(of: find.byKey(emailRow), matching: f);
  void expectRow(String value, {required bool managed}) {
    expect(inRow(find.text(value)), findsOneWidget);
    expect(
      inRow(find.byIcon(Icons.chevron_right_rounded)),
      managed ? findsNothing : findsOneWidget,
    );
  }

  Future<FakeAuthRepository> managedPump(
    WidgetTester tester, {
    EmailManagedBy by = EmailManagedBy.google,
    String? email = 'y@gmail.com',
    List<LinkedIdentity> identities = const <LinkedIdentity>[_google],
  }) => _pump(
    tester,
    email: email,
    emailVerified: email != null,
    managedBy: by,
    identities: identities,
  );

  Future<void> passwordSubmit(WidgetTester tester) async {
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey<String>('step_up_password')),
        matching: find.byType(EditableText),
      ),
      'Beautica1',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('reauth-submit')));
    await tester.pumpAndSettle();
  }

  Future<void> linkGoogle(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('signin-methods-google-link')));
    await tester.pumpAndSettle();
    await passwordSubmit(tester);
  }

  Future<void> unlinkGoogle(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('signin-methods-google-unlink')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('unlink-confirm')));
    await tester.pumpAndSettle();
    await passwordSubmit(tester);
  }

  testWidgets('ADOPTED: the row shows the provider address, no chevron', (
    tester,
  ) async {
    final FakeAuthRepository repo = await _pump(
      tester,
      email: 'x@b.ua',
      emailVerified: true,
      identities: const <LinkedIdentity>[],
    );
    repo
      ..linkEmailOutcome = EmailOutcome.adopted
      ..meAfterLink = me();
    expectRow('x@b.ua', managed: false);
    await linkGoogle(tester);
    expectRow('y@gmail.com', managed: true);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('ADOPTED with no email yet: the row holds only «Email» and the '
      'provider address', (tester) async {
    final FakeAuthRepository repo = await _pump(
      tester,
      identities: const <LinkedIdentity>[],
    );
    repo
      ..linkEmailOutcome = EmailOutcome.adopted
      ..meAfterLink = me();
    final AppLocalizations l10n = _l10n(tester);
    expectRow(l10n.emailPromptAdd, managed: false);
    await linkGoogle(tester);
    expectRow('y@gmail.com', managed: true);
    expect(
      tester
          .widgetList<Text>(inRow(find.byType(Text)))
          .map((Text t) => t.data)
          .toSet(),
      <String>{l10n.settingsContactsEmailLabel, 'y@gmail.com'},
    );
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('ADOPTED on the address the account already has (CLAIMED): the '
      'adopted snack, the row turns managed', (tester) async {
    final FakeAuthRepository repo = await _pump(
      tester,
      email: 'y@gmail.com',
      emailVerified: true,
      identities: const <LinkedIdentity>[],
    );
    repo
      ..linkEmailOutcome = EmailOutcome.adopted
      ..meAfterLink = me();
    expectRow('y@gmail.com', managed: false);
    await linkGoogle(tester);
    expectVelvetSnack(
      _l10n(tester).signInLinkedEmailSnack('Google', 'o***@gmail.com'),
    );
    expectRow('y@gmail.com', managed: true);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('UNCHANGED: the row keeps the old address', (tester) async {
    final FakeAuthRepository repo = await _pump(
      tester,
      email: 'x@b.ua',
      emailVerified: true,
      identities: const <LinkedIdentity>[],
    );
    repo.meAfterLink = me();
    await linkGoogle(tester);
    expectRow('x@b.ua', managed: false);
    expect(repo.meCallCount, 0);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('ADOPTED with a failing me(): the row is left as it was', (
    tester,
  ) async {
    final FakeAuthRepository repo = await _pump(
      tester,
      email: 'x@b.ua',
      emailVerified: true,
      identities: const <LinkedIdentity>[],
    );
    repo
      ..linkEmailOutcome = EmailOutcome.adopted
      ..meResult = const NetworkFailure();
    await linkGoogle(tester);
    expectRow('x@b.ua', managed: false);
    expect(tester.takeException(), isNull);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('a lost link response (IDENTITY_ALREADY_LINKED) still refreshes '
      'the row', (tester) async {
    final FakeAuthRepository repo = await _pump(
      tester,
      email: 'x@b.ua',
      emailVerified: true,
      identities: const <LinkedIdentity>[],
    );
    repo
      ..linkGoogleFailure = const SocialAuthFailure(
        code: SocialAuthErrorCode.identityAlreadyLinked,
      )
      ..meResult = me();
    await linkGoogle(tester);
    expectRow('y@gmail.com', managed: true);
    await pumpPastVelvetSnack(tester);
  });

  for (final (EmailManagedBy by, String name) in <(EmailManagedBy, String)>[
    (EmailManagedBy.google, 'Google'),
    (EmailManagedBy.apple, 'Apple'),
  ]) {
    testWidgets('$name-managed tap: one forced re-read, the snack, no push', (
      tester,
    ) async {
      final FakeAuthRepository repo = await managedPump(tester, by: by);
      repo.meResult = me(by: by);
      final AppLocalizations l10n = _l10n(tester);
      await tester.tap(find.byKey(emailRow));
      await tester.pumpAndSettle();
      expect(
        l10n.emailManagedBySnack('Google'),
        'Щоб змінити email, '
        'відключіть Google',
      );
      expectVelvetSnack(l10n.emailManagedBySnack(name));
      expect(find.byKey(const Key('stub-email')), findsNothing);
      expect(repo.meCallCount, 1);
      await pumpPastVelvetSnack(tester);
    });
  }

  testWidgets('managed tap after an unlink elsewhere opens the email screen', (
    tester,
  ) async {
    final FakeAuthRepository repo = await managedPump(tester);
    repo.meResult = me(by: EmailManagedBy.none);
    await tester.tap(find.byKey(emailRow));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stub-email')), findsOneWidget);
    expect(find.byType(VelvetSnack), findsNothing);
  });

  testWidgets('managed tap with a failing me() → the cached provider snack', (
    tester,
  ) async {
    final FakeAuthRepository repo = await managedPump(tester);
    repo.meResult = const NetworkFailure();
    final AppLocalizations l10n = _l10n(tester);
    await tester.tap(find.byKey(emailRow));
    await tester.pumpAndSettle();
    expectVelvetSnack(l10n.emailManagedBySnack('Google'));
    expect(find.byKey(const Key('stub-email')), findsNothing);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('managed without a confirmed email reads «Додати» and opens the '
      'email screen', (tester) async {
    await managedPump(tester, email: null);
    expectRow(_l10n(tester).emailPromptAdd, managed: false);
    await tester.tap(find.byKey(emailRow));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stub-email')), findsOneWidget);
  });

  for (final String? own in <String?>['x@b.ua', null]) {
    testWidgets('unlink of the managing provider → "$own"', (tester) async {
      final FakeAuthRepository repo = await managedPump(tester);
      repo.meAfterUnlink = me(email: own, by: EmailManagedBy.none);
      expectRow('y@gmail.com', managed: true);
      await unlinkGoogle(tester);
      expectRow(own ?? _l10n(tester).emailPromptAdd, managed: false);
      await pumpPastVelvetSnack(tester);
    });
  }

  testWidgets('unlink of another provider leaves the row managed', (
    tester,
  ) async {
    final FakeAuthRepository repo = await managedPump(
      tester,
      by: EmailManagedBy.apple,
    );
    repo.meAfterUnlink = me(by: EmailManagedBy.apple);
    await unlinkGoogle(tester);
    expectRow('y@gmail.com', managed: true);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('semantics: a button with the label once and the hint; the '
      '«Додати» row has no hint', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await managedPump(tester);
    final AppLocalizations l10n = _l10n(tester);
    final SemanticsNode node = tester.getSemantics(find.byKey(emailRow));
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.hint, l10n.emailManagedBySnack('Google'));
    expect(l10n.settingsContactsEmailLabel.allMatches(node.label).length, 1);
    final SemanticsNode phone = tester.getSemantics(
      find.byKey(const Key('row-contact-phone')),
    );
    expect(l10n.phoneLabel.allMatches(phone.label).length, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await managedPump(tester, email: null);
    expect(tester.getSemantics(find.byKey(emailRow)).hint, isEmpty);
    handle.dispose();
  });

  for (final double scale in <double>[1, 1.3]) {
    testWidgets('D11: «Телефон» stays one line at 360 dp x$scale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(tester, width: 360);
      final Finder label = find.text(_l10n(tester).phoneLabel);
      final Finder number = find.text('+380 50 123 45 67');
      expect(tester.getSize(label).height, lessThan(24 * scale));
      if (scale == 1) {
        expect(
          tester.getCenter(number).dy,
          moreOrLessEquals(tester.getCenter(label).dy, epsilon: 2),
        );
      } else {
        expect(
          tester.getTopLeft(number).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(label).dy),
        );
      }
      expect(tester.takeException(), isNull);
    });
  }
}
