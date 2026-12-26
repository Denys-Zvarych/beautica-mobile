// Phase 363 — pixel baseline for the «Сповіщення» feed screen.
//
// DRIFT GUARD, NOT ACCEPTANCE. The acceptance for this screen is the user's
// side-by-side review against the approved preview
// (`docs/signup-designs/NotificationsFeed/`) and the compact-card direction of
// 2026-09-30 — a golden generated from the code under review is a picture of
// that code. What these PNGs do pin is the RENDER of the shared primitives the
// row is built from (`PressableSurface`, `NeumorphicGlyphWell`,
// `NeumorphicIconButton(faceSize:)`, `VelvetShadows.flushSmall`,
// `SectionHeader`), so a later edit to any of them that moves this screen shows
// up here.
//
// SCENARIOS (one width, both text scales)
//   • mixed — a provider's feed: an unread row with the ✓ and a salon label,
//     an unread multi-service row, a READ row pressed flush, a NoTarget row,
//     across three day groups («Сьогодні», «Вчора», a dated header). The mark-all
//     strip is showing (unread > 0).
//   • empty — the empty state: the inset bell disc and the «what will arrive»
//     sub-line.
//
// The clock is pinned (`clockProvider`), and the fake repository answers
// without a network, so the render is byte-stable.

import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/notifications/data/notification_repository.dart';
import 'package:beautica_mobile/features/notifications/domain/app_notification.dart';
import 'package:beautica_mobile/features/notifications/presentation/notifications_screen.dart';
import 'package:beautica_mobile/features/notifications/presentation/unread_notifications_notifier.dart';
import '../helpers/fakes/fake_notification_repository.dart';
import 'helpers/golden_pump.dart';

final DateTime _now = DateTime.utc(2026, 9, 30, 12);

NotificationParams _params({
  String counterpart = 'Олена Коваль',
  String service = 'Манікюр',
  int count = 1,
  String? salon,
}) => NotificationParams(
  counterpartName: counterpart,
  serviceName: service,
  serviceCount: count,
  startsAt: DateTime.utc(2026, 10, 3, 11, 30),
  salonName: salon,
);

List<AppNotification> _mixed() => <AppNotification>[
  notif(
    'u1',
    createdAt: DateTime.utc(2026, 9, 30, 11, 40),
    params: _params(salon: 'Beautica Центр'),
  ),
  notif(
    'u2',
    type: AppNotificationType.bookingRescheduled,
    createdAt: DateTime.utc(2026, 9, 30, 9, 5),
    params: _params(counterpart: 'Марія Іванюк', service: 'Стрижка', count: 3),
  ),
  notif(
    'r1',
    type: AppNotificationType.reviewReceived,
    read: true,
    createdAt: DateTime.utc(2026, 9, 29, 15, 20),
    params: _params(counterpart: 'Ірина Мельник', service: 'Педикюр'),
  ),
  notif(
    'gone',
    type: AppNotificationType.bookingCancelledByClient,
    createdAt: DateTime.utc(2026, 9, 29, 8, 10),
    params: NotificationParams.empty,
    target: const NotificationTarget.none(),
  ),
  notif(
    'r2',
    type: AppNotificationType.inviteAccepted,
    read: true,
    createdAt: DateTime.utc(2026, 9, 28, 10),
    params: const NotificationParams(
      subjectName: 'Оксана',
      subjectRole: 'SALON_MASTER',
      salonName: 'Beautica Оболонь',
    ),
    target: const NotificationTarget.salonTeam(salonId: 's2'),
  ),
];

// Phase 412 — the two decision shapes: a rejection carrying the admin's reason
// (sentence + «Причина: …», three-line body) and an approval (no reason line).
List<AppNotification> _decisions() => <AppNotification>[
  notif(
    'd1',
    type: AppNotificationType.categoryRequestRejected,
    createdAt: DateTime.utc(2026, 9, 30, 11, 40),
    target: const NotificationTarget.serviceCatalog(),
    params: const NotificationParams(
      categoryName: 'Манікюр',
      decisionReason: 'Така категорія вже існує',
    ),
  ),
  notif(
    'd2',
    type: AppNotificationType.serviceTypeSuggestionApproved,
    read: true,
    createdAt: DateTime.utc(2026, 9, 30, 9, 5),
    target: const NotificationTarget.serviceCatalog(),
    params: const NotificationParams(
      categoryName: 'Манікюр',
      serviceName: 'Гель-лак',
    ),
  ),
];

