// M679 — «Вхід і безпека» with BOTH groups: «Контакти» (phone row, the «Email»
// row, caption) above «Способи входу». Baselines are a DRIFT GUARD; the design
// is accepted against `docs/signup-designs/SocialSignIn/` (option C). The row
// label «Email» is the user's copy step (R-e), not the preview's longer label.
//
// States: email confirmed; no email («Додати»); no-password (Google-only)
// account. Copy comes from the generated l10n inside the widgets.
//
// SEED / REFRESH: `flutter test --update-goldens
// test/golden/sign_in_security_screen_golden_test.dart`.

import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/linked_identity.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/features/settings/presentation/identities_provider.dart';
import 'package:beautica_mobile/features/settings/presentation/sign_in_security_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;

import '../helpers/fakes/fake_social_providers.dart';
import 'helpers/golden_pump.dart';

const double _kWidth = 360;

const LinkedIdentity _google = LinkedIdentity(
  provider: SocialProvider.google,
  maskedEmail: 'o***@gmail.com',
);

class _Auth extends AuthNotifier {
  _Auth({
    this.email,
    this.emailVerified,
    this.hasPassword = true,
    this.managedBy = EmailManagedBy.none,
  });

  final EmailManagedBy managedBy;

  final String? email;
  final bool? emailVerified;
  final bool hasPassword;

  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(
      id: 'u1',
      email: email,
      role: UserRole.client,
      phoneNumber: '+380501234567',
      emailVerified: emailVerified,
      hasPassword: hasPassword,
      emailManagedBy: managedBy,
    ),
    accessToken: 'tok',
  );
}

List<Object> _overrides(
  _Auth Function() auth, {
  required List<LinkedIdentity> identities,
}) => <Object>[
  authProvider.overrideWith(auth),
  identitiesProvider.overrideWith((Ref _) async => identities),
  socialProvidersProvider.overrideWith(
    FakeSocialProviders.with_(<SocialProvider>{SocialProvider.google}),
  ),
];

void main() {
  for (final double scale in kGoldenTextScales) {
    final String sfx = widthScaleSuffix(_kWidth, scale);
    void screen(String name, String file, List<Object> overrides) => goldenTest(
      'sign-in & security — $name ${_kWidth.toInt()}dp x$scale',
      fileName: 'sign_in_security_${file}_$sfx',
      constraints: BoxConstraints.tight(const Size(_kWidth, kGoldenHeight)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(width: _kWidth, overrides: overrides),
      builder: () => const SignInSecurityScreen(),
    );

    screen(
      'email confirmed, password + Google',
      'email_confirmed',
      _overrides(
        () => _Auth(email: 'olena@beautica.ua', emailVerified: true),
        identities: const <LinkedIdentity>[_google],
      ),
    );
    screen(
      'no email («Додати»)',
      'no_email',
      _overrides(_Auth.new, identities: const <LinkedIdentity>[]),
    );
    screen(
      'no-password (Google-only) account',
      'no_password',
      _overrides(
        () => _Auth(
          email: 'olena@beautica.ua',
          emailVerified: true,
          hasPassword: false,
        ),
        identities: const <LinkedIdentity>[_google],
      ),
    );
    // M690 (D5) — the provider owns the «Email» row: no chevron.
    screen(
      'Google-managed email',
      'managed_google',
      _overrides(
        () => _Auth(
          email: 'olena@gmail.com',
          emailVerified: true,
          managedBy: EmailManagedBy.google,
        ),
        identities: const <LinkedIdentity>[_google],
      ),
    );
    screen(
      'Apple-managed relay email',
      'managed_apple',
      _overrides(
        () => _Auth(
          email: 'olena7@privaterelay.appleid.com',
          emailVerified: true,
          managedBy: EmailManagedBy.apple,
        ),
        identities: const <LinkedIdentity>[
          LinkedIdentity(
            provider: SocialProvider.apple,
            maskedEmail: 'o***@privaterelay.appleid.com',
          ),
        ],
      ),
    );
  }
}
