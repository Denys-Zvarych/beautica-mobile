// M690 (D9) — the `RouteNames.changePassword` builder: which identifier the
// code is verified with, and which email the copy may name.
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/reset_otp_verification_screen.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/authed_router_harness.dart';
import '../helpers/fakes/fake_auth_repository.dart';

const String _p = '+380671234567';
const String _r = 'x@privaterelay.appleid.com';
const String _y = 'y@gmail.com';
const String _x = 'x@b.ua';

User _user({
  String? email,
  String? phone,
  bool? verified,
  EmailManagedBy by = EmailManagedBy.none,
}) => User(
  id: 'u-1',
  role: UserRole.client,
  email: email,
  phoneNumber: phone,
  phoneVerified: verified,
  emailManagedBy: by,
);

void main() {
  for (final (String name, User user, String identifier, String? shown)
      in <(String, User, String, String?)>[
        (
          'Apple-managed, verified phone',
          _user(email: _r, phone: _p, verified: true, by: EmailManagedBy.apple),
          _p,
          null,
        ),
        (
          'Google-managed, verified phone',
          _user(
            email: _y,
            phone: _p,
            verified: true,
            by: EmailManagedBy.google,
          ),
          _p,
          _y,
        ),
        (
          'own email, verified phone',
          _user(email: _x, phone: _p, verified: true),
          _p,
          _x,
        ),
        (
          'phone not verified',
          _user(email: _x, phone: _p, verified: false),
          _x,
          _x,
        ),
        ('phone verification unknown', _user(email: _x, phone: _p), _x, _x),
        (
          'no email, verified phone',
          _user(phone: _p, verified: true),
          _p,
          null,
        ),
        ('no email, no phone', _user(), '', null),
        ('no email, unverified phone', _user(phone: _p), _p, null),
      ]) {
    testWidgets('$name → identifier "$identifier", copy email $shown', (
      WidgetTester tester,
    ) async {
      final GoRouter router = await pumpAuthedRouter(
        tester,
        SettableAuthNotifier(user),
      );
      router.push<void>(RouteNames.changePassword).ignore();
      await settleRouter(tester);

      final ResetOtpVerificationScreen screen = tester.widget(
        find.byType(ResetOtpVerificationScreen),
      );
      expect(screen.displayEmail, shown);
      final FakeAuthRepository repo =
          ProviderScope.containerOf(
                tester.element(find.byType(ResetOtpVerificationScreen)),
              ).read(authRepositoryProvider)
              as FakeAuthRepository;
      await screen.onVerify('123456');
      expect(repo.verifyPasswordResetOtpCalls.single.email, identifier);
    });
  }
}
