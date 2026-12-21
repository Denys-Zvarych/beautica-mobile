// Phase 677 (D1) — «Вхід і безпека». Reached from the «Акаунт» page row by
// every role at `RouteNames.settingsSignInMethods`; hosts the shared
// [SignInMethodsSection] as its «Способи входу» group. M679 adds «Контакти».
//
// Screen chrome ported from the approved SocialSignIn preview
// (`SignInSecurityVariantC`): [SectionScaffold] + a section label.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';
import '../../../l10n/app_localizations.dart';
import '../../../routing/role_home.dart';
import '../../../routing/route_names.dart';
import '../../../shared/widgets/section_header.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/domain/social_provider.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../../master/presentation/widgets/section_scaffold.dart';
import 'sign_in_methods_section.dart';

class SignInSecurityScreen extends ConsumerWidget {
  const SignInSecurityScreen({super.key, this.unlinkProvider});

  /// D11 — opens this provider's unlink confirmation on arrival.
  final SocialProvider? unlinkProvider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
          Padding(
            padding: const EdgeInsets.only(
              left: VelvetSpacing.xs,
              bottom: VelvetSpacing.sm,
            ),
            child: SectionHeader(
              title: l10n.signInMethodsHeader,
              titleStyle: VelvetText.sectionLabel(),
            ),
          ),
          SignInMethodsSection(unlinkProvider: unlinkProvider),
        ],
      ),
    );
  }
}
