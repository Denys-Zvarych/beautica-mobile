// Phase 672 (D3, SAL-59) — `SalonInviteBatch`: the «Команда» page's draft rows
// and the sequential one-request-per-row send.
//
// REAL notifier + real `salonInvitesProvider` over the shared
// `FakeSalonRepository`, which records every `inviteStaff` call in order.
// Phones are asserted by their normalised wire form; no Cyrillic finders.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/salon/application/salon_invite_batch_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_invites_notifier.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/invite_draft_row.dart';
import 'package:beautica_mobile/features/salon/domain/invite_status.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_invite.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_salon_repository.dart';
import '../../../helpers/test_container.dart';

const String _salon = 'salon-1';

// Three valid, distinct UA mobiles (display form → wire form below).
const String _p1 = '+380 67 111 11 11';
const String _p2 = '+380 67 222 22 22';
const String _p3 = '+380 67 333 33 33';
String _wire(String display) => display.replaceAll(' ', '');

void main() {
  late FakeSalonRepository repo;
  late ProviderContainer container;

  SalonInviteBatch notifier() =>
      container.read(salonInviteBatchProvider(_salon).notifier);
  SalonInviteBatchState state() =>
      container.read(salonInviteBatchProvider(_salon));

  /// Sets the page to rows holding [phones] (first row reused, rest added).
  void fill(List<String> phones, {List<UserRole>? roles}) {
    for (int i = 1; i < phones.length; i++) {
      notifier().addRow();
    }
    for (int i = 0; i < phones.length; i++) {
      final String id = state().rows[i].id;
      notifier().setPhone(id, phones[i]);
      if (roles != null) notifier().setRole(id, roles[i]);
    }
  }

  setUp(() {
    repo = FakeSalonRepository(
      salon: const Salon(id: _salon, name: 'Salon'),
    )..mintInviteOnSuccess = true;
    container = makeTestContainer(
      overrides: <Object>[salonRepositoryProvider.overrideWithValue(repo)],
    );
    // Keep the history alive so an invalidation is observable as a refetch.
    container.listen(salonInvitesProvider(_salon), (_, _) {});
    container.listen(salonInviteBatchProvider(_salon), (_, _) {});
  });

  Future<void> settleInvites() =>
      container.read(salonInvitesProvider(_salon).future);

  group('rows', () {
    test('starts with one blank row, role «Майстер» preselected', () {
      expect(state().rows, hasLength(1));
      expect(state().rows.single.role, UserRole.salonMaster);
      expect(state().filledCount, 0);
    });

    test('rows add up to 10, then the 11th is rejected', () {
      for (int i = 0; i < 20; i++) {
        notifier().addRow();
      }
      expect(state().rows, hasLength(kMaxInviteRows));
      expect(state().canAddRow, isFalse);
    });

    test('removing the LAST remaining row clears it instead', () {
      final String first = state().rows.single.id;
      notifier().setPhone(first, _p1);
      notifier().removeRow(first);
      expect(state().rows, hasLength(1));
      expect(state().rows.single.phone, isEmpty);
      expect(state().rows.single.id, isNot(first));
    });

    test('removing a middle row keeps the others in order', () {
      fill(<String>[_p1, _p2, _p3]);
      final List<String> ids = <String>[
        for (final InviteDraftRow r in state().rows) r.id,
      ];
      notifier().removeRow(ids[1]);
      expect(state().rows.map((InviteDraftRow r) => r.phone), <String>[
        _p1,
        _p3,
      ]);
    });
  });

  group('client validation', () {
    test('a bad format marks that row and sends nothing', () async {
      fill(<String>[_p1, '+380 11 111 11 11']);
      final int sent = await notifier().send();
      expect(sent, 0);
      expect(repo.inviteRequests, isEmpty);
      expect(state().rows[0].clientError, isNull);
      expect(state().rows[1].clientError, InviteRowClientError.notUaMobile);
    });

    test(
      'a repeated phone among the rows marks the second and sends nothing',
      () async {
        fill(<String>[_p1, _p1]);
        final int sent = await notifier().send();
        expect(sent, 0);
        expect(repo.inviteRequests, isEmpty);
        expect(state().rows[0].clientError, isNull);
        expect(state().rows[1].clientError, InviteRowClientError.duplicate);
      },
    );

    test('a phone with a still-PENDING invite counts as a duplicate', () async {
      repo.salonInvites.add(
        SalonInvite(
          inviteId: 'i-0',
          recipientPhone: _wire(_p1),
          role: SalonStaffRole.master,
          status: InviteStatus.pending,
          createdAt: DateTime.utc(2026, 12, 16),
          expiresAt: DateTime.utc(2026, 12, 18),
        ),
      );
      // The history was built (empty) in setUp: refetch it with the new row.
      container.invalidate(salonInvitesProvider(_salon));
      await settleInvites();
      fill(<String>[_p1]);
      expect(await notifier().send(), 0);
      expect(state().rows.single.clientError, InviteRowClientError.duplicate);
      expect(repo.inviteRequests, isEmpty);
    });

    test('typing clears the row error; blank rows are ignored', () async {
      fill(<String>[_p1, '+380 11 111 11 11', '']);
      await notifier().send();
      final String bad = state().rows[1].id;
      notifier().setPhone(bad, _p2);
      expect(state().rows[1].clientError, isNull);
      expect(state().filledCount, 2);
    });
  });

  group('send', () {
    test('3 rows all succeed: 3 calls in order with their roles, drafts '
        'reset, invites refetched ONCE', () async {
      await settleInvites();
      final int before = repo.listSalonInvitesCalls;
      fill(
        <String>[_p1, _p2, _p3],
        roles: <UserRole>[
          UserRole.salonMaster,
          UserRole.salonAdmin,
          UserRole.salonMaster,
        ],
      );
      expect(await notifier().send(), 3);
      expect(repo.inviteRequests.map((r) => r.phone), <String>[
        _wire(_p1),
        _wire(_p2),
        _wire(_p3),
      ]);
      expect(repo.inviteRequests.map((r) => r.role), <UserRole>[
        UserRole.salonMaster,
        UserRole.salonAdmin,
        UserRole.salonMaster,
      ]);
      expect(state().rows, hasLength(1));
      expect(state().rows.single.filled, isFalse);
      expect(state().sending, isFalse);

      final List<SalonInvite> pending = (await container.read(
        salonInvitesProvider(_salon).future,
      )).pending;
      expect(pending, hasLength(3));
      expect(repo.listSalonInvitesCalls, before + 1);
    });

    test('row 2 already registered: rows 1 and 3 sent, row 2 kept with its '
        'error', () async {
      repo.inviteErrorFor = (String phone) => phone == _wire(_p2)
          ? const PhoneIdentityFailure(
              code: PhoneIdentityErrorCode.phoneAlreadyRegistered,
            )
          : null;
      fill(<String>[_p1, _p2, _p3]);
      expect(await notifier().send(), 2);
      expect(repo.inviteRequests, hasLength(3));
      expect(state().rows, hasLength(1));
      expect(state().rows.single.phone, _p2);
      expect(
        state().rows.single.failure,
        isA<PhoneIdentityFailure>().having(
          (PhoneIdentityFailure f) => f.code,
          'code',
          PhoneIdentityErrorCode.phoneAlreadyRegistered,
        ),
      );
    });

    test('INVITE_SMS_LIMIT on row 2 stops the loop: row 3 is never called and '
        'rows 2 and 3 keep the limit error', () async {
      repo.inviteErrorFor = (String phone) => phone == _wire(_p2)
          ? const PhoneIdentityFailure(
              code: PhoneIdentityErrorCode.inviteSmsLimit,
            )
          : null;
      fill(<String>[_p1, _p2, _p3]);
      expect(await notifier().send(), 1);
      expect(repo.inviteRequests.map((r) => r.phone), <String>[
        _wire(_p1),
        _wire(_p2),
      ]);
      expect(state().rows.map((InviteDraftRow r) => r.phone), <String>[
        _p2,
        _p3,
      ]);
      for (final InviteDraftRow r in state().rows) {
        expect(
          (r.failure as PhoneIdentityFailure).code,
          PhoneIdentityErrorCode.inviteSmsLimit,
        );
      }
    });

    test(
      'calls are SEQUENTIAL: call 2 starts only after call 1 completes',
      () async {
        final Completer<void> gate1 = Completer<void>();
        repo.inviteGateFor = (String phone) =>
            phone == _wire(_p1) ? gate1.future : Future<void>.value();
        fill(<String>[_p1, _p2]);
        final Future<int> sending = notifier().send();
        await pumpEventQueue();
        expect(repo.inviteRequests, hasLength(1), reason: 'call 2 must wait');
        expect(state().sending, isTrue);
        gate1.complete();
        expect(await sending, 2);
        expect(repo.inviteRequests.map((r) => r.phone), <String>[
          _wire(_p1),
          _wire(_p2),
        ]);
      },
    );

    test('a second send() while one runs is ignored (double tap)', () async {
      final Completer<void> gate = Completer<void>();
      repo.inviteGateFor = (_) => gate.future;
      fill(<String>[_p1]);
      final Future<int> first = notifier().send();
      await pumpEventQueue();
      expect(await notifier().send(), 0);
      gate.complete();
      expect(await first, 1);
      expect(repo.inviteRequests, hasLength(1));
    });

    test('disposed mid-send: the loop stops, no request after the in-flight '
        'one and no invalidation', () async {
      await settleInvites();
      final int before = repo.listSalonInvitesCalls;
      final Completer<void> gate1 = Completer<void>();
      repo.inviteGateFor = (String phone) =>
          phone == _wire(_p1) ? gate1.future : Future<void>.value();
      fill(<String>[_p1, _p2, _p3]);
      final Future<int> sending = notifier().send();
      await pumpEventQueue();
      expect(repo.inviteRequests, hasLength(1));

      container.dispose();
      gate1.complete();

      expect(await sending, 0, reason: 'nothing counted after the dispose');
      await pumpEventQueue();
      expect(repo.inviteRequests, hasLength(1), reason: 'rows 2 and 3 unsent');
      expect(repo.listSalonInvitesCalls, before);
    });

    test('every row failing triggers NO history refetch', () async {
      await settleInvites();
      final int before = repo.listSalonInvitesCalls;
      repo.inviteErrorFor = (_) => const PhoneIdentityFailure(
        code: PhoneIdentityErrorCode.phoneAlreadyRegistered,
      );
      fill(<String>[_p1, _p2]);
      expect(await notifier().send(), 0);
      await settleInvites();
      expect(repo.inviteRequests, hasLength(2));
      expect(repo.listSalonInvitesCalls, before);
    });

    test('with no filled row nothing is sent or refetched', () async {
      await settleInvites();
      final int before = repo.listSalonInvitesCalls;
      expect(await notifier().send(), 0);
      expect(repo.inviteRequests, isEmpty);
      expect(repo.listSalonInvitesCalls, before);
    });
  });
}
