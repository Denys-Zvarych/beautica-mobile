// M685 U2 — the SALON_ADMIN «Особисті дані» back stack on the REAL router:
// lone back → settings hub, save → own profile, back from there → salon home.

import 'package:beautica_mobile/core/app_start_time.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/home/data/client_profile_repository.dart';
import 'package:beautica_mobile/features/home/domain/client_profile_update.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/authed_router_harness.dart';
import '../helpers/back_router.dart';
import '../helpers/velvet_snack_matchers.dart';

class _MockRepo extends Mock implements ClientProfileRepository {}

final User _admin = harnessUser(role: UserRole.salonAdmin, salonId: 'salon-1');

/// The save re-reads the session user; the shared fake repository answers with
/// a different account, so the refresh is a no-op here.
class _AdminAuth extends SettableAuthNotifier {
  _AdminAuth() : super(_admin);

  @override
  Future<void> refreshUser({bool force = false}) async {}
}

class _StubEditProfile extends ClientEditProfile {
  @override
  Future<User> build() => Future<User>.value(_admin);
}

void main() {
  setUpAll(() => registerFallbackValue(const ClientProfileUpdate()));
  setUp(
    () => AppStartTime.setStartForTest(
      DateTime.now().subtract(const Duration(seconds: 5)),
    ),
  );
  tearDown(AppStartTime.resetForTest);

  Future<GoRouter> openLone(WidgetTester tester) async {
    final _MockRepo repo = _MockRepo();
    when(() => repo.updateMyProfile(any())).thenAnswer((_) async {});
    final GoRouter router = await pumpAuthedRouter(
      tester,
      _AdminAuth(),
      overrides: <Object>[
        clientEditProfileProvider.overrideWith(_StubEditProfile.new),
        clientProfileRepositoryProvider.overrideWithValue(repo),
      ],
    );
    router.go(RouteNames.adminEditPersonal);
    await settleRouter(tester);
    expect(locationOf(router), RouteNames.adminEditPersonal);
    return router;
  }

  testWidgets('a lone page: back falls to the admin settings hub', (
    tester,
  ) async {
    final GoRouter router = await openLone(tester);
    await tester.tap(find.byKey(const Key('btn-back-personal')));
    await settleRouter(tester);
    expect(locationOf(router), RouteNames.adminSettings);
  });

  testWidgets('save lands on the own profile; back from there → salon home', (
    tester,
  ) async {
    final GoRouter router = await openLone(tester);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('field-firstName')),
        matching: find.byType(TextField),
      ),
      'Оля',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('btn-save-personal')));
    await settleRouter(tester);
    expect(locationOf(router), RouteNames.adminOwnProfile);
    await pumpPastVelvetSnack(tester);

    await tester.binding.handlePopRoute();
    await settleRouter(tester);
    // `salonHome` is a redirect: it resolves to the admin's salon shell.
    expect(locationOf(router), '/salons/salon-1/shell');
  });
}
