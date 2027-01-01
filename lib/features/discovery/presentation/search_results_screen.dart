// Phase 13.4 / 761 — CLIENT discovery results screen.
//
// Ports the approved preview `docs/signup-designs/SearchResults/lib/screens/
// search_results_screen.dart`:
//   • a fixed header ([ResultsSearchHeader]) in place of the shell's top bar:
//     back · search field · filter icon; place + «Коли?»; sort + filter chips;
//   • suggestions and the «too short» message lying over the list;
//   • a scrolling list of master + salon cards with the found count above the
//     first one, infinite scroll and a bottom spinner;
//   • the four AsyncValue states (skeleton / cards / empty / error).
//
// ONE SOURCE OF TRUTH (D3). Place, text and filters live in the keepAlive
// controllers the filters screen uses. The header writes to them; this screen
// listens to [composedSearchFiltersProvider] and searches with what it says.
// [_filters] is only the key of the search on screen. Text searches on submit,
// on a suggestion or when cleared (D4); everything else at once.
//
// RE-KEYING KEEPS THE PREVIOUS PAGE ON SCREEN (perf LOW-2). A changed filter set
// points [searchResultsProvider] at a virgin family member with no cached value,
// so `.when(loading:)` fires and would otherwise unmount the whole rendered
// list. The outgoing page is therefore captured into [_retained] at the moment
// of the re-key and rendered behind a thin progress bar until the new page
// resolves. Both branches return the SAME widget shape (`_ResultsView`), which
// preserves the ListView's element. The scroll offset stays with the old cards
// and goes to 0 when the first data of the new filters replaces them (D18); the
// same search again (next page, retry, a change taken back) keeps it. The
// outgoing member is autoDisposed, which cancels its requests, so a late answer
// is dropped.
//
// go_router only — back/filter use context.pop(); cards push the public-profile
// routes.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/location/domain/settlement.dart';
import 'package:beautica_mobile/shared/formatters/rating_text.dart';
import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';
import 'package:beautica_mobile/shared/time/client_booking_horizon.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/widgets/period_range_picker.dart';

import '../../location/presentation/saved_settlement_label.dart';
import '../../services/data/service_repository.dart'
    show approvedCategoriesProvider;
import '../../services/domain/service_category_option.dart';

import '../application/search_results_notifier.dart';
import '../data/category_service_providers.dart';
import '../domain/category_service_option.dart';
import '../domain/search_filters.dart';
import '../domain/search_result_item.dart';
import '../domain/search_suggestion.dart';
import 'search_date_label.dart';
import 'search_suggestions_provider.dart';
import 'state/search_filters_controller.dart';
import 'widgets/location_sheet.dart';
import 'widgets/master_result_card.dart';
import 'widgets/results_count_row.dart';
import 'widgets/results_search_header.dart';
import 'widgets/results_states.dart';
import 'widgets/salon_result_card.dart';
import 'widgets/search_suggestion_list.dart';

/// Phase 762 (D2) — the longest period, the same number as the server.
const int kSearchMaxDateSpanDays = 31;

/// The discovery results screen. Receives the assembled [SearchFilters] via the
/// router's `extra`.
class SearchResultsScreen extends ConsumerStatefulWidget {
  const SearchResultsScreen({super.key, required this.initialFilters});

  /// The filter set forwarded from the Пошук screen. Null when reached without
  /// `extra` (e.g. a deep link) — treated as an empty filter set (browse all).
  final SearchFilters? initialFilters;

  @override
  ConsumerState<SearchResultsScreen> createState() =>
      _SearchResultsScreenState();
}

class _SearchResultsScreenState extends ConsumerState<SearchResultsScreen> {
  /// Pixels-from-bottom threshold that triggers the next-page fetch.
  static const double _loadMoreThreshold = 320;

  late SearchFilters _filters;
  final ScrollController _scrollController = ScrollController();

  /// The page rendered by the OUTGOING filter set, kept on screen while the new
  /// family member resolves (perf LOW-2), paired with the filters that produced
  /// it so the retained cards still carry the right booking-flow preselection.
  ///
  /// Captured in [_applyFilters] — i.e. in an event handler, never in `build()`
  /// — by reading the provider that is about to be re-keyed away. Null before
  /// the first successful search, and deliberately ignored when it holds an
  /// empty page (there is nothing worth retaining).
  ({SearchFilters filters, SearchResultsState data})? _retained;

  /// A drag began since the last failed next page, so it may be asked again.
  bool _draggedSinceFailure = false;

  /// The filters the cards on screen were fetched with (D18).
  late SearchFilters _shownFilters;

  final TextEditingController _query = TextEditingController();

  /// Whether the search field has focus, and whether a too short text was
  /// submitted — either one keeps the message over the list.
  final ValueNotifier<bool> _queryFocused = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _shortSubmitted = ValueNotifier<bool>(false);

  /// Text typed here and not searched yet; applied when the page is left.
  bool _textDirty = false;

