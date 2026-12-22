// Phase 677 (D11, AUTH-118) — «Це не я — відключити»: the section opened with
// an unlink provider starts the unlink confirmation ONCE, only when that
// provider is linked and it is not the last sign-in method.
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/linked_identity.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/features/settings/presentation/sign_in_security_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/fakes/fake_social_providers.dart';
import '../../../helpers/fakes/fake_social_sign_in_service.dart';
import '../../../helpers/pump_app.dart';

class _Auth extends AuthNotifier {
  _Auth(this.hasPassword);
  final bool hasPassword;

  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(
      id: 'u1',
      email: 'a@b.ua',
      role: UserRole.client,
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
  required SocialProvider? unlink,
  List<LinkedIdentity> identities = const <LinkedIdentity>[_google],
  bool hasPassword = true,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final FakeAuthRepository repo = FakeAuthRepository()
    ..identitiesList = identities;
  await tester.pumpApp(
    SignInSecurityScreen(unlinkProvider: unlink),
    overrides: <Object>[
      authProvider.overrideWith(() => _Auth(hasPassword)),
      authRepositoryProvider.overrideWith((_) => repo),
      secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
      socialSignInServiceProvider.overrideWithValue(FakeSocialSignInService()),
      socialProvidersProvider.overrideWith(
        FakeSocialProviders.with_(<SocialProvider>{SocialProvider.google}),
      ),
    ],
  );
  await tester.pumpAndSettle();
  return repo;
}

final Finder _confirm = find.byKey(const Key('unlink-confirm'));

void main() {
  testWidgets('a linked provider opens the confirmation once', (tester) async {
    final FakeAuthRepository repo = await _pump(
      tester,
      unlink: SocialProvider.google,
    );
    expect(_confirm, findsOneWidget);
    // Nothing is unlinked without the user's confirmation + step-up.
    expect(repo.unlinkCalls, isEmpty);

    await tester.tap(find.byKey(const ValueKey<String>('unlink_cancel')));
    await tester.pumpAndSettle();
    expect(_confirm, findsNothing, reason: 'cancel does not reopen it');
  });

  testWidgets('no entry param: no sheet', (tester) async {
    await _pump(tester, unlink: null);
    expect(_confirm, findsNothing);
  });

  testWidgets('the provider is not linked (already removed): no sheet', (
    tester,
  ) async {
    await _pump(
      tester,
      unlink: SocialProvider.google,
      identities: const <LinkedIdentity>[],
    );
    expect(_confirm, findsNothing);
  });

  testWidgets(
    'it is the last sign-in method: no sheet, unlink disabled, no note',
    (tester) async {
      await _pump(tester, unlink: SocialProvider.google, hasPassword: false);
      expect(_confirm, findsNothing);
      expect(find.byKey(const Key('signin-methods-last-note')), findsNothing);
      final SettingsRow row = tester.widget(
        find.byKey(const Key('signin-methods-google-unlink')),
      );
      expect(row.enabled, isFalse);
    },
  );
}
