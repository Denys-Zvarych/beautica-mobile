// Phase 677 (D1, D2, D4, D6–D9, D11, D12; AUTH-105, AUTH-106, AUTH-107,
// AUTH-108, AUTH-112, AUTH-113, AUTH-118, AUTH-119; M678 D5) — «Способи входу»:
// the Google row, the Apple row and the password row. ONE section, hosted by
// `SignInSecurityScreen`, which every role's Account page reaches.
//
// Ported from `docs/signup-designs/SocialSignIn/lib/screens/
// sign_in_variants.dart` (`PlainMethodRows`, option C): plain [SettingsRow]s,
// label + state value, no emails (the masked Google email shows only in the
// unlink confirmation).
//
// Single flight (D9): one action at a time (link, unlink, password) — a second
// tap while one runs is ignored. State is read with `select` /
// `ref.watch(identitiesProvider)`; there is NO bare `authProvider` watch here.
//
// Apple row (M678 D5, AUTH-113, AUTH-D33): Apple off and no Apple identity →
// disabled «Незабаром» on both platforms; Apple on → «Підключити» on iPhone,
// hidden on Android (link is NEVER offered there); any Apple identity → the
// unlink row on both platforms.
//
// Unlink (D7): confirmation → step-up ([showReauthSheet]) → the repository
// call; the returned token pair is stored through [AuthNotifier] BEFORE the
// lists are invalidated; then `disconnect()` (best effort, AUTH-112) and the
// snackbar. D11: [unlinkProvider] opens that provider's confirmation as soon
// as the identities load; nothing is unlinked without confirmation + step-up.

import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/failures.dart';
import '../../../core/theme/brand_colors.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';
import '../../../core/widgets/neumorphic.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/feedback/show_velvet_snack.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/data/auth_repository_provider.dart';
import '../../auth/data/social_sign_in_service.dart';
import '../../auth/domain/linked_identity.dart';
import '../../auth/domain/social_provider.dart';
import '../../auth/domain/step_up.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../../auth/presentation/change_password_entry.dart';
import '../../auth/presentation/social_providers_provider.dart';
import '../../auth/presentation/widgets/reauth_sheet.dart';
import '../../auth/presentation/widgets/social_sign_in_button.dart';
import '../../master/presentation/widgets/settings_row.dart';
import 'identities_provider.dart';
import 'unlink_confirm_sheet.dart';

class SignInMethodsSection extends ConsumerStatefulWidget {
  const SignInMethodsSection({super.key, this.unlinkProvider});

  /// D11 — the provider whose unlink confirmation opens on arrival (`null` =
  /// none). An unlinked / unknown provider opens nothing.
  final SocialProvider? unlinkProvider;

  @override
  ConsumerState<SignInMethodsSection> createState() =>
      _SignInMethodsSectionState();
}

class _SignInMethodsSectionState extends ConsumerState<SignInMethodsSection> {
  /// D9 — one action at a time.
  bool _busy = false;

  /// True only while the password row's own code request is in flight, so
  /// the row spinner is not shown during the link / unlink sheets.
  bool _passwordBusy = false;

  bool _entryHandled = false;

  @override
  void initState() {
    super.initState();
    final SocialProvider? entry = widget.unlinkProvider;
    if (entry != null) {
      ref.listenManual<AsyncValue<List<LinkedIdentity>>>(
        identitiesProvider,
        (_, AsyncValue<List<LinkedIdentity>> next) => _onEntry(entry, next),
        fireImmediately: true,
      );
    }
  }

