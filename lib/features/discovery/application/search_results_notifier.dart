// Phase 13.4 — Discovery results notifier (network + pagination).
//
// A `@riverpod` AsyncNotifier seeded with the [SearchFilters] forwarded from the
// Пошук filters screen (13.3) via `context.push(extra:)`. It queries BOTH
// discovery endpoints — `/search/masters` AND `/search/salons` — because the
// approved results screen mixes master and salon cards in a single list.
//
// Pagination: masters and salons are paged INDEPENDENTLY (each endpoint has its
// own page cursor + hasMore). The two sorted streams are joined into ONE list by
// the chosen sort (`mergeSearchResults`, phase 761 D14); cards whose place is not
// certain yet are held back in the state. [loadMore] asks only the endpoint(s)
// whose loaded cards ran out, guards against a double-fetch (an in-flight
// [loadMore] is a no-op), and is a no-op once both endpoints are exhausted.
//
// The four AsyncValue states the screen renders map onto this notifier:
//   • AsyncLoading (no data)        → first-page skeleton,
//   • AsyncData (non-empty)         → the card list (+ bottom spinner while
//                                     [isLoadingMore] is true),
//   • AsyncData (empty)             → the empty state,
//   • AsyncError                    → the retry state.
//
// Cancellation (perf/sec MEDIUM-1): every family member owns a [CancelToken]
// that `ref.onDispose` cancels, so a search superseded by the next settled
// keystroke aborts its in-flight GETs rather than running them to completion on
// unthrottled `permitAll` endpoints. A cancelled request CANNOT surface as a
// user-visible error: Riverpod's `handleFuture` flips its internal `running`
// flag off when the element is disposed or recomputed, so the rejected future is
// swallowed inside `.catchError` and never becomes an AsyncError — and the
// element it would have belonged to is gone from the tree anyway.
//
// Error path note (mobile-backlog row 236): the repository throws a typed
// [Failure] (an Error-like sealed type implementing Exception). A widget test
// that wants a synchronous pure AsyncError can override the repo to throw a
// `StateError` and pump once; the build() future then completes with an error
// on the first frame rather than lingering in seamless AsyncLoading.

import 'dart:math' as math;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/errors/failures.dart';
import '../../../core/media/rate_limit_retry.dart';
import '../presentation/state/search_filters_controller.dart';
import '../data/search_repository.dart';
import '../data/search_repository_provider.dart';
import '../domain/master_search_item.dart';
import '../domain/merge_search_results.dart';
import '../domain/salon_search_item.dart';
import '../domain/search_filters.dart';
import '../domain/search_result_item.dart';

part 'search_results_notifier.g.dart';

/// Phase 762 (D11) — wait before the one repeat of a busy dated search.
const Duration kSearchBusyDefaultWait = Duration(seconds: 2);
const Duration kSearchBusyMaxWait = Duration(seconds: 3);

/// Immutable snapshot of the merged results list + paging cursors.
@immutable
class SearchResultsState {
  const SearchResultsState({
    required this.items,
    required this.masterPage,
    required this.masterHasMore,
    required this.salonPage,
    required this.salonHasMore,
    required this.masterTotal,
    required this.salonTotal,
    this.waitingMasters = const <MasterSearchItem>[],
    this.waitingSalons = const <SalonSearchItem>[],
    this.isLoadingMore = false,
    this.loadMoreFailed = false,
  });

  /// The merged master + salon results accumulated so far, in display order.
  /// Only ever grows at the end.
  final List<SearchResultItem> items;

  /// Loaded masters not shown yet: their place depends on the next salons page.
  final List<MasterSearchItem> waitingMasters;

  /// Loaded salons not shown yet: their place depends on the next masters page.
  final List<SalonSearchItem> waitingSalons;

  /// Zero-based index of the last fetched masters page.
  final int masterPage;

  /// Whether `/search/masters` has another page beyond [masterPage].
  final bool masterHasMore;

