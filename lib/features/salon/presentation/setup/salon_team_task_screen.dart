// Phase 672 — the salon setup hub's «Команда» task (`/owner/setup/team`,
// SAL-59): invite SEVERAL colleagues in one go. Optional.
//
// Design source: `docs/signup-designs/SalonOnboarding/lib/screens/
// team_task_screen.dart` (`?s=11/12/13`), ported literally:
//   • «Кого запросити»: compact rows = phone well + «Майстер» | «Адмін» toggle
//     + 48 dp remove; «Додати ще» up to 10; beyond 3 rows the rows area scrolls
//     inside itself (the page never scrolls).
//   • Footer «Надіслати запрошення (N)» (N = filled rows), «Готово» (back to the
//     hub) when no row is filled.
//   • Client errors (format, repeat) show inline and block the send; the send
//     then loops the existing single invite request per row
//     (`SalonInviteBatch`). Sent rows move to «Очікують підтвердження»; failed
//     rows stay with their server error; `INVITE_SMS_LIMIT` stops the loop.
//   • Preview plumbing swapped: local draft → `salonInviteBatchProvider`;
//     the preview's mirror of the sent row → the production [SalonInviteRow]
//     (cancel wired to `salonInvitesProvider`); `Navigator` → go_router.
//
// REUSE-FIRST: [SalonRoleToggle] (compact, promoted from the invite form),
// [SalonInviteRow], [UaPhoneInputFormatter], [QuietAction], [SetupTaskIntro],
// [SectionScaffold]. Done (hub) = ≥ 1 live invite OR ≥ 1 joined staff member.
// Phones are PII: never logged.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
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
import 'package:beautica_mobile/shared/widgets/destructive_action.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/large_text_scale.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_task_intro.dart';

import '../../../auth/presentation/auth_notifier.dart';
import '../../../master/presentation/widgets/section_scaffold.dart';
import '../../application/salon_invite_batch_notifier.dart';
import '../../application/salon_invites_notifier.dart';
import '../../application/salon_management_profile_notifier.dart';
import '../../domain/invite_draft_row.dart';
import '../../domain/salon_invite.dart';
import '../widgets/invite_failure_message.dart';
import '../widgets/salon_invite_row.dart';
import '../widgets/salon_role_toggle.dart';
import 'salon_setup_hub_provider.dart' show joinedStaffCount;

/// Height of the sent-invites strip (a horizontal list of [SalonInviteRow]s).
const double _kStripHeight = 124;

/// Row geometry of the rows area (preview `_rowH` / `_rowGap`).
const double _kRowH = VelvetSizes.field;
const double _kRowGap = VelvetSpacing.sm;

/// One error line under a row.
const double _kErrorLineH = 18;

class SalonTeamTaskScreen extends ConsumerStatefulWidget {
  const SalonTeamTaskScreen({super.key, required this.salonId});

  /// The owner's primary salon (resolved by the route).
  final String salonId;

  @override
  ConsumerState<SalonTeamTaskScreen> createState() =>
      _SalonTeamTaskScreenState();
}

class _SalonTeamTaskScreenState extends ConsumerState<SalonTeamTaskScreen> {
  /// One text controller per draft row, by row id; dropped with the row.
  final Map<String, TextEditingController> _controllers =
      <String, TextEditingController>{};

  // Captured in initState so dispose() never touches `ref` (Riverpod 3.x
  // throws on `ref` in dispose) — same lifecycle as `InviteStaffScreen`.
  late final ScreenProtectionManager _screenProtection;

  // Built once: an identical instance is skipped by the framework, so a
  // keystroke in a phone well never rebuilds the joined line or the sent strip
  // (they follow only their own providers).
  // Rebuilt only when the salon changes (`didUpdateWidget`).
  late Widget _joinedLine = _JoinedLine(salonId: widget.salonId);
  late Widget _sentInvites = _SentInvites(salonId: widget.salonId);

