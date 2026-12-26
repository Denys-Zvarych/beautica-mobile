// M517 (AUTH-D17, CLI-D09) — the «Email для сповіщень» prompts, built
// ONLY from existing widgets (no new visual element): the shared
// [SettingsRow] and [VelvetBanner] (with its additive M515 «Не зараз»
// action). Ported from docs/signup-designs/PhoneFirstAuth/lib/screens/
// email_prompt_screens.dart + master_home_screen.dart (approved 2026-11-18).
//
//   (a) [NotificationEmailSettingsRow] — the «Email» row in «Вхід і безпека»
//       → «Контакти» (M679, R-e): «Додати» until an email is confirmed, then
//       the address (ellipsized); tap = add / change. Always visible.
//   (b) [ClientEmailPromptCard] + [claimClientEmailPrompt] — the CLIENT
//       booking-success card, shown once ever (claimed on first show).
//
// The provider home card (former (c)) was removed 2026-11-19 (user decision:
// redundant with (a)).
//
// (b) shows only on an EXPLICIT `emailVerified == false` from GET /users/me —
// an unknown state never prompts. All prompt state is device-local
// ([EmailPromptStore]).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/navigation/single_flight.dart';
import '../../../../core/theme/brand_colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../routing/route_names.dart';
import '../../../../shared/feedback/show_velvet_snack.dart';
import '../../../../shared/widgets/velvet_banner.dart';
import '../../../master/presentation/widgets/settings_row.dart';
import '../../data/email_prompt_store.dart';
import '../../domain/email_prompt_state.dart';
import '../../domain/social_provider.dart';
import '../../domain/user.dart';
import '../../domain/user_role.dart';
import '../auth_notifier.dart';
import '../auth_selectors.dart';
import 'social_sign_in_button.dart';

// ── (a) Profile row ─────────────────────────────────────────────────────────

/// «Email» settings row (AUTH-D17 a; label per M679 R-e — the screen it opens
/// is still titled «Email для сповіщень») — the shared
/// [SettingsRow], no subtitle, so it has the same height, padding, trailing
/// alignment and chevron as its neighbours (manual-test fix 2026-11-19).
///
/// M690 (D5, AUTH-142) — while Google / Apple manages the confirmed email the
/// row is read-only: the address, no chevron, and a tap only says how to
/// change it (after a fresh `me()`).
class NotificationEmailSettingsRow extends ConsumerStatefulWidget {
  const NotificationEmailSettingsRow({super.key});

  @override
  ConsumerState<NotificationEmailSettingsRow> createState() =>
      _NotificationEmailSettingsRowState();
}

class _NotificationEmailSettingsRowState
    extends ConsumerState<NotificationEmailSettingsRow> {
  /// The managed tap is re-reading the user: the row shows its spinner and
  /// repeat taps are dropped (also in the same frame).
  bool _busy = false;

  Future<void> _onManagedTap() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Stale after an unlink on another device: re-read first. A failed
      // read is tolerated and leaves the cached (managed) user.
      await ref.read(authProvider.notifier).refreshUser(force: true);
      // Never a snack or a screen over a page opened while waiting.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      final User? user = ref.read(currentUserProvider);
      if (user == null) return;
      final String? snack = emailManagedBySnackText(
        AppLocalizations.of(context),
        user.emailManagedBy,
      );
      if (snack == null) {
        unawaited(context.pushOnce(RouteNames.notificationEmail));
      } else {
        showInfoSnack(context, snack);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? email = ref.watch(
      currentUserProvider.select((User? u) => u?.confirmedEmail),
    );
    final EmailManagedBy managedBy = ref.watch(
      currentUserProvider.select(
        (User? u) => u?.emailManagedBy ?? EmailManagedBy.none,
      ),
    );
    // Managed without a confirmed email reads as unmanaged («Додати»).
    final String? hint = email == null
        ? null
        : emailManagedBySnackText(l10n, managedBy);
    return SettingsRow(
      key: const Key('row-notification-email'),
      icon: Icons.alternate_email_rounded,
      label: l10n.settingsContactsEmailLabel,
      value: email ?? l10n.emailPromptAdd,
      ellipsizeValue: true,
      semanticsHint: hint,
      showChevron: hint == null,
      loading: _busy,
      onTap: hint == null
          ? () => context.pushOnce(RouteNames.notificationEmail)
          : _onManagedTap,
    );
  }
}

/// M690 (D5, D6) — «Щоб змінити email, відключіть {provider}», or `null` while
/// no provider manages the email.
String? emailManagedBySnackText(AppLocalizations l10n, EmailManagedBy by) {
  final SocialProvider? provider = switch (by) {
    EmailManagedBy.google => SocialProvider.google,
    EmailManagedBy.apple => SocialProvider.apple,
    EmailManagedBy.none => null,
  };
  return provider == null
      ? null
      : l10n.emailManagedBySnack(socialProviderName(l10n, provider));
}

// ── (b) Client booking-success card ─────────────────────────────────────────

/// Decides — once, at the success screen's first build — whether the CLIENT
/// booking-success card shows, and records it as shown when it does (AUTH-D17
/// b: "shown once", the flag set on first show). `false` for any non-client,
/// a confirmed / unknown email, or a card already shown on this device.
Future<bool> claimClientEmailPrompt(WidgetRef ref) async {
  final User? user = ref.read(currentUserProvider);
  if (user == null ||
      user.role != UserRole.client ||
      !user.lacksConfirmedEmail) {
    return false;
  }
  final EmailPromptStore store = ref.read(emailPromptStoreProvider);
  final EmailPromptState state = await store.read(user.id);
  if (!state.clientCardDue) return false;
  await store.write(user.id, state.withClientCardShown());
  return true;
}

/// The CLIENT booking-success card (AUTH-D17 b). The host removes it on
/// [onDismiss]; «Додати» also opens the email entry.
class ClientEmailPromptCard extends StatelessWidget {
  const ClientEmailPromptCard({super.key, required this.onDismiss});

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return VelvetBanner(
      key: const Key('booking-success-email-card'),
      icon: Icons.mark_email_unread_outlined,
      color: BrandColors.accentDeep,
      message: l10n.bookingSuccessEmailPromptTitle,
      actionLabel: l10n.emailPromptAdd,
      onAction: () {
        onDismiss();
        context.pushOnce(RouteNames.notificationEmail);
      },
      secondaryActionLabel: l10n.emailPromptNotNow,
      onSecondaryAction: onDismiss,
    );
  }
}
