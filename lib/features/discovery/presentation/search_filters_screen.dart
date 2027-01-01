// Phase 13.3 — CLIENT Пошук (Search) filters screen.
//
// The elevated-center bottom-nav tab (branch index 2). Ports the approved
// preview `docs/signup-designs/SearchBooking/lib/screens/search_filters_screen.dart`
// into the real Riverpod + go_router structure, mapping the preview's standalone
// tokens to the in-app VelvetTouch design system.
//
// Layout (scrollable body + CTA floating over it, [FloatingFooter]):
//   1. Top bar — shared [ClientTopBar] (wordmark · bell · burger). Branch root,
//      so no back button.
//   2. Pill search field — «Пошук майстра або послуги». LIVE end-to-end: the
//      text is written onto [SearchFilters.query] and forwarded to the backend
//      `q` param by the repository on BOTH `/search/masters` and
//      `/search/salons`. (An older comment here claimed the field was "inert
//      backend-side in v1" — that was never true of the shipped backend and is
//      corrected.) A term of 1–2 characters is below the backend minimum: it is
//      never applied and it CLEARS any previously applied query. Suggestions
//      show from the first letter; the red error comes only when a search is
//      tried («Показати майстрів» or the keyboard's search key).
//      Salon-employed masters are deliberately NOT name-searchable — search
//      covers independent masters + salons — so the field never promises them.
//   3. «Місто» — recessed select row → opens the existing locality picker
//      (Phase 346: one «Населений пункт» autocomplete, not an oblast → city
//      cascade) and writes the chosen settlement onto SearchFilters.
//   4. «Категорія» — a horizontal rail of ALL approved categories
//      ([CategoryRailTile]), each tile sized to its label so the full name
//      shows. Populated from the live
//      `approvedCategoriesProvider`; single-select. Tapping a category reveals
//      its bookable SERVICES as chips in a recessed [ServiceChipDrawer] below
//      (multi-select, second level — Variant A «Рейка + послуги»).
//   5. «Вартість послуги» — single-thumb price slider with a live «до N ₴»
//      readout (collapses to «будь-яка» at the ceiling).
//   6. Floating «Показати майстрів» CTA → pushes /search/results with the
//      assembled [SearchFilters] in `extra`.
//
// The screen assembles [SearchFilters] only; it never calls the search
// repository (that is the results screen's job — phase 13.x). go_router only;
// no Navigator. Every user-facing string flows through AppLocalizations except
// backend data (city / category names) and numeric prices.

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';

import '../../../core/icons/category_icons.dart';
import '../../../core/theme/brand_colors.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';
import '../../../core/widgets/neumorphic.dart';
import '../../../l10n/app_localizations.dart';
import '../../../routing/route_names.dart';
import '../../location/domain/city_district.dart';
import '../../location/presentation/saved_settlement_label.dart';
import '../../location/presentation/widgets/locality_picker_sheet.dart';
import '../../location/presentation/widgets/settlement_locality_field.dart';
import '../../location/presentation/widgets/settlement_select_field.dart';
import '../../location/state/location_providers.dart';
import '../../services/data/service_repository.dart';
import '../../services/domain/service_category_option.dart';
import '../data/category_service_providers.dart';
import '../domain/category_service_option.dart';
import '../domain/search_filters.dart';
import '../domain/search_suggestion.dart';
import 'search_suggestions_provider.dart';
import 'state/search_filters_controller.dart';
import 'widgets/category_rail.dart';
import 'widgets/locality_tap_row.dart';
import 'package:beautica_mobile/shared/formatters/rating_text.dart';
import 'package:beautica_mobile/shared/widgets/bottom_inset_spacer.dart';
import 'package:beautica_mobile/shared/widgets/edge_fade.dart';
import 'package:beautica_mobile/shared/widgets/floating_footer.dart';
import 'package:beautica_mobile/shared/widgets/search_query_field.dart';
import 'widgets/search_suggestion_list.dart';
import 'widgets/service_chip_drawer.dart';
import 'widgets/service_type_tile.dart';
import 'widgets/staggered_reveal.dart';

/// The CLIENT Пошук (Search) filters screen — branch index 2.
class ClientSearchScreen extends ConsumerStatefulWidget {
  const ClientSearchScreen({super.key});

  @override
  ConsumerState<ClientSearchScreen> createState() => _ClientSearchScreenState();
}