  @override
  void didUpdateWidget(SalonTeamTaskScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.salonId != widget.salonId) {
      _joinedLine = _JoinedLine(salonId: widget.salonId);
      _sentInvites = _SentInvites(salonId: widget.salonId);
    }
  }

  @override
  void initState() {
    super.initState();
    // SEC LOW — the sent strip shows FULL invitee phones: hold the ref-counted
    // app-switcher guard while mounted (no screenshot blocking).
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
  }

  @override
  void dispose() {
    _screenProtection.release();
    for (final TextEditingController c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerOf(InviteDraftRow row) => _controllers
      .putIfAbsent(row.id, () => TextEditingController(text: row.phone));

  /// Disposes controllers of rows that are gone (after the frame: a removed
  /// row's field may still be building).
  void _pruneControllers(List<InviteDraftRow> rows) {
    final Set<String> live = <String>{
      for (final InviteDraftRow r in rows) r.id,
    };
    final List<String> gone = <String>[
      for (final String id in _controllers.keys)
        if (!live.contains(id)) id,
    ];
    if (gone.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final String id in gone) {
        _controllers.remove(id)?.dispose();
      }
    });
  }

  void _leave() {
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go(RouteNames.ownerSetup);
    }
  }

  Future<void> _send() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final int sent = await ref
        .read(salonInviteBatchProvider(widget.salonId).notifier)
        .send();
    if (!mounted || sent == 0) return;
    showSuccessSnack(context, l10n.salonSetupTeamSent(sent));
  }

  void _onBack() {
    if (ref.read(salonInviteBatchProvider(widget.salonId)).sending) {
      showInfoSnack(
        context,
        AppLocalizations.of(context).inviteStaffSubmitInProgressHint,
      );
      return;
    }
    _leave();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final provider = salonInviteBatchProvider(widget.salonId);
    final List<InviteDraftRow> rows = ref.watch(
      provider.select((SalonInviteBatchState s) => s.rows),
    );
    final bool sending = ref.watch(
      provider.select((SalonInviteBatchState s) => s.sending),
    );
    final int n = ref.watch(
      provider.select((SalonInviteBatchState s) => s.filledCount),
    );
    final bool canAddRow = rows.length < kMaxInviteRows;
    final SalonInviteBatch notifier = ref.read(
      salonInviteBatchProvider(widget.salonId).notifier,
    );
    _pruneControllers(rows);

    return PopScope(
      canPop: !sending,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) {
          showInfoSnack(context, l10n.inviteStaffSubmitInProgressHint);
        }
      },
      child: SectionScaffold(
        title: l10n.salonSetupHubTaskTeamTitle,
        backKey: const Key('btn-back-salon-team-task'),
        backIcon: Icons.close_rounded,
        backSemanticLabel: l10n.masterCancelButton,
        onBack: _onBack,
        intro: SetupTaskIntro(
          title: l10n.salonSetupTeamIntroTitle,
          lead: l10n.salonSetupTeamIntroLead,
        ),
        footer: NeumorphicButton(
          key: const Key('team-send'),
          label: n == 0 ? l10n.salonSetupTeamDone : l10n.salonSetupTeamSend(n),
          icon: n == 0 ? null : Icons.send_rounded,
          loading: sending,
          onPressed: sending ? null : (n == 0 ? _leave : _send),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(left: VelvetSpacing.xs),
              child: Text(
                l10n.salonSetupTeamRowsLabel,
                style: VelvetText.sectionLabel(),
              ),
            ),
            const SizedBox(height: VelvetSpacing.sm + 2),
            _RowsArea(
              rows: rows,
              enabled: !sending,
              controllerOf: _controllerOf,
              notifier: notifier,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: canAddRow
                  ? QuietAction(
                      key: const Key('invite-add-row'),
                      label: l10n.salonSetupTeamAddRow,
                      icon: Icons.add_rounded,
                      onPressed: sending ? () {} : notifier.addRow,
                    )
                  : Padding(
                      key: const Key('invite-rows-max'),
                      padding: const EdgeInsets.symmetric(
                        vertical: VelvetSpacing.md,
                        horizontal: VelvetSpacing.xs,
                      ),
                      child: Text(
                        l10n.salonSetupTeamMaxRows(kMaxInviteRows),
                        style: VelvetText.feedback(BrandColors.muted),
                      ),
                    ),
            ),
            const SizedBox(height: VelvetSpacing.sm),
            _joinedLine,
            _sentInvites,
          ],
        ),
      ),
    );
  }
}

/// The draft rows: grows to three rows, then scrolls inside itself.
class _RowsArea extends StatelessWidget {
  const _RowsArea({
    required this.rows,
    required this.enabled,
    required this.controllerOf,
    required this.notifier,
  });

  final List<InviteDraftRow> rows;
  final bool enabled;
  final TextEditingController Function(InviteDraftRow) controllerOf;
  final SalonInviteBatch notifier;

