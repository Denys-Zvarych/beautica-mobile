// Phase 672 (D4, SAL-59) — the salon setup hub's «Команда» task
// (`SalonTeamTaskScreen`): several invites in one go.
//
// REAL batch notifier + invites + management-profile providers over the shared
// `FakeSalonRepository` (records every `inviteStaff` call). Finders are Keys /
// ARB strings, never raw Ukrainian literals.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_invites_notifier.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/invite_draft_row.dart';
import 'package:beautica_mobile/features/salon/domain/invite_status.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_invite.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_team_task_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/widgets/salon_invite_row.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/fakes/fake_salon_repository.dart';
import '../../../../helpers/pump_app.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const String _kSalonId = 'salon-1';

const User _owner = User(
  id: 'owner-1',
  email: 'owner@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Оксана',
  lastName: 'Швець',
);

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _owner, accessToken: 'tok');
}

const Salon _salon = Salon(id: _kSalonId, name: 'Студія Лум’єр');

// Distinct valid UA mobiles, typed as 9 subscriber digits (the mask formats).
const List<String> _typed = <String>[
  '671111111',
  '672222222',
  '673333333',
  '674444444',
  '675555555',
  '676666666',
  '677777777',
  '678888888',
  '679999999',
  '501010101',
];
String _wire(int i) => '+380${_typed[i]}';

SalonInvite _invite(String id, String phone, {SalonStaffRole? role}) =>
    SalonInvite(
      inviteId: id,
      recipientPhone: phone,
      role: role ?? SalonStaffRole.master,
      status: InviteStatus.pending,
      createdAt: DateTime.utc(2026, 12, 16),
      expiresAt: DateTime.utc(2026, 12, 18),
    );

Key _phone(int i) => Key('team-row-$i-phone');
const Key _send = Key('team-send');
const Key _addRow = Key('invite-add-row');

/// Serves a different invite history per salon id.
class _PerSalonRepo extends FakeSalonRepository {
  _PerSalonRepo({required super.salon, required this.bySalon});

  final Map<String, List<SalonInvite>> bySalon;

  @override
  Future<SalonInviteHistory> listSalonInvites(String salonId) async =>
      (invites: bySalon[salonId] ?? const <SalonInvite>[], truncated: false);
}

