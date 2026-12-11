// M623 regression — an EMPTY client-note block must leave NO trace on «Деталі
// запису». It once rendered a zero-height `ClientNotesSection` that the recap
// still spaced with a 16 dp gap, pushing the pinned provider footer down for
// salon owner / admin (who never see notes) and for an independent master whose
// block was hidden. The screen now adds the recap entry only when the block is
// visible (`showClientNotes`).
//
// Measured, not eyeballed: the footer button's top edge sits exactly one
// scaffold gap below the last recap card. Salon roles never call the
// repository (D4).

import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/application/booking_detail_notifier.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_detail_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_summary_cards.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/booking_fixture_dates.dart';
import '../../../helpers/fakes/fake_notification_repository.dart';
import '../../../helpers/pump_app.dart';

class _MockNotes extends Mock implements ClientNoteRepository {}

class _NoOpScreenProtection extends ScreenProtectionManager {
  @override
  void acquire() {}
  @override
  void release() {}
}

const Key _footerKey = Key('booking-detail-leave-client-feedback');

/// Footer top minus the last recap card's bottom when the recap holds only
/// the summary card — the scaffold's own recap → footer spacing (measured
/// with no client-note entry at all).
const double _footerGap = 32;

Booking _booking() {
  final DateTime start = futureBookingStart();
  return Booking(
    id: 'b1',
    masterId: 'm1',
    masterFirstName: 'Марія',
    masterLastName: 'Іванюк',
    masterType: 'INDEPENDENT_MASTER',
    clientId: 'c1',
    clientFirstName: 'Олена',
    clientLastName: 'Ковальчук',
    serviceId: 's1',
    serviceName: 'Манікюр з покриттям',
    durationMinutes: 90,
    price: 650,
    startAt: start,
    endAt: start.add(const Duration(minutes: 90)),
    status: BookingStatus.completed,
    canReview: false,
    providerCanReviewClient: true,
  );
}

/// Pumps the detail as [role] and returns `footerTop - summaryBottom`.
Future<double> _gap(
  WidgetTester tester,
  UserRole role,
  ClientNoteRepository repo,
) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const BookingDetailScreen(bookingId: 'b1'),
    overrides: <Object>[
      screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
      bookingDetailProvider('b1').overrideWith((ref) async => _booking()),
      authProvider.overrideWith(() => FixedRoleAuth(role)),
      clientNoteRepositoryProvider.overrideWithValue(repo),
    ],
  );
  await tester.pumpAndSettle();
  expect(find.byKey(_footerKey), findsOneWidget, reason: 'footer rendered');
  return tester.getTopLeft(find.byKey(_footerKey)).dy -
      tester.getBottomLeft(find.byType(BookingSummaryCards)).dy;
}

_MockNotes _repoAnswering(ClientNoteBlock block) {
  final _MockNotes repo = _MockNotes();
  when(
    () => repo.getBlock(any(), cancelToken: any(named: 'cancelToken')),
  ).thenAnswer((_) async => block);
  return repo;
}

void main() {
  // A block that WOULD render if the role were allowed: any leak shows.
  const ClientNoteBlock writable = ClientNoteBlock(writable: true);

  // M625 (D1): the salon provider roles reach the block like the independent
  // master: it is requested, and a visible block pushes the footer down.
  for (final UserRole role in <UserRole>[
    UserRole.salonOwner,
    UserRole.salonAdmin,
  ]) {
    testWidgets('$role: the block is requested and a visible one pushes the '
        'footer down', (tester) async {
      final _MockNotes repo = _repoAnswering(writable);

      final double gap = await _gap(tester, role, repo);

      verify(
        () => repo.getBlock('b1', cancelToken: any(named: 'cancelToken')),
      ).called(1);
      expect(gap, greaterThan(_footerGap + 16));
    });
  }

  testWidgets(
    'INDEPENDENT_MASTER with a hidden block: footer sits at the no-section '
    'position (the block WAS requested)',
    (tester) async {
      final _MockNotes repo = _repoAnswering(ClientNoteBlock.none);

      final double gap = await _gap(tester, UserRole.independentMaster, repo);

      verify(
        () => repo.getBlock('b1', cancelToken: any(named: 'cancelToken')),
      ).called(1);
      expect(gap, closeTo(_footerGap, 0.5));
    },
  );

  testWidgets('probe sensitivity: a VISIBLE block does push the footer down', (
    tester,
  ) async {
    final _MockNotes repo = _repoAnswering(writable);

    final double gap = await _gap(tester, UserRole.independentMaster, repo);

    expect(gap, greaterThan(_footerGap + 16));
  });
}
