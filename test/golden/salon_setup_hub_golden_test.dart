// Phase 669 — goldens for the SALON_OWNER setup hub (`/owner/setup`).
//
// The 4 states of the approved preview (`?s=1..4`): 0 з 5, schedule only
// (1 з 5), bookable with the cover missing (2 з 5, the compact SALON link
// row), 5 з 5 — each at 320 / 360 / 414 dp on a 740 dp-tall phone: the hub
// fits one screen with no scrolling and no overflow (feedback #3).
//
// REAL salonSetupHubProvider + hints over the shared fake world
// (`salon_setup_hub_test_world.dart`); the booking link comes from a stubbed
// repository so the bookable states render the production `BookingLinkCard`.
//
// CI golden mode obscures text into blocks, so these pin LAYOUT, colour,
// geometry and ring arcs — copy is pinned by the widget tests. Generate with
// `flutter test test/golden/salon_setup_hub_golden_test.dart --update-goldens`
// and compare the crops against the preview before approving.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/data/booking_links_repository.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_setup_hub_screen.dart';
import 'package:flutter/material.dart' hide BoxConstraints, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../features/salon/presentation/setup/salon_setup_hub_test_world.dart';
import '../helpers/fakes/fake_notification_repository.dart' show FixedRoleAuth;
import 'helpers/golden_pump.dart';

class _MockLinks extends Mock implements BookingLinksRepository {}

const BookingLink _link = BookingLink(
  kind: BookingLinkKind.salon,
  slug: 'studio-lumiere-x7k2',
  url: 'https://beautica.app/book/s/studio-lumiere-x7k2',
  displayName: 'Studio Lumière',
  salonId: salonHubSalonId,
  bookable: true,
);

typedef _Fixture = ({String name, SalonHubWorld Function() world});

final List<_Fixture> _states = <_Fixture>[
  (name: 'zero', world: SalonHubWorld.new),
  (name: 'partial', world: () => SalonHubWorld(hasSchedule: true)),
  // 674 (SAL-60): the owner's saved title is the open «Про салон» caption.
  (
    name: 'owner_title',
    world: () => SalonHubWorld(hasSchedule: true, ownerTitle: 'Колорист'),
  ),
  (
    name: 'bookable',
    world: () => SalonHubWorld(
      hasSchedule: true,
      hasServices: true,
      logoUrl: 'https://x.test/l.jpg',
    ),
  ),
  (
    name: 'complete',
    world: () => SalonHubWorld(
      hasSchedule: true,
      hasServices: true,
      logoUrl: 'https://x.test/l.jpg',
      coverUrl: 'https://x.test/c.jpg',
      ownerAvatarUrl: 'https://x.test/o.jpg',
      description: 'Затишний салон у центрі міста',
      pendingInvites: 2,
      staff: 2,
    ),
  ),
];

List<Object> _overrides(SalonHubWorld world) {
  final _MockLinks links = _MockLinks();
  when(() => links.getMine()).thenAnswer(
    (_) async =>
        const BookingLinks(shareEnabled: true, links: <BookingLink>[_link]),
  );
  return <Object>[
    authProvider.overrideWith(
      () => FixedRoleAuth(UserRole.salonOwner, salonId: salonHubSalonId),
    ),
    bookingLinksRepositoryProvider.overrideWithValue(links),
    ...salonHubWorldOverrides((_) => world),
  ];
}

/// 360x740: the user's target phone, one screen, no scrolling.
const double _kHubHeight = 740;

void main() {
  for (final double width in kGoldenWidths) {
    final String w = width.toInt().toString();
    for (final _Fixture f in _states) {
      goldenTest(
        'salon setup hub — ${f.name} ($w dp)',
        fileName: 'salon_setup_hub_${f.name}_$w',
        constraints: BoxConstraints.tight(Size(width, _kHubHeight)),
        pumpWidget: _pump(width, _overrides(f.world())),
        builder: () => const SalonSetupHubScreen(),
      );
    }
  }
}

/// Like [goldenPumpWidget] but with a hub-sized (tall) viewport and the hub's
/// providers settled, including the booking-link card's own fetch.
Future<void> Function(WidgetTester, Widget) _pump(
  double width,
  List<Object> overrides,
) {
  final Future<void> Function(WidgetTester, Widget) base = goldenPumpWidget(
    width: width,
    overrides: overrides,
  );
  return (WidgetTester tester, Widget w) async {
    await base(tester, w);
    tester.view.physicalSize = Size(width, _kHubHeight);
    await tester.pumpAndSettle();
  };
}
