// M623 (D4/D8) — the four client-note routes live under `/master/…`, so the
// existing prefix gate must bounce every non-INDEPENDENT_MASTER role. A role
// that never lands on the screen never reaches the repository.
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/routing/auth_redirect.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final List<String> paths = <String>[
    RouteNames.masterClientNotesUser('11111111-1111-4111-8111-111111111111'),
    RouteNames.masterClientNotesGuest('11111111-1111-4111-8111-111111111111'),
    RouteNames.masterBookingNote('11111111-1111-4111-8111-111111111111'),
    RouteNames.masterBookingNoteEdit('11111111-1111-4111-8111-111111111111'),
  ];

  test('route builders produce the D8 paths', () {
    expect(
      paths[0],
      endsWith('/user/11111111-1111-4111-8111-111111111111/notes'),
    );
    expect(paths[1], contains('/guest/'));
    expect(paths[2], endsWith('/note'));
    expect(paths[3], endsWith('/note/edit'));
    for (final String p in paths) {
      expect(p, startsWith('/master/'));
    }
  });

  for (final UserRole role in UserRole.values) {
    if (role == UserRole.independentMaster) continue;
    for (final String p in paths) {
      test('${role.name} is bounced from $p', () {
        final String? r = authRedirectForLocation(_session(role), p);
        expect(r, isNotNull);
        expect(r, isNot(startsWith('/master/')));
      });
    }
  }

  for (final String p in paths) {
    test('independent master passes $p', () {
      expect(
        authRedirectForLocation(_session(UserRole.independentMaster), p),
        isNull,
      );
    });
  }
}

AsyncValue<AuthSession> _session(UserRole role) => AsyncData<AuthSession>(
  AuthSession.authenticated(
    user: User(id: 'u1', email: 'u@b.c', role: role),
    accessToken: 't',
  ),
);
