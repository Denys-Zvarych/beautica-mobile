// Phase 677 goldens — «Вхід і безпека» (the sign-in methods section + sheets).
//
//   • section states (360 dp x {1.0, 1.3}): password + no Google (link row),
//     password + Google (unlink row), Google-only (disabled unlink + the
//     last-method note), Google switched OFF with an identity still linked
//     (AUTH-119: link hidden, unlink shown), loading skeleton, error + retry.
//     Every state carries the disabled Apple «Незабаром» row (D12).
//   • ReauthSheet in BOTH modes (password / Google) and the unlink
//     confirmation (360 dp x 1.0).
//
// The baselines are a DRIFT GUARD, not acceptance — the design is accepted
// against `docs/signup-designs/SocialSignIn/`. Copy comes from the generated
// l10n inside the widgets; fixtures carry only data (a masked address).
//
// SEED / REFRESH: `flutter test --update-goldens
// test/golden/settings_sign_in_methods_golden_test.dart`.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/linked_identity.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/reauth_sheet.dart';
import 'package:beautica_mobile/features/settings/presentation/identities_provider.dart';
import 'package:beautica_mobile/features/settings/presentation/sign_in_methods_section.dart';
import 'package:beautica_mobile/features/settings/presentation/unlink_confirm_sheet.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;

import '../helpers/fakes/fake_auth_repository.dart';
import '../helpers/fakes/fake_notification_repository.dart' show FixedRoleAuth;
import '../helpers/fakes/fake_social_providers.dart';
import 'helpers/golden_pump.dart';

const double _kWidth = 360;
const double _kSectionHeight = 420;

const LinkedIdentity _google = LinkedIdentity(
  provider: SocialProvider.google,
  maskedEmail: 'o***@gmail.com',
);

/// The section on the page ground, at the page's own gutter.
Widget _section() => const ColoredBox(
  color: BrandColors.base,
  child: Padding(
    padding: EdgeInsets.all(16),
    child: SingleChildScrollView(child: SignInMethodsSection()),
  ),
);

List<Object> _overrides({
  required bool hasPassword,
  required Future<List<LinkedIdentity>> Function() identities,
  Set<SocialProvider> enabled = const <SocialProvider>{SocialProvider.google},
}) => <Object>[
  authProvider.overrideWith(
    () => FixedRoleAuth(UserRole.client, hasPassword: hasPassword),
  ),
  identitiesProvider.overrideWith((Ref _) => identities()),
  socialProvidersProvider.overrideWith(FakeSocialProviders.with_(enabled)),
];

/// The step-up sheet for «відключити Google» (purpose from the l10n).
Widget _reauth({required bool hasPassword, SocialProvider? provider}) =>
    Builder(
      builder: (BuildContext context) => ReauthSheet(
        hasPassword: hasPassword,
        provider: provider,
        purpose: AppLocalizations.of(context).reauthPurposeUnlink('Google'),
        linkedMaskedEmail: 'o***@gmail.com',
        onSubmit: (_) async {},
      ),
    );

void main() {
  for (final double scale in kGoldenTextScales) {
    final String sfx = widthScaleSuffix(_kWidth, scale);
    void section(
      String name,
      String file,
      List<Object> overrides, {
      bool settle = true,
    }) => goldenTest(
      'sign-in methods — $name ${_kWidth.toInt()}dp x$scale',
      fileName: 'sign_in_methods_${file}_$sfx',
      constraints: BoxConstraints.tight(const Size(_kWidth, _kSectionHeight)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(
        width: _kWidth,
        overrides: overrides,
        settle: settle,
      ),
      builder: _section,
    );

    section(
      'password, no Google (link)',
      'password_no_google',
      _overrides(
        hasPassword: true,
        identities: () async => const <LinkedIdentity>[],
      ),
    );
    section(
      'password + Google (unlink)',
      'password_google',
      _overrides(
        hasPassword: true,
        identities: () async => const <LinkedIdentity>[_google],
      ),
    );
    section(
      'Google-only (disabled unlink + last-method note)',
      'google_only_last_method',
      _overrides(
        hasPassword: false,
        identities: () async => const <LinkedIdentity>[_google],
      ),
    );
    section(
      'Google switched off, identity linked (unlink only)',
      'google_off_linked',
      _overrides(
        hasPassword: true,
        enabled: const <SocialProvider>{},
        identities: () async => const <LinkedIdentity>[_google],
      ),
    );
    section(
      'loading',
      'loading',
      _overrides(
        hasPassword: true,
        identities: () => Completer<List<LinkedIdentity>>().future,
      ),
    );
    section(
      'error + retry',
      'error',
      _overrides(
        hasPassword: true,
        identities: () async => throw const ServerFailure(statusCode: 403),
      ),
    );
  }

  Widget sheet(Widget child) =>
      Align(alignment: Alignment.bottomCenter, child: child);

  goldenTest(
    'step-up sheet — password mode',
    fileName: 'sign_in_methods_reauth_password',
    constraints: BoxConstraints.tight(const Size(_kWidth, kGoldenHeight)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(width: _kWidth),
    builder: () => sheet(_reauth(hasPassword: true)),
  );

  goldenTest(
    'step-up sheet — Google mode',
    fileName: 'sign_in_methods_reauth_google',
    constraints: BoxConstraints.tight(const Size(_kWidth, kGoldenHeight)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(width: _kWidth),
    builder: () =>
        sheet(_reauth(hasPassword: false, provider: SocialProvider.google)),
  );

  // M678 — the Google-mode sheet when the linked-identities read FAILED: the
  // error banner and the «Спробувати ще раз» retry, the provider button inert
  // (never a silent Google default). `provider` is null so the sheet reads.
  goldenTest(
    'step-up sheet — identities read failed (banner + retry)',
    fileName: 'sign_in_methods_reauth_read_failed',
    constraints: BoxConstraints.tight(const Size(_kWidth, kGoldenHeight)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(
      width: _kWidth,
      overrides: <Object>[
        authRepositoryProvider.overrideWith(
          (Ref _) =>
              FakeAuthRepository()
                ..identitiesResult = const ServerFailure(statusCode: 500),
        ),
      ],
    ),
    builder: () => sheet(_reauth(hasPassword: false)),
  );

  // M678 (AUTH-D33, MS-Q2) — Android + Apple-only account with no password: no
  // Apple flow exists here, so the sheet shows the info line + «Створити пароль».
  goldenTest(
    'step-up sheet — Android Apple-only (create password)',
    fileName: 'sign_in_methods_reauth_apple_create_password',
    constraints: BoxConstraints.tight(const Size(_kWidth, kGoldenHeight)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(width: _kWidth),
    builder: () =>
        sheet(_reauth(hasPassword: false, provider: SocialProvider.apple)),
  );

  goldenTest(
    'unlink confirmation',
    fileName: 'sign_in_methods_unlink_confirm',
    constraints: BoxConstraints.tight(const Size(_kWidth, kGoldenHeight)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(width: _kWidth),
    builder: () => sheet(
      const UnlinkConfirmSheet(
        providerName: 'Google',
        maskedEmail: 'o***@gmail.com',
      ),
    ),
  );
}
