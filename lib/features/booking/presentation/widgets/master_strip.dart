// MasterStrip — the ONE "who you're booking with" identity card, shared by
// every booking screen in both flows (independent-master AND salon).
//
// Transcribed verbatim (tokens, layout, shadows) from
// `docs/signup-designs/BookingServiceSelection/lib/widgets/selection_widgets.dart`
// (`MasterStrip`) / `docs/signup-designs/BookingSlotPicker/lib/widgets/master_strip.dart`.
//
// Content model: avatar · name · title-or-role sub-line · ★ rating (+ review
// count). The card is DATA-AGNOSTIC — it takes primitives, so it can be fed
// from a [Master] ([MasterStrip.fromMaster]), a [SalonMasterSchedule]
// ([MasterStrip.fromSchedule]) or a bare `SalonMasterSummary` (the salon
// master picker, which passes primitives directly). Every booking screen —
// service selector, date, time, confirm, success, salon master picker, salon
// date/time, salon confirm, salon success — renders THIS widget, so a change
// here reaches all of them.
//
// The outer frame (surface, paddings, avatar badge, Hero-flight `Material`
// guard) lives in [MasterStripShell]; any `Hero(tag:)` stays OUTSIDE both, at
// the call sites that own it (`slot_picker_screen.dart`,
// `booking_summary_cards.dart`).

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/master_role_label.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/rating_text.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart'
    show PhotoViewerReport;

import '../../domain/booking.dart';
import '../../domain/booking_display_x.dart';
import '../../domain/salon_master_schedule.dart';
import 'master_strip_shell.dart';

/// A compact "who you're booking with" strip — a camel-wash card with a small
/// raised avatar glyph, the master's name, their title/role sub-line and their
/// ★ rating.
///
/// [showRole] adds the muted sub-line under the name (the master's own
/// [professionalTitle] when set, else the generic [masterRoleLabel] for their
/// [type]); [showRating] adds the trailing camel-★ + [avgRating] readout (plus
/// a muted `(reviewCount)` suffix when there is at least one review). Both
/// default to `false` so a call site can opt into the name-only card.
///
/// A `null` [avgRating] renders the [noRatingLabel] em-dash — the salon
/// roster's convention for "no reviews yet". Every factory below funnels its
/// source's "unrated" shape onto that single null, so no call site can render
/// a damning `0.0` for a master nobody has reviewed yet.
class MasterStrip extends StatelessWidget {
  const MasterStrip({
    super.key,
    required this.name,
    required this.type,
    this.professionalTitle,
    this.avgRating,
    this.reviewCount = 0,
    this.showLabel = true,
    this.showRole = false,
    this.showRating = false,
    this.avatarGradient,
    this.avatarBordered = false,
    this.avatarImageUrl,
    this.onTap,
    this.avatarPreviewOnTap = false,
    this.avatarPreviewReport,
  });

  /// Builds the strip from the independent flow's [Master] domain entity.
  ///
  /// Feeds [MasterRatingX.displayRating], not the raw `avgRating`: since the
  /// rating became nullable the raw field can still arrive as a stale `0.0`
  /// from a pre-Phase-240 payload, and `displayRating` folds that, a genuine
  /// null and a `reviewCount == 0` onto one null so the star and the readout
  /// cannot disagree (same getter `PublicMasterProfileScreen` renders).
  MasterStrip.fromMaster(
    Master master, {
    super.key,
    this.showLabel = true,
    this.showRole = false,
    this.showRating = false,
    this.avatarGradient,
    this.avatarBordered = false,
    this.onTap,
    this.avatarPreviewOnTap = false,
    this.avatarPreviewReport,
  }) : name = '${master.firstName} ${master.lastName}'.trim(),
       type = master.type,
       professionalTitle = master.professionalTitle,
       avgRating = master.displayRating,
       reviewCount = master.reviewCount,
       avatarImageUrl = master.avatarUrl;

  /// Builds the strip from the salon flow's per-master [SalonMasterSchedule]
  /// (the "Час" slide header, the confirm card, the success card).
  MasterStrip.fromSchedule(
    SalonMasterSchedule schedule, {
    super.key,
    this.showLabel = true,
    this.showRole = false,
    this.showRating = false,
    this.avatarGradient,
    this.avatarBordered = false,
    this.onTap,
    this.avatarPreviewOnTap = false,
    this.avatarPreviewReport,
  }) : name = '${schedule.firstName} ${schedule.lastName}'.trim(),
       type = schedule.type,
       professionalTitle = schedule.professionalTitle,
       avgRating = (schedule.reviewCount > 0) ? schedule.avgRating : null,
       reviewCount = schedule.reviewCount,
       avatarImageUrl = schedule.avatarUrl;

