// M679 (R-c) — the promoted phone row of «Вхід і безпека» → «Контакти».
//
// Assertions MOVED here from the retired `client_contacts_edit_screen_test.dart`
// (M517 phone-change group: a non-UA number is refused inline, a new number goes
// SMS → code + current password, backing out saves nothing; the SALON_ADMIN
// reuse's salon-scoped refresh via `invalidateOwnIdentity`).
//
// Finders use Keys (M2). Layer: Widget.

import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/contact_verify_args.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/auth/presentation/contact_verify_screen.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/settings/presentation/widgets/contact_phone_row.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/fakes/fake_auth_repository.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/velvet_snack_matchers.dart';

const String _kSalonId = 'salon-probe-1';
const String _kOtherSalonId = 'salon-other-1';

const User _user = User(
  id: 'user-1',
  email: 'client@beautica.ua',
  role: UserRole.salonAdmin,
  firstName: 'Олена',
  lastName: 'Ковальчук',
  phoneNumber: '+380501234567',
  salonId: _kSalonId,
);

class _StubAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _user, accessToken: 'test-token');
}

class _CountingSalon extends SalonManagementProfile {
  static int builds = 0;
  static int otherBuilds = 0;

  @override
  Future<SalonManagementProfileData> build(String salonId) async {
    if (salonId == _kSalonId) {
      builds++;
    } else {
      otherBuilds++;
    }
    return (Salon(id: salonId, name: 'Probe'), const <SalonStaffMember>[]);
  }
}

class _Host extends ConsumerWidget {
  const _Host();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Two warm salon family elements: only the caller's own may rebuild.
    ref.watch(salonManagementProfileProvider(_kSalonId));
    ref.watch(salonManagementProfileProvider(_kOtherSalonId));
    return const Scaffold(body: ContactPhoneRow());
  }
}

Finder _field() => find.byKey(const Key('field-phone'));

void main() {
  late FakeAuthRepository auth;

  setUp(() {
    auth = FakeAuthRepository();
    _CountingSalon.builds = 0;
    _CountingSalon.otherBuilds = 0;
  });

  GoRouter router() => GoRouter(
    initialLocation: RouteNames.settingsSignInMethods,
    routes: <RouteBase>[
      GoRoute(
        path: RouteNames.settingsSignInMethods,
        builder: (_, _) => const _Host(),
      ),
      GoRoute(
        path: RouteNames.phoneChangeVerify,
        builder: (_, state) =>
            ContactVerifyScreen(args: state.extra! as ContactVerifyArgs),
      ),
    ],
  );

  Future<void> open(WidgetTester tester) async {
    await tester.pumpRoutedApp(
      router(),
      overrides: <Object>[
        authProvider.overrideWith(_StubAuthNotifier.new),
        authRepositoryProvider.overrideWithValue(auth),
        salonManagementProfileProvider.overrideWith2((_) => _CountingSalon()),
      ],
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('row-contact-phone')));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String typed) async {
    await tester.enterText(_field(), typed);
    await tester.pump();
    await tester.tap(find.byKey(const Key('btn-phone-change-submit')));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the verified phone in the UA mask as the row value', (
    tester,
  ) async {
    await open(tester);

    expect(find.byKey(const Key('row-contact-phone')), findsOneWidget);
    expect(find.text('+380 50 123 45 67'), findsOneWidget);
  });

  testWidgets('the sheet carries the current-number helper', (tester) async {
    await open(tester);
    await openSheet(tester);
    final AppLocalizations l10n = AppLocalizations.of(tester.element(_field()));

    expect(
      find.text(l10n.contactsPhoneChangeHelper('+380 50 123 45 67')),
      findsOneWidget,
    );
  });

  testWidgets('a non-UA number is refused inline: no SMS', (tester) async {
    await open(tester);
    await openSheet(tester);
    final AppLocalizations l10n = AppLocalizations.of(tester.element(_field()));

    await submit(tester, '044 123 45 67');

    expect(find.text(l10n.errPhoneNotUaMobile), findsOneWidget);
    expect(auth.sendPhoneCodeCalls, isEmpty);
  });

  testWidgets('an empty number is refused inline: no SMS', (tester) async {
    await open(tester);
    await openSheet(tester);
    final AppLocalizations l10n = AppLocalizations.of(tester.element(_field()));

    await tester.tap(find.byKey(const Key('btn-phone-change-submit')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.errPhoneRequired), findsOneWidget);
    expect(auth.sendPhoneCodeCalls, isEmpty);
  });

  testWidgets(
    'the same number (re-spelled) sends no SMS and closes the sheet',
    (tester) async {
      await open(tester);
      await openSheet(tester);

      await submit(tester, '050 123 45 67');

      expect(auth.sendPhoneCodeCalls, isEmpty);
      expect(_field(), findsNothing);
    },
  );

  testWidgets('a new number: SMS → code + current password → sheet closes, '
      'only the caller\'s own salon family element refreshes', (tester) async {
    await open(tester);
    final int ownBefore = _CountingSalon.builds;
    final int otherBefore = _CountingSalon.otherBuilds;
    await openSheet(tester);

    await submit(tester, '067 000 11 22');

    expect(auth.sendPhoneCodeCalls, <String>['+380670001122']);
    expect(
      find.byKey(const ValueKey<String>('phone_code_current_password')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('phone_code_input')),
      '123456',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('phone_code_current_password')),
      'Secret1',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('phone_code_submit')));
    await pumpVelvetSnackIn(tester);

    expect(auth.verifyPhoneCodeCalls.single.phone, '+380670001122');
    expect(auth.verifyPhoneCodeCalls.single.currentPassword, 'Secret1');
    expect(_field(), findsNothing);
    expect(auth.meCallCount, greaterThan(0), reason: 'the session refreshes');
    expect(_CountingSalon.builds, ownBefore + 1);
    expect(_CountingSalon.otherBuilds, otherBefore);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('backing out of the code step keeps the sheet, saves nothing', (
    tester,
  ) async {
    await open(tester);
    await openSheet(tester);

    await submit(tester, '067 000 11 22');
    await tester.tap(find.byKey(const ValueKey<String>('auth_scaffold_back')));
    await tester.pumpAndSettle();

    expect(_field(), findsOneWidget);
    expect(auth.verifyPhoneCodeCalls, isEmpty);
  });

  testWidgets('694 — the sheet closed before the change finishes: the '
      'identity still reloads', (tester) async {
    await open(tester);
    final int before = _CountingSalon.builds;
    await openSheet(tester);
    await submit(tester, '067 000 11 22');
    // The sheet goes while the code page is on top.
    final BuildContext sheet = tester.element(
      find.byType(ContactPhoneChangeSheet, skipOffstage: false),
    );
    Navigator.of(sheet, rootNavigator: true).removeRoute(ModalRoute.of(sheet)!);
    await tester.pumpAndSettle();
    expect(
      find.byType(ContactPhoneChangeSheet, skipOffstage: false),
      findsNothing,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('phone_code_input')),
      '123456',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('phone_code_current_password')),
      'Secret1',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('phone_code_submit')));
    await pumpVelvetSnackIn(tester);

    expect(auth.verifyPhoneCodeCalls, hasLength(1));
    expect(_CountingSalon.builds, before + 1);
    expect(tester.takeException(), isNull);
    await pumpPastVelvetSnack(tester);
  });
}
