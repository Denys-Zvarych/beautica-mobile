// Phase 13.6 — Salon public service catalogue accordion ("Послуги" tab).
//
// Ported from the approved preview app at
// `docs/signup-designs/PublicSalonProfile/lib/widgets/salon_services.dart`,
// wired to the real [SalonServiceCategoryEntry] / [SalonCatalogService]
// domain models loaded from `GET /salons/{salonId}/services` instead of the
// preview's static mock catalogue.
//
// Reproduces the BookingServiceSelection vocabulary (carved-card category
// header + raised count badge + camel chevron + `AnimatedSize` expand) MINUS
// all selection machinery — no checkboxes, no selected-count badge, no
// pinned summary bar. NOTE: the real booking service-selection screen
// (Phase 14.1) has not shipped yet in this codebase (only a placeholder route
// exists), so this accordion is transcribed directly from the preview rather
// than mirrored from a live sibling widget.
//
// On load the first category is expanded and the rest collapsed.
//
// Phase 699 — with [SalonServicesAccordion.onBook] the rows are the shared
// [CatalogueBookRow] (each with its own book button); without it they are the
// inert [_SalonServiceRow] (salon management). Tapping a row does nothing.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/icons/category_icon_glyph.dart';
import 'package:beautica_mobile/core/icons/category_icons.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/catalogue_book_row.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/salon_service_catalogue.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/name_with_hint.dart';

import '../../domain/salon_service_catalog.dart';

/// Phase 470 — copy hints per catalogue, memoised on the `categories` list's
/// identity (the provider's value) so the rule runs once per load, not per
/// build.
final Expando<Map<String, String>> _hintsByCatalogue =
    Expando<Map<String, String>>('salonCatalogNameHints');

/// The categories + services accordion.
///
/// A plain [StatelessWidget] over a list of [_SalonCategoryGroup] rows
/// (mobile-perf MEDIUM fix, Phase 13.6 audit): each category owns its own
/// `_expanded` bool in its own [State], so toggling one category's disclosure
/// only rebuilds THAT category's subtree instead of every category group in
/// the accordion (the previous top-level `setState` regenerated the whole
/// widget list on every toggle).
///
/// 2026-09-13 audit (M9) — the doc above used to claim a `ListView.builder`.
/// The body was, and in the default box form still is, a plain [Column]: this
/// widget is mounted inside somebody else's scrollable, so it cannot own a
/// `ListView` without nesting two scroll views. Use [SalonServicesAccordion
/// .sliver] from a [CustomScrollView] to get genuine laziness; the per-group
/// body is lazy in BOTH forms since the same audit (see
/// [_SalonCategoryGroupState.build]).
class SalonServicesAccordion extends StatelessWidget {
  const SalonServicesAccordion({
    super.key,
    required this.categories,
    this.onBook,
  }) : _asSliver = false;

  /// 2026-09-13 audit (M9) — the LAZY form, for a [CustomScrollView] host.
  ///
  /// Renders the identical groups with the identical horizontal padding, but
  /// contributes a [SliverList.builder] instead of a [Column], so off-screen
  /// category groups are never built. Additive and opt-in: the default
  /// constructor above, and therefore every pre-existing call site, is
  /// untouched — `public_salon_profile_screen.dart` mounts this inside a box
  /// [Column] and MUST keep the box form.
  const SalonServicesAccordion.sliver({
    super.key,
    required this.categories,
    this.onBook,
  }) : _asSliver = true;

  final List<SalonServiceCategoryEntry> categories;

  /// Which of the two forms this instance is. Private: the choice is made by
  /// picking a constructor, never by passing a flag.
  final bool _asSliver;

  /// Books the service with this id. `null` = no row buttons.
  final ValueChanged<String>? onBook;

  /// One group plus the inter-group gap, shared verbatim by both forms so the
  /// sliver and the box render identically.
  Widget _group(int i, Map<String, String> hints) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: i < categories.length - 1 ? VelvetSpacing.md : 0,
      ),
      child: _SalonCategoryGroup(
        category: categories[i],
        hints: hints,
        onBook: onBook,
        // Seeds the first category open on load; the rest start
        // collapsed. Each group's own State owns this after the
        // first build, so re-builds of THIS StatelessWidget (e.g. a
        // sibling category toggling) never reset an already-toggled
        // group back to its initial value.
        initiallyExpanded: i == 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, String> hints = _hintsByCatalogue[categories] ??=
        salonCatalogNameHints(categories);
    if (_asSliver) {
      return SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.lg),
        sliver: SliverList.builder(
          itemCount: categories.length,
          itemBuilder: (BuildContext context, int i) => _group(i, hints),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int i = 0; i < categories.length; i++) _group(i, hints),
        ],
      ),
    );
  }
}