  late final SearchFiltersController _controller;

  /// Coming back to the app can find the chosen day in the past (D7).
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(searchFiltersControllerProvider.notifier);
    _filters = _live(
      widget.initialFilters ?? ref.read(composedSearchFiltersProvider),
    );
    _shownFilters = _filters;
    _lifecycle = AppLifecycleListener(onResume: _refreshDates);
    final String draft = ref.read(searchQueryDraftControllerProvider);
    _query.text = draft.isNotEmpty ? draft : (_filters.query ?? '');
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    if (_textDirty) {
      // After the frame: providers must not change while the tree unmounts.
      final SearchFiltersController controller = _controller;
      final String typed = _query.text.trim();
      if (isBelowSearchMinimum(typed)) {
        // Too short to search: the searched text comes back (778 D10).
        final String searched = _filters.query ?? '';
        Future<void>.microtask(
          () => controller.revertQueryDraft(typed: typed, searched: searched),
        );
      } else {
        Future<void>.microtask(controller.commitQueryDraft);
      }
    }
    _lifecycle.dispose();
    _query.dispose();
    _queryFocused.dispose();
    _shortSubmitted.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    // Cheapest test first: geometry, straight off the controller. Only once the
    // threshold is crossed do we touch Riverpod at all.
    if (!_scrollController.hasClients) return;
    final ScrollPosition pos = _scrollController.position;
    // The list ends with the free space of the bottom bar, so the lead counts
    // it too. Read without subscribing: `MediaQuery.paddingOf` here would
    // rebuild the whole page whenever the keyboard opens.
    final double navInset =
        context
            .getInheritedWidgetOfExactType<MediaQuery>()
            ?.data
            .padding
            .bottom ??
        0;
    if (pos.pixels < pos.maxScrollExtent - _loadMoreThreshold - navInset) {
      return;
    }

    // Derived HERE rather than cached from `build()` (perf LOW-3): a `build()`
    // that writes State fields turns into a rebuild loop the moment anyone adds
    // a `setState` beside it. `ref.read` on an already-watched provider is a
    // map lookup — no new subscription, no re-resolve of the family.
    final SearchResultsState? data = ref
        .read(searchResultsProvider(_filters))
        .value;
    if (data == null || !data.hasMore || data.isLoadingMore) return;
    // After a failure one try per drag (D14), not one per scroll tick.
    if (data.loadMoreFailed) {
      if (!_draggedSinceFailure) return;
      _draggedSinceFailure = false;
    }

    // A day that passed while the page was open starts a new search instead.
    if (_refreshDates()) return;