  @override
  Widget build(BuildContext context) {
    final int errors = rows.where((InviteDraftRow r) => r.hasError).length;
    // R5: at large text a row is two lines (phone well, then role + remove).
    final double rowH = isLargeTextScale(context)
        ? 2 * _kRowH + VelvetSpacing.xs
        : _kRowH;
    // The error line is text: its allowance scales with the text scaler.
    final double errorLineH = MediaQuery.textScalerOf(
      context,
    ).scale(_kErrorLineH);
    final double height = rows.length <= 3
        ? rows.length * rowH +
              (rows.length - 1) * _kRowGap +
              errors * errorLineH
        : 3 * rowH + 2 * _kRowGap + errorLineH + rowH / 2;
    return SizedBox(
      height: height,
      child: ListView.separated(
        key: const Key('invite-rows'),
        padding: EdgeInsets.zero,
        physics: rows.length > 3
            ? const BouncingScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        itemCount: rows.length,
        separatorBuilder: (_, _) => const SizedBox(height: _kRowGap),
        itemBuilder: (BuildContext context, int i) {
          final InviteDraftRow row = rows[i];
          return _InviteDraftRowView(
            key: ValueKey<String>('team-row-${row.id}'),
            index: i,
            row: row,
            controller: controllerOf(row),
            enabled: enabled,
            onPhone: (String v) => notifier.setPhone(row.id, v),
            onRole: (UserRole r) => notifier.setRole(row.id, r),
            onRemove: () => notifier.removeRow(row.id),
          );
        },
      ),
    );
  }
}

/// One draft invite: phone well + compact role toggle + remove (48 dp); the
/// error, if any, on one line under the row.
class _InviteDraftRowView extends StatelessWidget {
  const _InviteDraftRowView({
    super.key,
    required this.index,
    required this.row,
    required this.controller,
    required this.enabled,
    required this.onPhone,
    required this.onRole,
    required this.onRemove,
  });

  final int index;
  final InviteDraftRow row;
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String> onPhone;
  final ValueChanged<UserRole> onRole;
  final VoidCallback onRemove;

  String? _error(BuildContext context, AppLocalizations l10n) {
    final InviteRowClientError? client = row.clientError;
    if (client != null) {
      return switch (client) {
        InviteRowClientError.notUaMobile => l10n.errPhoneNotUaMobile,
        InviteRowClientError.duplicate => l10n.salonSetupTeamErrDuplicate,
      };
    }
    final Failure? failure = row.failure;
    return failure == null
        ? null
        : inviteRowFailureMessage(context, failure, l10n);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? error = _error(context, l10n);
    final Widget phoneWell = NeumorphicInset(
      hasError: error != null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.sm),
        child: Center(
          child: TextField(
            key: Key('team-row-$index-phone'),
            controller: controller,
            enabled: enabled,
            keyboardType: TextInputType.phone,
            inputFormatters: const <TextInputFormatter>[
              UaPhoneInputFormatter(),
            ],
            style: VelvetText.input(),
            cursorColor: BrandColors.accentDeep,
            decoration: InputDecoration.collapsed(
              hintText: l10n.registerPhoneHint,
              hintStyle: VelvetText.input().copyWith(
                color: BrandColors.placeholder,
              ),
            ),
            onChanged: onPhone,
          ),
        ),
      ),
    );
    final Widget roleToggle = SalonRoleToggle(
      key: Key('team-row-$index-role'),
      compact: true,
      role: row.role,
      adminKey: Key('team-row-$index-role-admin'),
      masterKey: Key('team-row-$index-role-master'),
      onChanged: enabled ? onRole : (UserRole _) {},
    );
    final Widget removeButton = SizedBox(
      width: 48,
      height: 48,
      child: IconButton(
        key: Key('team-row-$index-remove'),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        tooltip: l10n.salonSetupTeamRemoveRow,
        onPressed: enabled ? onRemove : null,
        icon: const Icon(
          Icons.close_rounded,
          size: 20,
          color: BrandColors.muted,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (isLargeTextScale(context)) ...<Widget>[
          SizedBox(height: _kRowH, child: phoneWell),
          const SizedBox(height: VelvetSpacing.xs),
          SizedBox(
            height: _kRowH,
            child: Row(
              children: <Widget>[const Spacer(), roleToggle, removeButton],
            ),
          ),
        ] else
          SizedBox(
            height: _kRowH,
            child: Row(
              children: <Widget>[
                Expanded(child: phoneWell),
                const SizedBox(width: VelvetSpacing.xs),
                roleToggle,
                removeButton,
              ],
            ),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(left: 6, top: 2),
            child: Text(
              error,
              key: Key('team-row-$index-error'),
              style: VelvetText.feedback(BrandColors.error),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}

/// «Уже в команді: N» — hidden while nobody has joined.
class _JoinedLine extends ConsumerWidget {
  const _JoinedLine({required this.salonId});

  final String salonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final int joined = ref.watch(
      salonManagementProfileProvider(salonId).select(
        (AsyncValue<SalonManagementProfileData> a) =>
            a.hasValue ? joinedStaffCount(a.requireValue.$2, userId) : 0,
      ),
    );
    if (joined == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(
        left: VelvetSpacing.xs,
        bottom: VelvetSpacing.md,
      ),
      child: Row(
        key: const Key('team-joined'),
        children: <Widget>[
          const Icon(
            Icons.check_circle_outline_rounded,
            size: 16,
            color: BrandColors.success,
          ),
          const SizedBox(width: VelvetSpacing.sm),
          Expanded(
            child: Text(
              AppLocalizations.of(context).salonSetupTeamJoined(joined),
              style: VelvetText.bodyStrong(),
            ),
          ),
        ],
      ),
    );
  }
}

/// «Очікують підтвердження»: the salon's live invites as a horizontal strip of
/// production [SalonInviteRow]s, or the empty card.
class _SentInvites extends ConsumerWidget {
  const _SentInvites({required this.salonId});

  final String salonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<SalonInvitesState> async = ref.watch(
      salonInvitesProvider(salonId),
    );
    // `.value` survives a refetch, so the strip does not blink after a send.
    final SalonInvitesState? data = async.value;

    final Widget content;
    if (data != null) {
      content = data.pending.isEmpty
          ? const _EmptyInvites()
          : _Strip(salonId: salonId, state: data);
    } else if (async.hasError && !async.isLoading) {
      final Object error = async.error ?? const UnknownFailure();
      final Failure failure = error is Failure
          ? error
          : UnknownFailure(cause: error);
      content = Row(
        key: const Key('team-invites-error'),
        children: <Widget>[
          Expanded(
            child: Text(
              failure.userMessage(context),
              style: VelvetText.feedback(BrandColors.error),
            ),
          ),
          QuietAction(
            key: const Key('team-invites-retry'),
            label: l10n.retryLabel,
            onPressed: () => ref.invalidate(salonInvitesProvider(salonId)),
          ),
        ],
      );
    } else {
      content = const SizedBox(
        height: _kStripHeight,
        child: Center(
          key: Key('team-invites-loading'),
          child: CircularProgressIndicator(color: BrandColors.accent),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: VelvetSpacing.xs),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.inviteStaffPendingSectionLabel,
                  style: VelvetText.sectionLabel(),
                ),
              ),
              if (data != null && data.pending.isNotEmpty)
                Text(
                  // raw-ui-string-ok: an interpolated count, not copy.
                  '${data.pending.length}',
                  style: VelvetText.feedbackMutedSm,
                ),
            ],
          ),
        ),
        const SizedBox(height: VelvetSpacing.sm + 2),
        content,
      ],
    );
  }
}

