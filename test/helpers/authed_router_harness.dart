// M684 (R8) — the authenticated REAL-router harness, extracted from
// `test/routing/missing_route_extra_fallback_test.dart`.

import 'dart:typed_data';

import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/network/dio_provider.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/master_nav_setup_hints_provider.dart';
import 'package:beautica_mobile/features/rating/application/my_rating_notifier.dart';
import 'package:beautica_mobile/features/rating/domain/client_rating.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/wishlist/application/wishlist_notifier.dart';
import 'package:beautica_mobile/features/wishlist/domain/wishlist_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'fakes/fake_auth_repository.dart';
import 'fakes/fake_media_upload_repository.dart';
import 'fakes/fake_secure_storage.dart';
import 'test_container.dart';

/// Settles to the given session; a test then assigns `state` directly.
class SettableAuthNotifier extends AuthNotifier {
  SettableAuthNotifier(this.initial);

  final User initial;

  @override
  Future<AuthSession> build() async =>
      AuthSession.authenticated(user: initial, accessToken: 'token-0');

  void emit(User user) => state = AsyncData<AuthSession>(
    AuthSession.authenticated(user: user, accessToken: 'token-0'),
  );

  void signOut() =>
      state = const AsyncData<AuthSession>(AuthSession.unauthenticated());
}

class _SettledWishlistNotifier extends Wishlist {
  @override
  Future<List<WishlistService>> build() async => const <WishlistService>[];
}

/// Every request fails at once, so an unfaked repository renders its error
/// state instead of leaving a timer pending.
class _OfflineAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw DioException(
    requestOptions: options,
    type: DioExceptionType.connectionError,
  );

  @override
  void close({bool force = false}) {}
}

User harnessUser({
  UserRole role = UserRole.client,
  String? salonId,
  bool mustAddPhone = false,
}) => User(
  id: 'u-self',
  email: 'self@example.com',
  role: role,
  firstName: 'Self',
  lastName: 'User',
  salonId: salonId,
  phoneRequiredBy: mustAddPhone ? '2020-01-01' : null,
);

/// Pumps the real `appRouterProvider` for an authenticated [role] and settles
/// on whatever that role lands on.
Future<GoRouter> pumpAuthedRouter(
  WidgetTester tester,
  SettableAuthNotifier auth, {
  List<Object> overrides = const <Object>[],
  List<ServiceCategoryOption> categories = const <ServiceCategoryOption>[],
}) async {
  final ProviderContainer container = makeTestContainer(
    retry: (_, _) => null,
    overrides: <Object>[
      masterNavSetupHintsProvider.overrideWithValue(BookingLinkSetupHints.none),
      portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
      authProvider.overrideWith(() => auth),
      authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
      secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
      dioProvider.overrideWithValue(
        Dio()..httpClientAdapter = _OfflineAdapter(),
      ),
      approvedCategoriesProvider.overrideWith((ref) async => categories),
      wishlistProvider.overrideWith(_SettledWishlistNotifier.new),
      myRatingProvider.overrideWith((ref) async => const ClientRating()),
      ...overrides,
    ],
  );
  final GoRouter router = container.read(appRouterProvider);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk', 'UA'),
      ),
    ),
  );
  await settleRouter(tester);
  return router;
}

/// A bounded settle: a skeleton/spinner on a screen never settles.
Future<void> settleRouter(WidgetTester tester) async {
  for (int i = 0; i < 12; i++) {
    // fixed-wait-ok: a frame-step clock over a page with endless shimmers.
    await tester.pump(const Duration(milliseconds: 100));
  }
}
