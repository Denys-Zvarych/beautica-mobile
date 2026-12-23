// Phase 676 (M675 D1.5) — «Акаунт уже існує»: the provider (Google / Apple) email (or, in the
// sign-up wizard, the verified phone — AUTH-E08) matches an existing password
// account. Chrome = the shipped confirm dialog (AlertDialog on `base`,
// `VelvetRadii.card`); three actions do not fit a TextButton bar, so the
// primary is the shipped [NeumorphicButton] and the two secondaries are links.
//
// Returns the user's choice; the caller owns the flow (link mode / forgot
// password / abandon). The masked target is display only.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/single_flight.dart';
import '../../../../core/theme/brand_colors.dart';
import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/theme/velvet_text.dart';
import '../../../../core/widgets/neumorphic.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../routing/route_names.dart';
import '../../domain/social_provider.dart';
import '../../state/register_draft_notifier.dart';
import '../social_flow_provider.dart';
import 'social_sign_in_button.dart';

/// What matched the existing account.
enum SocialExistsMatch { email, phone }

/// The dialog's outcomes.
enum SocialExistsChoice { signInWithPassword, forgotPassword, cancel }

/// Shows the dialog; a barrier / back dismissal counts as [cancel].
/// [target] is the already-masked email or phone.
Future<SocialExistsChoice> showSocialAccountExistsDialog(
  BuildContext context, {
  required SocialExistsMatch match,
  required String target,
  SocialProvider provider = SocialProvider.google,
}) async {
  final SocialExistsChoice? choice = await showDialog<SocialExistsChoice>(
    context: context,
    builder: (BuildContext ctx) => SocialAccountExistsDialog(
      match: match,
      target: target,
      provider: provider,
    ),
  );
  return choice ?? SocialExistsChoice.cancel;
}

/// D-dev2c — the single dialog-and-route helper for callers that ALREADY put
/// the flow in link mode (`beginLink` / `promoteToLink`, which keeps the ticket
/// and drops the sign-up draft): shows the dialog, then routes to the login
/// (link mode). «Забули пароль?» also opens the forgot-password screen on top;
/// Cancel calls `flow.abandon()` (one provider `signOut()`) before the login.
/// M691 (D12) — the sign-up [draft] is wiped after the navigation.
Future<void> showSocialAccountExistsAndRoute(
  BuildContext context, {
  required SocialFlow flow,
  required RegisterDraftNotifier draft,
  required SocialExistsMatch match,
  required String target,
}) async {
  final SocialExistsChoice choice = await showSocialAccountExistsDialog(
    context,
    match: match,
    target: target,
    provider: flow.provider,
  );
  // M691 (D12) — not awaited: `abandon` drops ticket and phase synchronously,
  // and a slow provider sign-out must not let the draft wipe be skipped.
  if (choice == SocialExistsChoice.cancel) unawaited(flow.abandon());
  if (!context.mounted) return;
  context.go(RouteNames.login);
  draft.reset();
  if (choice == SocialExistsChoice.forgotPassword) {
    unawaited(context.pushOnce(RouteNames.forgotPassword));
  }
}

class SocialAccountExistsDialog extends StatelessWidget {
  const SocialAccountExistsDialog({
    super.key,
    required this.match,
    required this.target,
    this.provider = SocialProvider.google,
  });

  final SocialProvider provider;
  final SocialExistsMatch match;
  final String target;

  /// Minimum tap height of the two link actions (a11y).
  static const double _linkMinHeight = 48;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String name = socialProviderName(l10n, provider);
    return AlertDialog(
      key: const ValueKey<String>('social-exists-dialog'),
      backgroundColor: BrandColors.base,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(VelvetRadii.card)),
      ),
      title: Text(l10n.socialExistsTitle, style: VelvetText.heading()),
      content: Text(
        match == SocialExistsMatch.email
            ? l10n.socialExistsBodyEmail(target, name)
            : l10n.socialExistsBodyPhone(target, name),
        style: VelvetText.body(),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        VelvetSpacing.lg,
        0,
        VelvetSpacing.lg,
        VelvetSpacing.md,
      ),
      actions: <Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            NeumorphicButton(
              key: const ValueKey<String>('social-exists-login'),
              label: l10n.socialExistsLogin,
              onPressed: () =>
                  context.pop(SocialExistsChoice.signInWithPassword),
            ),
            const SizedBox(height: VelvetSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                _link(
                  context,
                  'social-exists-cancel',
                  l10n.socialExistsCancel,
                  SocialExistsChoice.cancel,
                  VelvetText.link().copyWith(color: BrandColors.muted),
                ),
                _link(
                  context,
                  'social-exists-forgot',
                  l10n.loginForgotPassword,
                  SocialExistsChoice.forgotPassword,
                  VelvetText.link(),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _link(
    BuildContext context,
    String key,
    String label,
    SocialExistsChoice choice,
    TextStyle style,
  ) {
    return Semantics(
      button: true,
      child: InkWell(
        key: ValueKey<String>(key),
        borderRadius: BorderRadius.circular(VelvetRadii.field),
        onTap: () => context.pop(choice),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _linkMinHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.sm),
            child: Center(widthFactor: 1, child: Text(label, style: style)),
          ),
        ),
      ),
    );
  }
}
