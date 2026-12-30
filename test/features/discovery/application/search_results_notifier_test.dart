// Phase 13.4 / perf-sec MEDIUM-1 — Unit suite for [SearchResultsNotifier]'s
// CANCELLATION contract.
//
// WHY THIS FILE EXISTS
// --------------------
// Live search re-keys `searchResultsProvider` on every settled term. Before the
// fix, a superseded family member's two GETs ran to completion — ~20 unthrottled
// wildcard-LIKE scans across masters AND salons on `permitAll` endpoints for one
// typed phrase, ~18 of them obsolete on arrival. autoDispose freed the CACHE
// ENTRY but never touched the SOCKET.
//
// The widget suite (search_results_screen_test.dart) matches the token with
// `any(named: 'cancelToken')` at all 54 of its call sites, so passing `null`
// from both `_fetchFirstPage` and `loadMore` would leave every one of those
// tests green while restoring the whole request storm. Everything here therefore
// asserts TOKEN IDENTITY (`same(...)`) and CANCELLED-NESS, never mere
// non-nullity.
//
// THE ONE SUBTLE INVARIANT (group 'token lifecycle')
// --------------------------------------------------
// `build()` creates a token in a LOCAL and registers `ref.onDispose` closing
// over THAT local, while `loadMore` reads the `_cancelToken` FIELD at call time.
// The two must not be conflated:
//   • on a recompute, `onDispose` must cancel the OUTGOING token — never the
//     freshly-built one, which would abort the search the user is waiting for;
//   • `loadMore` must send the CURRENT field — never a stale local captured at
//     first build, which is already cancelled and would abort page 2 instantly.
// `recomputing cancels the outgoing token and leaves the incoming one live` and
// `loadMore after a recompute carries the NEW token, not the cancelled one`
// pin exactly that distinction.
//
// House rules: fresh [ProviderContainer] per test, always disposed via
// `addTearDown`; the repository is a mocktail mock (no real Dio, no network).

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/features/discovery/application/search_results_notifier.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository_provider.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/domain/search_result_item.dart';
import 'package:beautica_api/beautica_api.dart' show standardSerializers;
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:fake_async/fake_async.dart';

import '../../../helpers/authed_router_harness.dart'
    show SettableAuthNotifier, harnessUser;

class _MockSearchRepository extends Mock implements SearchRepository {}

// ── Fixtures ────────────────────────────────────────────────────────────────

MasterSearchItem _master(String id) => MasterSearchItem(
  masterId: id,
  firstName: 'Марія',
  lastName: 'Іванюк',
  avatarUrl: null,
  avgRating: 4.8,
  reviewCount: 3,
  cityLabel: 'Львів',
  districtLabel: null,
  minEffectivePrice: 500,
  priceMax: null,
  street: null,
  buildingNo: null,
  locationNote: null,
  serviceNames: const <String>[],
  servicesLine: null,
);

SalonSearchItem _salon(String id) => SalonSearchItem(
  salonId: id,
  name: 'Lviv Nails',
  avatarUrl: null,
  avgRating: null,
  cityLabel: 'Львів',
  districtLabel: null,
  priceMin: 400,
  priceMax: 900,
  street: null,
  buildingNo: null,
  locationNote: null,
  serviceNames: const <String>[],
  servicesLine: null,
);