class _Strip extends ConsumerWidget {
  const _Strip({required this.salonId, required this.state});

  final String salonId;
  final SalonInvitesState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<SalonInvite> pending = state.pending;
    return SizedBox(
      height: _kStripHeight,
      child: ListView.separated(
        key: const Key('invite-strip'),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        clipBehavior: Clip.none,
        itemCount: pending.length,
        separatorBuilder: (_, _) => const SizedBox(width: VelvetSpacing.sm + 2),
        itemBuilder: (BuildContext context, int i) {
          final SalonInvite invite = pending[i];
          return SizedBox(
            width: pending.length == 1 ? 312 : 290,
            child: SalonInviteRow(
              key: salonInviteRowKey(invite.inviteId),
              invite: invite,
              cancelling: state.cancelling.contains(invite.inviteId),
              failed: state.failed.contains(invite.inviteId),
              onCancel: () => ref
                  .read(salonInvitesProvider(salonId).notifier)
                  .cancelInvite(invite.inviteId),
            ),
          );
        },
      ),
    );
  }
}

/// «Немає запрошень» — the same empty copy as the invitations screen.
class _EmptyInvites extends StatelessWidget {
  const _EmptyInvites();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return NeumorphicInset(
      key: const Key('team-invites-empty'),
      radius: VelvetRadii.card,
      child: Padding(
        padding: const EdgeInsets.all(VelvetSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: BrandColors.accent.withValues(alpha: 0.14),
              ),
              child: const Icon(
                Icons.group_add_outlined,
                size: 19,
                color: BrandColors.accentDeep,
              ),
            ),
            const SizedBox(width: VelvetSpacing.sm + 2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.salonPendingInvitesEmptyTitle,
                    style: VelvetText.bodyStrong(),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.salonPendingInvitesEmptyBody,
                    style: VelvetText.body(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
