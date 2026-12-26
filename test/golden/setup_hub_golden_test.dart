// Phase 663 / 666 — goldens for the INDEPENDENT_MASTER setup hub
// (`/master/setup`).
//
// States (D2): 0/4, partial (schedule only), «Фото» half (avatar only —
// phase 666), bookable-only (both required done, optionals open → the compact
// booking-link row), 4/4 — each at 320 / 360 / 414 dp on a 690 dp-tall phone
// (phase 666: the hub fits one screen, ring 96..148). Plus `SetupRing` small +
// large for every progress level (4 segments, «Фото» half-filled at level 3).
//
// REAL setupHubProvider + hints over the shared fake world
// (`setup_hub_test_world.dart`); the booking link comes from a stubbed
// repository so the bookable states render the production `BookingLinkCard`.
//
// CI golden mode obscures text into blocks, so these pin LAYOUT, colour,
// geometry and ring arcs — copy is pinned by the widget tests. Generate with
// `flutter test test/golden/setup_hub_golden_test.dart --update-goldens`.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/data/booking_links_repository.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/master/domain/setup_hub.dart';
import 'package:beautica_mobile/features/master/presentation/setup/setup_hub_screen.dart';
import 'package:beautica_mobile/features/master/presentation/setup/master_hub_task_views.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_ring.dart';
import 'package:flutter/material.dart' hide BoxConstraints, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../features/master/presentation/setup/setup_hub_test_world.dart';
import '../helpers/fakes/fake_notification_repository.dart' show FixedRoleAuth;
import 'helpers/golden_pump.dart';

class _MockLinks extends Mock implements BookingLinksRepository {}

const BookingLink _link = BookingLink(
  kind: BookingLinkKind.master,
  slug: 'olena-koval-x7k2',
  url: 'https://beautica.app/book/olena-koval-x7k2',
  displayName: 'Олена Коваль',
  bookable: true,
);

/// A hub fixture per preview state (`?s=0..3`).
typedef _Fixture = ({String name, HubWorld Function() world});

final List<_Fixture> _states = <_Fixture>[
  (name: 'zero', world: HubWorld.new),
  (name: 'partial', world: () => HubWorld(hasSchedule: true)),
  (
    name: 'photos_half',
    world: () => HubWorld(avatarUrl: 'https://x.test/a.jpg'),
  ),
  (
    name: 'bookable',
    world: () => HubWorld(hasSchedule: true, hasServices: true),
  ),
  (
    name: 'complete',
    world: () => HubWorld(
      hasSchedule: true,
      hasServices: true,
      avatarUrl: 'https://x.test/a.jpg',
      bio: 'Досвід 5 років',
      title: 'Майстер манікюру',
      portfolio: 3,
    ),
  ),
];

List<Object> _overrides(HubWorld world) {
  final _MockLinks links = _MockLinks();
  when(() => links.getMine()).thenAnswer(
    (_) async =>
        const BookingLinks(shareEnabled: true, links: <BookingLink>[_link]),
  );
  return <Object>[
    authProvider.overrideWith(() => FixedRoleAuth(UserRole.independentMaster)),
    bookingLinksRepositoryProvider.overrideWithValue(links),
    ...hubWorldOverrides((_) => world),
  ];
}

/// Ring level 0..5: schedule, services, avatar («Фото» half), portfolio
/// («Фото» full), bio.
SetupHubState _ring(int level) => SetupHubState.derive(
  scheduleDone: level >= 1,
  servicesDone: level >= 2,
  hasAvatar: level >= 3,
  bio: level >= 5 ? 'bio' : null,
  title: null,
  portfolioCount: level >= 4 ? 1 : 0,
);

Widget _ringCell(SetupHubState state, {required double size}) => SizedBox(
  width: size + 24,
  height: size + 24,
  child: Center(
    child: SetupRing(
      segments: masterRingSegments(state),
      bookable: state.bookable,
      size: size,
      center: RingCenter(
        done: state.doneCount,
        total: HubTask.values.length,
        bookable: state.bookable,
        large: size >= 120,
      ),
    ),
  ),
);

/// 360x690 is the one-screen-fit target of phase 666.
const double _kHubHeight = 690;

void main() {
  for (final double width in kGoldenWidths) {
    final String w = width.toInt().toString();
    for (final _Fixture f in _states) {
      goldenTest(
        'setup hub — ${f.name} ($w dp)',
        fileName: 'setup_hub_${f.name}_$w',
        // The user's target phone: one screen, no scrolling (phase 666).
        constraints: BoxConstraints.tight(Size(width, _kHubHeight)),
        pumpWidget: _pump(width, _overrides(f.world())),
        builder: () => const SetupHubScreen(fromRegistration: true),
      );
    }
  }

  goldenTest(
    'setup ring — large (196) at every progress level',
    fileName: 'setup_ring_large',
    constraints: BoxConstraints.tight(const Size(3 * 220, 2 * 220)),
    pumpWidget: goldenPumpWidget(width: 660),
    builder: () => Wrap(
      children: <Widget>[
        for (int i = 0; i <= 4; i++) _ringCell(_ring(i), size: 196),
        _ringCell(_ring(5), size: 196),
      ],
    ),
  );

  goldenTest(
    'setup ring — small (56) at every progress level',
    fileName: 'setup_ring_small',
    constraints: BoxConstraints.tight(const Size(6 * 80, 80)),
    pumpWidget: goldenPumpWidget(width: 480),
    builder: () => Wrap(
      children: <Widget>[
        for (int i = 0; i <= 5; i++) _ringCell(_ring(i), size: 56),
      ],
    ),
  );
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
