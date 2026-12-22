// Phase 21.4 — Invite Staff (form only).
//
// Reached from the salon management profile's «Персонал» tab «+» tile
// (`salon_management_profile_screen.dart`'s `_openInviteStaff`, wired this
// phase). A `SALON_OWNER`/`SALON_ADMIN` invites a new admin or master by
// phone (M521, B520 — the email field was deleted, AUTH-D16): a compact
// two-segment role toggle (Адміністратор | Майстер) with a one-line
// description of the selected role beneath it, then the invitee's Ukrainian
// mobile number, then a primary «Надіслати запрошення» CTA. The backend sends
// the join link by SMS. Design: docs/signup-designs/PhoneFirstAuth/lib/
// screens/invite_screens.dart (`InviteStaffScreen`).
//
// Errors (B520): 400 PHONE_NOT_UA_MOBILE and 409 PHONE_ALREADY_REGISTERED →
// inline on the phone field; 429 INVITE_SMS_LIMIT → in-form banner; 403
// APP_CHECK_FAILED → the M515 copy; plain 403 / 429 / other → snack.
//
// SCOPE — form only. The approved preview's own «Очікують підтвердження»
// pending-invites block is descoped to Phase 21.11 (backend Phase 23.1's
// `GET/DELETE /salons/{salonId}/invites/...` endpoints don't exist yet);
// the preview itself guards that block behind `if (pending.isNotEmpty)`, so
// this screen renders the empty-list branch — literal transcription, not a
// cut corner. The preview's own success DIALOG is likewise NOT ported:
// [_submit] uses the SAME `showSuccessSnack` + `context.pop()` pattern
// `RegisterSalonScreen._submit` already uses, for the same reason that
// screen substituted [SectionScaffold] for the preview's own `FormScaffold`
// — production siblings share one submit-feedback idiom rather than each
// screen inventing its own.
//
// REUSE-FIRST:
//   - [SectionScaffold] (Phase 21.10 family) — page chrome, back button,
//     pinned footer. Same substitution [RegisterSalonScreen]/
//     [SalonProfileEditScreen]/[SalonAddressEditScreen]/
//     [SalonContactsEditScreen] already made for their own preview source.
//   - [NeumorphicTextField] + [UaPhoneInputFormatter] — the phone field.
//   - [NeumorphicInset] + [NeumorphicButton] — the role-toggle track and the
//     submit CTA, exactly like every other production form.
//   - [normalizeUaMobile] — the M515 Ukrainian-mobile classifier.
//   - [VelvetBanner] — the SMS-limit banner (preview `invite_staff_error`).
//   - [showSuccessSnack]/[showErrorSnack]/[showInfoSnack] — feedback, same
//     mechanism [RegisterSalonScreen] uses.
//   - `SalonRepository.inviteStaff` / `InviteStaff.submit` — the write path;
//     no new Dio call site, no new `Failure` subtype.
//
// The role toggle is [SalonRoleToggle] (`widgets/salon_role_toggle.dart`),
// promoted from this file's private `_RoleToggle` in phase 672 when the salon
// setup hub's «Команда» rows became its second consumer; its default (non-
// compact) rendering is unchanged.
//
// Lifecycle guarding — mirrors [RegisterSalonScreen]'s own CRITICAL fix
// (autoDispose notifier element disposed mid-`await` → `UnmountedRefException`,
// plus the back-navigation-mid-submit variant through `PopScope`). See
// `invite_staff_notifier.dart`'s own header doc for why [InviteStaff.submit]
// itself cannot reproduce the exact crash this phase (no post-await `ref`
// call), and why the guarding is reproduced here anyway.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/formatters/ua_phone_input_formatter.dart';
import 'package:beautica_mobile/shared/validators/identifier_classifier.dart';
import 'package:beautica_mobile/shared/widgets/section_header.dart';
import 'package:beautica_mobile/shared/widgets/velvet_banner.dart';

import '../../master/presentation/widgets/section_scaffold.dart';
import '../application/invite_staff_notifier.dart';
import '../application/salon_invites_notifier.dart';
import '../domain/salon_invite.dart';
import 'widgets/invite_failure_message.dart';
import 'widgets/salon_invite_row.dart';
import 'widgets/salon_role_toggle.dart';

// The two segment keys moved with the toggle (phase 672); re-exported so every
// existing importer of this screen keeps resolving them.
export 'widgets/salon_role_toggle.dart'
    show kInviteRoleAdminKey, kInviteRoleMasterKey;

/// The `SALON_OWNER`/`SALON_ADMIN`'s «Запросити персонал» form.
class InviteStaffScreen extends ConsumerStatefulWidget {
  const InviteStaffScreen({super.key, required this.salonId});

  final String salonId;