/// One category's disclosure header + its (collapsible) service rows.
/// Owns its own expand/collapse state so toggling it never rebuilds sibling
/// category groups.
class _SalonCategoryGroup extends StatefulWidget {
  const _SalonCategoryGroup({
    required this.category,
    required this.initiallyExpanded,
    required this.onBook,
    this.hints = const <String, String>{},
  });

  final SalonServiceCategoryEntry category;

  /// Copy hints for the WHOLE catalogue, keyed by service id (Phase 470).
  final Map<String, String> hints;
  final bool initiallyExpanded;
  final ValueChanged<String>? onBook;

  @override
  State<_SalonCategoryGroup> createState() => _SalonCategoryGroupState();
}

class _SalonCategoryGroupState extends State<_SalonCategoryGroup> {
  late bool _expanded = widget.initiallyExpanded;

  void _toggleExpand() => setState(() => _expanded = !_expanded);

  /// The expanded body. 2026-09-13 audit (M9) — called ONLY from the
  /// `_expanded` arm below. It used to be a `final Widget rows = ...` built at
  /// the top of `build`, i.e. every service row of every category was
  /// allocated on every build and then thrown away by the collapse gate.
  Widget _rows(SalonServiceCategoryEntry cat) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final SalonCatalogService s in cat.services)
          Padding(
            padding: const EdgeInsets.only(top: VelvetSpacing.md),
            child: widget.onBook == null
                ? _SalonServiceRow(service: s, hint: widget.hints[s.id])
                : CatalogueBookRow(
                    row: salonCatalogueRow(s, hint: widget.hints[s.id]),
                    onBook: widget.onBook,
                    keyPrefix: 'salon-service',
                  ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final SalonServiceCategoryEntry cat = widget.category;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SalonCategoryHeader(
          label: cat.displayName,
          count: cat.count,
          expanded: _expanded,
          onTap: _toggleExpand,
          // `SalonServiceCategoryEntry.category` is the backend's stable
          // uppercase slug (see the domain model doc). The salon offering
          // is master-performed only (locked product decision) so the
          // backend always sends a real, non-blank slug here — there is no
          // client-side "uncategorized" bucket on this surface the way the
          // master's own services list has. Passed raw anyway:
          // `_SalonCategoryHeader` resolves its icon via
          // `categoryIconOrNullFor`, which already treats a blank slug as
          // "no icon" — no local isEmpty gate needed here.
          slug: cat.category,
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _expanded
              // One layer for the whole category, so its rows' shadows are not
              // repainted on every frame of the opening.
              ? RepaintBoundary(child: _rows(cat))
              : const SizedBox(width: double.infinity, height: 0),
        ),
      ],
    );
  }
}

/// A category disclosure header — an EXTRUDED card pillow carrying the
/// category title on the left, a small RAISED count badge on the right, and a
/// camel chevron that rotates from "points right" (collapsed) to "points
/// down" (expanded).
class _SalonCategoryHeader extends StatelessWidget {
  const _SalonCategoryHeader({
    required this.label,
    required this.count,
    required this.expanded,
    required this.onTap,
    this.slug,
  });

  final String label;
  final int count;
  final bool expanded;
  final VoidCallback onTap;

  /// Additive — the backend's stable uppercase category slug (blank or
  /// `null` both mean "uncategorized"), resolved via [categoryIconOrNullFor]
  /// (same convention as
  /// `CategorySection`/`ServiceCategoryCard`/`CatalogueCategoryHeader`).
  ///
  /// The 20dp icon slot and its trailing spacer are ALWAYS reserved in the
  /// header `Row` — only the glyph inside is conditional on the resolved
  /// result. Every label sits 28dp further right than it would with no slot
  /// at all, whether or not its category has an icon.
  final String? slug;

  static final TextStyle _headerStyle = VelvetText.subheading16;