  /// Builds the strip from a placed [Booking] — «Деталі запису» and «Залишити
  /// відгук», the two screens that show the master AFTER the booking exists.
  ///
  /// Replaces the former `MasterStripFromBooking` adapter that lived in
  /// `booking_detail_screen.dart`: the rating fields the adapter was missing
  /// now ride on the booking itself (`masterAvgRating`/`masterReviewCount`,
  /// backend Phase 240), so this belongs beside its two sibling factories
  /// rather than as a fourth widget.
  ///
  /// A booking carries no live [MasterType] on the wire, so the sub-line's
  /// generic fallback is derived from `atSalon` instead — the same
  /// salon-vs-independent split [masterRoleLabel] makes.
  ///
  /// [showRating] defaults to `true` here: both call sites want it, and the
  /// whole point of the factory is that a booking finally carries the rating.
  MasterStrip.fromBooking(
    Booking booking, {
    super.key,
    this.showLabel = true,
    this.showRole = true,
    this.showRating = true,
    this.avatarGradient,
    this.avatarBordered = false,
    this.onTap,
    this.avatarPreviewOnTap = false,
    this.avatarPreviewReport,
    bool firstNameOnly = false,
  }) : name = firstNameOnly ? booking.masterFirstNameOnly : booking.masterName,
       type = booking.atSalon
           ? MasterType.salonMaster
           : MasterType.independentMaster,
       professionalTitle = booking.masterProfessionalTitle,
       // An unreviewed master must read «—», never «0.0». Routed through
       // `BookingDisplayX.masterDisplayRating` — the booking-side twin of
       // `MasterRatingX.displayRating` that `fromMaster` above uses — so this
       // factory folds ALL THREE "no rating yet" shapes, not just a known-zero
       // review count. Guarding on the count alone let `masterAvgRating: 0.0`
       // with an ABSENT count render «0.0», the exact artefact this surface
       // exists to remove.
       avgRating = booking.masterDisplayRating,
       reviewCount = booking.masterReviewCount ?? 0,
       avatarImageUrl = booking.masterAvatarUrl;

  /// Master display name (already joined — "Олена Ковальчук").
  final String name;

  /// Role / tenure type — the sub-line fallback when no title is set.
  final MasterType type;

  /// The master's own professional title, preferred over the generic role
  /// label whenever it is non-blank.
  final String? professionalTitle;

  /// Average review rating, or `null` when the master has no reviews yet.
  final double? avgRating;

  /// Total number of reviews — rendered as the muted `(n)` suffix when > 0.
  final int reviewCount;

  /// Renders the muted «Запис до майстра» caption above the name. Off on the
  /// salon master PICKER, where no master has been chosen yet, so the caption
  /// would be both untrue and repeated once per row.
  final bool showLabel;

  /// Adds the muted title/role sub-line under the name.
  final bool showRole;

  /// Adds the trailing ★ rating (+ review count) readout.
  final bool showRating;

  /// Two-stop diagonal avatar gradient; `null` falls back to the independent
  /// flow's default camel→mocha wash.
  final List<Color>? avatarGradient;

  /// Adds the salon flow's translucent-white avatar ring.
  final bool avatarBordered;

  /// Phase 9.7 — the master's photo URL. Derived by the `from*` factories from
  /// their source model; `null` renders the gradient glyph as before.
  final String? avatarImageUrl;

  /// ADDITIVE (2026-11-21): forwarded to
  /// [MasterStripShell.avatarPreviewOnTap]; `false` (the default) changes
  /// nothing.
  final bool avatarPreviewOnTap;

  /// ADDITIVE (MOD-39): with [avatarPreviewOnTap], the viewer's «Поскаржитися»
  /// for this profile (forwarded to [MasterStripShell.avatarPreviewReport]).
  /// `null` (the default) → no report button.
  final PhotoViewerReport? avatarPreviewReport;

  /// Makes the card tappable; `null` leaves it inert.
  ///
  /// ## Tappability policy (locked — MAS-39, widened 2026-11-16)
  ///
  /// Every CLIENT booking screen whose top carries this card — service
  /// selection, date, time (new booking AND reschedule), confirm, «Деталі
  /// запису», «Залишити відгук», salon «Час» / confirm / success — makes it
  /// TAPPABLE via `masterProfileTap` / `clientMasterProfileTap`
  /// (`master_profile_tap.dart`): a `push` of the master's public profile,
  /// whose back button / system back returns with the screen's state intact.
  /// The profile hides its book CTA from every entry except «Деталі запису».
  ///
  ///  * INERT for a provider/staff viewer (the profile route is
  ///    `clientOnlyGuard`ed) and on an empty master id.
  ///  * The salon master PICKER passes its own selection callback instead:
  ///    there the tap CHOOSES the master, it does not navigate away.
  ///
  /// Booking details is also the only route to a master's profile for a
  /// `NOT_COMPLETED` booking, whose action footer is deliberately empty.
  final VoidCallback? onTap;

