// Phase 676 — goldens for the Google sign-in surfaces.
//
// Two widths (360 / 414 dp) per surface: the button states, the row (with and
// without divider), the link-mode banner, the error banners, the account
// exists dialog, invite accept with Google, the social sign-up steps, and the
// login screen with / without the Google row (and with a provider error),
// and role choice in password mode. Social
// providers are faked; no network.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/invite_details.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/accept_invite_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/login_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/register_step_1_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/register_step_2_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/register_step_3_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/role_selection_screen.dart';
import 'package:beautica_mobile/features/auth/presentation/social_flow_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_account_exists_dialog.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_chosen_card.dart';
import 'package:beautica_mobile/features/settings/presentation/unlink_confirm_sheet.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_error_banner.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_link_banner.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/social_sign_in_button.dart';
import 'package:beautica_mobile/features/auth/state/accept_invite_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes/fake_auth_repository.dart';
import '../helpers/fakes/fake_secure_storage.dart';
import '../helpers/fakes/fake_social_providers.dart';
import '../helpers/fakes/fake_social_sign_in_service.dart';
import 'helpers/golden_pump.dart';

class _IdleAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.unauthenticated();
}

/// A social sign-up in progress (the wizard's social mode).
class _SignupFlow extends SocialFlow {
  @override
  SocialFlowState build() => const SocialFlowState(
    phase: SocialFlowPhase.signup,
    ticket: 't-signup',
    firstName: 'Олена',
    lastName: 'Коваль',
    maskedEmail: 'o***@gmail.com',
  );
}

const String _inviteToken = 'golden-invite';

class _Invite extends AcceptInviteNotifier {
  @override
  Future<InviteDetails> build(String token) async => InviteDetails(
    phoneMasked: '+380 •• ••• •• 45',
    salonName: 'Salon Lumière',
    role: UserRole.salonMaster,
    expiresAt: DateTime(2030),
  );
}

const List<double> _widths = <double>[360, 414];

List<Object> _overrides({bool google = true}) => <Object>[
  authProvider.overrideWith(_IdleAuthNotifier.new),
  authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
  secureStorageProvider.overrideWithValue(FakeSecureStorage()),
  socialProvidersProvider.overrideWith(
    FakeSocialProviders.with_(
      google ? const <SocialProvider>{SocialProvider.google} : const {},
    ),
  ),
];

Widget _pad(Widget child) => Scaffold(
  body: SafeArea(
    child: Padding(padding: const EdgeInsets.all(20), child: child),
  ),
);

void _surface(
  String name,
  Widget Function() builder, {
  bool settle = true,
  bool google = true,
  double textScale = 1.0,
  List<Object> extra = const <Object>[],
}) {
  for (final double width in _widths) {
    goldenTest(
      '$name ${width.toInt()}dp',
      fileName: 'social_${name}_${width.toInt()}',
      textScaleFactor: textScale,
      constraints: BoxConstraints.tight(Size(width, kGoldenHeight)),
      pumpWidget: goldenPumpWidget(
        overrides: <Object>[
          ..._overrides(google: google),
          ...extra,
        ],
        width: width,
        settle: settle,
      ),
      pumpBeforeTest: settle ? onlyPumpAndSettle : pumpOnce,
      builder: builder,
    );
  }
}

/// Invite accept on the details step with Google live; walks the phone and SMS
/// code steps first, then (when [chosen]) picks the Google account.
void _inviteSurface(String name, {bool chosen = false}) {
  for (final double width in _widths) {
    goldenTest(
      '$name ${width.toInt()}dp',
      fileName: 'social_${name}_${width.toInt()}',
      constraints: BoxConstraints.tight(Size(width, kGoldenHeight)),
      pumpWidget: goldenPumpWidget(
        overrides: <Object>[
          authProvider.overrideWith(_IdleAuthNotifier.new),
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository()
              ..socialSignInResult = const SocialSignupRequired(
                ticket: 't-invite',
                firstName: 'Олена',
                lastName: 'Коваль',
                maskedEmail: 'o***@gmail.com',
              ),
          ),
          secureStorageProvider.overrideWithValue(FakeSecureStorage()),
          socialProvidersProvider.overrideWith(
            FakeSocialProviders.with_(const <SocialProvider>{
              SocialProvider.google,
            }),
          ),
          socialSignInServiceProvider.overrideWithValue(
            FakeSocialSignInService(),
          ),
          acceptInviteProvider(_inviteToken).overrideWith(_Invite.new),
        ],
        width: width,
      ),
      pumpBeforeTest: (WidgetTester tester) async {
        Future<void> tapKey(String key) async {
          final Finder f = find.byKey(ValueKey<String>(key));
          await tester.ensureVisible(f);
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        await tester.enterText(
          find.byKey(const ValueKey<String>('invite_phone')),
          '0671234545',
        );
        await tester.pump();
        await tapKey('invite_send_code');
        await tester.enterText(
          find.byKey(const ValueKey<String>('phone_code_input')),
          '123456',
        );
        await tester.pump();
        await tapKey('phone_code_submit');
        if (chosen) await tapKey('invite-google');
        expect(
          find.byKey(
            ValueKey<String>(chosen ? 'invite-google-chosen' : 'invite-google'),
          ),
          findsOneWidget,
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      },
      builder: () => const AcceptInviteScreen(token: _inviteToken),
    );
  }
}

/// M691 — the login screen after a failed Google tap: `_surface` cannot tap.
void _loginErrorSurface() {
  const double width = 360;
  goldenTest(
    'login_error ${width.toInt()}dp',
    fileName: 'social_login_error_${width.toInt()}',
    constraints: BoxConstraints.tight(const Size(width, kGoldenHeight)),
    pumpWidget: goldenPumpWidget(
      overrides: <Object>[
        ..._overrides(),
        socialSignInServiceProvider.overrideWithValue(
          FakeSocialSignInService()..enqueue(const SocialSignInUnavailable()),
        ),
      ],
      width: width,
    ),
    pumpBeforeTest: (WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('login-google')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('social_error_banner')),
        findsOneWidget,
      );
    },
    builder: () => const LoginScreen(),
  );
}