class _ClientSearchScreenState extends ConsumerState<ClientSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  /// Phase 778 D4 — true from the moment a search is tried with a too short text
  /// until the text changes. Gates the field's error.
  final ValueNotifier<bool> _shortTried = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    // Re-hydrate the field from the surviving (keepAlive) DRAFT — what the user
    // last typed — falling back to the applied query. The two agree except when
    // the draft is below the minimum, and in exactly that case seeding from the
    // applied query would restore the old term over the user's own characters.
    final String draft = ref.read(searchQueryDraftControllerProvider);
    final String? query = ref.read(searchFiltersControllerProvider).query;
    final String seed = draft.isNotEmpty ? draft : (query ?? '');
    if (seed.isNotEmpty) {
      _searchController.text = seed;
    }
    // One-time, per-session prefill of the locality filter from the signed-in
    // CLIENT's saved profile location. The controller owns the one-shot +
    // anti-clobber guards (so a back-nav re-entry never re-seeds and a manual
    // change is never overwritten); calling it here on every open is safe. Fired
    // off the build/initState frame (microtask) so it never mutates providers
    // synchronously during widget construction.
    Future<void>.microtask(() {
      if (!mounted) return;
      ref
          .read(searchFiltersControllerProvider.notifier)
          .prefillFromProfileIfNeeded();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    _shortTried.dispose();
    super.dispose();
  }

  /// Settlement chosen in the shared «Населений пункт» autocomplete.
  ///
  /// Phase 346 — replaces the former `_pickRegion` + `_pickCity` pair and the
  /// two bottom sheets behind them. The settlement widget owns the sheet, the
  /// debounce and the label, so this only commits the id and mirrors the label
  /// the widget composed onto the sibling labels controller.
  ///
  /// `selectSettlement` clears any stale district; `cityHasDistricts` is
  /// re-established from the same [districtsOf] read the address screens use,
  /// so the District row below gates on the settlement the user just picked.
  void _onSettlement(String settlementId, String label) {
    final filtersCtrl = ref.read(searchFiltersControllerProvider.notifier);
    filtersCtrl.selectSettlement(cityId: settlementId);
    ref.read(searchFilterLabelsControllerProvider.notifier)
      ..setCityName(label)
      ..setDistrictName(null);
  }

  /// Clears the settlement — back to a nationwide search. The district goes
  /// with it (it is only meaningful inside its settlement).
  void _clearSettlement() {
    ref
        .read(searchFiltersControllerProvider.notifier)
        .selectSettlement(cityId: null);
    ref.read(searchFilterLabelsControllerProvider.notifier)
      ..setCityName(null)
      ..setDistrictName(null);
  }

  /// District field tap — the optional third step (gated on a city that
  /// subdivides). Picking a district commits its id + label; the row also
  /// offers an inline clear to return to a city-wide search.
  Future<void> _pickDistrict() async {
    final l10n = AppLocalizations.of(context);
    final filtersCtrl = ref.read(searchFiltersControllerProvider.notifier);
    final labelsCtrl = ref.read(searchFilterLabelsControllerProvider.notifier);

    final String? cityId = ref.read(searchFiltersControllerProvider).cityId;
    if (cityId == null) return;

    final districtProvider = districtListProvider(cityId);
    final CityDistrict? district = await showLocalityPickerSheet<CityDistrict>(
      context: context,
      provider: districtProvider,
      labelOf: (CityDistrict d) => d.name,
      idOf: (CityDistrict d) => d.id,
      titleLabel: l10n.localityDistrictLabel,
      onRetry: () => ref.invalidate(districtProvider),
    );
    if (district == null || !mounted) return;

    filtersCtrl.selectDistrict(districtId: district.id);
    labelsCtrl.setDistrictName(district.name);
  }

  /// Clears just the (optional) district — back to a city-wide search.
  void _clearDistrict() {
    ref
        .read(searchFiltersControllerProvider.notifier)
        .selectDistrict(districtId: null);
    ref
        .read(searchFilterLabelsControllerProvider.notifier)
        .setDistrictName(null);
  }

  /// Clears every non-location filter back to the prefilled baseline — the
  /// category, the per-service selection, the price band and the free-text
  /// query — while KEEPING the locality that was pre-filled from the client's
  /// saved profile (or manually picked). Also empties the search text field so
  /// its content matches the now-cleared [SearchFilters.query].
  void _clearFilters() {
    ref.read(searchFiltersControllerProvider.notifier).clearFilters();
    _shortTried.value = false;
    _searchController.clear();
  }

  /// Suggestion row tap (Phase 352 D5/D6). Applies the suggestion, closes the
  /// keyboard, and runs the exact same push [_onShowMasters] would — so a
  /// suggestion tap is indistinguishable, results-wise, from typing the label
  /// and pressing «Показати майстрів».
  void _onPickSuggestion(SearchSuggestion suggestion) {
    ref
        .read(searchFiltersControllerProvider.notifier)
        .applySuggestion(suggestion);
    _onShowMasters();
  }

  /// «Показати майстрів». A 1–2 letter text is not searched (the backend would
  /// not honour it): the message appears under the field instead (D3).
  void _onTapShowMasters() {
    if (isBelowSearchMinimum(ref.read(searchQueryDraftControllerProvider))) {
      _shortTried.value = true;
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    _onShowMasters();
  }

  void _onSubmitQuery(String value) {
    if (isBelowSearchMinimum(value)) _shortTried.value = true;
  }

  void _onShowMasters() {
    // D9: the keyboard must not come back with this page.
    FocusManager.instance.primaryFocus?.unfocus();
    // Fold the second-level service selection (held in the sibling
    // [SearchServiceSelectionController]) into the wire-facing filter set at
    // push time. The base controller never stores the slugs itself — they are
    // snapshotted here — so a category switch (which calls
    // SearchServiceSelectionController.clear()) can never leak a stale slug into
    // the applied filters. Forward the assembled set to the results screen via
    // `extra`.
    final SearchFilters base = ref.read(searchFiltersControllerProvider);
    final Set<String> serviceTypeSlugs = ref.read(
      searchServiceSelectionControllerProvider,
    );
    final SearchFilters filters = base.copyWith(
      serviceTypeSlugs: serviceTypeSlugs,
    );
    context.pushOnce(RouteNames.clientSearchResults, extra: filters);
  }

  /// The field's cross: empties the text only, searches nothing (782 D2).
  void _onClearQuery() {
    _shortTried.value = false;
    _searchController.clear();
    ref.read(searchFiltersControllerProvider.notifier).setQuery('');
  }

  /// Mirrors a draft change made while this screen is covered back into its
  /// text box.
  ///
  /// `context.push` leaves this screen MOUNTED under the results screen, so its
  /// `initState` re-hydration never runs on a pop back. The live case is the
  /// results screen's applied-query chip: tapping it routes through
  /// `setQuery('')`, which empties the draft — and this box must come back
  /// empty to match, not still showing the term the user just cleared.
  ///
  /// Driven by the DRAFT, not by [SearchFilters.query], so a below-minimum term
  /// the user typed here (which clears the applied query by contract) is never
  /// overwritten with the previously applied one. The write is a no-op whenever
  /// the box already shows the same term, so typing here never fights its own
  /// caret (a trailing-space edit trims to the same term and is left alone).
  void _syncQueryField(String draft) {
    if (_searchController.text.trim() == draft) return;
    _shortTried.value = false;
    _searchController.text = draft;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    ref.listen<String>(
      searchQueryDraftControllerProvider,
      (String? _, String next) => _syncQueryField(next),
    );

    return Scaffold(
      // Stable branch key carried over from the placeholder this screen
      // replaces, so the client-shell E2E branch-2 assertion keeps a
      // locale-independent target.
      key: const Key('client-branch-search'),
      backgroundColor: BrandColors.base,
      // Top bar (wordmark · bell — Пошук omits the burger) AND bottom nav are
      // hosted by ClientShell — this screen is just the body. The shell owns
      // the single SafeArea(top), so the body must NOT re-wrap one; the
      // bottom inset is [FloatingFooter]'s.
      body: RepaintBoundary(
        // Phase 784 — the list runs behind the button and the nav pill.
        child: FloatingFooter(
          footer: Padding(
            padding: const EdgeInsets.fromLTRB(
              VelvetSpacing.lg,
              VelvetSpacing.sm,
              VelvetSpacing.lg,
              VelvetSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Quiet, low-emphasis reset — ranked clearly BELOW the
                // primary CTA (a small right-aligned pill, not a competing
                // button). Self-renders only when a clearable filter is
                // active.
                _ClearFiltersButton(
                  label: l10n.searchClearFilters,
                  onClear: _clearFilters,
                ),
                NeumorphicButton(
                  key: const Key('search_show_masters_cta'),
                  label: l10n.searchCtaShowMasters,
                  icon: Icons.search_rounded,
                  onPressed: _onTapShowMasters,
                ),
              ],
            ),
          ),
          child: _SoftEdges(
            child: _SearchFiltersBody(
              l10n: l10n,
              scrollController: _scrollController,
              errorGate: _shortTried,
              onSubmitQuery: _onSubmitQuery,
              onClearQuery: _onClearQuery,
              searchController: _searchController,
              onSettlement: _onSettlement,
              onClearSettlement: _clearSettlement,
              onPickDistrict: _pickDistrict,
              onClearDistrict: _clearDistrict,
              onPickSuggestion: _onPickSuggestion,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Soft top edge (phase 778 D5; no bottom edge since phase 784, the content
// shows behind the button).
// ---------------------------------------------------------------------------

/// An [EdgeFade] on the top of the page's list, visible only while there is
/// more above. Driven by a notifier: scrolling rebuilds the fade, never the
/// page.
class _SoftEdges extends StatefulWidget {
  const _SoftEdges({required this.child});

  final Widget child;

  @override
  State<_SoftEdges> createState() => _SoftEdgesState();
}

class _SoftEdgesState extends State<_SoftEdges> {
  final ValueNotifier<bool> _moreAbove = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _moreAbove.dispose();
    super.dispose();
  }

  /// Depth 0 only: the category and service rows scroll too.
  bool _sync(ScrollMetrics metrics, int depth) {
    if (depth != 0) return false;
    final bool next = metrics.extentBefore > 1;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      // Reported from layout: the fade cannot rebuild in this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _moreAbove.value = next;
      });
    } else {
      _moreAbove.value = next;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // Metrics changes (keyboard, new suggestions) come without a scroll.
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (ScrollMetricsNotification n) =>
          _sync(n.metrics, n.depth),
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification n) => _sync(n.metrics, n.depth),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            widget.child,
            ValueListenableBuilder<bool>(
              valueListenable: _moreAbove,
              builder: (BuildContext context, bool more, _) =>
                  EdgeFade(alignment: Alignment.topCenter, visible: more),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// «Скинути фільтри» — quiet secondary reset link.
//
// Sits directly above the primary CTA and reads as a subordinate action: a
// muted, right-aligned small pill (leading refresh glyph), opaque because it
// floats over the moving content (phase 784), and far quieter than «Показати
// майстрів».
//
// Self-renders only when at least one CLEARABLE (non-location) filter is active
// — query, category, per-service selection, a price bound or a rating floor. A location-only
// state (the profile prefill with nothing else picked) never surfaces it, since
// clearing would be a no-op there AND clearing must never wipe the prefilled
// location. Watches only the narrow clearable slice + the sibling per-service
// selection, so an oblast / city / district pick never rebuilds this button.
// ---------------------------------------------------------------------------

class _ClearFiltersButton extends ConsumerWidget {
  const _ClearFiltersButton({required this.label, required this.onClear});

  final String label;
  final VoidCallback onClear;

  static final ButtonStyle _clearStyle = TextButton.styleFrom(
    foregroundColor: BrandColors.muted,
    backgroundColor: BrandColors.base,
    shape: const StadiumBorder(),
    textStyle: VelvetText.discClearButton,
    padding: const EdgeInsets.symmetric(
      horizontal: VelvetSpacing.sm + VelvetSpacing.xs,
      vertical: VelvetSpacing.xs,
    ),
    backgroundBuilder: _raised,
  );

  /// The raised face. Not [Ink], which clips the shadow to the button's box;
  /// the opaque face hides the splash, so a press tints it instead.
  static Widget _raised(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => DecoratedBox(
    decoration: ShapeDecoration(
      color: states.contains(WidgetState.pressed)
          ? Color.alphaBlend(_pressedTint, BrandColors.base)
          : BrandColors.base,
      shape: const StadiumBorder(),
      shadows: VelvetShadows.extrudedSmall,
    ),
    child: child,
  );

  static final Color _pressedTint = BrandColors.muted.withValues(alpha: 0.12);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ({bool hasCategory, bool hasPrice, bool hasRating}) f = ref.watch(
      searchFiltersControllerProvider.select(
        (SearchFilters s) => (
          hasCategory: s.categoryKey != null,
          hasPrice: s.minPrice != null || s.maxPrice != null,
          hasRating: s.minRating != null,
        ),
      ),
    );
    // Keyed off the DRAFT rather than `SearchFilters.query`: a below-minimum
    // term clears the applied query, so watching the applied one would hide the
    // reset link at exactly the moment the box has text the user may want gone.
    final bool hasQuery = ref.watch(
      searchQueryDraftControllerProvider.select((String d) => d.isNotEmpty),
    );
    final bool hasServices = ref.watch(
      searchServiceSelectionControllerProvider.select(
        (Set<String> s) => s.isNotEmpty,
      ),
    );
    final bool anyActive =
        hasQuery || f.hasCategory || f.hasPrice || f.hasRating || hasServices;
    if (!anyActive) return const SizedBox.shrink();

    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(bottom: VelvetSpacing.xs),
        child: TextButton.icon(
          key: const Key('search_clear_filters'),
          onPressed: onClear,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: Text(label),
          style: _clearStyle,
          // A backgroundBuilder clips by default, which would cut the shadow.
          clipBehavior: Clip.none,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Body — scrollable filter sections.
// ---------------------------------------------------------------------------

class _SearchFiltersBody extends ConsumerWidget {
  const _SearchFiltersBody({
    required this.l10n,
    required this.scrollController,
    required this.errorGate,
    required this.onSubmitQuery,
    required this.onClearQuery,
    required this.searchController,
    required this.onSettlement,
    required this.onClearSettlement,
    required this.onPickDistrict,
    required this.onClearDistrict,
    required this.onPickSuggestion,
  });

  final AppLocalizations l10n;
  final ScrollController scrollController;
  final ValueNotifier<bool> errorGate;
  final ValueChanged<String> onSubmitQuery;
  final VoidCallback onClearQuery;
  final TextEditingController searchController;
  final void Function(String settlementId, String label) onSettlement;
  final VoidCallback onClearSettlement;
  final VoidCallback onPickDistrict;
  final VoidCallback onClearDistrict;
  final ValueChanged<SearchSuggestion> onPickSuggestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // No broad watch here: the body shell never needs to rebuild on a filter
    // change. Each section below self-watches only the slice it renders, so a
    // slider drag rebuilds just [_PriceSection], a category tap rebuilds just
    // [_CategorySection], and a city pick rebuilds just [_CitySelectRow].
    //
    // Variant A («Рейка + послуги») staggered fade-up entrance: the surface
    // assembles itself on mount rather than snapping in flat. Each [reveal]
    // slice mirrors the approved preview's start/end intervals exactly.
    return SearchStaggeredReveal(
      builder: (BuildContext context, SearchRevealFn reveal) {
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(
            VelvetSpacing.lg,
            VelvetSpacing.sm,
            VelvetSpacing.lg,
            // Phase 784 D10 — «Скинути фільтри», which comes with a tap on the
            // last row, must not cover it.
            VelvetSpacing.xxl,
          ),
          children: <Widget>[
            // ── Pill search field ──────────────────────────────────────────
            reveal(
              start: 0.0,
              end: 0.4,
              // No debounce: this screen never fetches — it only writes the
              // applied query onto the keepAlive controller, and nothing reads
              // it until «Показати майстрів» is tapped, so a keystroke here
              // can never cost a request.
              child: SearchQueryField(
                controller: searchController,
                hintText: l10n.searchFieldHint,
                minLengthError: l10n.searchQueryMinLengthError,
                errorGate: errorGate,
                onSubmitted: onSubmitQuery,
                onClear: onClearQuery,
                onChanged: (String value) {
                  errorGate.value = false;
                  ref
                      .read(searchFiltersControllerProvider.notifier)
                      .setQuery(value);
                },
              ),
            ),
            // ── Suggestion list — inline, directly below the search field ──
            // (Phase 352 D6). Renders nothing (SizedBox.shrink) when there is
            // no draft or no match, so the gap below collapses exactly as it
            // did before this section existed.
            _SuggestionSection(onPick: onPickSuggestion),
            const SizedBox(height: VelvetSpacing.lg),

            // ── Локація — three discrete fields (Регіон → Місто → Район) ────
            reveal(
              start: 0.1,
              end: 0.5,
              child: _LocationSection(
                onSettlement: onSettlement,
                onClearSettlement: onClearSettlement,
                onPickDistrict: onPickDistrict,
                onClearDistrict: onClearDistrict,
              ),
            ),
            const SizedBox(height: VelvetSpacing.lg),

            // ── Категорія (rail) + Послуги (drawer) — Variant A ─────────────
            _CategorySection(reveal: reveal),
            const SizedBox(height: VelvetSpacing.lg),

            // ── Вартість послуги ────────────────────────────────────────────
            const _PriceSection(),
            const SizedBox(height: VelvetSpacing.lg),

            // ── Рейтинг (phase 767) ────────────────────────────────────────
            const _RatingSection(),
            // Clear of the button and the nav pill the list runs behind.
            const BottomInsetSpacer(),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// «Пошук» suggestion list — Phase 352. Self-watches ONLY the suggestion
// provider, so a keystroke rebuilds just this section, not the whole
// staggered body.
// ---------------------------------------------------------------------------

class _SuggestionSection extends ConsumerWidget {
  const _SuggestionSection({required this.onPick});

  final ValueChanged<SearchSuggestion> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<SearchSuggestion> suggestions = ref.watch(
      searchSuggestionsProvider,
    );
    if (suggestions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: VelvetSpacing.sm),
      child: SearchSuggestionList(suggestions: suggestions, onPick: onPick),
    );
  }
}

// ---------------------------------------------------------------------------
// Section label (Comfortaa, left-inset to align with the field corners).
// ---------------------------------------------------------------------------

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Text(text, style: VelvetText.label()),
    );
  }
}

// ---------------------------------------------------------------------------
// Локація — three discrete, independently-tappable fields.
//
// Region → City → District is a gated funnel: City is disabled until a Region is
// chosen, District (optional) until a City that subdivides is chosen. Each field
// shows its current selection or a placeholder, with an inline clear («×») when
// set (else a chevron), and a quiet helper line when disabled. This replaces the
// old single combined «Місто · Район» row.
//
// Watches only the locality label slices, so the section rebuilds on a locality
// pick but NOT on a price drag or category tap.
// ---------------------------------------------------------------------------

class _LocationSection extends ConsumerWidget {
  const _LocationSection({
    required this.onSettlement,
    required this.onClearSettlement,
    required this.onPickDistrict,
    required this.onClearDistrict,
  });

  final void Function(String settlementId, String label) onSettlement;
  final VoidCallback onClearSettlement;
  final VoidCallback onPickDistrict;
  final VoidCallback onClearDistrict;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final SearchFilterLabels loc = ref.watch(
      searchFilterLabelsControllerProvider,
    );

    final bool hasCity = loc.cityName != null;
    final String? settlementId = ref.watch(
      searchFiltersControllerProvider.select((SearchFilters f) => f.cityId),
    );
    // Phase 346 — the district row still gates on "does this settlement
    // subdivide", but the answer no longer rides on `City.hasDistricts` (the
    // settlement search response carries no such flag). [districtsOf] is the
    // same read the address screens use, so search and the address forms can
    // never disagree about whether a settlement has districts.
    final bool districtAvailable =
        hasCity && districtsOf(ref, settlementId).isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // ── Населений пункт ─────────────────────────────────────────────────
        // The SHARED autocomplete — the same widget the five address surfaces
        // render (phase-346 D1/D8). Search is the sixth caller, and it is in
        // scope precisely so a master who registers in a village is findable:
        // leaving discovery on the retired cascade would have made that
        // impossible by construction.
        SettlementSelectField(
          key: const Key('search_settlement_field'),
          fieldKey: const Key('search_city_value'),
          // A profile-prefilled settlement is composed here, with the same
          // function every settlement seed uses; any other label (a pick, a
          // profile-location save) is already composed and is `cityName`.
          initialLabel:
              savedSettlementLabel(l10n, loc.citySettlement) ?? loc.cityName,
          onSelected: onSettlement,
          onCleared: onClearSettlement,
        ),
        const SizedBox(height: VelvetSpacing.md),

        // ── Район (optional) ─────────────────────────────────────────────────
        _SectionLabel(text: l10n.searchDistrictLabel),
        const SizedBox(height: VelvetSpacing.sm),
        LocalityTapRow(
          fieldKey: const Key('search_district_value'),
          icon: Icons.apartment_outlined,
          value: loc.districtName,
          placeholder: l10n.searchDistrictPlaceholder,
          enabled: districtAvailable,
          // Helper depends on WHY the field is gated: no city yet, vs. a city
          // that simply has no districts.
          helperText: districtAvailable
              ? null
              : (hasCity
                    ? l10n.searchDistrictNoneHint
                    : l10n.searchDistrictDisabledHint),
          onTap: onPickDistrict,
          onClear: loc.districtName != null ? onClearDistrict : null,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Категорія (rail) + Послуги (drawer) — Variant A «Рейка + послуги».
//
// First level: a horizontal rail of ALL approved categories. Each tile sizes to
// its label, so the full category name shows (short or long) without clipping.
//
// Second level: tapping a category reveals its bookable services as selectable
// chips in a recessed [ServiceChipDrawer], wrapped in an [AnimatedSize] so the
// drawer slides open/closed (240 ms easeOutCubic) exactly as in the preview.
// ---------------------------------------------------------------------------

class _CategorySection extends ConsumerWidget {
  const _CategorySection({required this.reveal});

  final SearchRevealFn reveal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // Watch only the selected-category slice for the rail highlight — so a
    // price drag does NOT rebuild the rail or drawer.
    final String? selectedKey = ref.watch(
      searchFiltersControllerProvider.select(
        (SearchFilters f) => f.categoryKey,
      ),
    );
    final categoriesAsync = ref.watch(approvedCategoriesProvider);

    return categoriesAsync.when(
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          reveal(
            start: 0.2,
            end: 0.7,
            child: _SectionLabel(text: l10n.searchCategoryLabel),
          ),
          const SizedBox(height: VelvetSpacing.sm),
          reveal(start: 0.25, end: 0.8, child: const _RailSkeleton()),
        ],
      ),
      error: (Object e, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _SectionLabel(text: l10n.searchCategoryLabel),
          const SizedBox(height: VelvetSpacing.sm),
          _GridError(
            message: l10n.searchCategoriesLoadError,
            onRetry: () => ref.invalidate(approvedCategoriesProvider),
          ),
        ],
      ),
      data: (List<ServiceCategoryOption> categories) {
        if (categories.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _SectionLabel(text: l10n.searchCategoryLabel),
              const SizedBox(height: VelvetSpacing.sm),
              _GridEmpty(message: l10n.searchCategoriesEmpty),
            ],
          );
        }

        // Resolve the selected category once here (this branch already holds
        // both `selectedKey` and the list) so the drawer slot doesn't re-scan
        // the list on every rebuild — including each frame of its 240ms
        // open/close animation.
        ServiceCategoryOption? selectedCategory;
        if (selectedKey != null) {
          for (final ServiceCategoryOption c in categories) {
            if (c.name == selectedKey) {
              selectedCategory = c;
              break;
            }
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            reveal(
              start: 0.2,
              end: 0.7,
              child: _SectionLabel(text: l10n.searchCategoryLabel),
            ),
            const SizedBox(height: VelvetSpacing.sm),

            // Fixed-height rail — scrolls sideways, never grows the page. Shows
            // EVERY approved category as a clean row of UNIFORM cards (every
            // tile is a fixed [CategoryRailTile.kTileWidth] ×
            // [CategoryRailTile.kTileHeight]); 1- and 2-line labels read in
            // full at identical size. Lazy [ListView.builder] so only the
            // visible tiles build. Height = tile height + the 4 dp top/bottom
            // list padding, so the uniform card fills the rail cleanly.
            reveal(
              start: 0.25,
              end: 0.8,
              child: SizedBox(
                height: CategoryRailTile.kTileHeight + 8,
                child: ListView.separated(
                  key: const Key('search_category_rail'),
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 4,
                  ),
                  itemCount: categories.length,
                  separatorBuilder: (BuildContext _, int index) =>
                      const SizedBox(width: VelvetSpacing.sm + 2),
                  itemBuilder: (BuildContext context, int index) {
                    final ServiceCategoryOption c = categories[index];
                    return Center(
                      child: CategoryRailTile(
                        key: Key('search_service_type_${c.name}'),
                        icon: serviceTypeIcon(c.name),
                        iconAsset: categoryIconOrNullFor(
                          categoryKey: c.name,
                          categoryName: c.displayName,
                        ),
                        iconCategoryKey: c.name,
                        label: c.displayName,
                        selected: selectedKey == c.name,
                        onTap: () => _toggle(ref, c, selectedKey),
                      ),
                    );
                  },
                ),
              ),
            ),

            // Service drawer (second level). AnimatedSize slides it open/closed.
            _ServiceDrawerSlot(category: selectedCategory),
          ],
        );
      },
    );
  }

  /// Rail tap: toggles the category (tapping the active one collapses the
  /// drawer), mirroring the filter + label + clearing the service selection.
  void _toggle(
    WidgetRef ref,
    ServiceCategoryOption category,
    String? selectedKey,
  ) {
    final bool willSelect = selectedKey != category.name;
    ref
        .read(searchFiltersControllerProvider.notifier)
        .toggleServiceType(category.name);
    // Mirror the human-readable label for any chrome that shows the active
    // category; cleared when the tile is deselected.
    ref
        .read(searchFilterLabelsControllerProvider.notifier)
        .setCategoryName(willSelect ? category.displayName : null);
    // The parent category changed (selected, deselected, or switched) → clear
    // the second-level service selection so it never leaks across categories.
    ref.read(searchServiceSelectionControllerProvider.notifier).clear();
  }
}

/// The animated slot beneath the rail that opens the service-chip drawer for
/// the selected category. Collapsed (zero-height) when nothing is selected.
class _ServiceDrawerSlot extends ConsumerWidget {
  const _ServiceDrawerSlot({required this.category});

  /// The already-resolved selected category (resolved once in the parent), or
  /// `null` when nothing is selected — the drawer collapses to zero height.
  final ServiceCategoryOption? category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    Widget content = const SizedBox(width: double.infinity);
    {
      final ServiceCategoryOption? category = this.category;
      if (category != null) {
        final ServiceCategoryOption resolved = category;
        final AsyncValue<List<CategoryServiceOption>> servicesAsync = ref.watch(
          categoryServiceOptionsProvider(resolved.name),
        );
        final String drawerLabel = l10n.searchServicesDrawerLabel(
          resolved.displayName,
        );
        content = servicesAsync.when(
          loading: () => Padding(
            padding: const EdgeInsets.only(top: VelvetSpacing.lg),
            child: _ServiceDrawerSkeleton(label: drawerLabel),
          ),
          error: (Object e, _) => Padding(
            padding: const EdgeInsets.only(top: VelvetSpacing.lg),
            child: _GridError(
              message: l10n.searchServicesLoadError,
              onRetry: () =>
                  ref.invalidate(categoryServiceOptionsProvider(resolved.name)),
            ),
          ),
          data: (List<CategoryServiceOption> services) {
            // Only render the drawer when the category actually has services —
            // an empty list would otherwise show an empty well.
            if (services.isEmpty) {
              return const SizedBox(width: double.infinity);
            }
            final Set<String> selectedServices = ref.watch(
              searchServiceSelectionControllerProvider,
            );
            return Padding(
              padding: const EdgeInsets.only(top: VelvetSpacing.lg),
              child: ServiceChipDrawer(
                label: drawerLabel,
                services: services,
                selectedKeys: selectedServices,
                onToggle: (String key) => ref
                    .read(searchServiceSelectionControllerProvider.notifier)
                    .toggle(key),
              ),
            );
          },
        );
      }
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: content,
    );
  }
}

/// Loading placeholder for the service-chip drawer — the labelled recessed well
/// with a centred spinner, so the drawer's reveal animation has stable chrome
/// while the per-category service types load.
class _ServiceDrawerSkeleton extends StatelessWidget {
  const _ServiceDrawerSkeleton({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Text(label, style: VelvetText.label()),
        ),
        const SizedBox(height: VelvetSpacing.sm),
        const NeumorphicInset(
          radius: VelvetRadii.card,
          child: Padding(
            padding: EdgeInsets.all(VelvetSpacing.md),
            child: Center(
              child: SizedBox(
                height: 24,
                width: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: BrandColors.accent,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Loading placeholder shaped like the rail — a row of muted raised pills.
class _RailSkeleton extends StatelessWidget {
  const _RailSkeleton();

  static final BoxDecoration _pill = BoxDecoration(
    color: BrandColors.faint.withValues(alpha: 0.3),
    borderRadius: BorderRadius.circular(VelvetRadii.card),
  );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: CategoryRailTile.kTileHeight + 8,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        children: <Widget>[
          for (int i = 0; i < 5; i++) ...<Widget>[
            Container(
              height: CategoryRailTile.kTileHeight,
              width: CategoryRailTile.kTileWidth,
              decoration: _pill,
            ),
            const SizedBox(width: VelvetSpacing.sm + 2),
          ],
        ],
      ),
    );
  }
}

class _GridError extends StatelessWidget {
  const _GridError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          message,
          style: VelvetText.body().copyWith(color: BrandColors.muted),
        ),
        const SizedBox(height: VelvetSpacing.sm),
        TextButton(
          key: const Key('search_categories_retry'),
          onPressed: onRetry,
          style: TextButton.styleFrom(foregroundColor: BrandColors.accentDeep),
          child: Text(l10n.retryLabel),
        ),
      ],
    );
  }
}

class _GridEmpty extends StatelessWidget {
  const _GridEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Text(
      message,
      style: VelvetText.body().copyWith(color: BrandColors.muted),
    );
  }
}

// ---------------------------------------------------------------------------
// Рейтинг (phase 767) — one choice of «Будь-який» and [kSearchRatingFloors].
// ---------------------------------------------------------------------------

class _RatingSection extends ConsumerWidget {
  const _RatingSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double? floor = ref.watch(
      searchFiltersControllerProvider.select((SearchFilters s) => s.minRating),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _SectionLabel(text: l10n.searchRatingLabel),
        const SizedBox(height: VelvetSpacing.xs),
        Wrap(
          spacing: VelvetSpacing.sm,
          children: <Widget>[
            for (final double? f in <double?>[null, ...kSearchRatingFloors])
              ServiceChip(
                key: Key('search_rating_${f ?? 'any'}'),
                label: f == null
                    ? l10n.searchRatingAny
                    : l10n.searchRatingFrom(ratingText(f, l10n.localeName)),
                selected: floor == f,
                exclusive: true,
                onTap: () => ref
                    .read(searchFiltersControllerProvider.notifier)
                    .setMinRating(f),
              ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Вартість послуги — two-thumb price range slider + live readout + axis labels
// + paired MIN/MAX numeric input fields.
//
// The RangeSlider, the readout, and the two text fields are bidirectionally
// synced through [SearchFiltersController]: a drag and a field edit both write
// the two bounds via `setPriceRange`, and the controller is the single source of
// truth that flows back into the slider thumbs and, when the fields mean
// something else or are left (phase 778 D11), into the field text.
//
// Semantics carried over from the controller:
//   • minPrice == null  → no lower bound (left thumb at 0,    empty MIN field)
//   • maxPrice == null  → no upper bound (right thumb at ceil, empty MAX field)
//   • the controller enforces min <= max, so the UI can never emit a 400-able
//     inverted pair.
// ---------------------------------------------------------------------------

class _PriceSection extends ConsumerStatefulWidget {
  const _PriceSection();

  @override
  ConsumerState<_PriceSection> createState() => _PriceSectionState();
}

class _PriceSectionState extends ConsumerState<_PriceSection> {
  static final TextStyle _readoutStyle = VelvetText.discPriceAccent;
  static final TextStyle _endLabelStyle = VelvetText.discCaptionMuted;

  // Digits-only + cap length at 5 chars (max meaningful value is the 20000
  // ceiling; the controller clamps the parsed value to the ceiling anyway).
  static final List<TextInputFormatter> _priceFormatters = <TextInputFormatter>[
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(5),
  ];

  final TextEditingController _minController = TextEditingController();
  final TextEditingController _maxController = TextEditingController();

  /// Whether one of the two price fields has the focus.
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    // Hydrate the fields from any surviving (keepAlive) price selection so a
    // back-nav from results shows the previously entered bounds.
    final SearchFilters filters = ref.read(searchFiltersControllerProvider);
    _minController.text = _format(filters.minPrice);
    _maxController.text = _format(filters.maxPrice);
  }

  @override
  void dispose() {
    _minController.dispose();
    _maxController.dispose();
    super.dispose();
  }

  /// Renders a bound as field text — null (no bound) becomes an empty field.
  static String _format(double? value) =>
      value == null ? '' : value.round().toString();

  static double? _parse(String raw) =>
      raw.isEmpty ? null : double.tryParse(raw);

  /// Writes the state's bounds into the fields. While a field is being edited
  /// only when the two texts mean something else than the state (slider, chip,
  /// «Скинути фільтри»): a swapped pair is not rewritten under the caret.
  void _syncFieldsFromState(double? minPrice, double? maxPrice) {
    if (_editing &&
        normalizedPriceRange(
              _parse(_minController.text),
              _parse(_maxController.text),
            ) ==
            (min: minPrice, max: maxPrice)) {
      return;
    }
    final String minText = _format(minPrice);
    final String maxText = _format(maxPrice);
    if (_minController.text != minText) _minController.text = minText;
    if (_maxController.text != maxText) _maxController.text = maxText;
  }

  /// One handler for both fields: typing in one never changes the other.
  void _onFieldChanged(String _) => ref
      .read(searchFiltersControllerProvider.notifier)
      .setPriceRange(
        min: _parse(_minController.text),
        max: _parse(_maxController.text),
      );

  /// Leaving both fields shows them in the order the search uses.
  void _onFieldsFocusChange(bool hasFocus) {
    _editing = hasFocus;
    if (hasFocus || !mounted) return;
    final SearchFilters filters = ref.read(searchFiltersControllerProvider);
    _syncFieldsFromState(filters.minPrice, filters.maxPrice);
  }

  void _onRangeChanged(RangeValues values) {
    ref
        .read(searchFiltersControllerProvider.notifier)
        .setPriceRange(min: values.start, max: values.end);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Watch only the price slice — so a slider drag / field edit rebuilds ONLY
    // this section, not the category grid or city row.
    final ({double? min, double? max}) price = ref.watch(
      searchFiltersControllerProvider.select(
        (SearchFilters f) => (min: f.minPrice, max: f.maxPrice),
      ),
    );
    final double? minPrice = price.min;
    final double? maxPrice = price.max;

    // null bounds map to the rail extremes: left thumb at 0, right at ceiling.
    final RangeValues sliderValues = RangeValues(
      minPrice ?? 0,
      maxPrice ?? kSearchPriceCeiling,
    );

    final String readout = _readoutText(l10n, minPrice, maxPrice);

    // Push the authoritative bounds into the fields after this frame's build,
    // so a slider drag updates the MIN/MAX text (without fighting the caret).
    _syncFieldsFromState(minPrice, maxPrice);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            _SectionLabel(text: l10n.searchPriceLabel),
            Flexible(
              child: Text(
                readout,
                key: const Key('search_price_readout'),
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _readoutStyle,
              ),
            ),
          ],
        ),
        const SizedBox(height: VelvetSpacing.xs),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 5,
            activeTrackColor: BrandColors.accent,
            inactiveTrackColor: BrandColors.shadowDarkCard,
            thumbColor: BrandColors.accentDeep,
            overlayColor: BrandColors.accent.withValues(alpha: 0.16),
            rangeThumbShape: const RoundRangeSliderThumbShape(
              enabledThumbRadius: 11,
            ),
            // Hide the per-division tick dots while keeping 500-₴ snapping.
            rangeTickMarkShape: const RoundRangeSliderTickMarkShape(
              tickMarkRadius: 0,
            ),
            activeTickMarkColor: Colors.transparent,
            inactiveTickMarkColor: Colors.transparent,
          ),
          child: RangeSlider(
            key: const Key('search_price_slider'),
            values: sliderValues,
            min: 0,
            max: kSearchPriceCeiling,
            divisions: kSearchPriceDivisions,
            onChanged: _onRangeChanged,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(l10n.searchPriceMin, style: _endLabelStyle),
              Text(l10n.searchPriceMax, style: _endLabelStyle),
            ],
          ),
        ),
        const SizedBox(height: VelvetSpacing.md),
        // Paired MIN / MAX numeric wells — two labelled fields split evenly.
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: _onFieldsFocusChange,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: _PriceField(
                  fieldKey: const Key('search_price_min_field'),
                  label: l10n.searchPriceMinFieldLabel,
                  hintText: l10n.searchPriceMinFieldHint,
                  suffix: l10n.searchPriceCurrencySuffix,
                  controller: _minController,
                  formatters: _priceFormatters,
                  onChanged: _onFieldChanged,
                ),
              ),
              const SizedBox(width: VelvetSpacing.md),
              Expanded(
                child: _PriceField(
                  fieldKey: const Key('search_price_max_field'),
                  label: l10n.searchPriceMaxFieldLabel,
                  hintText: l10n.searchPriceMaxFieldHint,
                  suffix: l10n.searchPriceCurrencySuffix,
                  controller: _maxController,
                  formatters: _priceFormatters,
                  onChanged: _onFieldChanged,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Builds the live price readout from the current bounds:
  ///   both set   → «від X до Y ₴»
  ///   max only   → «до Y ₴»
  ///   min only   → «від X ₴»
  ///   neither    → «будь-яка»
  String _readoutText(
    AppLocalizations l10n,
    double? minPrice,
    double? maxPrice,
  ) {
    if (minPrice != null && maxPrice != null) {
      return l10n.searchPriceRange(minPrice.round(), maxPrice.round());
    }
    if (maxPrice != null) {
      return l10n.searchPriceUpTo(maxPrice.round());
    }
    if (minPrice != null) {
      return l10n.searchPriceFrom(minPrice.round());
    }
    return l10n.searchPriceAny;
  }
}

/// One compact numeric price well (the MIN or MAX field). A labelled recessed
/// inset that reuses the screen's existing field chrome, with an inline «₴»
/// suffix so it reads as a unit rather than a bare number.
class _PriceField extends StatelessWidget {
  const _PriceField({
    required this.fieldKey,
    required this.label,
    required this.hintText,
    required this.suffix,
    required this.controller,
    required this.formatters,
    required this.onChanged,
  });

  final Key fieldKey;
  final String label;
  final String hintText;
  final String suffix;
  final TextEditingController controller;
  final List<TextInputFormatter> formatters;
  final ValueChanged<String> onChanged;

  static final TextStyle _hintStyle = VelvetText.input().copyWith(
    color: BrandColors.placeholder,
    fontWeight: FontWeight.w600,
  );
  static final TextStyle _suffixStyle = VelvetText.input().copyWith(
    color: BrandColors.muted,
    fontWeight: FontWeight.w600,
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Text(label, style: VelvetText.label()),
        ),
        const SizedBox(height: VelvetSpacing.sm),
        NeumorphicInset(
          child: SizedBox(
            height: VelvetSizes.field,
            child: Row(
              children: <Widget>[
                const SizedBox(width: VelvetSpacing.md),
                Expanded(
                  child: TextField(
                    key: fieldKey,
                    controller: controller,
                    onChanged: onChanged,
                    scrollPadding: FloatingFooter.fieldScrollPadding(context),
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    inputFormatters: formatters,
                    style: VelvetText.input(),
                    cursorColor: BrandColors.accent,
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      hintText: hintText,
                      hintStyle: _hintStyle,
                    ),
                  ),
                ),
                const SizedBox(width: VelvetSpacing.xs),
                Text(suffix, style: _suffixStyle),
                const SizedBox(width: VelvetSpacing.md),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