  // Matches the sibling list-row surfaces' 20dp glyph.
  static const double _iconSize = 20;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final String? iconAsset = categoryIconOrNullFor(categoryKey: slug);
    return Semantics(
      button: true,
      header: true,
      expanded: expanded,
      label: l10n.salonServiceCategoryHeaderSemanticLabel(
        label,
        count,
        expanded
            ? l10n.salonServiceCategoryExpanded
            : l10n.salonServiceCategoryCollapsed,
      ),
      child: GestureDetector(
        key: Key('salon-service-category-$label'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: VelvetSpacing.md,
            vertical: VelvetSpacing.sm + 2,
          ),
          decoration: BoxDecoration(
            color: BrandColors.base,
            borderRadius: BorderRadius.circular(VelvetRadii.card),
            boxShadow: VelvetShadows.extrudedCard,
          ),
          child: Row(
            children: <Widget>[
              // Leading category glyph — see [slug]'s doc: this SizedBox
              // and the spacer below are unconditional; only the glyph is.
              SizedBox(
                width: _iconSize,
                height: _iconSize,
                child: iconAsset == null
                    ? null
                    : CategoryIconGlyph(
                        iconAsset,
                        categoryKey: slug,
                        size: _iconSize,
                        color: BrandColors.accentDeep,
                      ),
              ),
              const SizedBox(width: VelvetSpacing.sm),
              Expanded(
                child: Text(
                  label,
                  style: _headerStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: VelvetSpacing.sm),
              _CountBadge(count: count),
              const SizedBox(width: VelvetSpacing.sm),
              AnimatedRotation(
                turns: expanded ? 0.0 : -0.25,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 22,
                  color: BrandColors.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small RAISED count pill on the right of a category header.
class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: VelvetSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: BrandColors.base,
        borderRadius: BorderRadius.circular(999),
        boxShadow: VelvetShadows.extrudedSmall,
      ),
      child: Text(
        '$count',
        style: VelvetText.bookFeedback125w800.copyWith(
          color: BrandColors.textSecondary,
        ),
      ),
    );
  }
}

/// The inert service row (no `onBook`): a raised neumorphic tile carrying the
/// service name + a muted duration on the left and the camel price on the
/// right.
class _SalonServiceRow extends StatelessWidget {
  const _SalonServiceRow({required this.service, this.hint});

  final SalonCatalogService service;

  /// Phase 470 — the copy hint after the name; `null` renders as before.
  final String? hint;

  /// Compact metadata scale (12.5 sp) matching the reference screen's
  /// `_MetaItem._valueStyle` in `services_list_screen.dart` — NOT the 15 sp
  /// `bodyStrong()` base, which visibly overpowers the 12 sp duration label
  /// next to it. Hoisted to a static so build() never allocates a new
  /// [TextStyle] per frame (matches the perf pattern used throughout
  /// `VelvetText` call sites in this codebase).
  static final TextStyle _priceStyle = VelvetText.pillSm;

  /// Name scale matching the reference screen's `_ServiceInfo._nameStyle` in
  /// `services_list_screen.dart` — Comfortaa `cardTitle()` at 15 sp with a
  /// tight 1.15 line-height (NOT the 1.5 line-height of `bodyStrong()`,
  /// which visibly bulks up each row). Hoisted to a static so build() never
  /// allocates a new [TextStyle] per frame.
  static final TextStyle _nameStyle = VelvetText.svcCardName;

  /// Phase 470 — the copy hint after the name (469 hint styling).
  static final TextStyle _hintStyle = _nameStyle.copyWith(
    color: BrandColors.textSecondary,
  );

  /// Duration meta scale matching the reference screen's
  /// `_MetaItem._valueStyle` in `services_list_screen.dart` — `pill()` at
  /// 12.5 sp (bold, camel `accentDeep`, baked into the `pill()` base) — NOT
  /// a muted `feedback()` 12 sp label. The name and price scales were
  /// already migrated to the reference in earlier fixes (9f8011e, 541a71e);
  /// this one was missed. Hoisted to a static so build() never allocates a
  /// new [TextStyle] per frame.
  static final TextStyle _durationStyle = VelvetText.pillSm;

  @override
  Widget build(BuildContext context) {
    final String name = service.name;
    final String duration = service.durationLabel;
    final String price = service.priceDisplay;

    final Widget tile = Container(
      decoration: BoxDecoration(
        color: BrandColors.base,
        borderRadius: BorderRadius.circular(VelvetRadii.field),
        boxShadow: VelvetShadows.extrudedSmall,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: VelvetSpacing.sm + 4,
        vertical: VelvetSpacing.sm + 2,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                NameWithHint(
                  name: name,
                  nameStyle: _nameStyle,
                  hint: hint,
                  hintStyle: _hintStyle,
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.schedule_outlined,
                      size: 13,
                      color: BrandColors.accent,
                    ),
                    const SizedBox(width: VelvetSpacing.xs),
                    Flexible(
                      child: Text(
                        duration,
                        style: _durationStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: VelvetSpacing.sm),
          Text(price, style: _priceStyle),
        ],
      ),
    );

    return Semantics(
      // mobile-qa (2026-09-14) — the locale-independent handle on a
      // salon-management «Послуги» row; [CatalogueBookRow] carries the same
      // key in the booking arm, and exactly one arm renders per service.
      key: Key('salon-service-row-${service.id}'),
      label: '$name, $duration, $price',
      // The label already says everything the tile shows — drop the child
      // Texts so the row is announced exactly once.
      excludeSemantics: true,
      child: tile,
    );
  }
}