// M677 (AUTH-117 / AUTH-118) — the sign-in security notices: a provider linked,
// a provider unlinked (the masked contact is shown VERBATIM) and the password
// reset that still lists a linked provider (tap → unlink confirmation).
List<AppNotification> _identity() => <AppNotification>[
  notif(
    'i1',
    type: AppNotificationType.securityIdentityLinked,
    createdAt: DateTime.utc(2026, 9, 30, 11, 40),
    target: const NotificationTarget.signInMethods(),
    params: const NotificationParams(maskedContact: 'Google o***@gmail.com'),
  ),
  notif(
    'i2',
    type: AppNotificationType.securityIdentityUnlinked,
    createdAt: DateTime.utc(2026, 9, 30, 9, 5),
    target: const NotificationTarget.signInMethods(),
    params: const NotificationParams(maskedContact: 'Google o***@gmail.com'),
  ),
  notif(
    'i3',
    type: AppNotificationType.securityPasswordReset,
    read: true,
    createdAt: DateTime.utc(2026, 9, 29, 15, 20),
    target: const NotificationTarget.signInMethods(unlinkProvider: 'GOOGLE'),
    params: NotificationParams.empty,
  ),
];

// M690 D16 — the reset notice with TWO providers still linked: no
// single-provider target and no per-provider actions on the tile.
List<AppNotification> _twoProviderReset() => <AppNotification>[
  notif(
    't1',
    type: AppNotificationType.securityPasswordReset,
    createdAt: DateTime.utc(2026, 9, 30, 11, 40),
    target: const NotificationTarget.signInMethods(),
    params: NotificationParams.empty,
  ),
];

// T15 — a client's salon rows: the label only where the text has no salon name.
List<AppNotification> _clientSalon() => <AppNotification>[
  notif(
    'c1',
    createdAt: DateTime.utc(2026, 9, 30, 11, 40),
    params: _params(counterpart: 'TestSalon', salon: 'TestSalon'),
  ),
  notif(
    'c2',
    type: AppNotificationType.bookingRescheduled,
    createdAt: DateTime.utc(2026, 9, 30, 9, 5),
    params: _params(counterpart: 'TestSalon', salon: 'TestSalon'),
  ),
  notif(
    'c3',
    type: AppNotificationType.bookingCancelledSalonClosed,
    createdAt: DateTime.utc(2026, 9, 29, 15, 20),
    params: _params(counterpart: 'TestSalon', salon: 'TestSalon'),
  ),
];

List<Object> _overrides(
  List<AppNotification> items,
  int unread, {
  UserRole role = UserRole.salonOwner,
}) => <Object>[
  authProvider.overrideWith(() => FixedRoleAuth(role)),
  notificationRepositoryProvider.overrideWithValue(
    FakeNotificationRepository(pages: <NotificationPage>[onePage(items)]),
  ),
  unreadNotificationsProvider.overrideWith(() => RecordingUnread(unread)),
  clockProvider.overrideWithValue(() => _now),
];

void main() {
  const double width = 360;

  for (final double scale in kGoldenTextScales) {
    goldenTest(
      'notifications — mixed list ${width.toInt()}dp x$scale',
      fileName: 'notifications_mixed_${widthScaleSuffix(width, scale)}',
      constraints: BoxConstraints.tight(const Size(width, 640)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(
        width: width,
        overrides: _overrides(_mixed(), 2),
      ),
      builder: () => const NotificationsScreen(),
    );

    goldenTest(
      'notifications — empty ${width.toInt()}dp x$scale',
      fileName: 'notifications_empty_${widthScaleSuffix(width, scale)}',
      constraints: BoxConstraints.tight(const Size(width, 640)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(
        width: width,
        overrides: _overrides(const <AppNotification>[], 0),
      ),
      builder: () => const NotificationsScreen(),
    );

    goldenTest(
      'notifications — decisions ${width.toInt()}dp x$scale',
      fileName: 'notifications_decisions_${widthScaleSuffix(width, scale)}',
      constraints: BoxConstraints.tight(const Size(width, 640)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(
        width: width,
        overrides: _overrides(_decisions(), 1),
      ),
      builder: () => const NotificationsScreen(),
    );

    goldenTest(
      'notifications — sign-in security notices ${width.toInt()}dp x$scale',
      fileName: 'notifications_identity_${widthScaleSuffix(width, scale)}',
      constraints: BoxConstraints.tight(const Size(width, 640)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(
        width: width,
        overrides: _overrides(_identity(), 2),
      ),
      builder: () => const NotificationsScreen(),
    );

    goldenTest(
      'notifications — client salon rows ${width.toInt()}dp x$scale',
      fileName: 'notifications_client_salon_${widthScaleSuffix(width, scale)}',
      constraints: BoxConstraints.tight(const Size(width, 640)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(
        width: width,
        overrides: _overrides(_clientSalon(), 3, role: UserRole.client),
      ),
      builder: () => const NotificationsScreen(),
    );
  }
  goldenTest(
    'notifications — two-provider reset notice ${width.toInt()}dp x1.0',
    fileName:
        'notifications_reset_two_providers_${widthScaleSuffix(width, 1.0)}',
    constraints: BoxConstraints.tight(const Size(width, 640)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(
      width: width,
      overrides: _overrides(_twoProviderReset(), 1),
    ),
    builder: () => const NotificationsScreen(),
  );
}