  /// Zero-based index of the last fetched salons page.
  final int salonPage;

  /// Whether `/search/salons` has another page beyond [salonPage].
  final bool salonHasMore;

  /// `totalElements` of the newest masters answer.
  final int masterTotal;

  /// `totalElements` of the newest salons answer.
  final int salonTotal;

  /// Whether a [SearchResultsNotifier.loadMore] fetch is currently in flight.
  /// The screen shows the bottom spinner while this is true.
  final bool isLoadingMore;

  /// Whether the last next-page fetch failed. The screen then waits for a new
  /// drag before it asks again.
  final bool loadMoreFailed;

  /// Whether any endpoint still has a page to fetch.
  bool get hasMore => masterHasMore || salonHasMore;

  /// How many masters and salons the search found: the sum of both totals,
  /// never below the number of cards already loaded (held-back ones included).
  int get totalFound => math.max(
    masterTotal + salonTotal,
    items.length + waitingMasters.length + waitingSalons.length,
  );

  SearchResultsState copyWith({
    List<SearchResultItem>? items,
    List<MasterSearchItem>? waitingMasters,
    List<SalonSearchItem>? waitingSalons,
    int? masterPage,
    bool? masterHasMore,
    int? salonPage,
    bool? salonHasMore,
    int? masterTotal,
    int? salonTotal,
    bool? isLoadingMore,
    bool? loadMoreFailed,
  }) {
    return SearchResultsState(
      items: items ?? this.items,
      waitingMasters: waitingMasters ?? this.waitingMasters,
      waitingSalons: waitingSalons ?? this.waitingSalons,
      masterPage: masterPage ?? this.masterPage,
      masterHasMore: masterHasMore ?? this.masterHasMore,
      salonPage: salonPage ?? this.salonPage,
      salonHasMore: salonHasMore ?? this.salonHasMore,
      masterTotal: masterTotal ?? this.masterTotal,
      salonTotal: salonTotal ?? this.salonTotal,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreFailed: loadMoreFailed ?? this.loadMoreFailed,
    );
  }
}

/// Whether one step (a first or a next page) has used its one repeat (D12).
class _BusyRepeat {
  bool used = false;
}

/// Paged discovery results for a given [filters] set.
///
/// Family-keyed by [SearchFilters] so two different searches never share a
/// cache entry. autoDispose (the default for a `@riverpod class`) so the cache
/// is dropped when the results screen is popped — a fresh search rebuilds from
/// page 0.
@riverpod
class SearchResultsNotifier extends _$SearchResultsNotifier {
  /// Aborts every request issued by THIS family member.
  ///
  /// Live search re-keys the family on each settled term, so a superseded search
  /// used to leave its two GETs running to completion — ~20 unthrottled requests
  /// for one typed phrase, ~18 obsolete on arrival, each a wildcard-LIKE scan
  /// across masters AND salons on `permitAll` endpoints (perf/sec MEDIUM-1).
  /// autoDispose frees the cache entry but never touched the socket; this token
  /// does. Recreated on every [build] because a cancelled [CancelToken] cannot
  /// be reused.
  CancelToken? _cancelToken;

  @override
  Future<SearchResultsState> build(SearchFilters filters) async {
    final CancelToken token = CancelToken();
    _cancelToken = token;
    // Fires when this family member is disposed OR recomputed — i.e. exactly
    // when its results became irrelevant.
    ref.onDispose(() {
      if (!token.isCancelled) token.cancel('search superseded');
    });
    final _BusyRepeat step = _BusyRepeat();
    try {
      return await _fetchFirstPage(filters, token, step);
    } on ValidationFailure catch (failure) {
      // Phase 762 (D7) — the change re-keys the search, so this member stays
      // loading until it is disposed and no error flashes.
      if (token.isCancelled || !_dropRefusedDate(filters, failure)) rethrow;
      await token.whenCancel;
      rethrow;
    }
  }