  void _onEntry(SocialProvider entry, AsyncValue<List<LinkedIdentity>> next) {
    if (_entryHandled) return;
    final List<LinkedIdentity>? list = next.value;
    if (list == null) return;
    _entryHandled = true;
    final LinkedIdentity? target = _find(list, entry);
    if (target == null) return; // unlinked / unknown provider: no sheet.
    if (_isLastMethod(list)) return; // D6: unlink is disabled.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _unlink(target);
    });
  }

  static LinkedIdentity? _find(List<LinkedIdentity> l, SocialProvider p) {
    for (final LinkedIdentity i in l) {
      if (i.provider == p) return i;
    }
    return null;
  }

  bool _isLastMethod(List<LinkedIdentity> list) =>
      !ref.read(authProvider.select(authHasPassword)) && list.length == 1;

  void _refresh() {
    ref.invalidate(identitiesProvider);
  }

  // ── Link ──────────────────────────────────────────────────────────────────

  /// The provider a no-password account steps up with: a LINKED one (Google when
  /// both are, AUTH-108). `null` = let the sheet read the list.
  SocialProvider? _stepUpProvider() {
    final List<LinkedIdentity>? list = ref.read(identitiesProvider).value;
    if (list == null) return null;
    if (_find(list, SocialProvider.google) != null) {
      return SocialProvider.google;
    }
    if (_find(list, SocialProvider.apple) != null) return SocialProvider.apple;
    return null;
  }

  /// Masked address of the account the step-up asks for (not the one being
  /// linked or removed).
  String? _stepUpMaskedEmail() {
    final SocialProvider? provider = _stepUpProvider();
    if (provider == null) return null;
    final List<LinkedIdentity>? list = ref.read(identitiesProvider).value;
    return list == null ? null : _find(list, provider)?.maskedEmail;
  }

  Future<void> _link(SocialProvider provider) async {
    if (_busy) return;
    setState(() => _busy = true);
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String name = socialProviderName(l10n, provider);
    // M690 (D2) — the result of the LAST successful submit.
    LinkedIdentity? linked;
    try {
      final bool hasPassword = ref.read(authProvider.select(authHasPassword));
      final bool done = await showReauthSheet(
        context,
        hasPassword: hasPassword,
        purpose: l10n.reauthPurposeLink(name),
        provider: hasPassword ? null : _stepUpProvider(),
        linkedMaskedEmail: _stepUpMaskedEmail(),
        onSubmit: (StepUp stepUp) async {
          // AT SUBMIT (R-MS12): a fresh provider token for the link itself.
          final SocialAuthAttempt attempt = await ref
              .read(socialServiceForProvider(provider))
              .authenticate();
          switch (attempt) {
            case SocialCredential(:final String token):
              final AuthRepository repo = ref.read(authRepositoryProvider);
              if (provider == SocialProvider.apple) {
                linked = await repo.linkApple(
                  identityToken: token,
                  authorizationCode: attempt.authorizationCode,
                  rawNonce: attempt.rawNonce,
                  stepUp: stepUp,
                );
              } else {
                linked = await repo.linkGoogle(idToken: token, stepUp: stepUp);
              }
            case SocialSignInCancelled():
              throw const SocialAuthFailure(
                code: SocialAuthErrorCode.cancelled,
              );
            case SocialSignInUnavailable():
              throw const SocialAuthFailure(
                code: SocialAuthErrorCode.deviceUnavailable,
              );
            case SocialSignInFailed(:final Failure? failure):
              throw failure ??
                  const SocialAuthFailure(code: SocialAuthErrorCode.failed);
          }
        },
      );
      if (!mounted || !done) return;
      _refresh();
      final bool adopted = linked?.emailOutcome == EmailOutcome.adopted;
      final String? email = linked?.maskedEmail;
      showSuccessSnack(
        context,
        adopted && email != null && email.isNotEmpty
            ? l10n.signInLinkedEmailSnack(name, email)
            : l10n.signInLinkedSnack(name),
      );
      // The server replaced the notifications email: re-read the user.
      if (adopted) _refreshUser();
    } on Failure catch (f) {
      if (mounted) _showFailure(f, provider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Unlink ────────────────────────────────────────────────────────────────

  Future<void> _unlink(LinkedIdentity identity) async {
    if (_busy) return;
    setState(() => _busy = true);
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String name = socialProviderName(l10n, identity.provider);
    try {
      final bool confirmed = await showUnlinkConfirmSheet(
        context,
        providerName: name,
        maskedEmail: identity.maskedEmail,
        provider: identity.provider,
        canRelink: _canRelink(identity.provider),
      );
      if (!mounted || !confirmed) return;
      final bool hasPassword = ref.read(authProvider.select(authHasPassword));
      final AuthNotifier auth = ref.read(authProvider.notifier);
      final bool done = await showReauthSheet(
        context,
        hasPassword: hasPassword,
        purpose: l10n.reauthPurposeUnlink(name),
        provider: hasPassword ? null : _stepUpProvider(),
        linkedMaskedEmail: _stepUpMaskedEmail(),
        // M688 (D9): the whole unlink (and storing the new pair) runs in the
        // notifier, under the token lock.
        onSubmit: (StepUp stepUp) =>
            auth.unlinkIdentity(provider: identity.provider, stepUp: stepUp),
      );
      if (!mounted || !done) return;
      _refresh();
      showSuccessSnack(context, l10n.signInUnlinkedSnack(name));
      // M690 (D4) — the server restored (or cleared) the notifications email.
      _refreshUser();
      // AUTH-112: clear the device's provider sign-in state (best effort) — the
      // UNLINKED provider's, never Google's for an Apple unlink. M688 (M-P4):
      // never awaited, so a hung plugin cannot hold the row busy.
      unawaited(_disconnect(identity.provider));
    } on Failure catch (f) {
      if (mounted) _showFailure(f, identity.provider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// M690 (D14) — the rule that shows the «Підключити» row.
  bool _canRelink(SocialProvider provider) =>
      (ref.read(socialProvidersProvider).value?.contains(provider) ?? false) &&
      (provider == SocialProvider.google ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// M690 (D2) — forced: an in-flight `me()` may predate the link / unlink.
  void _refreshUser() =>
      unawaited(ref.read(authProvider.notifier).refreshUser(force: true));

  Future<void> _disconnect(SocialProvider provider) async {
    try {
      await ref
          .read(socialServiceForProvider(provider))
          .disconnect()
          .timeout(const Duration(seconds: 5));
    } on Object catch (e) {
      log(
        'disconnect failed: ${e.runtimeType}',
        name: 'auth.social',
        level: 800,
      );
    }
  }

  void _showFailure(Failure f, SocialProvider provider) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (f is SocialAuthFailure) {
      switch (f.code) {
        case SocialAuthErrorCode.cancelled:
          return;
        case SocialAuthErrorCode.identityAlreadyLinked:
          _refresh(); // D8: refresh silently.
          // M690 (D2) — a retry after a lost response: the email may have
          // changed with the link that did go through.
          _refreshUser();
          return;
        case SocialAuthErrorCode.identityNotFound:
          _refresh(); // D8: refresh silently.
          // M690 — unlinked on another device: the managing provider may have
          // changed with it.
          _refreshUser();
          return;
        case SocialAuthErrorCode.lastSignInMethod:
          // D6 stale-list race: reload the identities and `hasPassword`, no
          // message; the refreshed row renders the unlink disabled.
          _refresh();
          unawaited(ref.read(authProvider.notifier).refreshUser());
          return;
        case SocialAuthErrorCode.identityInUse:
          showErrorSnack(
            context,
            l10n.signInErrIdentityInUse(socialProviderName(l10n, provider)),
          );
          return;
        case SocialAuthErrorCode.tokenInvalid:
          showErrorSnack(
            context,
            l10n.socialErrFailed(socialProviderName(l10n, provider)),
          );
          return;
        case SocialAuthErrorCode.providerDisabled:
          // M688 (D5, M-E11): re-read the flags; the row follows.
          unawaited(ref.read(socialProvidersProvider.notifier).refresh());
          showErrorSnack(
            context,
            l10n.socialProviderUnavailableShort(
              socialProviderName(l10n, provider),
            ),
          );
          return;
        default:
          break;
      }
    }
    showErrorSnack(
      context,
      (f is SocialAuthFailure ? f.withProvider(provider) : f).userMessage(
        context,
      ),
    );
  }

  // ── Password (D3) ─────────────────────────────────────────────────────────

  Future<void> _openPassword({required bool create}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _passwordBusy = true;
    });
    final AppLocalizations l10n = AppLocalizations.of(context);
    try {
      // Same entry as the old «Змінити пароль» row: the first code is sent
      // BEFORE navigating (shared with the step-up «Забули пароль?»).
      await startChangePasswordFlow(context, create: create);
    } on Object catch (e) {
      if (!mounted) return;
      showErrorSnack(
        context,
        e is Failure ? e.userMessage(context) : l10n.errUnknown,
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _passwordBusy = false;
        });
      }
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool hasPassword = ref.watch(authProvider.select(authHasPassword));
    final Set<SocialProvider> enabled =
        ref.watch(socialProvidersProvider).value ?? const <SocialProvider>{};
    final AsyncValue<List<LinkedIdentity>> identities = ref.watch(
      identitiesProvider,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // M690 (D12) — each state ends with its own 16 px above «Пароль».
        identities.when(
          skipLoadingOnReload: true,
          skipError: false,
          data: (List<LinkedIdentity> list) =>
              _providerRows(l10n, list, enabled, hasPassword: hasPassword),
          loading: () => const _MethodsSkeleton(),
          error: (Object e, StackTrace _) => _MethodsError(onRetry: _refresh),
        ),
        SettingsRow(
          key: const Key('signin-methods-password'),
          icon: Icons.lock_outline_rounded,
          label: l10n.signInMethodsPasswordLabel,
          value: hasPassword
              ? l10n.signInMethodsPasswordSet
              : l10n.signInMethodsPasswordCreate,
          loading: _passwordBusy,
          onTap: () => _openPassword(create: !hasPassword),
        ),
      ],
    );
  }

  Widget _providerRows(
    AppLocalizations l10n,
    List<LinkedIdentity> list,
    Set<SocialProvider> enabled, {
    required bool hasPassword,
  }) {
    const Widget gap = SizedBox(height: VelvetSpacing.md);
    final LinkedIdentity? google = _find(list, SocialProvider.google);
    final LinkedIdentity? apple = _find(list, SocialProvider.apple);
    final bool lastMethod = !hasPassword && list.length == 1;
    final bool googleOn = enabled.contains(SocialProvider.google);
    final bool appleOn = enabled.contains(SocialProvider.apple);
    final bool onIos = defaultTargetPlatform == TargetPlatform.iOS;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // D2 / AUTH-119 — an existing identity is always listed; «Підключити»
        // hides while the provider is switched off.
        if (google != null || googleOn) ...<Widget>[
          if (google != null)
            SettingsRow(
              key: const Key('signin-methods-google-unlink'),
              icon: Icons.g_mobiledata_rounded,
              iconWidget: const GoogleGMark(size: 19),
              label: l10n.socialProviderGoogle,
              value: l10n.signInMethodsConnected,
              enabled: !lastMethod,
              onTap: () => _unlink(google),
            )
          else
            SettingsRow(
              key: const Key('signin-methods-google-link'),
              icon: Icons.g_mobiledata_rounded,
              iconWidget: const GoogleGMark(size: 19),
              label: l10n.socialProviderGoogle,
              value: l10n.signInMethodsConnect,
              onTap: () => _link(SocialProvider.google),
            ),
          gap,
        ],
        // D5 — Apple: an existing identity always shows its unlink row (both
        // platforms, AUTH-D33); else «Підключити» on iPhone once Apple is on;
        // else «Незабаром» (disabled) while it is off; hidden on Android once
        // it is on (link is never offered there).
        if (apple != null)
          SettingsRow(
            key: const Key('signin-methods-apple-unlink'),
            icon: Icons.apple,
            iconWidget: const AppleMark(size: 19),
            label: l10n.socialProviderApple,
            value: l10n.signInMethodsConnected,
            enabled: !lastMethod,
            onTap: () => _unlink(apple),
          )
        else if (!appleOn)
          SettingsRow(
            key: const Key('signin-methods-apple'),
            icon: Icons.apple,
            iconWidget: const AppleMark(size: 19, color: BrandColors.faint),
            label: l10n.socialProviderApple,
            value: l10n.socialComingSoon,
            enabled: false,
            showChevron: false,
            onTap: () {},
          )
        else if (onIos)
          SettingsRow(
            key: const Key('signin-methods-apple-link'),
            icon: Icons.apple,
            iconWidget: const AppleMark(size: 19),
            label: l10n.socialProviderApple,
            value: l10n.signInMethodsConnect,
            onTap: () => _link(SocialProvider.apple),
          ),
        if (apple != null || !appleOn || onIos) gap,
      ],
    );
  }
}

/// D8 — the loading row (a skeleton the height of a settings row).
class _MethodsSkeleton extends StatelessWidget {
  const _MethodsSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    key: Key('signin-methods-loading'),
    padding: EdgeInsets.only(bottom: VelvetSpacing.md),
    child: NeumorphicInset(
      child: SizedBox(height: VelvetSizes.field, width: double.infinity),
    ),
  );
}

/// D8 — the error row with «Спробувати ще раз».
class _MethodsError extends StatelessWidget {
  const _MethodsError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: VelvetSpacing.md),
      child: Row(
        key: const Key('signin-methods-error'),
        children: <Widget>[
          Expanded(
            child: Text(l10n.signInMethodsLoadError, style: VelvetText.body()),
          ),
          TextButton(
            key: const Key('signin-methods-retry'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: onRetry,
            child: Text(l10n.signInMethodsRetry, style: VelvetText.link()),
          ),
        ],
      ),
    );
  }
}
