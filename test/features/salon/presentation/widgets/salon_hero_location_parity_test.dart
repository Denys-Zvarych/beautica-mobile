// LOC-18 parity pin: the salon's PUBLIC profile hero and the owner's OWN
// profile hero render the location through ONE shared definition
// (`salon_hero_location.dart`). This test renders the SAME salon through both
// screens and asserts the address texts are identical — with and without a
// district — so neither screen can drift (e.g. drop the city) unnoticed.

import 'package:dio/dio.dart' show CancelToken;
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/data/booking_links_repository.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/location/data/location_repository.dart';
import 'package:beautica_mobile/features/location/domain/city.dart';
import 'package:beautica_mobile/features/location/domain/city_district.dart';
import 'package:beautica_mobile/features/location/domain/oblast.dart';
import 'package:beautica_mobile/features/location/domain/settlement.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/presentation/public_salon_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_management_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/fakes/fake_salon_repository.dart';
import '../../../../helpers/pump_app.dart';

const String _kSalonId = 'salon-1';

const User _owner = User(
  id: 'owner-1',
  email: 'owner@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Оксана',
  lastName: 'Швець',
);

const Oblast _oblast = Oblast(
  id: 'ob-1',
  name: 'Львівська область',
  katotthCode: 'A',
);
const City _city = City(
  id: 'ct-1',
  oblastId: 'ob-1',
  name: 'Львів',
  katotthCode: 'B',
  hasDistricts: true,
);
const CityDistrict _district = CityDistrict(
  id: 'd-1',
  cityId: 'ct-1',
  name: 'Галицький',
  katotthCode: 'C',
);

const Salon _withDistrict = Salon(
  id: _kSalonId,
  name: 'Салон «Вельвет»',
  street: 'вул. Велика Васильківська',
  buildingNo: '44',
  oblastId: 'ob-1',
  cityId: 'ct-1',
  districtId: 'd-1',
  avgRating: 4.9,
  reviewCount: 128,
);

const Salon _withoutDistrict = Salon(
  id: _kSalonId,
  name: 'Салон «Вельвет»',
  street: 'вул. Велика Васильківська',
  buildingNo: '44',
  oblastId: 'ob-1',
  cityId: 'ct-1',
  avgRating: 4.9,
  reviewCount: 128,
);

class _OwnerAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _owner, accessToken: 'tok');
}

class _FakeLocationRepository implements LocationRepository {
  @override
  Future<List<Oblast>> fetchOblasts() async => const <Oblast>[_oblast];

  @override
  Future<List<City>> fetchCities(String oblastId) async => const <City>[_city];

  @override
  Future<List<CityDistrict>> fetchDistricts(String cityId) async =>
      const <CityDistrict>[_district];

  @override
  Future<List<Settlement>> searchSettlements(
    String query, {
    CancelToken? cancelToken,
  }) => throw UnimplementedError();
}

class _HiddenBookingLinks implements BookingLinksRepository {
  @override
  Future<BookingLinks> getMine() async =>
      const BookingLinks(shareEnabled: false, links: <BookingLink>[]);

  @override
  Future<BookingLinkMutationOutcome> regenerate(BookingLink link) =>
      throw UnimplementedError();
}

List<Object> _overrides(Salon salon) => <Object>[
  authProvider.overrideWith(_OwnerAuth.new),
  salonRepositoryProvider.overrideWithValue(FakeSalonRepository(salon: salon)),
  locationRepositoryProvider.overrideWith((_) => _FakeLocationRepository()),
  bookingLinksRepositoryProvider.overrideWithValue(_HiddenBookingLinks()),
];

/// Pumps [screen] at `/` and returns the rendered text of [addressKey].
Future<String?> _addressOf(
  WidgetTester tester, {
  required Widget screen,
  required Key addressKey,
  required Salon salon,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpRoutedApp(
    GoRouter(
      routes: <RouteBase>[
        GoRoute(path: '/', builder: (context, state) => screen),
      ],
    ),
    overrides: _overrides(salon),
  );
  await tester.pumpAndSettle();
  return tester.widget<Text>(find.byKey(addressKey)).data;
}

Future<(String?, String?)> _renderBoth(WidgetTester tester, Salon salon) async {
  tester.view.physicalSize = const Size(800, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final String? owner = await _addressOf(
    tester,
    screen: const SalonManagementProfileScreen(salonId: _kSalonId),
    addressKey: const Key('salon-manage-address'),
    salon: salon,
  );
  final String? public = await _addressOf(
    tester,
    screen: const PublicSalonProfileScreen(salonId: _kSalonId),
    addressKey: const Key('salon-profile-address'),
    salon: salon,
  );
  return (owner, public);
}

void main() {
  testWidgets('a salon WITH a district: public hero line == owner hero line', (
    tester,
  ) async {
    final (String? owner, String? public) = await _renderBoth(
      tester,
      _withDistrict,
    );

    expect(owner, 'Львів, Галицький, вул. Велика Васильківська, 44');
    expect(public, owner);
  });

  testWidgets('a salon WITHOUT a district: public hero line == owner hero '
      'line', (tester) async {
    final (String? owner, String? public) = await _renderBoth(
      tester,
      _withoutDistrict,
    );

    expect(owner, 'Львів, вул. Велика Васильківська, 44');
    expect(public, owner);
  });
}
