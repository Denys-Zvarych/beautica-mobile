// The two-segment staff-role toggle (Адміністратор | Майстер) — a recessed
// inset track holding both segments, with the active half a raised
// camel-gradient pillow that slides between positions.
//
// PROMOTED (phase 672) from `InviteStaffScreen`'s private `_RoleToggle`:
// its second consumer is the salon setup hub's «Команда» invite rows, which
// render the SAME toggle at row height via the additive [compact] flag. With
// [compact] false (the default) the widget renders exactly as it always did in
// the invite form.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

/// Widget key of the «Адміністратор» half of the role toggle.
///
/// The segments are keyed (rather than addressed by their glyph) because
/// `Icons.admin_panel_settings_outlined` / `Icons.brush_outlined` are ALSO the
/// `SalonInviteRow` role-chip glyphs — deliberately, so the two surfaces read
/// as one system — which made `find.byIcon(...)` ambiguous the moment the
/// invite screen grew its own pending block. A key is the only finder that
/// stays unambiguous as the tree gains more role glyphs.
const Key kInviteRoleAdminKey = Key('invite_role_admin');

/// Widget key of the «Майстер» half of the role toggle — see
/// [kInviteRoleAdminKey].
const Key kInviteRoleMasterKey = Key('invite_role_master');

class SalonRoleToggle extends StatelessWidget {
  const SalonRoleToggle({
    super.key,
    required this.role,
    required this.onChanged,
    this.compact = false,
    this.adminKey = kInviteRoleAdminKey,
    this.masterKey = kInviteRoleMasterKey,
  });

  final UserRole role;
  final ValueChanged<UserRole> onChanged;

  /// Row-height variant for a list of invite rows: field height, no glyphs,
  /// short labels («Майстер» | «Адмін», master first). Default false = the
  /// invite form's full-width toggle.
  final bool compact;

  /// Keys of the two halves — several compact toggles can share a screen, so a
  /// row passes its own. Defaults are the invite form's constants.
  final Key adminKey;
  final Key masterKey;

  static const double _height = 52;
  static const double _pad = VelvetSpacing.xs;

  // Compact geometry (preview `_CompactRoleToggle`).
  static const double _compactSeg = 56;
  static const double _compactPad = 3;
  static final TextStyle _compactOn = VelvetText.label().copyWith(
    color: BrandColors.white,
    fontWeight: FontWeight.w700,
  );
  static final TextStyle _compactOff = VelvetText.label().copyWith(
    color: BrandColors.textSecondary,
  );

  @override
  Widget build(BuildContext context) {
    if (compact) return _buildCompact(context);
    final l10n = AppLocalizations.of(context);
    return NeumorphicInset(
      radius: VelvetRadii.button,
      child: Padding(
        padding: const EdgeInsets.all(_pad),
        child: SizedBox(
          height: _height - (_pad * 2),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double half = constraints.maxWidth / 2;
              // mobile-perf MEDIUM fix — the AnimatedAlign's sliding pillow
              // repaints every animation tick (240ms each toggle); without a
              // boundary that repaint propagates up into the surrounding
              // form's layer, same class of fix as `NeumorphicButton`'s own
              // press-animation `RepaintBoundary` (Phase 2.17 fix P1-2).
              return RepaintBoundary(
                child: Stack(
                  children: <Widget>[
                    AnimatedAlign(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      alignment: role == UserRole.salonAdmin
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                      child: Container(
                        width: half,
                        height: _height - (_pad * 2),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              BrandColors.accentLatte,
                              BrandColors.accentDeep,
                            ],
                          ),
                          borderRadius: BorderRadius.all(Radius.circular(12)),
                          boxShadow: VelvetShadows.extrudedSmall,
                        ),
                      ),
                    ),
                    Row(
                      children: <Widget>[
                        _RoleSegment(
                          key: adminKey,
                          selected: role == UserRole.salonAdmin,
                          icon: Icons.admin_panel_settings_outlined,
                          label: l10n.inviteStaffRoleAdmin,
                          onTap: () => onChanged(UserRole.salonAdmin),
                        ),
                        _RoleSegment(
                          key: masterKey,
                          selected: role == UserRole.salonMaster,
                          icon: Icons.brush_outlined,
                          label: l10n.inviteStaffRoleMaster,
                          onTap: () => onChanged(UserRole.salonMaster),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildCompact(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final bool admin = role == UserRole.salonAdmin;
    return SizedBox(
      width: _compactSeg * 2 + _compactPad * 2,
      height: VelvetSizes.field,
      child: NeumorphicInset(
        radius: VelvetRadii.button,
        child: Stack(
          children: <Widget>[
            // The sliding pillow repaints every animation tick; isolate it
            // (compact path only — the default render is untouched).
            RepaintBoundary(
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                alignment: admin ? Alignment.centerRight : Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.all(_compactPad),
                  child: Container(
                    width: _compactSeg,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          BrandColors.accentLatte,
                          BrandColors.accentDeep,
                        ],
                      ),
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                      boxShadow: VelvetShadows.extrudedSmall,
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: <Widget>[
                _compactHalf(
                  key: masterKey,
                  selected: !admin,
                  semantic: l10n.inviteStaffRoleMaster,
                  text: l10n.inviteStaffRoleMaster,
                  onTap: () => onChanged(UserRole.salonMaster),
                ),
                _compactHalf(
                  key: adminKey,
                  selected: admin,
                  semantic: l10n.inviteStaffRoleAdmin,
                  text: l10n.salonSetupTeamRoleAdminShort,
                  onTap: () => onChanged(UserRole.salonAdmin),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// One full-height half; the whole half is the hit area.
  Widget _compactHalf({
    required Key key,
    required bool selected,
    required String semantic,
    required String text,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: semantic,
        excludeSemantics: true,
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            // R5: never breaks mid-word at large text; the 118 dp width stays.
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  text,
                  maxLines: 1,
                  softWrap: false,
                  style: selected ? _compactOn : _compactOff,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleSegment extends StatelessWidget {
  const _RoleSegment({
    super.key,
    required this.selected,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  // mobile-perf LOW fix — only two (selected/unselected) label styles ever
  // exist; `.copyWith` was reallocating one of these two on every rebuild
  // (each toggle animation frame included). Hoisted to the two static
  // variants and picked by `selected`, mirroring `NeumorphicButton`'s own
  // `_ctaDisabledStyle` precedent.
  static final TextStyle _selectedLabelStyle = VelvetText.cta().copyWith(
    color: BrandColors.white,
    fontWeight: FontWeight.w700,
  );
  static final TextStyle _unselectedLabelStyle = VelvetText.cta().copyWith(
    color: BrandColors.textSecondary,
    fontWeight: FontWeight.w600,
  );

  @override
  Widget build(BuildContext context) {
    final Color fg = selected ? BrandColors.white : BrandColors.textSecondary;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: VelvetSpacing.xs),
                Flexible(
                  child: Text(
                    label,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: selected
                        ? _selectedLabelStyle
                        : _unselectedLabelStyle,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
