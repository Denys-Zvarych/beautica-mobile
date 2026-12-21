// Phase 677 (D1) — «Вхід і безпека». Reached from the «Акаунт» page row by
// every role at `RouteNames.settingsSignInMethods`; hosts the shared
// [SignInMethodsSection] as its «Способи входу» group. M679 adds the «Контакти»
// group above it: the verified phone ([ContactPhoneRow]), the contact email
// ([NotificationEmailSettingsRow], row label «Email», R-e) and the caption.
//
// Screen chrome ported from the approved SocialSignIn preview
// (`SignInSecurityVariantC`): [SectionScaffold] + two section labels.
//
// PII (phone, email): holds the ref-counted screenshot / app-switcher guard,
// as the retired «Контакти» screens and the hubs did.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/security/screen_protection.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';
import '../../../l10n/app_localizations.dart';
import '../../../routing/role_home.dart';
import '../../../routing/route_names.dart';
import '../../../shared/widgets/section_header.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/domain/social_provider.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../../auth/presentation/widgets/email_prompts.dart';
import '../../master/presentation/widgets/section_scaffold.dart';
import 'sign_in_methods_section.dart';
import 'widgets/contact_phone_row.dart';

class SignInSecurityScreen extends ConsumerStatefulWidget {
  const SignInSecurityScreen({super.key, this.unlinkProvider});

  /// D11 — opens this provider's unlink confirmation on arrival.
  final SocialProvider? unlinkProvider;

  @override
  ConsumerState<SignInSecurityScreen> createState() =>
      _SignInSecurityScreenState();
}

class _SignInSecurityScreenState extends ConsumerState<SignInSecurityScreen> {
  // Captured in initState so dispose() never touches `ref` (Riverpod 3.x
  // throws there).
  late final ScreenProtectionManager _screenProtection;

  @override
  void initState() {
    super.initState();
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
  }

  @override
  void dispose() {
    _screenProtection.release();
    super.dispose();
  }

  Widget _header(String title) => Padding(
    padding: const EdgeInsets.only(
      left: VelvetSpacing.xs,
      bottom: VelvetSpacing.sm,
    ),
    child: SectionHeader(title: title, titleStyle: VelvetText.sectionLabel()),
  );

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return SectionScaffold(
      title: l10n.signInSecurityTitle,
      backKey: const Key('btn-back-sign-in-security'),
      backSemanticLabel: l10n.masterCancelButton,
      onBack: () {
        if (context.canPop()) {
          context.pop();
          return;
        }
        final AuthSession? s = ref.read(authProvider).value;
        context.go(
          s is Authenticated ? roleHomePath(s.user.role) : RouteNames.login,
        );
      },
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _header(l10n.contactsTitle),
          const ContactPhoneRow(),
          const SizedBox(height: VelvetSpacing.md),
          const NotificationEmailSettingsRow(),
          const SizedBox(height: VelvetSpacing.sm),
          Padding(
            padding: const EdgeInsets.only(left: VelvetSpacing.xs),
            child: Text(
              l10n.settingsContactsCaption,
              key: const Key('contacts-caption'),
              style: VelvetText.feedbackMutedSm,
            ),
          ),
          const SizedBox(height: VelvetSpacing.lg),
          _header(l10n.signInMethodsHeader),
          SignInMethodsSection(unlinkProvider: widget.unlinkProvider),
        ],
      ),
    );
  }
}
