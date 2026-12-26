// Phase 676 (M675 D1.8) — a social sign-in failure shown as the shipped
// [VelvetBanner] directly above the social row. The copy is the mapped l10n
// string of the typed [SocialAuthFailure] / [NetworkFailure] — NEVER the server
// `message` or exception text (D10). A dismissed sheet is silent (no banner).

import 'package:flutter/material.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/brand_colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/velvet_banner.dart';
import 'social_sign_in_button.dart' show socialProviderName;

/// The banner for [failure]; `null` when it is silent (cancelled).
class SocialErrorBanner extends StatelessWidget {
  const SocialErrorBanner({
    super.key,
    required this.failure,
    this.onRetry,
    this.shortProviderCopy = false,
  });

  /// M688 (D5) — every screen but login: a disabled provider shows the short
  /// «зараз недоступний» copy (no password advice).
  final bool shortProviderCopy;

  final Failure failure;

  /// The retry action (re-runs the provider sheet for a fresh token — a used
  /// ID token is never resent, D6). Shown for transport / ticket errors only.
  final VoidCallback? onRetry;

  /// `true` when [failure] should render nothing.
  static bool isSilent(Failure failure) =>
      failure is SocialAuthFailure && failure.isSilent;

  bool get _retryable =>
      failure is NetworkFailure ||
      (failure is SocialAuthFailure &&
          (failure as SocialAuthFailure).code ==
              SocialAuthErrorCode.ticketInvalid);

  IconData get _icon {
    final Failure f = failure;
    if (f is NetworkFailure) return Icons.wifi_off_rounded;
    if (f is SocialAuthFailure) {
      return switch (f.code) {
        SocialAuthErrorCode.deviceUnavailable => Icons.phonelink_erase_rounded,
        SocialAuthErrorCode.ticketInvalid => Icons.timer_off_outlined,
        SocialAuthErrorCode.providerDisabled ||
        SocialAuthErrorCode.providerUnavailable ||
        SocialAuthErrorCode.rateLimited => Icons.info_outline_rounded,
        _ => Icons.error_outline_rounded,
      };
    }
    return Icons.error_outline_rounded;
  }

  Color get _color {
    final Failure f = failure;
    final bool soft =
        f is SocialAuthFailure &&
        (f.code == SocialAuthErrorCode.providerDisabled ||
            f.code == SocialAuthErrorCode.providerUnavailable ||
            f.code == SocialAuthErrorCode.rateLimited);
    return soft ? BrandColors.accent : BrandColors.error;
  }

  String _message(BuildContext context, AppLocalizations l10n) {
    final Failure f = failure;
    if (shortProviderCopy &&
        f is SocialAuthFailure &&
        f.code == SocialAuthErrorCode.providerDisabled) {
      return l10n.socialProviderUnavailableShort(
        socialProviderName(l10n, f.provider),
      );
    }
    return f.userMessage(context);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return VelvetBanner(
      key: const ValueKey<String>('social_error_banner'),
      icon: _icon,
      color: _color,
      message: _message(context, l10n),
      actionLabel: _retryable && onRetry != null ? l10n.socialErrRetry : null,
      onAction: _retryable ? onRetry : null,
    );
  }
}