  @override
  ConsumerState<InviteStaffScreen> createState() => _InviteStaffScreenState();
}

class _InviteStaffScreenState extends ConsumerState<InviteStaffScreen> {
  final TextEditingController _phoneCtrl = TextEditingController();

  UserRole _role = UserRole.salonMaster;
  bool _submitting = false;

  /// Inline error under the phone field (not a UA mobile / already
  /// registered).
  String? _errPhone;

  /// The in-form banner under the field (429 `INVITE_SMS_LIMIT`).
  String? _banner;

  // mobile-perf LOW fix — the role-description caption's style is the SAME
  // Color/height on every build (never varies with `_role`, only the TEXT
  // does), so the `.copyWith` call was reallocating an identical TextStyle
  // every rebuild. Hoisted once, mirroring `NeumorphicButton`'s own
  // `_ctaDisabledStyle` precedent.
  static final TextStyle _roleDescriptionStyle = VelvetText.feedback(
    BrandColors.muted,
  ).copyWith(height: 1.35);

  // Captured in initState so dispose() never touches `ref` (Riverpod 3.x
  // throws on `ref` in dispose) — same lifecycle as `AcceptInviteScreen`.
  late final ScreenProtectionManager _screenProtection;

  @override
  void initState() {
    super.initState();
    // SEC LOW (M521 audit) — the recent-invites list shows FULL invitee
    // phones: hold the ref-counted app-switcher / data-leakage guard while
    // mounted (internally !kDebugMode-guarded).
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
  }

  @override
  void dispose() {
    _screenProtection.release();
    _phoneCtrl.dispose();
    super.dispose();
  }

  String _roleDescription(AppLocalizations l10n) => switch (_role) {
    UserRole.salonAdmin => l10n.inviteStaffRoleAdminDescription,
    UserRole.salonMaster => l10n.inviteStaffRoleMasterDescription,
    UserRole.client || UserRole.salonOwner || UserRole.independentMaster => '',
  };

  /// Maps a submit [Failure] to the screen's own copy — see
  /// [inviteStaffErrorMessage] (shared with the setup hub's «Команда» rows).
  String _errorMessage(Failure failure, AppLocalizations l10n) =>
      inviteStaffErrorMessage(failure, l10n);

  Future<void> _submit() async {
    if (_submitting) return;
    final l10n = AppLocalizations.of(context);

    // M515 classifier — Ukrainian mobile only, same inline error as login /
    // registration; the backend re-checks (400 PHONE_NOT_UA_MOBILE).
    final String? phone = normalizeUaMobile(_phoneCtrl.text);
    if (phone == null) {
      setState(() {
        _errPhone = l10n.errPhoneNotUaMobile;
        _banner = null;
      });
      showErrorSnack(context, l10n.editValidationSummary);
      return;
    }

    setState(() {
      _submitting = true;
      _banner = null;
    });
    final Failure? failure = await ref
        .read(inviteStaffProvider.notifier)
        .submit(salonId: widget.salonId, phone: phone, role: _role);
    if (!mounted) return;
    setState(() => _submitting = false);
    if (failure != null) {
      // FIELD-level problems (the number itself, not the request) render
      // inline on `_errPhone`, plus the `editValidationSummary` snack: the
      // field can be scrolled out of view on this form.
      if (failure is PhoneIdentityFailure) {
        switch (failure.code) {
          case PhoneIdentityErrorCode.phoneNotUaMobile:
            setState(() => _errPhone = l10n.errPhoneNotUaMobile);
            showErrorSnack(context, l10n.editValidationSummary);
          case PhoneIdentityErrorCode.phoneAlreadyRegistered:
            setState(
              () => _errPhone = l10n.inviteStaffErrorPhoneAlreadyRegistered,
            );
            showErrorSnack(context, l10n.editValidationSummary);
          case PhoneIdentityErrorCode.inviteSmsLimit:
            setState(() => _banner = l10n.errInviteSmsLimit);
          case PhoneIdentityErrorCode.invalidCode ||
              PhoneIdentityErrorCode.registrationTicketInvalid ||
              PhoneIdentityErrorCode.rateLimited ||
              PhoneIdentityErrorCode.appCheckFailed ||
              PhoneIdentityErrorCode.appCheckUnavailable ||
              PhoneIdentityErrorCode.invitePhoneMismatch:
            // 403 APP_CHECK_FAILED / 503 APP_CHECK_UNAVAILABLE → M515 copy.
            showErrorSnack(context, failure.userMessage(context));
        }
        return;
      }
      showErrorSnack(context, _errorMessage(failure, l10n));
      return;
    }
    showSuccessSnack(context, l10n.inviteStaffSuccess);
    // mobile-perf MEDIUM fix (Phase 21.11) — the screen we are about to pop
    // BACK to may be `SalonPendingInvitesScreen`, and it is a live listener of
    // this exact `salonInvitesProvider(salonId)` family instance for its
    // whole lifetime. Without this invalidation that instance survives the
    // push/pop still holding the PRE-SEND list, so the invitation the user
    // just watched succeed is missing from the list they land on. This
    // screen's own pending block (see [build]) is fed by the same instance,
    // so the refetch covers both surfaces. Invalidated BEFORE the pop, while
    // this element is still mounted and `ref` is guaranteed usable.
    ref.invalidate(salonInvitesProvider(widget.salonId));
    context.popOrGo(_backFallback);
  }