  /// Shown in place of the rating when the master has no reviews yet. Public
  /// so a call site that must build its own semantics label for a row wrapping
  /// this card (`SalonMasterSelectionScreen`) reads the same placeholder.
  static const String noRatingLabel = '—';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Prefer the master's own professional title; fall back to the generic
    // role label only when no title is set. Mirrors the same idiom used on
    // `SalonMasterSelectionScreen` / `PublicSalonProfileScreen`.
    final String? title = professionalTitle?.trim();
    final String subtitle = (title != null && title.isNotEmpty)
        ? title
        : masterRoleLabel(type, l10n);
    final double? rating = avgRating;
    final String ratingLabel = rating == null
        ? noRatingLabel
        : ratingText(rating, l10n.localeName);

    final String semanticsLabel = showRating
        ? l10n.bookingSummaryMasterSemantics(
            name,
            subtitle,
            ratingLabel,
            l10n.salonReviewCountLabel(reviewCount),
          )
        : l10n.bookingMasterStripSemantics(name, subtitle);

    return MasterStripShell(
      semanticsLabel: semanticsLabel,
      onTap: onTap,
      name: name,
      topLabel: showLabel ? l10n.bookingMasterStripLabel : null,
      avatarGradient: avatarGradient,
      avatarBordered: avatarBordered,
      avatarImageUrl: avatarImageUrl,
      avatarPreviewOnTap: avatarPreviewOnTap,
      avatarPreviewReport: avatarPreviewReport,
      middleLine: showRole
          ? Text(
              subtitle,
              style: VelvetText.feedbackMutedSm,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            )
          : null,
      trailing: showRating
          ? MasterRatingReadout(avgRating: rating, reviewCount: reviewCount)
          : null,
    );
  }
}

/// The camel-★ rating readout — `★ 4.8 (12)`, or `★ —` when the master has no
/// reviews yet.
///
/// Extracted from [MasterStrip]'s trailing slot so the leave-review screen's
/// [MasterFeedbackCard], which cannot use the strip itself (it carries an
/// extra visit-context line the strip has no slot for), renders the byte-same
/// composition rather than a near-miss copy. This is the ONE place the app
/// decides what a rating looks like inside a booking-flow identity card.
class MasterRatingReadout extends StatelessWidget {
  const MasterRatingReadout({
    super.key,
    required this.avgRating,
    required this.reviewCount,
    this.opacity = 1.0,
    this.compact = false,
  });

  /// `null` renders [MasterStrip.noRatingLabel] — never a `0.0`.
  final double? avgRating;

  /// Rendered as the muted `(n)` suffix, suppressed entirely at zero: «(0)»
  /// beside an em-dash would be noise, and the em-dash already says it.
  final int reviewCount;

  /// Alpha multiplier applied to every color in this readout — 1.0 (default)
  /// renders identically to before this param existed. Additive: lets
  /// `salon_booking_wizard_steps.dart`'s `_SalonMasterTile` dim a
  /// non-covering master's rating without wrapping the whole tile subtree in
  /// `Opacity` (mobile-perf P1, Phase 250 — a subtree `Opacity` forces a
  /// `saveLayer` per non-covering tile on screen).
  final double opacity;

  /// Phase 21.12 — the roster-chip size. `false` (the default) renders exactly
  /// what every pre-existing call site renders today: a 16dp star, the
  /// [VelvetText.bodyStrong14] figure and a 2dp gap between them.
  ///
  /// `true` drops both to the salon board's roster-chip scale (an 11dp star,
  /// [VelvetText.timelineColumnRating], a 1dp gap). ADDITIVE, so the strip's
  /// star is still THIS widget's star — the alternative was a second, drifting
  /// «★ 4.8» spelling inside `master_column_strip.dart`, which is exactly what
  /// this class was extracted to prevent (see its doc above).
  ///
  /// [reviewCount] is still honoured when non-zero; the roster chip simply
  /// passes `0`, because at 148dp the trailing figure must unambiguously be
  /// the DAY'S BOOKING COUNT.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final double? rating = avgRating;
    final bool dimmed = opacity != 1.0;
    Color fade(Color color) =>
        dimmed ? color.withValues(alpha: color.a * opacity) : color;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        AppIcon(
          BeauticaAssetIcons.star,
          size: compact ? 11 : 16,
          color: fade(BrandColors.accent),
        ),
        SizedBox(width: compact ? 1 : 2),
        Text(
          rating == null
              ? MasterStrip.noRatingLabel
              : ratingText(
                  rating,
                  Localizations.localeOf(context).languageCode,
                ),
          style: compact
              ? VelvetText.timelineColumnRating
              : VelvetText.bodyStrong14.copyWith(color: fade(BrandColors.text)),
        ),
        if (reviewCount > 0) ...<Widget>[
          const SizedBox(width: 3),
          Text(
            '($reviewCount)',
            style: VelvetText.bookFeedbackMuted115.copyWith(
              color: fade(BrandColors.muted),
            ),
          ),
        ],
      ],
    );
  }
}