void main() {
  _surface(
    'button_states',
    () => _pad(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SocialSignInButton(provider: SocialProvider.google, onPressed: () {}),
          const SizedBox(height: 12),
          SocialSignInButton(
            provider: SocialProvider.google,
            onPressed: () {},
            loading: true,
          ),
          const SizedBox(height: 12),
          SocialSignInButton(
            provider: SocialProvider.apple,
            onPressed: () {},
            comingSoon: true,
          ),
        ],
      ),
    ),
    settle: false,
  );

  _surface('row_with_divider', () => _pad(SocialSignInRow(onGoogle: () {})));

  _surface(
    'row_no_divider',
    () => _pad(SocialSignInRow(onGoogle: () {}, showDivider: false)),
  );

  _surface(
    'link_banner',
    () =>
        _pad(SocialLinkBanner(maskedEmail: 'o***@gmail.com', onCancel: () {})),
  );

  _surface(
    'error_banners',
    () => _pad(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SocialErrorBanner(failure: const NetworkFailure(), onRetry: () {}),
          const SizedBox(height: 12),
          const SocialErrorBanner(
            failure: SocialAuthFailure(
              code: SocialAuthErrorCode.deviceUnavailable,
            ),
          ),
          const SizedBox(height: 12),
          SocialErrorBanner(
            failure: const SocialAuthFailure(
              code: SocialAuthErrorCode.ticketInvalid,
            ),
            onRetry: () {},
          ),
          const SizedBox(height: 12),
          const SocialErrorBanner(
            failure: SocialAuthFailure(
              code: SocialAuthErrorCode.providerDisabled,
            ),
          ),
        ],
      ),
    ),
  );

  _surface(
    'exists_dialog_email',
    () => const Scaffold(
      body: Center(
        child: SocialAccountExistsDialog(
          match: SocialExistsMatch.email,
          target: 'o***@gmail.com',
        ),
      ),
    ),
  );

  _surface(
    'exists_dialog_phone',
    () => const Scaffold(
      body: Center(
        child: SocialAccountExistsDialog(
          match: SocialExistsMatch.phone,
          target: '+380 •• ••• •• 33',
        ),
      ),
    ),
  );

  // M688 (M-Q12) — existing UI that had no golden.
  _surface(
    'chosen_cards',
    () => _pad(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SocialChosenCard(maskedEmail: 'o***@gmail.com', onCancel: () {}),
          const SizedBox(height: 12),
          SocialChosenCard(
            provider: SocialProvider.apple,
            maskedEmail: 'o***@icloud.com',
            onCancel: () {},
          ),
        ],
      ),
    ),
  );

  _surface(
    'apple_live',
    () => _pad(
      SocialSignInButton(provider: SocialProvider.apple, onPressed: () {}),
    ),
  );

  _surface(
    'apple_unlink_confirm',
    () => const Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: UnlinkConfirmSheet(
          providerName: 'Apple',
          maskedEmail: 'o***@icloud.com',
          provider: SocialProvider.apple,
        ),
      ),
    ),
  );

  _surface(
    'row_text_scale_13',
    () => _pad(SocialSignInRow(onGoogle: () {})),
    textScale: 1.3,
  );

  _inviteSurface('invite_with_google');
  _inviteSurface('invite_google_chosen', chosen: true);

  // The social sign-up wizard, step by step.
  for (final (String step, Widget Function() screen)
      in <(String, Widget Function())>[
        ('role', () => const RoleSelectionScreen()),
        ('step_1', () => const RegisterStep1Screen()),
        ('step_2', () => const RegisterStep2Screen()),
        ('step_3', () => const RegisterStep3Screen()),
      ]) {
    _surface(
      'signup_$step',
      screen,
      extra: <Object>[socialFlowProvider.overrideWith(_SignupFlow.new)],
    );
  }

  _surface('login_with_google', () => const LoginScreen());
  _surface('login_without_google', () => const LoginScreen(), google: false);
  _loginErrorSurface();

  // M691 (D6) — role choice in password mode: no provider row.
  _surface('role_select', () => const RoleSelectionScreen());
}