  /// M684 — the lone-page back target (button, system back and submit).
  String get _backFallback => RouteNames.salonManage(widget.salonId);

  /// Guards the top-bar back icon against the same reachable defect the
  /// enclosing `PopScope` guards for the system back gesture/hardware
  /// button — see [build]'s own doc. `PopScope.canPop` only governs
  /// SYSTEM-initiated pops, not this explicit imperative `context.pop()`.
  void _onBack() {
    if (_submitting) {
      showInfoSnack(
        context,
        AppLocalizations.of(context).inviteStaffSubmitInProgressHint,
      );
      return;
    }
    context.popOrGo(_backFallback);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // `ref.watch(inviteStaffProvider)` — mirrors `RegisterSalonScreen`'s own
    // CRITICAL fix: registers this screen as a live listener of the
    // (autoDispose) `inviteStaffProvider` for the screen's whole lifetime, so
    // its element is never torn down mid-request regardless of how long
    // `POST /salons/{salonId}/invite` takes. `build()` returns `void` and
    // `submit()` never reassigns `state`, so this watch never fires a
    // rebuild after the first one.
    ref.watch(inviteStaffProvider);
    final String? banner = _banner;

    // The pending-invites block below. `.value` (not `.when`) deliberately:
    // this list is SECONDARY to the form, so a loading or errored fetch
    // renders nothing rather than a spinner/banner over the primary task.
    // `.value` also survives a refetch (Riverpod keeps the previous
    // `AsyncData` value attached through `AsyncLoading`), so the block does
    // not blink away while the list reloads after a cancel.
    final SalonInvitesState history =
        ref.watch(salonInvitesProvider(widget.salonId)).value ??
        const (
          invites: <SalonInvite>[],
          pending: <SalonInvite>[],
          truncated: false,
          cancelling: <String>{},
          failed: <String>{},
        );

    // FILTERED TO PENDING — the shared provider now serves the salon's whole
    // invitation HISTORY, and this surface is not a history view. It is the
    // tail of the INVITE FORM, whose job is "who is already waiting, so I do
    // not invite them twice"; accepted, expired and revoked invitations
    // answer a different question and belong on
    // [SalonPendingInvitesScreen]. Without this filter, sending one invite
    // would drop every invitation the salon has ever issued underneath the
    // form. `truncated` is deliberately NOT surfaced here either: the cap
    // applies to the history, and a filtered subset of it saying "showing
    // the 200 most recent" would be about rows this block never shows.
    //
    // The filter itself now lives in the notifier ([SalonInvitesState.pending])
    // — same predicate, same order, computed once per data change. Doing it
    // here walked all 200 history rows and allocated a fresh `List` on every
    // build of this screen, and this screen rebuilds on a role toggle, on the
    // `_submitting` flip, and on every keystroke that changes the phone
    // field's error (mobile-perf MEDIUM).
    final List<SalonInvite> pendingInvites = history.pending;

    // mobile-qa-precedent fix (mirrors RegisterSalonScreen) — block the
    // SYSTEM back gesture/hardware button while a submit is in flight so the
    // screen stays mounted for the whole request; the top-bar icon needs its
    // own guard too (see [_onBack]) because `PopScope.canPop` does not cover
    // an explicit imperative `context.pop()` call.
    return PopScope(
      canPop: !_submitting && (GoRouter.maybeOf(context)?.canPop() ?? true),
      onPopInvokedWithResult: (bool didPop, Object? result) {
        // M684 — the same handler as the arrow: the in-flight snack while
        // submitting, else the lone-page fallback.
        if (!didPop) _onBack();
      },
      child: SectionScaffold(
        title: l10n.inviteStaffTitle,
        backSemanticLabel: l10n.inviteStaffBackSemanticLabel,
        onBack: _onBack,
        footer: NeumorphicButton(
          key: const Key('send_invite'),
          label: l10n.inviteStaffSubmitCta,
          icon: Icons.send_rounded,
          loading: _submitting,
          onPressed: _submitting ? null : _submit,
        ),
        // SLIVERS — the form itself is one box adapter (it is a fixed, short
        // stack of fields), and the pending block below it is a lazily built
        // `SliverList`. Same physics, same scroll padding, same geometry as
        // the `body:` path this screen used before; see
        // [SectionScaffold.slivers].
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(
                    left: 4,
                    bottom: VelvetSpacing.lg,
                  ),
                  child: Text(
                    l10n.inviteStaffSubtitle,
                    style: VelvetText.body(),
                  ),
                ),
                Text(
                  l10n.inviteStaffRoleSectionLabel,
                  style: VelvetText.label(),
                ),
                const SizedBox(height: VelvetSpacing.sm),
                SalonRoleToggle(
                  role: _role,
                  onChanged: (UserRole r) => setState(() => _role = r),
                ),
                const SizedBox(height: VelvetSpacing.sm),
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    _roleDescription(l10n),
                    style: _roleDescriptionStyle,
                  ),
                ),
                const SizedBox(height: VelvetSpacing.lg),
                NeumorphicTextField(
                  key: const ValueKey<String>('invite_phone'),
                  label: l10n.phoneLabel,
                  controller: _phoneCtrl,
                  enabled: !_submitting,
                  hintText: l10n.registerPhoneHint,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  maxLength: 17,
                  prefixIcon: const Icon(Icons.phone_outlined),
                  errorText: _errPhone,
                  helperText: _errPhone == null
                      ? l10n.inviteStaffPhoneHelper
                      : null,
                  inputFormatters: const <TextInputFormatter>[
                    UaPhoneInputFormatter(),
                  ],
                  autofillHints: const <String>[AutofillHints.telephoneNumber],
                  onChanged: (String _) {
                    if (_errPhone != null || _banner != null) {
                      setState(() {
                        _errPhone = null;
                        _banner = null;
                      });
                    }
                  },
                ),
                if (banner != null) ...<Widget>[
                  const SizedBox(height: VelvetSpacing.md),
                  VelvetBanner(
                    key: const ValueKey<String>('invite_staff_error'),
                    icon: Icons.sms_failed_outlined,
                    color: BrandColors.error,
                    message: banner,
                  ),
                ],
                // The preview's own «Очікують підтвердження» block, appended
                // here (NOT forked into a second invite screen). Consumes the
                // SAME [SalonInviteRow] + [SectionHeader] the dedicated
                // [SalonPendingInvitesScreen] renders, so a fix to either
                // lands on both surfaces.
                //
                // Guarded on the RESOLVED, PENDING-ONLY list, exactly as the
                // preview's `if (pending.isNotEmpty)` guard does: while the
                // fetch is loading or errored this screen renders nothing
                // extra — the form is the task at hand and a spinner/error
                // banner for a secondary list would fight it.
                // `salonInvitesProvider` is a family shared with the dedicated
                // screen, so a cancel here flips the row there too with no
                // refetch — and drops it from THIS block, which shows pending
                // rows only.
                if (pendingInvites.isNotEmpty) ...<Widget>[
                  const SizedBox(height: VelvetSpacing.xl),
                  SectionHeader(
                    key: const Key('invite-pending-header'),
                    // ITS OWN KEY, not the history screen's section label.
                    // That key now reads «Історія запрошень», which would be a
                    // lie over a pending-only block.
                    title: l10n.inviteStaffPendingSectionLabel,
                    titleStyle: VelvetText.sectionLabel(),
                    trailing: Text(
                      '${pendingInvites.length}',
                      // raw-ui-string-ok: an interpolated count, not copy.
                      style: VelvetText.feedbackMutedSm,
                    ),
                  ),
                  const SizedBox(height: VelvetSpacing.sm + 2),
                ],
              ],
            ),
          ),
          // The pending rows themselves — a SIBLING sliver of the form above,
          // so they are built lazily by the scaffold's own viewport. NOT a
          // nested `ListView`: that would need `shrinkWrap` (which lays every
          // row out anyway) and would steal drag gestures from the form.
          if (pendingInvites.isNotEmpty)
            SliverList.builder(
              itemCount: pendingInvites.length,
              itemBuilder: (BuildContext context, int i) {
                final SalonInvite invite = pendingInvites[i];
                return Padding(
                  padding: EdgeInsets.only(
                    top: i == 0 ? 0 : VelvetSpacing.sm + 2,
                  ),
                  child: SalonInviteRow(
                    // Keyed at the CALL SITE — see `salonInviteRowKey`'s doc.
                    key: salonInviteRowKey(invite.inviteId),
                    invite: invite,
                    cancelling: history.cancelling.contains(invite.inviteId),
                    failed: history.failed.contains(invite.inviteId),
                    onCancel: () => ref
                        .read(salonInvitesProvider(widget.salonId).notifier)
                        .cancelInvite(invite.inviteId),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