void main() {
  late FakeSalonRepository repo;
  late GoRouter router;
  late bool? popResult;
  late bool popped;

  Future<void> pump(
    WidgetTester tester, {
    List<SalonInvite>? invites,
    List<SalonStaffMember>? staff,
    Size size = const Size(360, 740),
    List<Object> extraOverrides = const <Object>[],
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repo = FakeSalonRepository(
      salon: _salon,
      salonInvites: invites,
      staff: staff,
    )..mintInviteOnSuccess = true;
    popResult = null;
    popped = false;
    router = GoRouter(
      initialLocation: '/start',
      routes: <RouteBase>[
        GoRoute(
          path: '/start',
          builder: (_, _) => Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                key: const Key('start'),
                onPressed: () async {
                  popResult = await context.push<bool>(
                    RouteNames.ownerSetupTeam,
                  );
                  popped = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: RouteNames.ownerSetupTeam,
          builder: (_, _) => const SalonTeamTaskScreen(salonId: _kSalonId),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        authProvider.overrideWith(_Auth.new),
        salonRepositoryProvider.overrideWithValue(repo),
        ...extraOverrides,
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start')));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, int row, String digits) async {
    await tester.enterText(find.byKey(_phone(row)), digits);
    await tester.pump();
  }

  Future<void> addRows(WidgetTester tester, int count) async {
    for (int i = 0; i < count; i++) {
      await tester.tap(find.byKey(_addRow));
      await tester.pump();
    }
  }

  String sendLabel(WidgetTester tester) =>
      tester.widget<NeumorphicButton>(find.byKey(_send)).label;

  Future<void> tapSend(WidgetTester tester) async {
    await tester.tap(find.byKey(_send));
    await tester.pumpAndSettle();
  }

  testWidgets('empty (?s=11): intro, one blank row, «Готово», empty invites, '
      'no joined line, role «Майстер» preselected', (tester) async {
    await pump(tester);

    expect(find.text(_l10n.salonSetupTeamIntroTitle), findsOneWidget);
    expect(find.text(_l10n.salonSetupTeamIntroLead), findsOneWidget);
    expect(find.text(_l10n.salonSetupTeamRowsLabel), findsOneWidget);
    expect(find.byKey(_phone(0)), findsOneWidget);
    expect(find.byKey(_phone(1)), findsNothing);
    expect(sendLabel(tester), _l10n.salonSetupTeamDone);
    expect(find.byKey(const Key('team-joined')), findsNothing);
    expect(find.byKey(const Key('team-invites-empty')), findsOneWidget);
    expect(find.text(_l10n.salonPendingInvitesEmptyTitle), findsOneWidget);

    // «Майстер» preselected: sending it as-is invites a master.
    await type(tester, 0, _typed[0]);
    await tapSend(tester);
    expect(repo.inviteRequests.single.role, UserRole.salonMaster);
  });

  testWidgets('with no filled row «Готово» returns to the hub with true', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(_send));
    await tester.pumpAndSettle();
    expect(popped, isTrue);
    expect(popResult, isTrue);
    expect(repo.inviteRequests, isEmpty);
  });

  testWidgets('the close control also returns true', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('btn-back-salon-team-task')));
    await tester.pumpAndSettle();
    expect(popResult, isTrue);
  });

  testWidgets('joined + sent (?s=12): «Уже в команді» and the invite strip', (
    tester,
  ) async {
    await pump(
      tester,
      invites: <SalonInvite>[
        _invite('i-1', '+380671234501'),
        _invite('i-2', '+380671234502', role: SalonStaffRole.admin),
      ],
      staff: const <SalonStaffMember>[
        SalonStaffMember(
          userId: 'm-1',
          masterId: 'm-1',
          role: SalonStaffRole.master,
          firstName: 'Олена',
          lastName: 'Т',
        ),
        SalonStaffMember(
          userId: 'm-2',
          masterId: 'm-2',
          role: SalonStaffRole.master,
          firstName: 'Ірина',
          lastName: 'К',
        ),
      ],
    );

    expect(find.text(_l10n.salonSetupTeamJoined(2)), findsOneWidget);
    expect(find.byKey(const Key('invite-strip')), findsOneWidget);
    expect(find.byKey(salonInviteRowKey('i-1')), findsOneWidget);
    expect(find.byKey(salonInviteRowKey('i-2')), findsOneWidget);
    expect(find.byKey(const Key('team-invites-empty')), findsNothing);
  });

  testWidgets('pending invites stack vertically, full width, with no '
      'horizontal scrollable inside the strip', (tester) async {
    await pump(
      tester,
      invites: <SalonInvite>[
        _invite('i-1', '+380671234501'),
        _invite('i-2', '+380671234502', role: SalonStaffRole.admin),
        _invite('i-3', '+380671234503'),
      ],
    );

    final Finder strip = find.byKey(const Key('invite-strip'));
    final Finder first = find.byKey(salonInviteRowKey('i-1'));
    final Finder second = find.byKey(salonInviteRowKey('i-2'));
    final Finder third = find.byKey(salonInviteRowKey('i-3'));
    for (final Finder f in <Finder>[strip, first, second, third]) {
      expect(f, findsOneWidget);
    }

    final Rect r1 = tester.getRect(first);
    final Rect r2 = tester.getRect(second);
    final Rect r3 = tester.getRect(third);
    expect(r2.top, greaterThan(r1.bottom - 0.01), reason: 'row 2 under row 1');
    expect(r3.top, greaterThan(r2.bottom - 0.01), reason: 'row 3 under row 2');
    expect(r2.left, r1.left, reason: 'same left x');
    expect(r3.left, r1.left, reason: 'same left x');
    expect(r1.width, tester.getRect(strip).width, reason: 'full-width rows');
    expect(
      find.descendant(of: strip, matching: find.byType(Scrollable)),
      findsNothing,
      reason: 'the strip is a plain Column, no nested scrollable',
    );
  });

  testWidgets('3 rows, one with a bad number (?s=13): the label counts the '
      'filled rows, the inline error blocks the send', (tester) async {
    await pump(tester);
    await addRows(tester, 2);
    await type(tester, 0, _typed[0]);
    await type(tester, 1, '111111111');
    await type(tester, 2, _typed[2]);
    expect(sendLabel(tester), _l10n.salonSetupTeamSend(3));

    await tapSend(tester);
    expect(find.byKey(const Key('team-row-1-error')), findsOneWidget);
    expect(find.text(_l10n.errPhoneNotUaMobile), findsOneWidget);
    expect(
      repo.inviteRequests,
      isEmpty,
      reason: 'a client error sends nothing',
    );
    expect(popped, isFalse);

    // Typing into the bad row clears its error.
    await type(tester, 1, _typed[1]);
    expect(find.byKey(const Key('team-row-1-error')), findsNothing);
  });

  testWidgets('a number repeated among the rows is flagged', (tester) async {
    await pump(tester);
    await addRows(tester, 1);
    await type(tester, 0, _typed[0]);
    await type(tester, 1, _typed[0]);
    await tapSend(tester);
    expect(find.text(_l10n.salonSetupTeamErrDuplicate), findsOneWidget);
    expect(repo.inviteRequests, isEmpty);
  });

  testWidgets('the role toggle picks «Адмін» per row', (tester) async {
    await pump(tester);
    await addRows(tester, 1);
    await type(tester, 0, _typed[0]);
    await type(tester, 1, _typed[1]);
    await tester.tap(find.byKey(const Key('team-row-1-role-admin')));
    await tester.pump();
    await tapSend(tester);
    expect(repo.inviteRequests.map((r) => r.role), <UserRole>[
      UserRole.salonMaster,
      UserRole.salonAdmin,
    ]);
  });

  testWidgets('R3/R5: at 1.3x a row stacks on two lines — no exception, no '
      'overlap, «Майстер» on one line, the phone hint fits one line', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester);

    expect(tester.takeException(), isNull);
    final Rect phone = tester.getRect(find.byKey(_phone(0)));
    final Rect toggle = tester.getRect(
      find.byKey(const Key('team-row-0-role')),
    );
    final Rect remove = tester.getRect(
      find.byKey(const Key('team-row-0-remove')),
    );
    expect(phone.overlaps(toggle), isFalse);
    expect(toggle.overlaps(remove), isFalse);
    expect(toggle.top, greaterThanOrEqualTo(phone.bottom));

    final Finder master = find.descendant(
      of: find.byKey(const Key('team-row-0-role-master')),
      matching: find.byType(Text),
    );
    final RenderParagraph label = tester.renderObject<RenderParagraph>(master);
    final TextPainter oneLine = TextPainter(
      text: TextSpan(
        text: _l10n.inviteStaffRoleMaster,
        style: tester.widget<Text>(master).style,
      ),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(1.3),
    )..layout();
    expect(label.size.height, lessThanOrEqualTo(oneLine.height + 0.5));

    final TextField field = tester.widget<TextField>(find.byKey(_phone(0)));
    final TextPainter hint = TextPainter(
      text: TextSpan(
        text: field.decoration!.hintText,
        style: field.decoration!.hintStyle,
      ),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(1.3),
      maxLines: 1,
    )..layout(maxWidth: phone.width - 2 * VelvetSpacing.sm);
    expect(hint.didExceedMaxLines, isFalse);
  });

  testWidgets('R5 + inline error at 1.3x: every row with an error line stays '
      'inside the list viewport (_kErrorLineH not clipped) and the send '
      'button is clear of it', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester);
    await addRows(tester, 2);
    // The LAST row carries an error: it is the one a missing allowance clips.
    await type(tester, 0, _typed[0]);
    await type(tester, 1, '222222222');
    await type(tester, 2, '333333333');
    await tapSend(tester);

    expect(tester.takeException(), isNull);
    final Finder err0 = find.byKey(const Key('team-row-1-error'));
    final Finder err1 = find.byKey(const Key('team-row-2-error'));
    expect(err0, findsOneWidget);
    expect(err1, findsOneWidget);

    final Rect list = tester.getRect(find.byKey(const Key('invite-rows')));
    final Rect row2 = tester.getRect(find.byKey(_phone(2)));
    expect(row2.bottom, lessThanOrEqualTo(list.bottom));
    for (final Finder f in <Finder>[err0, err1]) {
      final Rect e = tester.getRect(f);
      expect(e.bottom, lessThanOrEqualTo(list.bottom + 0.01));
      expect(e.top, greaterThanOrEqualTo(list.top));
    }
    // An error line never paints over the next row's phone well.
    final Rect e0 = tester.getRect(err0);
    final Rect row2b = tester.getRect(find.byKey(_phone(2)));
    expect(e0.overlaps(row2b), isFalse);
    expect(tester.getRect(err1).overlaps(row2), isFalse);
    expect(
      list.bottom,
      lessThanOrEqualTo(tester.getRect(find.byKey(_send)).top),
    );
  });

  testWidgets('remove drops a row; removing the last one only clears it', (
    tester,
  ) async {
    await pump(tester);
    await addRows(tester, 1);
    await type(tester, 0, _typed[0]);
    await type(tester, 1, _typed[1]);
    await tester.tap(find.byKey(const Key('team-row-0-remove')));
    await tester.pump();
    expect(find.byKey(_phone(1)), findsNothing);
    expect(
      tester.widget<TextField>(find.byKey(_phone(0))).controller!.text,
      isNotEmpty,
    );

    await tester.tap(find.byKey(const Key('team-row-0-remove')));
    await tester.pump();
    expect(find.byKey(_phone(0)), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(_phone(0))).controller!.text,
      isEmpty,
    );
    expect(sendLabel(tester), _l10n.salonSetupTeamDone);
  });

  testWidgets('«Додати ще» is gone at 10 rows and the cap line shows', (
    tester,
  ) async {
    await pump(tester);
    await addRows(tester, kMaxInviteRows - 1);
    expect(find.byKey(_addRow), findsNothing);
    expect(
      find.text(_l10n.salonSetupTeamMaxRows(kMaxInviteRows)),
      findsOneWidget,
    );
  });

  testWidgets('beyond 3 rows the rows area scrolls inside itself and keeps '
      'its height; the page does not grow', (tester) async {
    await pump(tester);
    final double h1 = tester
        .getSize(find.byKey(const Key('invite-rows')))
        .height;
    await addRows(tester, 2);
    final double h3 = tester
        .getSize(find.byKey(const Key('invite-rows')))
        .height;
    expect(h3, greaterThan(h1));

    await addRows(tester, 4);
    final Finder rows = find.byKey(const Key('invite-rows'));
    final double h7 = tester.getSize(rows).height;
    expect(h7, lessThan(h3 + 60), reason: 'capped at ~3.5 rows');
    final ScrollableState inner = tester.state<ScrollableState>(
      find.descendant(of: rows, matching: find.byType(Scrollable)).first,
    );
    expect(inner.position.maxScrollExtent, greaterThan(0));
    final ScrollableState page = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(
      page.position.maxScrollExtent,
      0,
      reason: 'rows scroll inside themselves; the page never scrolls',
    );
  });

  testWidgets('partial failure: sent rows move to «Очікують підтвердження», '
      'the already-registered row keeps its error', (tester) async {
    await pump(tester);
    repo.inviteErrorFor = (String phone) => phone == _wire(1)
        ? const PhoneIdentityFailure(
            code: PhoneIdentityErrorCode.phoneAlreadyRegistered,
          )
        : null;
    await addRows(tester, 2);
    for (int i = 0; i < 3; i++) {
      await type(tester, i, _typed[i]);
    }
    await tapSend(tester);

    expect(repo.inviteRequests, hasLength(3));
    // Rows 1 and 3 are now invites; row 2 stays alone with its error.
    expect(find.byKey(_phone(1)), findsNothing);
    expect(find.byKey(_phone(0)), findsOneWidget);
    expect(
      find.text(_l10n.inviteStaffErrorPhoneAlreadyRegistered),
      findsOneWidget,
    );
    expect(find.byKey(const Key('invite-strip')), findsOneWidget);
    expect(find.byType(SalonInviteRow), findsWidgets);
    expect(find.byKey(const Key('team-invites-empty')), findsNothing);
    expect(sendLabel(tester), _l10n.salonSetupTeamSend(1));
    expect(popped, isFalse, reason: 'the page stays open after a send');
  });

  testWidgets('INVITE_SMS_LIMIT stops the loop: the remaining rows keep the '
      'limit message', (tester) async {
    await pump(tester);
    repo.inviteErrorFor = (String phone) => phone == _wire(1)
        ? const PhoneIdentityFailure(
            code: PhoneIdentityErrorCode.inviteSmsLimit,
          )
        : null;
    await addRows(tester, 2);
    for (int i = 0; i < 3; i++) {
      await type(tester, i, _typed[i]);
    }
    await tapSend(tester);

    expect(repo.inviteRequests, hasLength(2), reason: 'row 3 is never sent');
    expect(find.text(_l10n.errInviteSmsLimit), findsNWidgets(2));
  });

  testWidgets('while sending the button is busy and disabled (no double '
      'send), rows are read-only, back is held', (tester) async {
    await pump(tester);
    final Completer<void> gate = Completer<void>();
    repo.inviteGateFor = (_) => gate.future;
    await type(tester, 0, _typed[0]);
    await tester.tap(find.byKey(_send));
    await tester.pump();

    final NeumorphicButton busy = tester.widget<NeumorphicButton>(
      find.byKey(_send),
    );
    expect(busy.loading, isTrue);
    expect(busy.onPressed, isNull);
    expect(tester.widget<TextField>(find.byKey(_phone(0))).enabled, isFalse);
    await tester.tap(find.byKey(_send), warnIfMissed: false);
    await tester.pump();
    expect(repo.inviteRequests, hasLength(1));

    // Back while sending is held (no pop, no crash).
    await tester.tap(find.byKey(const Key('btn-back-salon-team-task')));
    await tester.pump();
    expect(popped, isFalse);
    expect(find.byKey(_send), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(repo.inviteRequests, hasLength(1));
    expect(sendLabel(tester), _l10n.salonSetupTeamDone);
  });

  testWidgets('screen protection (SEC LOW — full invitee phones): held while '
      'mounted, released on dispose', (tester) async {
    final ScreenProtectionManager manager = ScreenProtectionManager();
    await pump(
      tester,
      extraOverrides: <Object>[
        screenProtectionProvider.overrideWithValue(manager),
      ],
    );
    expect(find.byType(SalonTeamTaskScreen), findsOneWidget);
    expect(manager.acquirerCount, 1);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(SalonTeamTaskScreen), findsNothing);
    expect(manager.acquirerCount, 0, reason: 'a popped page must not latch it');
  });

  testWidgets('didUpdateWidget: re-pumping the same State with another salon '
      'shows THAT salon\'s invites', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ValueNotifier<String> salonId = ValueNotifier<String>('salon-a');
    addTearDown(salonId.dispose);
    final _PerSalonRepo repo2 = _PerSalonRepo(
      salon: _salon,
      bySalon: <String, List<SalonInvite>>{
        'salon-a': <SalonInvite>[_invite('a-1', '+380671234501')],
        'salon-b': <SalonInvite>[_invite('b-1', '+380671234502')],
      },
    );
    final GoRouter r = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, _) => ValueListenableBuilder<String>(
            valueListenable: salonId,
            builder: (_, String id, _) => SalonTeamTaskScreen(salonId: id),
          ),
        ),
      ],
    );
    addTearDown(r.dispose);
    await tester.pumpRoutedApp(
      r,
      overrides: <Object>[
        authProvider.overrideWith(_Auth.new),
        salonRepositoryProvider.overrideWithValue(repo2),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byKey(salonInviteRowKey('a-1')), findsOneWidget);

    final State<StatefulWidget> before = tester.state(
      find.byType(SalonTeamTaskScreen),
    );
    salonId.value = 'salon-b';
    await tester.pumpAndSettle();
    expect(
      tester.state(find.byType(SalonTeamTaskScreen)),
      same(before),
      reason: 'the SAME State is re-pumped',
    );
    expect(find.byKey(salonInviteRowKey('b-1')), findsOneWidget);
    expect(find.byKey(salonInviteRowKey('a-1')), findsNothing);
  });

  testWidgets('rebuild scope: typing rebuilds the rows area but NOT the joined '
      'line or the sent strip; an invites change DOES rebuild the strip', (
    tester,
  ) async {
    await pump(tester, invites: <SalonInvite>[_invite('i-1', '+380671234501')]);
    final List<String> rebuilt = <String>[];
    debugOnRebuildDirtyWidget = (Element e, bool builtOnce) =>
        rebuilt.add(e.widget.runtimeType.toString());
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    rebuilt.clear();
    await type(tester, 0, _typed[0]);
    expect(rebuilt, contains('_RowsArea'), reason: 'positive control');
    expect(rebuilt, isNot(contains('_JoinedLine')));
    expect(rebuilt, isNot(contains('_SentInvites')));

    // The strip is not frozen: a history change rebuilds it.
    repo.salonInvites.add(_invite('i-2', '+380671234502'));
    rebuilt.clear();
    ProviderScope.containerOf(
      tester.element(find.byType(SalonTeamTaskScreen)),
    ).invalidate(salonInvitesProvider(_kSalonId));
    await tester.pumpAndSettle();
    expect(rebuilt, contains('_SentInvites'));
    expect(find.byKey(salonInviteRowKey('i-2')), findsOneWidget);
  });
}