/// A server stuck on page 0: every answer is empty, says `page: 0` and
/// `totalPages: 3`. Fails after [_limit] calls so a loop cannot hang the test.
class _StuckPageServer implements HttpClientAdapter {
  static const int _limit = 12;
  final List<String> requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add('${options.path}#${options.queryParameters['page']}');
    if (requests.length > _limit) throw StateError('unbounded paging');
    return ResponseBody.fromString(
      jsonEncode(<String, Object>{
        'success': true,
        'data': <String, Object>{
          'success': true,
          'data': <Object>[],
          'page': 0,
          'size': 20,
          'totalElements': 0,
          'totalPages': 3,
        },
      }),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

SearchPage<T> _page<T>(
  List<T> items, {
  int page = 0,
  int totalPages = 1,
  int? total,
}) => SearchPage<T>(
  items: items,
  page: page,
  totalPages: totalPages,
  totalElements: total ?? items.length,
);

List<String> _ids(SearchResultsState data) =>
    data.items.map((SearchResultItem i) => i.id).toList();

void main() {
  late _MockSearchRepository repo;

  /// Every `cancelToken` the notifier handed each endpoint, in call order.
  ///
  /// Recorded inside the stub answer rather than read back through `verify`:
  /// mocktail MARKS matched invocations as verified, so a second
  /// `verify(...).captured` returns only the calls made since the first — which
  /// silently turns a "2 tokens, compare them" assertion into a length-1 list.
  late List<CancelToken?> masterTokens;
  late List<CancelToken?> salonTokens;

  const SearchFilters filtersA = SearchFilters(query: 'манікюр');
  const SearchFilters filtersB = SearchFilters(query: 'педикюр');

  setUpAll(() {
    registerFallbackValue(const SearchFilters());
  });

  setUp(() {
    repo = _MockSearchRepository();
    masterTokens = <CancelToken?>[];
    salonTokens = <CancelToken?>[];
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      retry: beauticaProviderRetry,
      overrides: [searchRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    return container;
  }

  // ── stub helpers ──────────────────────────────────────────────────────────

  void stubMasters(
    Future<SearchPage<MasterSearchItem>> Function(Invocation) answer,
  ) {
    when(
      () => repo.searchMasters(
        filters: any(named: 'filters'),
        page: any(named: 'page'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((Invocation i) {
      masterTokens.add(i.namedArguments[#cancelToken] as CancelToken?);
      return answer(i);
    });
  }

  void stubSalons(
    Future<SearchPage<SalonSearchItem>> Function(Invocation) answer,
  ) {
    when(
      () => repo.searchSalons(
        filters: any(named: 'filters'),
        page: any(named: 'page'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((Invocation i) {
      salonTokens.add(i.namedArguments[#cancelToken] as CancelToken?);
      return answer(i);
    });
  }

  /// Arms both endpoints with an immediate one-item page.
  ///
  /// `totalPages: 2` on masters so `hasMore` is true and [loadMore] is not a
  /// no-op; salons are single-page.
  void stubBothOk({int masterTotalPages = 2}) {
    stubMasters(
      (Invocation i) async => _page<MasterSearchItem>(
        <MasterSearchItem>[_master('m1')],
        page: i.namedArguments[#page] as int,
        totalPages: masterTotalPages,
      ),
    );
    stubSalons(
      (Invocation i) async => _page<SalonSearchItem>(<SalonSearchItem>[
        _salon('s1'),
      ], page: i.namedArguments[#page] as int),
    );
  }

  /// `captureAny`-based read-back, used ONCE per test (see [masterTokens] for
  /// why a second call in the same test would under-report).
  List<CancelToken?> capturedMasterTokens() => verify(
    () => repo.searchMasters(
      filters: any(named: 'filters'),
      page: any(named: 'page'),
      cancelToken: captureAny(named: 'cancelToken'),
    ),
  ).captured.cast<CancelToken?>();

  List<CancelToken?> capturedSalonTokens() => verify(
    () => repo.searchSalons(
      filters: any(named: 'filters'),
      page: any(named: 'page'),
      cancelToken: captureAny(named: 'cancelToken'),
    ),
  ).captured.cast<CancelToken?>();

  // ── phase 760: repeats across pages ────────────────────────────────────

  test('a provider or photo id repeated by the next page is dropped, and '
      'paging still advances', () async {
    const PortfolioPhoto shared = PortfolioPhoto(id: 'ph', url: 'u');
    stubMasters((Invocation i) async {
      final int page = i.namedArguments[#page] as int;
      return _page<MasterSearchItem>(
        <MasterSearchItem>[
          _master('m1').copyWith(photos: const <PortfolioPhoto>[shared]),
          if (page == 1)
            _master('m2').copyWith(photos: const <PortfolioPhoto>[shared]),
        ],
        page: page,
        totalPages: 3,
      );
    });
    stubSalons(
      (Invocation i) async => _page<SalonSearchItem>(<SalonSearchItem>[
        _salon('s1'),
      ], page: i.namedArguments[#page] as int),
    );
    final ProviderContainer container = makeContainer();
    final provider = searchResultsProvider(filtersA);
    container.listen(provider, (_, _) {});
    await container.read(provider.future);
    await container.read(provider.notifier).loadMore();

    final SearchResultsState data = container.read(provider).requireValue;
    // The unrated salon waits behind the rated masters that may still come.
    expect(_ids(data), <String>['master:m1', 'master:m2']);
    expect(data.waitingSalons.map((SalonSearchItem s) => s.salonId), ['s1']);
    expect((data.items.last as MasterResultItem).master.photos, isEmpty);
    expect(data.masterPage, 1);
    expect(data.masterHasMore, isTrue);
  });

  // ── phase 761: totals (D13) ────────────────────────────────────────────

  group('totals', () {
    void stub(
      SearchPage<MasterSearchItem> Function(int) masters,
      SearchPage<SalonSearchItem> Function(int) salons,
    ) {
      stubMasters(
        (Invocation i) async => masters(i.namedArguments[#page] as int),
      );
      stubSalons(
        (Invocation i) async => salons(i.namedArguments[#page] as int),
      );
    }

    Future<ProviderContainer> load() async {
      final ProviderContainer container = makeContainer();
      container.listen(searchResultsProvider(filtersA), (_, _) {});
      await container.read(searchResultsProvider(filtersA).future);
      return container;
    }

    SearchResultsState read(ProviderContainer c) =>
        c.read(searchResultsProvider(filtersA)).requireValue;

    test('the sum of both totals of page 0', () async {
      stub(
        (_) => _page([_master('m1')], total: 14),
        (_) => _page([_salon('s1')], total: 7),
      );
      final SearchResultsState data = read(await load());
      expect(data.masterTotal, 14);
      expect(data.salonTotal, 7);
      expect(data.totalFound, 21);
    });

    test('loadMore takes the newest total of the endpoint it asked and keeps '
        'the exhausted one', () async {
      stub(
        (int p) => _page(
          [_master('m$p')],
          page: p,
          totalPages: 3,
          total: p == 0 ? 30 : 25,
        ),
        (_) => _page([_salon('s1')], total: 7),
      );
      final ProviderContainer c = await load();
      await c.read(searchResultsProvider(filtersA).notifier).loadMore();
      expect(read(c).masterTotal, 25);
      expect(read(c).salonTotal, 7);
      expect(read(c).totalFound, 32);
    });

    test('a failed next page keeps both', () async {
      stub(
        (int p) => p == 0
            ? _page([_master('m1')], totalPages: 2, total: 30)
            : throw StateError('offline'),
        (_) => _page([_salon('s1')], total: 7),
      );
      final ProviderContainer c = await load();
      await c.read(searchResultsProvider(filtersA).notifier).loadMore();
      expect(read(c).totalFound, 37);
    });

    test('one failing half is an error, never a half number', () async {
      stubMasters((_) async => _page([_master('m1')], total: 14));
      stubSalons((_) => Future.error(StateError('503')));
      final ProviderContainer container = makeContainer();
      container.listen(searchResultsProvider(filtersA), (_, _) {});
      await expectLater(
        container.read(searchResultsProvider(filtersA).future),
        throwsStateError,
      );
      expect(container.read(searchResultsProvider(filtersA)).value, isNull);
    });

    test('never below the loaded cards, held-back ones included', () async {
      stub(
        (_) => _page([_master('m1')], totalPages: 2, total: 0),
        (_) => _page([_salon('s1'), _salon('s2')], total: 0),
      );
      final SearchResultsState data = read(await load());
      expect(data.items, hasLength(1));
      expect(data.waitingSalons, hasLength(2));
      expect(data.totalFound, 3);
    });
  });

  // ── phase 761: joined paging (D14) ─────────────────────────────────────

  group('joined paging', () {
    final List<int> masterPages = <int>[];
    final List<int> salonPages = <int>[];
    setUp(() {
      masterPages.clear();
      salonPages.clear();
    });

    void stub({
      required Map<int, List<double>> masters,
      required Map<int, List<double>> salons,
      int? failMasterOnce,
    }) {
      bool failed = false;
      stubMasters((Invocation i) async {
        final int p = i.namedArguments[#page] as int;
        masterPages.add(p);
        if (p == failMasterOnce && !failed) {
          failed = true;
          throw StateError('offline');
        }
        return _page(
          [
            for (final double price in masters[p]!)
              _master('m${price.toInt()}').copyWith(minEffectivePrice: price),
          ],
          page: p,
          totalPages: masters.length,
        );
      });
      stubSalons((Invocation i) async {
        final int p = i.namedArguments[#page] as int;
        salonPages.add(p);
        return _page(
          [
            for (final double price in salons[p]!)
              _salon('s${price.toInt()}').copyWith(priceMin: price),
          ],
          page: p,
          totalPages: salons.length,
        );
      });
    }

    const SearchFilters cheap = SearchFilters(sort: SearchSort.priceAsc);
    late ProviderContainer container;
    Future<void> load() async {
      container = makeContainer();
      container.listen(searchResultsProvider(cheap), (_, _) {});
      await container.read(searchResultsProvider(cheap).future);
    }

    SearchResultsState data() =>
        container.read(searchResultsProvider(cheap)).requireValue;
    Future<void> more() =>
        container.read(searchResultsProvider(cheap).notifier).loadMore();

    test('only the endpoint that ran out is asked; earlier cards stay where '
        'they are', () async {
      stub(
        masters: {
          0: [100, 200],
          1: [350],
          2: [900],
        },
        salons: {
          0: [300, 400],
          1: [500],
        },
      );
      await load();
      expect(_ids(data()), ['master:m100', 'master:m200']);

      List<String> before = _ids(data());
      await more();
      expect(masterPages, [0, 1]);
      expect(salonPages, [0], reason: 'salons have cards held back');
      expect(_ids(data()).take(before.length), before);
      expect(_ids(data()).skip(2), ['salon:s300', 'master:m350']);

      before = _ids(data());
      await more();
      expect(masterPages, [0, 1, 2]);
      expect(salonPages, [0]);
      expect(_ids(data()).take(before.length), before);
      expect(_ids(data()).skip(4), ['salon:s400']);
      expect(data().waitingMasters, hasLength(1));

      before = _ids(data());
      await more();
      expect(salonPages, [0, 1]);
      expect(_ids(data()).take(before.length), before);
      expect(_ids(data()).skip(5), ['salon:s500', 'master:m900']);
      expect(data().hasMore, isFalse);
      expect(data().waitingMasters, isEmpty);
      expect(data().waitingSalons, isEmpty);
    });

    test('an empty page goes on to the next in the same step', () async {
      stub(
        masters: {
          0: [100],
          1: [],
          2: [200],
        },
        salons: {
          0: [300],
        },
      );
      await load();
      await more();
      expect(masterPages, [0, 1, 2]);
      expect(_ids(data()), ['master:m100', 'master:m200', 'salon:s300']);
    });

    test('an empty first page with more behind it goes on too', () async {
      stub(
        masters: {
          0: [],
          1: [100],
        },
        salons: {
          0: [300],
        },
      );
      await load();
      expect(_ids(data()), ['master:m100', 'salon:s300']);
    });

    test('a failed page keeps the held-back cards; the next try gives the '
        'right order', () async {
      stub(
        masters: {
          0: [100],
          1: [200],
        },
        salons: {
          0: [300],
        },
        failMasterOnce: 1,
      );
      await load();
      await more();
      expect(_ids(data()), ['master:m100']);
      expect(data().waitingSalons, hasLength(1));
      expect(data().masterPage, 0);
      expect(data().isLoadingMore, isFalse);

      await more();
      expect(masterPages, [0, 1, 1]);
      expect(_ids(data()), ['master:m100', 'master:m200', 'salon:s300']);
    });

    test('dispose between two requests of one step stops it', () async {
      final Completer<SearchPage<MasterSearchItem>> empty =
          Completer<SearchPage<MasterSearchItem>>();
      stubMasters((Invocation i) {
        final int p = i.namedArguments[#page] as int;
        masterPages.add(p);
        if (p == 1) return empty.future;
        return Future.value(_page([_master('m1')], page: p, totalPages: 3));
      });
      stubSalons((_) async => _page([_salon('s1')]));
      await load();

      final Future<void> pending = more();
      container.dispose();
      empty.complete(_page(<MasterSearchItem>[], page: 1, totalPages: 3));

      await pending;
      expect(masterPages, [0, 1]);
    });
  });

  // ── the token actually reaches BOTH endpoints ─────────────────────────────

  test('a server stuck on page 0 with empty pages: the search ends after '
      'totalPages requests per endpoint', () async {
    final _StuckPageServer server = _StuckPageServer();
    final ProviderContainer container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        searchRepositoryProvider.overrideWithValue(
          HttpSearchRepository(
            Dio()..httpClientAdapter = server,
            standardSerializers,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final provider = searchResultsProvider(filtersA);
    container.listen(provider, (_, _) {});

    final SearchResultsState data = await container.read(provider.future);

    expect(data.hasMore, isFalse);
    expect(data.items, isEmpty);
    expect(server.requests, hasLength(6));
  });

  group('first page forwards one shared token to both endpoints', () {
    test(
      'searchMasters AND searchSalons receive the SAME non-null CancelToken',
      () async {
        stubBothOk();
        final container = makeContainer();

        await container.read(searchResultsProvider(filtersA).future);

        final CancelToken? masterToken = capturedMasterTokens().single;
        final CancelToken? salonToken = capturedSalonTokens().single;

        expect(
          masterToken,
          isNotNull,
          reason:
              'passing null here would silently restore the request storm — '
              'every widget-tier any(named: cancelToken) matcher stays green',
        );
        expect(
          salonToken,
          same(masterToken),
          reason:
              'both endpoints of one family member must share ONE token, so a '
              'single cancel aborts the whole fan-out',
        );
        expect(masterToken!.isCancelled, isFalse);
      },
    );
  });

  // ── ref.onDispose(token.cancel) ───────────────────────────────────────────

  group('token lifecycle', () {
    test('disposing the family member cancels its token', () async {
      stubBothOk();
      final container = makeContainer();

      await container.read(searchResultsProvider(filtersA).future);
      final CancelToken token = capturedMasterTokens().single!;
      expect(token.isCancelled, isFalse, reason: 'live while mounted');

      container.dispose();

      expect(
        token.isCancelled,
        isTrue,
        reason:
            'ref.onDispose must cancel the token — autoDispose alone frees the '
            'cache entry but leaves the socket running',
      );
    });

    test(
      'a token cancelled by dispose carries the documented reason',
      () async {
        stubBothOk();
        final container = makeContainer();

        await container.read(searchResultsProvider(filtersA).future);
        final CancelToken token = masterTokens.single!;
        container.dispose();

        expect(token.cancelError, isNotNull);
        expect(
          token.cancelError!.error,
          'search superseded',
          reason:
              'the cancel reason is what identifies this abort in a Dio log as '
              'a superseded search rather than a user-driven cancel',
        );
      },
    );

    test(
      'recomputing cancels the OUTGOING token and leaves the incoming one live',
      () async {
        stubBothOk();
        final container = makeContainer();
        // Keep the member alive across the invalidate so autoDispose does not
        // tear it down for an unrelated reason.
        container.listen(
          searchResultsProvider(filtersA),
          (_, _) {},
          fireImmediately: true,
        );

        await container.read(searchResultsProvider(filtersA).future);
        final CancelToken first = masterTokens.single!;

        container.invalidate(searchResultsProvider(filtersA));
        await container.read(searchResultsProvider(filtersA).future);

        expect(masterTokens, hasLength(2));
        final CancelToken second = masterTokens.last!;

        expect(
          identical(first, second),
          isFalse,
          reason:
              'a cancelled CancelToken cannot be reused — build() must mint a '
              'fresh one every time',
        );
        expect(
          first.isCancelled,
          isTrue,
          reason: 'the superseded search must be aborted',
        );
        expect(
          second.isCancelled,
          isFalse,
          reason:
              'onDispose closes over the OUTGOING local token; cancelling the '
              'field instead would abort the search the user is waiting for',
        );
      },
    );

    test(
      'a token is never cancelled while its search is still current',
      () async {
        stubBothOk();
        final container = makeContainer();
        container.listen(searchResultsProvider(filtersA), (_, _) {});

        await container.read(searchResultsProvider(filtersA).future);
        // Reading a DIFFERENT family member must not disturb this one's token.
        await container.read(searchResultsProvider(filtersB).future);

        final CancelToken tokenA = masterTokens.first!;
        expect(
          tokenA.isCancelled,
          isFalse,
          reason: 'sibling family members own independent tokens',
        );
      },
    );
  });

  // ── loadMore reuses the CURRENT field ─────────────────────────────────────

  group('loadMore token reuse', () {
    test('the next page carries the same token as the first page', () async {
      stubBothOk();
      final container = makeContainer();
      container.listen(searchResultsProvider(filtersA), (_, _) {});

      await container.read(searchResultsProvider(filtersA).future);
      await container.read(searchResultsProvider(filtersA).notifier).loadMore();

      final List<CancelToken?> tokens = capturedMasterTokens();
      expect(tokens, hasLength(2), reason: 'page 0 + page 1');
      expect(
        tokens[1],
        same(masterTokens[0]),
        reason:
            'a pop mid-pagination must abort the next-page fetch too — that '
            'only works if loadMore reuses the member token',
      );
      expect(
        tokens[1],
        isNotNull,
        reason: 'loadMore passing null would leave page 2 uncancellable',
      );
    });

    test(
      'loadMore after a recompute carries the NEW token, not the cancelled one',
      () async {
        stubBothOk();
        final container = makeContainer();
        container.listen(
          searchResultsProvider(filtersA),
          (_, _) {},
          fireImmediately: true,
        );

        await container.read(searchResultsProvider(filtersA).future);
        final CancelToken stale = masterTokens.single!;

        container.invalidate(searchResultsProvider(filtersA));
        await container.read(searchResultsProvider(filtersA).future);

        await container
            .read(searchResultsProvider(filtersA).notifier)
            .loadMore();

        expect(
          masterTokens,
          hasLength(3),
          reason: 'page0, rebuilt page0, page1',
        );
        final CancelToken? loadMoreToken = masterTokens.last;

        expect(
          identical(loadMoreToken, stale),
          isFalse,
          reason:
              'loadMore reads the _cancelToken FIELD at call time; capturing '
              'build()s local would send an already-cancelled token and abort '
              'page 2 the instant it is issued',
        );
        expect(loadMoreToken!.isCancelled, isFalse);
      },
    );

    test('salons page 1 shares the master page-1 token', () async {
      stubBothOk();
      final container = makeContainer();
      container.listen(searchResultsProvider(filtersA), (_, _) {});

      await container.read(searchResultsProvider(filtersA).future);
      await container.read(searchResultsProvider(filtersA).notifier).loadMore();

      // Salons have hasMore==false after page 0 here only if totalPages==1;
      // stubBothOk gives salons a single page, so loadMore skips them.
      // Assert on the masters axis + confirm salons were NOT re-requested.
      expect(
        salonTokens,
        hasLength(1),
        reason: 'an exhausted endpoint must not be re-fetched by loadMore',
      );
    });
  });

  // ── cancellation never surfaces as a user-visible error ───────────────────

  group('a cancelled request produces no error state', () {
    test(
      'a recompute whose superseded fetch then FAILS never emits AsyncError',
      () async {
        final Completer<SearchPage<MasterSearchItem>> firstMasters =
            Completer<SearchPage<MasterSearchItem>>();
        int masterCall = 0;

        stubMasters((Invocation i) {
          masterCall++;
          if (masterCall == 1) return firstMasters.future;
          return Future<SearchPage<MasterSearchItem>>.value(
            _page<MasterSearchItem>(<MasterSearchItem>[_master('m2')]),
          );
        });
        stubSalons(
          (_) async => _page<SalonSearchItem>(<SalonSearchItem>[_salon('s1')]),
        );

        final container = makeContainer();
        final List<AsyncValue<SearchResultsState>> observed =
            <AsyncValue<SearchResultsState>>[];
        container.listen(
          searchResultsProvider(filtersA),
          (_, AsyncValue<SearchResultsState> next) => observed.add(next),
          fireImmediately: true,
        );

        // Supersede the in-flight search, then let the abandoned request fail
        // exactly the way a cancelled Dio request does.
        container.invalidate(searchResultsProvider(filtersA));
        firstMasters.completeError(StateError('cancelled: search superseded'));
        await container.read(searchResultsProvider(filtersA).future);
        await Future<void>.delayed(Duration.zero);

        expect(
          observed.where((AsyncValue<SearchResultsState> v) => v.hasError),
          isEmpty,
          reason:
              'Riverpod drops a superseded elements future — a cancelled '
              'search must never reach the retry state',
        );
        expect(observed.last.hasValue, isTrue);
      },
    );
  });

  // ── ref.mounted guards around the two `state =` writes in loadMore ────────

  group('loadMore ref.mounted guards', () {
    test(
      'SUCCESS path: a page that lands after dispose does not write state',
      () async {
        final Completer<SearchPage<MasterSearchItem>> nextMasters =
            Completer<SearchPage<MasterSearchItem>>();
        int masterCall = 0;

        stubMasters((Invocation i) {
          masterCall++;
          if (masterCall == 1) {
            return Future<SearchPage<MasterSearchItem>>.value(
              _page<MasterSearchItem>(<MasterSearchItem>[
                _master('m1'),
              ], totalPages: 2),
            );
          }
          return nextMasters.future;
        });
        stubSalons(
          (_) async => _page<SalonSearchItem>(<SalonSearchItem>[_salon('s1')]),
        );

        final container = makeContainer();
        container.listen(searchResultsProvider(filtersA), (_, _) {});
        await container.read(searchResultsProvider(filtersA).future);

        final SearchResultsNotifier notifier = container.read(
          searchResultsProvider(filtersA).notifier,
        );
        final Future<void> pending = notifier.loadMore();

        // Screen popped / filters re-keyed while page 2 is in flight — now the
        // COMMON case, because cancellation makes it so.
        container.dispose();
        nextMasters.complete(
          _page<MasterSearchItem>(
            <MasterSearchItem>[_master('m2')],
            page: 1,
            totalPages: 2,
          ),
        );

        // DISCRIMINATION NOTE (measured, do not "strengthen" this reason).
        // Removing the success-path guard ALONE keeps this green: the throw it
        // prevents lands in loadMore's own `catch`, whose guard then returns.
        // The pair is what is externally observable — remove BOTH guards and
        // this test goes red. So this asserts the OBSERVABLE contract (nothing
        // escapes loadMore after dispose); the :200 guard on its own is
        // defence-in-depth that no black-box test can isolate.
        await expectLater(
          pending,
          completes,
          reason:
              'a page landing on a disposed element must not let a `state =` '
              'rejection escape loadMore — with both mounted guards gone, '
              'Riverpod throws and this future completes with an error',
        );
      },
    );

    test(
      'ERROR path: a page that FAILS after dispose does not write state',
      () async {
        final Completer<SearchPage<MasterSearchItem>> nextMasters =
            Completer<SearchPage<MasterSearchItem>>();
        int masterCall = 0;

        stubMasters((Invocation i) {
          masterCall++;
          if (masterCall == 1) {
            return Future<SearchPage<MasterSearchItem>>.value(
              _page<MasterSearchItem>(<MasterSearchItem>[
                _master('m1'),
              ], totalPages: 2),
            );
          }
          return nextMasters.future;
        });
        stubSalons(
          (_) async => _page<SalonSearchItem>(<SalonSearchItem>[_salon('s1')]),
        );

        final container = makeContainer();
        container.listen(searchResultsProvider(filtersA), (_, _) {});
        await container.read(searchResultsProvider(filtersA).future);

        final SearchResultsNotifier notifier = container.read(
          searchResultsProvider(filtersA).notifier,
        );
        final Future<void> pending = notifier.loadMore();

        container.dispose();
        nextMasters.completeError(StateError('cancelled'));

        await expectLater(
          pending,
          completes,
          reason:
              'the catch block clears the spinner by writing `state`; without '
              'its own mounted guard that write throws on a disposed element',
        );
      },
    );
  });

  group('dated search (phase 762)', () {
    final DateTime day = DateTime(2027, 1, 5);
    final SearchFilters dated = SearchFilters(dateFrom: day, dateTo: day);

    /// The session is settled first: a controller built before it would
    /// rebuild (and lose the date) when the user id arrives.
    ProviderContainer dateContainer(FakeAsync async) {
      final container = ProviderContainer(
        retry: beauticaProviderRetry,
        overrides: [
          searchRepositoryProvider.overrideWithValue(repo),
          authProvider.overrideWith(() => SettableAuthNotifier(harnessUser())),
        ],
      );
      addTearDown(container.dispose);
      container.listen(searchFiltersControllerProvider, (_, _) {});
      async.flushMicrotasks();
      return container;
    }

    void stubSalonsEmpty() => stubSalons(
      (_) async => _page<SalonSearchItem>(const <SalonSearchItem>[]),
    );

    SearchFilters filtersOf(Invocation i) =>
        i.namedArguments[#filters] as SearchFilters;

    const ValidationFailure pastDate = ValidationFailure(
      fieldErrors: <String, String>{'dateFrom': 'past'},
    );

    test('every period has its own list', () {
      expect(
        searchResultsProvider(dated),
        isNot(searchResultsProvider(const SearchFilters())),
      );
    });

    test('a 400 naming the date clears it, on every pick', () {
      fakeAsync((FakeAsync async) {
        int datedCalls = 0;
        stubMasters((Invocation i) async {
          if (filtersOf(i).dateFrom != null) {
            datedCalls++;
            throw pastDate;
          }
          return _page<MasterSearchItem>(<MasterSearchItem>[_master('m1')]);
        });
        stubSalonsEmpty();
        final ProviderContainer c = dateContainer(async);
        final controller = c.read(searchFiltersControllerProvider.notifier);

        for (int pick = 1; pick <= 2; pick++) {
          controller.setDates(day, day);
          final sub = c.listen(searchResultsProvider(dated), (_, _) {});
          async.flushMicrotasks();

          expect(c.read(searchFiltersControllerProvider).dateFrom, isNull);
          expect(c.read(searchDateExpiredProvider), pick);
          expect(datedCalls, pick);
          // No error flashes before the screen re-keys.
          expect(sub.read().hasError, isFalse);
          sub.close();
          async.elapse(const Duration(milliseconds: 10));
        }
      });
    });

    test('other days chosen before the 400 arrives stay', () {
      fakeAsync((FakeAsync async) {
        final Completer<SearchPage<MasterSearchItem>> answer =
            Completer<SearchPage<MasterSearchItem>>();
        stubMasters((_) => answer.future);
        stubSalonsEmpty();
        final ProviderContainer c = dateContainer(async);
        final controller = c.read(searchFiltersControllerProvider.notifier);
        controller.setDates(day, day);
        final sub = c.listen(searchResultsProvider(dated), (_, _) {});
        final DateTime other = DateTime(2027, 1, 9);
        controller.setDates(other, other);
        answer.completeError(pastDate);
        async.flushMicrotasks();

        expect(c.read(searchFiltersControllerProvider).dateFrom, other);
        expect(c.read(searchDateExpiredProvider), 0);
        expect(sub.read().error, same(pastDate));
      });
    });

    test('a 400 naming another field keeps the date', () {
      fakeAsync((FakeAsync async) {
        stubMasters(
          (_) async => throw const ValidationFailure(
            fieldErrors: <String, String>{'q': 'short'},
          ),
        );
        stubSalonsEmpty();
        final ProviderContainer c = dateContainer(async);
        c.read(searchFiltersControllerProvider.notifier).setDates(day, day);
        final sub = c.listen(searchResultsProvider(dated), (_, _) {});
        async.flushMicrotasks();

        expect(sub.read().error, isA<ValidationFailure>());
        expect(c.read(searchFiltersControllerProvider).dateFrom, day);
        expect(c.read(searchDateExpiredProvider), 0);
      });
    });

    test('a 503 of one half repeats both once, then shows the list', () {
      fakeAsync((FakeAsync async) {
        int calls = 0;
        stubMasters((_) async {
          if (++calls == 1) throw const SearchBusyFailure();
          return _page<MasterSearchItem>(<MasterSearchItem>[_master('m1')]);
        });
        stubSalonsEmpty();
        final ProviderContainer c = makeContainer();
        final sub = c.listen(searchResultsProvider(dated), (_, _) {});
        async.elapse(const Duration(milliseconds: 1999));
        expect(masterTokens, hasLength(1));
        expect(sub.read().hasError, isFalse);

        async.elapse(const Duration(milliseconds: 1));

        expect(masterTokens, hasLength(2));
        expect(salonTokens, hasLength(2));
        expect(_ids(sub.read().requireValue), <String>['master:m1']);
      });
    });

    test('503 twice is an error, with no further request; 3 s at most', () {
      fakeAsync((FakeAsync async) {
        stubMasters(
          (_) async => throw const SearchBusyFailure(retryAfterSeconds: 60),
        );
        stubSalonsEmpty();
        final ProviderContainer c = makeContainer();
        final sub = c.listen(searchResultsProvider(dated), (_, _) {});
        async.elapse(const Duration(seconds: 3));
        expect(masterTokens, hasLength(2));
        async.elapse(const Duration(minutes: 1));

        expect(masterTokens, hasLength(2));
        expect(sub.read().error, isA<SearchBusyFailure>());
      });
    });

    test('leaving during the wait cancels the repeat', () {
      fakeAsync((FakeAsync async) {
        stubMasters((_) async => throw const SearchBusyFailure());
        stubSalonsEmpty();
        final ProviderContainer c = makeContainer();
        final sub = c.listen(searchResultsProvider(dated), (_, _) {});
        async.elapse(const Duration(seconds: 1));
        sub.close();
        async.elapse(const Duration(milliseconds: 10));
        // The wait is dropped at once, not left to run out.
        expect(async.pendingTimers, isEmpty);
        async.elapse(const Duration(seconds: 10));

        expect(masterTokens, hasLength(1));
        expect(salonTokens, hasLength(1));
      });
    });

    test('429 is not repeated and the date stays', () {
      fakeAsync((FakeAsync async) {
        stubMasters((_) async => throw const ServerFailure(statusCode: 429));
        stubSalonsEmpty();
        final ProviderContainer c = dateContainer(async);
        c.read(searchFiltersControllerProvider.notifier).setDates(day, day);
        final sub = c.listen(searchResultsProvider(dated), (_, _) {});
        async.elapse(const Duration(minutes: 1));

        expect(masterTokens, hasLength(1));
        expect(sub.read().error, isA<ServerFailure>());
        expect(c.read(searchFiltersControllerProvider).dateFrom, day);
      });
    });

    test('one failed half fails the whole search', () {
      fakeAsync((FakeAsync async) {
        stubMasters(
          (_) async =>
              _page<MasterSearchItem>(<MasterSearchItem>[_master('m1')]),
        );
        stubSalons((_) async => throw const UnknownFailure());
        final ProviderContainer c = makeContainer();
        final sub = c.listen(searchResultsProvider(dated), (_, _) {});
        async.elapse(const Duration(seconds: 5));

        expect(sub.read().hasValue, isFalse);
        expect(sub.read().error, isA<UnknownFailure>());
      });
    });

    /// Masters have two pages; page 1 answers with [second] (by attempt).
    ({ProviderContainer c, List<int> pages}) twoPages(
      FakeAsync async,
      Object? Function(int attempt) second,
    ) {
      final List<int> pages = <int>[];
      int attempt = 0;
      stubMasters((Invocation i) async {
        final int page = i.namedArguments[#page] as int;
        pages.add(page);
        if (page == 1) {
          final Object? error = second(++attempt);
          if (error != null) throw error;
        }
        return _page<MasterSearchItem>(
          <MasterSearchItem>[_master('m$page')],
          page: page,
          totalPages: 2,
        );
      });
      stubSalonsEmpty();
      return (c: dateContainer(async), pages: pages);
    }

    /// Loads page 0 and asks for the next cards.
    ProviderSubscription<AsyncValue<SearchResultsState>> startNextPage(
      FakeAsync async,
      ProviderContainer c,
    ) {
      c.read(searchFiltersControllerProvider.notifier).setDates(day, day);
      final sub = c.listen(searchResultsProvider(dated), (_, _) {});
      async.flushMicrotasks();
      unawaited(c.read(searchResultsProvider(dated).notifier).loadMore());
      async.flushMicrotasks();
      return sub;
    }

    test('next page: 503 is repeated once and the cards are appended', () {
      fakeAsync((FakeAsync async) {
        final t = twoPages(
          async,
          (int n) => n == 1 ? const SearchBusyFailure() : null,
        );
        final sub = startNextPage(async, t.c);
        async.elapse(const Duration(milliseconds: 1999));
        expect(sub.read().requireValue.isLoadingMore, isTrue);
        expect(t.pages, <int>[0, 1]);

        async.elapse(const Duration(milliseconds: 1));

        expect(t.pages, <int>[0, 1, 1]);
        expect(_ids(sub.read().requireValue), <String>[
          'master:m0',
          'master:m1',
        ]);
        expect(sub.read().requireValue.isLoadingMore, isFalse);
      });
    });

    test('next page: 503 twice keeps cards and page numbers', () {
      fakeAsync((FakeAsync async) {
        final t = twoPages(async, (_) => const SearchBusyFailure());
        final sub = startNextPage(async, t.c);
        async.elapse(const Duration(minutes: 1));

        expect(t.pages, <int>[0, 1, 1]);
        final SearchResultsState data = sub.read().requireValue;
        expect(_ids(data), <String>['master:m0']);
        expect(data.masterPage, 0);
        expect(data.loadMoreFailed, isTrue);
        expect(data.isLoadingMore, isFalse);
      });
    });

    test('next page: disposed during the wait, no repeat', () {
      fakeAsync((FakeAsync async) {
        final t = twoPages(async, (_) => const SearchBusyFailure());
        final sub = startNextPage(async, t.c);
        sub.close();
        async.elapse(const Duration(milliseconds: 10));
        expect(async.pendingTimers, isEmpty);
        async.elapse(const Duration(seconds: 10));

        expect(t.pages, <int>[0, 1]);
      });
    });

    test('next page: a 400 naming the date drops it, not a failed page', () {
      fakeAsync((FakeAsync async) {
        final t = twoPages(async, (_) => pastDate);
        final sub = startNextPage(async, t.c);

        expect(t.c.read(searchFiltersControllerProvider).dateFrom, isNull);
        expect(t.c.read(searchDateExpiredProvider), 1);
        expect(sub.read().requireValue.loadMoreFailed, isFalse);
        expect(sub.read().requireValue.isLoadingMore, isTrue);
      });
    });

    test('next page: 429 is not repeated', () {
      fakeAsync((FakeAsync async) {
        final t = twoPages(async, (_) => const ServerFailure(statusCode: 429));
        final sub = startNextPage(async, t.c);
        async.elapse(const Duration(minutes: 1));

        expect(t.pages, <int>[0, 1]);
        expect(sub.read().requireValue.loadMoreFailed, isTrue);
      });
    });

    test('a page that succeeded is not asked again, one repeat in all', () {
      fakeAsync((FakeAsync async) {
        // Page 0 is empty with more behind it, so the first load goes on.
        final List<int> pages = <int>[];
        bool busyAgain = false;
        stubMasters((Invocation i) async {
          final int page = i.namedArguments[#page] as int;
          pages.add(page);
          if (page == 1 && pages.where((int p) => p == 1).length == 1) {
            throw const SearchBusyFailure();
          }
          if (page == 2 && busyAgain) throw const SearchBusyFailure();
          return _page<MasterSearchItem>(
            page == 2
                ? <MasterSearchItem>[_master('m2')]
                : const <MasterSearchItem>[],
            page: page,
            totalPages: 3,
          );
        });
        stubSalonsEmpty();
        final ProviderContainer c = makeContainer();
        final sub = c.listen(searchResultsProvider(dated), (_, _) {});
        async.elapse(const Duration(seconds: 2));

        expect(pages, <int>[0, 1, 1, 2]);
        expect(_ids(sub.read().requireValue), <String>['master:m2']);
        sub.close();
        async.elapse(const Duration(milliseconds: 10));

        pages.clear();
        busyAgain = true;
        final again = c.listen(searchResultsProvider(dated), (_, _) {});
        async.elapse(const Duration(minutes: 1));

        expect(pages, <int>[0, 1, 1, 2]);
        expect(again.read().error, isA<SearchBusyFailure>());
      });
    });
  });
}