  /// Phase 762 (D7, D13) — the server says the chosen day has passed (phone
  /// clock is wrong): drops it. `false` when [failure] does not name a date of
  /// [filters], or other days are chosen by now.
  bool _dropRefusedDate(SearchFilters filters, ValidationFailure failure) {
    final DateTime? from = filters.dateFrom;
    final DateTime? to = filters.dateTo;
    if (from == null || to == null) return false;
    if (!failure.fieldErrors.containsKey('dateFrom') &&
        !failure.fieldErrors.containsKey('dateTo')) {
      return false;
    }
    return ref
        .read(searchFiltersControllerProvider.notifier)
        .dropRejectedDates(from, to);
  }

  /// Phase 762 (D11, D12) — runs one request pair; a busy dated search (503)
  /// repeats that pair after `Retry-After`, once per [step] (a whole first page
  /// or next page). A change or leaving disposes this member and cancels the
  /// wait.
  Future<T> _repeatOnceWhenBusy<T>(
    CancelToken token,
    _BusyRepeat step,
    Future<T> Function() fetch,
  ) async {
    try {
      return await fetch();
    } on SearchBusyFailure catch (failure) {
      if (step.used || token.isCancelled) rethrow;
      step.used = true;
      await cancellableRateLimitSleep(
        _busyWait(failure.retryAfterSeconds),
        token.whenCancel,
      );
      if (token.isCancelled) rethrow;
      return fetch();
    }
  }

  static Duration _busyWait(int? seconds) => seconds == null || seconds <= 0
      ? kSearchBusyDefaultWait
      : Duration(seconds: math.min(seconds, kSearchBusyMaxWait.inSeconds));

  /// Fetches page 0 of BOTH endpoints in parallel and joins them.
  Future<SearchResultsState> _fetchFirstPage(
    SearchFilters filters,
    CancelToken cancelToken,
    _BusyRepeat step,
  ) async {
    final SearchRepository repo = ref.read(searchRepositoryProvider);
    final results = await _repeatOnceWhenBusy(
      cancelToken,
      step,
      () => Future.wait(<Future<dynamic>>[
        repo.searchMasters(filters: filters, page: 0, cancelToken: cancelToken),
        repo.searchSalons(filters: filters, page: 0, cancelToken: cancelToken),
      ]),
    );
    final masters = results[0] as SearchPage<MasterSearchItem>;
    final salons = results[1] as SearchPage<SalonSearchItem>;

    final SearchResultsState first = _join(
      SearchResultsState(
        items: const <SearchResultItem>[],
        masterPage: 0,
        masterHasMore: masters.hasMore,
        salonPage: 0,
        salonHasMore: salons.hasMore,
        masterTotal: masters.totalElements,
        salonTotal: salons.totalElements,
      ),
      masters.items,
      salons.items,
    );
    // An empty page of one kind with more behind it would leave no card at all
    // on screen, and nothing to scroll: go on as a next page does.
    if (first.items.isNotEmpty || !first.hasMore || !ref.mounted) return first;
    return _nextCards(first, cancelToken, step);
  }