    // The notifier itself guards against double-fetch + last-page no-op.
    ref.read(searchResultsProvider(_filters).notifier).loadMore();
  }

  /// A new drag on the list is what retries a failed next page. Asked here as
  /// well as on the ticks: pulling on at the very end moves nothing.
  bool _onDragStart(ScrollStartNotification notification) {
    // Depth 0: the photo rails inside the cards scroll too.
    if (notification.depth == 0 && notification.dragDetails != null) {
      _draggedSinceFailure = true;
      _onScroll();
    }
    return false;
  }

  /// D18 — new results start at the top. Called when data of [_filters] arrives,
  /// before the frame that shows it. The listener is off for the jump: the
  /// extent is still the old list's and would ask for a next page.
  void _startAtTopIfNewSearch() {
    if (_shownFilters == _filters) return;
    _shownFilters = _filters;
    if (!_scrollController.hasClients) return;
    _scrollController.removeListener(_onScroll);
    _scrollController.jumpTo(0);
    _scrollController.addListener(_onScroll);
  }

  DateTime get _today => kyivToday(ref.read(clockProvider));

  /// D7 — [filters] with a day that has passed removed or moved to today. The
  /// controller follows after the current call, which may be `initState`.
  SearchFilters _live(SearchFilters filters) {
    final DateTime today = _today;
    final SearchFilters live = filters.withDatesFrom(today);
    if (live != filters) {
      Future<void>.microtask(() {
        if (mounted) _controller.normalizeDates(today);
      });
    }
    return live;
  }

  /// Before a search: `true` when the date changed, so a new one has started.
  bool _refreshDates() {
    final SearchFilters before = _filters;
    _applyFilters(before);
    return before != _filters;
  }

  /// The single re-key path: swaps [_filters] (and therefore the
  /// [searchResultsProvider] family member) after snapshotting the page that is
  /// about to be discarded.
  ///
  /// The snapshot is what lets the new, cache-less family member render the
  /// PREVIOUS results behind a progress bar instead of a full-screen skeleton
  /// (perf LOW-2). Taking it here — in the handler, from the still-live provider
  /// — keeps `build()` free of side effects; the outgoing member is autoDisposed
  /// immediately afterwards and its in-flight requests cancelled.
  ///
  void _applyFilters(SearchFilters requested) {
    final SearchFilters next = _live(requested);
    if (next == _filters) return;
    // `exists`: a key replaced before it was ever watched must not be built
    // (and searched) just to be read here.
    final SearchResultsState? outgoing =
        ref.exists(searchResultsProvider(_filters))
        ? ref.read(searchResultsProvider(_filters)).value
        : null;
    // NOT a reload-detection gate (that is `ref.watch`'s job), just a
    // placeholder fallback: re-keying twice inside one round trip leaves the
    // outgoing member itself value-less, and dropping to a skeleton there would
    // defeat the whole point. Keep the last page we rendered.
    if (outgoing != null) {
      _retained = (filters: _filters, data: outgoing);
    }
    setState(() => _filters = next);
  }

  // ---------------------------------------------------------------------------
  // Header actions — each writes to the controllers only.
  // ---------------------------------------------------------------------------

  void _onQueryChanged(String value) {
    _shortSubmitted.value = false;
    // An emptied box searches at once.
    if (value.trim().isEmpty) {
      _onQueryCleared();
      return;
    }
    _textDirty = true;
    _controller.editQueryDraft(value);
  }

  void _onQuerySubmitted(String value) {
    if (isBelowSearchMinimum(value)) {
      _shortSubmitted.value = true;
      return;
    }
    _textDirty = false;
    _controller.setQuery(value);
  }

  void _onQueryCleared() {
    _query.clear();
    _shortSubmitted.value = false;
    _textDirty = false;
    _controller.setQuery('');
  }

  /// «Очистити пошук» of the empty state: what the cross in the field does,
  /// and the focus goes (phase 783 D2).
  void _onClearSearch() {
    _onQueryCleared();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _onPickSuggestion(SearchSuggestion suggestion) {
    FocusManager.instance.primaryFocus?.unfocus();
    _shortSubmitted.value = false;
    _textDirty = false;
    _controller.applySuggestion(suggestion);
  }

  /// The client gives up: the field goes back to the searched text (778 D10).
  void _closeOverlay() {
    _revertQuery();
    FocusManager.instance.primaryFocus?.unfocus();
    _shortSubmitted.value = false;
  }

  void _revertQuery() {
    final String searched = _filters.query ?? '';
    _textDirty = false;
    // Before the field changes; refused after a sign-out in the same step.
    _controller.revertQueryDraft(typed: _query.text.trim(), searched: searched);
    _query.text = searched;
  }

  void _onQueryFocusChange(bool focused) {
    _queryFocused.value = focused;
    // Left with 1 or 2 letters and no message (778 D10).
    if (!focused &&
        _textDirty &&
        !_shortSubmitted.value &&
        isBelowSearchMinimum(_query.text)) {
      _revertQuery();
    }
  }

  /// What the controllers say changed. A long enough text typed here and not
  /// searched yet goes along (778 D10): writing it brings one more change with
  /// both, so there is one search.
  void _onFiltersChanged(SearchFilters next) {
    if (_textDirty && !_queryFocused.value) {
      final String draft = ref.read(searchQueryDraftControllerProvider);
      if (draft.isNotEmpty &&
          !isBelowSearchMinimum(draft) &&
          draft != next.query) {
        _textDirty = false;
        // Not inside the notification: a provider cannot change twice in one.
        Future<void>.microtask(() {
          // A sign-out in between has emptied the draft: nothing to carry.
          if (mounted &&
              ref.read(searchQueryDraftControllerProvider) == draft) {
            _controller.setQuery(draft);
          }
        });
        return;
      }
    }
    _applyFilters(next);
  }

  bool get _overlayOpen =>
      (_shortSubmitted.value && isBelowSearchMinimum(_query.text)) ||
      (_queryFocused.value && ref.read(searchSuggestionsProvider).isNotEmpty);

  /// The arrow closes the suggestions first, then leaves.
  void _onBack() => _overlayOpen ? _closeOverlay() : _openFilters();

  /// Re-opens the filter controls: pops back to the filters screen that lies
  /// under the results, or goes to it when there is none.
  void _openFilters() {
    FocusManager.instance.primaryFocus?.unfocus();
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router == null) return;
    if (router.canPop()) {
      context.pop();
    } else {
      context.go(RouteNames.clientSearch);
    }
  }

  void _setSort(SearchSort sort) => _controller.setSort(sort);

  Future<void> _pickPlace() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final SearchFilterLabels labels = ref.read(
      searchFilterLabelsControllerProvider,
    );
    final LocationChoice? picked = await showLocationSheet(
      context,
      initial: LocationChoice(
        cityId: _filters.cityId,
        cityName: labels.cityName,
        citySettlement: labels.citySettlement,
        cityHasDistricts: labels.cityHasDistricts,
        districtId: _filters.districtId,
        districtName: labels.districtName,
      ),
    );
    if (picked == null || !mounted) return;
    // «Застосувати» without a change writes nothing.
    if (picked.cityId == _filters.cityId &&
        picked.districtId == _filters.districtId) {
      return;
    }
    _controller.applyPlace(
      cityId: picked.cityId,
      cityName: picked.cityName,
      citySettlement: picked.citySettlement,
      cityHasDistricts: picked.cityHasDistricts,
      districtId: picked.districtId,
      districtName: picked.districtName,
    );
  }

  void _clearPlace() => _controller.applyPlace();

  /// «Коли?» (D1–D4). Dismissing the sheet changes nothing.
  Future<void> _pickDates() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DateTime Function() clock = ref.read(clockProvider);
    final DateTime today = kyivToday(clock);
    final DateTime last = clientBookingLastDay(today);
    final DateTime? from = _filters.dateFrom;
    final DateTime? to = _filters.dateTo;
    final DateTimeRange? picked = await showPeriodRangePicker(
      context,
      firstMonth: today,
      firstSelectableDay: today,
      lastSelectableDay: last,
      monthCount: (last.year - today.year) * 12 + last.month - today.month + 1,
      maxSpanDays: kSearchMaxDateSpanDays,
      initialRange: from == null || to == null
          ? null
          : DateTimeRange(start: from, end: to),
      // The raw instant source: the picker derives its Kyiv day itself.
      clock: clock,
      allowSingleDay: true,
      onClear: _controller.clearDates,
      strings: PeriodRangePickerStrings(
        title: l10n.searchResultsDatePlaceholder,
        emptyHint: l10n.searchDateEmptyHint,
        saveLabel: l10n.searchDateApply,
        clearLabel: l10n.searchDateReset,
        summaryOf: (DateTime start, DateTime? end) =>
            searchDateLabel(start, end, today),
        backSemantic: l10n.searchResultsBack,
        weekdayShort: <String>[
          l10n.weekdayShortMon,
          l10n.weekdayShortTue,
          l10n.weekdayShortWed,
          l10n.weekdayShortThu,
          l10n.weekdayShortFri,
          l10n.weekdayShortSat,
          l10n.weekdayShortSun,
        ],
        monthNames: monthNamesNominative,
      ),
    );
    if (picked == null || !mounted) return;
    _controller.setDates(picked.start, picked.end);
    // Midnight may have passed with the sheet open (D7).
    _controller.normalizeDates(_today);
  }

  void _showFavoriteError(Failure failure) {
    if (!mounted) return;
    // This route (`/search/results`, pushed onto the client shell's Search
    // branch) is NOT in `ClientShell`'s bottom-nav suppression list — that
    // list matches the booking-DETAIL pattern only — so the 5-tab bar stays
    // mounted underneath. bottomInset lifts the snack clear of it.
    showErrorSnack(
      context,
      failure.userMessage(context),
      bottomInset: VelvetSizes.bottomNavClearanceClient,
    );
  }

  @override
  Widget build(BuildContext context) {
    // The one way a search starts: what the controllers say changed.
    ref.listen<SearchFilters>(
      composedSearchFiltersProvider,
      (_, SearchFilters next) => _onFiltersChanged(next),
    );
    ref.listen<int>(searchDateExpiredProvider, (_, _) {
      showInfoSnack(
        context,
        AppLocalizations.of(context).searchDateExpired,
        bottomInset: VelvetSizes.bottomNavClearanceClient,
      );
    });
    ref.listen<String>(searchQueryDraftControllerProvider, (_, String next) {
      if (_query.text.trim() == next) return;
      _shortSubmitted.value = false;
      _query.text = next;
      _textDirty = false;
    });

    // Fill check: `_onScroll` only fires on scroll, so a page that does not fill
    // the viewport (tall screen, short page) would never request the next one
    // and the trailing spinner would spin forever. After a page LANDS (the item
    // count grew, or a page of only repeats moved a cursor on — a failed
    // load-more leaves both unchanged, so a persistent
    // failure cannot become a retry loop), re-run the same threshold test once
    // the new layout exists. `loadMore`'s own in-flight guard dedupes.
    ref.listen<AsyncValue<SearchResultsState>>(
      searchResultsProvider(_filters),
      (
        AsyncValue<SearchResultsState>? prev,
        AsyncValue<SearchResultsState> next,
      ) {
        final SearchResultsState? data = next.value;
        final SearchResultsState? before = prev?.value;
        if (data != null) _startAtTopIfNewSearch();
        // A drag that was already under way when the request failed is not new.
        if (data != null && data.loadMoreFailed) _draggedSinceFailure = false;
        if (data == null ||
            (before != null &&
                before.items.length == data.items.length &&
                before.masterPage == data.masterPage &&
                before.salonPage == data.salonPage)) {
          return;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onScroll();
        });
      },
    );

    return Scaffold(
      key: const Key('client-search-results'),
      backgroundColor: BrandColors.base,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: <Widget>[
            // The list starts under the free space below the pills, where the
            // header fades out, so the card highlight has no hard edge.
            Positioned.fill(
              top: ResultsSearchHeader.height - ResultsSearchHeader.fade,
              // Its own consumer: a next-page flip rebuilds the list only,
              // never the header or the overlay.
              child: NotificationListener<ScrollStartNotification>(
                onNotification: _onDragStart,
                child: Consumer(
                  builder: (BuildContext context, WidgetRef ref, _) =>
                      _results(ref),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: RepaintBoundary(
                child: _HeaderHost(
                  filters: _filters,
                  queryController: _query,
                  queryErrorGate: _shortSubmitted,
                  onQueryChanged: _onQueryChanged,
                  onQuerySubmitted: _onQuerySubmitted,
                  onQueryCleared: _onQueryCleared,
                  onQueryFocusChange: _onQueryFocusChange,
                  onPickPlace: _pickPlace,
                  onClearPlace: _clearPlace,
                  onPickDate: _pickDates,
                  onClearDate: _controller.clearDates,
                  onSort: _setSort,
                  onBack: _onBack,
                  onFilter: _openFilters,
                ),
              ),
            ),
            Positioned.fill(
              top: ResultsSearchHeader.suggestionsTop,
              child: _SearchOverlay(
                query: _query,
                focused: _queryFocused,
                shortSubmitted: _shortSubmitted,
                onPick: _onPickSuggestion,
                onClose: _closeOverlay,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The empty state with one reason (phase 783 D1), in this order: rating
  /// (767 D9), date (762 D9), the searched text, the other filters. With
  /// nothing chosen there is none.
  Widget _empty() {
    final DateTime? from = _filters.dateFrom;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final (String?, String?, VoidCallback?) reason;
    if (_filters.minRating != null) {
      reason = (
        from == null
            ? l10n.searchResultsEmptyRating
            : from == _filters.dateTo
            ? l10n.searchResultsEmptyRatingDay
            : l10n.searchResultsEmptyRatingPeriod,
        l10n.searchResultsRemoveRating,
        () => _controller.setMinRating(null),
      );
    } else if (from != null) {
      reason = (
        from == _filters.dateTo
            ? l10n.searchResultsEmptyDay
            : l10n.searchResultsEmptyPeriod,
        l10n.searchResultsRemoveDate,
        _controller.clearDates,
      );
    } else if (_filters.query != null) {
      reason = (
        l10n.searchResultsEmptyQuery,
        l10n.searchQueryClear,
        _onClearSearch,
      );
    } else if (_filters.activeFilterCount > 0) {
      reason = (l10n.searchResultsEmptyFilters, null, null);
    } else {
      reason = (null, null, null);
    }
    final (String? message, String? actionLabel, VoidCallback? onAction) =
        reason;
    final ResultsEmpty block = ResultsEmpty(
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
      onEditFilters: _openFilters,
    );
    // With a reason the block stands at the top of the list area and scrolls.
    return message == null ? block : SingleChildScrollView(child: block);
  }

  /// All four AsyncValue states stay explicit. The one deviation from a plain
  /// `.when`: `loading:` prefers the retained page over the skeleton when one
  /// exists, and routes it through the SAME `_ResultsView` the data branch uses
  /// (perf LOW-2, file header).
  Widget _results(WidgetRef ref) => ref
      .watch(searchResultsProvider(_filters))
      .when(
        loading: () {
          final retained = _retained;
          if (retained == null || retained.data.items.isEmpty) {
            return const ResultsSkeleton();
          }
          return _ResultsView(
            scrollController: _scrollController,
            data: retained.data,
            // The filters the retained cards were fetched WITH, not the
            // pending ones — a card tapped mid-transition must still
            // preselect the services its own search matched.
            activeFilters: retained.filters,
            onFavoriteError: _showFavoriteError,
            refreshing: true,
          );
        },
        error: (Object e, _) => _ClearOfBottomNav(
          child: ResultsError(
            error: e,
            onRetry: () {
              if (_refreshDates()) return;
              ref.invalidate(searchResultsProvider(_filters));
            },
          ),
        ),
        data: (SearchResultsState data) {
          if (data.items.isEmpty) {
            return _ClearOfBottomNav(child: _empty());
          }
          return _ResultsView(
            scrollController: _scrollController,
            data: data,
            activeFilters: _filters,
            onFavoriteError: _showFavoriteError,
            refreshing: false,
          );
        },
      );
}

// ---------------------------------------------------------------------------
// Header host — resolves the labels the header shows.
// ---------------------------------------------------------------------------

class _HeaderHost extends ConsumerWidget {
  const _HeaderHost({
    required this.filters,
    required this.queryController,
    required this.queryErrorGate,
    required this.onQueryChanged,
    required this.onQuerySubmitted,
    required this.onQueryCleared,
    required this.onQueryFocusChange,
    required this.onPickPlace,
    required this.onClearPlace,
    required this.onPickDate,
    required this.onClearDate,
    required this.onSort,
    required this.onBack,
    required this.onFilter,
  });

  final SearchFilters filters;
  final TextEditingController queryController;
  final ValueListenable<bool> queryErrorGate;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onQuerySubmitted;
  final VoidCallback onQueryCleared;
  final ValueChanged<bool> onQueryFocusChange;
  final VoidCallback onPickPlace;
  final VoidCallback onClearPlace;
  final VoidCallback onPickDate;
  final VoidCallback onClearDate;
  final ValueChanged<SearchSort> onSort;
  final VoidCallback onBack;
  final VoidCallback onFilter;

  /// The place pill: the district once chosen, else the city.
  String? _placeLabel(AppLocalizations l10n, SearchFilterLabels labels) {
    final String? city = labels.cityName;
    return labels.districtName ??
        savedSettlementShortLabel(l10n, labels.citySettlement) ??
        (city == null ? null : shortSettlementLabel(city));
  }

  /// Category, each service, price, rating. Place, date and text are never chips.
  List<ResultsFilterChip> _chips(WidgetRef ref, AppLocalizations l10n) {
    final String? category = filters.categoryKey;
    final List<ResultsFilterChip> chips = <ResultsFilterChip>[];
    if (category != null) {
      String? name;
      for (final ServiceCategoryOption c
          in ref.watch(approvedCategoriesProvider).value ??
              const <ServiceCategoryOption>[]) {
        if (c.name == category) name = c.displayName;
      }
      name ??= ref.watch(
        searchFilterLabelsControllerProvider.select(
          (SearchFilterLabels l) => l.categoryName,
        ),
      );
      chips.add((
        id: 'category',
        label: name ?? l10n.searchCategoryLabel,
        onRemove: () =>
            ref.read(searchFiltersControllerProvider.notifier).removeCategory(),
      ));
    }
    if (filters.serviceTypeSlugs.isNotEmpty) {
      final AsyncValue<List<CategoryServiceOption>>? options = category == null
          ? null
          : ref.watch(categoryServiceOptionsProvider(category));
      final Map<String, String> names = <String, String>{
        for (final CategoryServiceOption o
            in options?.value ?? const <CategoryServiceOption>[])
          o.key: o.displayName,
      };
      // No name yet → no chip yet; a name that never comes keeps the chip
      // removable under a general word.
      final bool pending = options?.isLoading ?? false;
      for (final String slug in filters.serviceTypeSlugs.toList()..sort()) {
        final String? name = names[slug];
        if (name == null && pending) continue;
        chips.add((
          id: 'service_$slug',
          label: name ?? l10n.searchServiceTypeLabel,
          onRemove: () => ref
              .read(searchServiceSelectionControllerProvider.notifier)
              .toggle(slug),
        ));
      }
    }
    final double? min = filters.minPrice;
    final double? max = filters.maxPrice;
    if (min != null || max != null) {
      chips.add((
        id: 'price',
        label: min == null
            ? l10n.searchPriceUpTo(max!.round())
            : max == null
            ? l10n.searchPriceFrom(min.round())
            : l10n.searchPriceRange(min.round(), max.round()),
        onRemove: () =>
            ref.read(searchFiltersControllerProvider.notifier).setPriceRange(),
      ));
    }
    final double? rating = filters.minRating;
    if (rating != null) {
      chips.add((
        id: 'rating',
        label: l10n.searchRatingChip(ratingText(rating, l10n.localeName)),
        onRemove: () => ref
            .read(searchFiltersControllerProvider.notifier)
            .setMinRating(null),
      ));
    }
    return chips;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final SearchFilterLabels labels = ref.watch(
      searchFilterLabelsControllerProvider,
    );
    final DateTime? from = filters.dateFrom;
    return ResultsSearchHeader(
      queryController: queryController,
      queryErrorGate: queryErrorGate,
      onQueryChanged: onQueryChanged,
      onQuerySubmitted: onQuerySubmitted,
      onQueryCleared: onQueryCleared,
      onQueryFocusChange: onQueryFocusChange,
      placeLabel: _placeLabel(l10n, labels),
      onPickPlace: onPickPlace,
      onClearPlace: onClearPlace,
      dateLabel: from == null
          ? null
          : searchDateLabel(
              from,
              filters.dateTo,
              kyivToday(ref.read(clockProvider)),
            ),
      onPickDate: onPickDate,
      onClearDate: onClearDate,
      activeSort: filters.sort,
      onSort: onSort,
      filterChips: _chips(ref, l10n),
      activeFilterCount: filters.activeFilterCount,
      onBack: onBack,
      onFilter: onFilter,
    );
  }
}

// ---------------------------------------------------------------------------
// Suggestions / «too short» message, over the list.
// ---------------------------------------------------------------------------

/// Rebuilds alone while the user types; the list behind it does not.
class _SearchOverlay extends StatelessWidget {
  const _SearchOverlay({
    required this.query,
    required this.focused,
    required this.shortSubmitted,
    required this.onPick,
    required this.onClose,
  });

  final TextEditingController query;
  final ValueNotifier<bool> focused;
  final ValueNotifier<bool> shortSubmitted;
  final ValueChanged<SearchSuggestion> onPick;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(<Listenable>[query, focused, shortSubmitted]),
    builder: (BuildContext context, _) => Consumer(
      builder: (BuildContext context, WidgetRef ref, _) {
        // D4: the message only once a search was tried.
        final bool message =
            shortSubmitted.value && isBelowSearchMinimum(query.text);
        // Watched only while the field has focus: the suggestion pipeline
        // (and the categories it reads) stays asleep otherwise.
        final List<SearchSuggestion> suggestions = focused.value
            ? ref.watch(searchSuggestionsProvider)
            : const <SearchSuggestion>[];
        final bool open = message || suggestions.isNotEmpty;
        // System back closes the overlay before it leaves the page.
        return PopScope(
          canPop: !open,
          onPopInvokedWithResult: (bool didPop, _) {
            if (!didPop) onClose();
          },
          child: open
              ? _overlay(context, message, suggestions)
              : const SizedBox.shrink(),
        );
      },
    ),
  );

  Widget _overlay(
    BuildContext context,
    bool message,
    List<SearchSuggestion> suggestions,
  ) {
    // Part of the field for tap-outside: a press on a row must not close the
    // list before the click lands.
    return TextFieldTapRegion(
      child: GestureDetector(
        key: const Key('results_search_overlay'),
        behavior: HitTestBehavior.opaque,
        onTap: onClose,
        // Quiets the page behind the list.
        child: ColoredBox(
          color: BrandColors.base.withValues(alpha: 0.8),
          child: Align(
            alignment: Alignment.topCenter,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                VelvetSpacing.lg,
                VelvetSpacing.xs,
                VelvetSpacing.lg,
                VelvetSpacing.lg + MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Opaque, the panel of the suggestions (778 D12).
                  if (message)
                    NeumorphicCard(
                      padding: const EdgeInsets.all(VelvetSpacing.md),
                      radius: VelvetRadii.field,
                      clipContent: true,
                      child: Semantics(
                        liveRegion: true,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Icon(
                              Icons.error_outline,
                              size: 15,
                              color: BrandColors.error,
                            ),
                            const SizedBox(width: VelvetSpacing.xs + 2),
                            Expanded(
                              child: Text(
                                AppLocalizations.of(
                                  context,
                                ).searchQueryMinLengthError,
                                key: const Key('search_query_min_length_hint'),
                                style: VelvetText.feedback(BrandColors.error),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (message && suggestions.isNotEmpty)
                    const SizedBox(height: VelvetSpacing.sm),
                  if (suggestions.isNotEmpty)
                    SearchSuggestionList(
                      suggestions: suggestions,
                      onPick: onPick,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps a non-scrolling state centred above the shell's bottom nav.
class _ClearOfBottomNav extends StatelessWidget {
  const _ClearOfBottomNav({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
    child: child,
  );
}

// ---------------------------------------------------------------------------
// Results view — the list plus the re-key progress affordance.
// ---------------------------------------------------------------------------

/// Wraps [_ResultsList] in the shape BOTH the `data:` and the retained
/// `loading:` branch return (perf LOW-2).
///
/// The list is always Stack child 0, so toggling [refreshing] adds/removes only
/// the trailing overlay — `Widget.canUpdate` still matches the list positionally
/// and its element, `ScrollPosition` and inflated cards all survive. Returning a
/// different widget type per branch is exactly what used to unmount 20
/// neumorphic cards and reset the scroll offset to 0 on every refined query.
class _ResultsView extends StatelessWidget {
  const _ResultsView({
    required this.scrollController,
    required this.data,
    required this.activeFilters,
    required this.onFavoriteError,
    required this.refreshing,
  });

  final ScrollController scrollController;
  final SearchResultsState data;
  final SearchFilters activeFilters;
  final void Function(Failure failure) onFavoriteError;

  /// Whether [data] is the OUTGOING page, held on screen while a re-keyed
  /// search resolves. Drives the top progress bar.
  final bool refreshing;

  /// Height of the re-key progress bar — deliberately hairline so the retained
  /// results stay fully readable underneath it.
  static const double _progressBarHeight = 3;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        _ResultsList(
          scrollController: scrollController,
          data: data,
          activeFilters: activeFilters,
          onFavoriteError: onFavoriteError,
        ),
        if (refreshing)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              key: const Key('results_refreshing_bar'),
              minHeight: _progressBarHeight,
              backgroundColor: Colors.transparent,
              color: BrandColors.accent,
              semanticsLabel: AppLocalizations.of(context).loadingLabel,
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Results list (cards + bottom load-more spinner).
// ---------------------------------------------------------------------------

class _ResultsList extends StatefulWidget {
  const _ResultsList({
    required this.scrollController,
    required this.data,
    required this.activeFilters,
    required this.onFavoriteError,
  });

  final ScrollController scrollController;
  final SearchResultsState data;

  /// The filter set the results were fetched with — forwarded to each card so a
  /// service filter can pre-check the matching service(s) in the booking flow.
  final SearchFilters activeFilters;
  final void Function(Failure failure) onFavoriteError;

  @override
  State<_ResultsList> createState() => _ResultsListState();
}

class _ResultsListState extends State<_ResultsList> {
  // Phase 076 row 6 — one built card per item id, reused while the item, the
  // active filters and the error callback are unchanged. The screen State
  // watches `searchResultsProvider`, so every emission (the `isLoadingMore`
  // flips at the scroll threshold included) re-runs this list's `build`;
  // handing Flutter the IDENTICAL widget lets `Element.updateChild` skip the
  // card's rebuild (`formatLocality`, price label, address block, ...).
  final Map<String, ({SearchResultItem item, Widget widget})> _cards =
      <String, ({SearchResultItem item, Widget widget})>{};
  List<SearchResultItem>? _cardsFor;
  SearchFilters? _cardsFilters;
  void Function(Failure failure)? _cardsOnError;

  Widget _cardFor(SearchResultItem item) {
    final ({SearchResultItem item, Widget widget})? hit = _cards[item.id];
    if (hit != null && hit.item == item) return hit.widget;
    final SearchFilters filters = widget.activeFilters;
    final void Function(Failure failure) onError = widget.onFavoriteError;
    // Isolate each animated card subtree so a heart scale / image decode
    // never repaints its siblings while the list scrolls. Key by the item's
    // stable id so element/boundary identity survives list re-orders.
    final Widget built = RepaintBoundary(
      key: ValueKey<String>(item.id),
      child: switch (item) {
        MasterResultItem(:final master) => MasterResultCard(
          master: master,
          activeFilters: filters,
          onFavoriteError: onError,
        ),
        SalonResultItem(:final salon) => SalonResultCard(
          salon: salon,
          activeFilters: filters,
          onFavoriteError: onError,
        ),
      },
    );
    _cards[item.id] = (item: item, widget: built);
    return built;
  }

  /// Drops every cached card when the inputs baked into them change, and prunes
  /// to the live ids when the list identity changes, so it never outgrows
  /// `items`.
  void _syncCache() {
    if (_cardsFilters != widget.activeFilters ||
        _cardsOnError != widget.onFavoriteError) {
      _cards.clear();
      _cardsFilters = widget.activeFilters;
      _cardsOnError = widget.onFavoriteError;
    }
    final List<SearchResultItem> items = widget.data.items;
    if (identical(_cardsFor, items)) return;
    _cardsFor = items;
    final Set<String> live = <String>{
      for (final SearchResultItem i in items) i.id,
    };
    _cards.removeWhere((String id, _) => !live.contains(id));
  }

  @override
  Widget build(BuildContext context) {
    _syncCache();
    final SearchResultsState data = widget.data;
    // +1 trailing slot for the load-more spinner when another page exists.
    final int extra = data.hasMore ? 1 : 0;
    // Not a `ListView`: only the SLIVER is keyed by the filters, so a new search
    // builds new rows measured from 0, while the list, its position and its key
    // stay (phase 778 D7). Kept rows would move the offset after the jump to the
    // top when the new cards are taller.
    return CustomScrollView(
      key: const Key('results_list'),
      controller: widget.scrollController,
      semanticChildCount: data.items.length + extra,
      slivers: <Widget>[
        SliverPadding(
          // + the shell's bottom nav, which the body runs behind.
          padding:
              kResultsListPadding +
              EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
          sliver: SliverList.separated(
            key: ValueKey<SearchFilters>(widget.activeFilters),
            itemCount: data.items.length + extra,
            separatorBuilder: (_, _) =>
                const SizedBox(height: VelvetSpacing.md),
            itemBuilder: (BuildContext context, int i) {
              if (i >= data.items.length) {
                return const _LoadMoreSpinner();
              }
              if (i > 0) return _cardFor(data.items[i]);
              // The count shares the first item and is painted after the card (bottom
              // to top), or the card highlight would wash the text out. Outside the
              // card cache: the number can change while the card does not.
              return Column(
                mainAxisSize: MainAxisSize.min,
                verticalDirection: VerticalDirection.up,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _cardFor(data.items[i]),
                  const SizedBox(height: VelvetSpacing.sm),
                  ResultsCountRow(total: data.totalFound),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _LoadMoreSpinner extends StatelessWidget {
  const _LoadMoreSpinner();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      key: Key('results_load_more_spinner'),
      padding: EdgeInsets.symmetric(vertical: VelvetSpacing.md),
      child: Center(
        child: SizedBox(
          height: 26,
          width: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: BrandColors.accent,
          ),
        ),
      ),
    );
  }
}