  /// Appends the next cards.
  ///
  /// No-op when: the notifier has no data yet (still loading / errored), a
  /// load-more is already in flight, or both endpoints are exhausted.
  Future<void> loadMore() async {
    final SearchResultsState? current = state.value;
    if (current == null) return;
    if (current.isLoadingMore) return; // double-fetch guard
    if (!current.hasMore) return; // last page no-op

    // Flag the in-flight load WITHOUT flipping the whole provider to
    // AsyncLoading (we keep the current data on screen + show a bottom spinner).
    state = AsyncData(
      current.copyWith(isLoadingMore: true, loadMoreFailed: false),
    );

    // Same token as the first page: a pop mid-pagination aborts the next-page
    // fetch too, instead of paying for a page nobody will ever see.
    final CancelToken token = _cancelToken!;

    try {
      final SearchResultsState next = await _nextCards(
        current.copyWith(loadMoreFailed: false),
        token,
        _BusyRepeat(),
      );
      // The notifier can be disposed (screen popped, filters re-keyed) while a
      // page is in flight — which cancellation makes the COMMON case. Writing
      // `state` on a disposed element throws; a cancelled token also means a
      // rebuilt search owns `state` now.
      if (!ref.mounted || token.isCancelled) return;
      state = AsyncData(next);
    } catch (error) {
      // A failed load-more must not blow away the already-rendered list (that is
      // the first-page error state's job). Just clear the spinner and keep the
      // cards, the held-back ones and the page cursors, so a new drag retries.
      //
      // A CANCELLED load-more lands here too; there is nothing to render.
      if (!ref.mounted || token.isCancelled) return;
      // Phase 762 (D12) — a refused date: the new search replaces this list, so
      // the spinner stays and the page is not marked failed.
      if (error is ValidationFailure && _dropRefusedDate(filters, error)) {
        return;
      }
      state = AsyncData(
        current.copyWith(isLoadingMore: false, loadMoreFailed: true),
      );
    }
  }

  /// Requests the next page of whichever endpoint(s) ran out of loaded cards,
  /// until a new card can be shown or there are no more pages.
  Future<SearchResultsState> _nextCards(
    SearchResultsState from,
    CancelToken token,
    _BusyRepeat step,
  ) async {
    final SearchRepository repo = ref.read(searchRepositoryProvider);
    SearchResultsState at = from.copyWith(isLoadingMore: false);
    while (at.hasMore) {
      final bool askMasters = at.masterHasMore && at.waitingMasters.isEmpty;
      final bool askSalons = at.salonHasMore && at.waitingSalons.isEmpty;
      if (!askMasters && !askSalons) break;

      final results = await _repeatOnceWhenBusy(
        token,
        step,
        () => Future.wait(<Future<dynamic>>[
          if (askMasters)
            repo.searchMasters(
              filters: filters,
              page: at.masterPage + 1,
              cancelToken: token,
            )
          else
            Future<SearchPage<MasterSearchItem>?>.value(null),
          if (askSalons)
            repo.searchSalons(
              filters: filters,
              page: at.salonPage + 1,
              cancelToken: token,
            )
          else
            Future<SearchPage<SalonSearchItem>?>.value(null),
        ]),
      );
      if (!ref.mounted || token.isCancelled) break;

      final masters = results[0] as SearchPage<MasterSearchItem>?;
      final salons = results[1] as SearchPage<SalonSearchItem>?;

      at = _join(
        at.copyWith(
          masterPage: masters != null ? at.masterPage + 1 : null,
          masterHasMore: masters?.hasMore,
          salonPage: salons != null ? at.salonPage + 1 : null,
          salonHasMore: salons?.hasMore,
          masterTotal: masters?.totalElements,
          salonTotal: salons?.totalElements,
        ),
        masters?.items ?? const <MasterSearchItem>[],
        salons?.items ?? const <SalonSearchItem>[],
      );
      if (at.items.length > from.items.length) break;
    }
    return at;
  }

  /// [at] with the newly fetched cards joined in behind the held-back ones.
  SearchResultsState _join(
    SearchResultsState at,
    List<MasterSearchItem> masters,
    List<SalonSearchItem> salons,
  ) {
    final MergedSearchResults merged = mergeSearchResults(
      shown: at.items,
      masters: <MasterSearchItem>[...at.waitingMasters, ...masters],
      salons: <SalonSearchItem>[...at.waitingSalons, ...salons],
      masterHasMore: at.masterHasMore,
      salonHasMore: at.salonHasMore,
      sort: filters.sort,
    );
    return at.copyWith(
      items: <SearchResultItem>[...at.items, ...merged.appended],
      waitingMasters: merged.waitingMasters,
      waitingSalons: merged.waitingSalons,
    );
  }
}
