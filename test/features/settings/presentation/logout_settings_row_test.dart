// M685 U5 — the shared «Вийти» row: spinner bound to `loading`, no spinner on a
// cancelled consent, one logout on a double tap.

import 'dart:async';

import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/settings/presentation/logout_settings_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/pump_app.dart';

class _BlockingAuth extends AuthNotifier {
  int logoutCalls = 0;

  @override
  Future<AuthSession> build() async => const AuthSession.unauthenticated();

  @override
  Future<void> logout() async {
    logoutCalls++;
    await Completer<void>().future;
  }
}

void main() {
  late ValueNotifier<bool> inFlight;
  late ValueNotifier<bool> loading;
  late _BlockingAuth auth;

  final Finder row = find.byKey(const Key('row-logout'));
  final Finder spinner = find.descendant(
    of: row,
    matching: find.byType(CircularProgressIndicator),
  );

  Future<void> pump(WidgetTester tester) async {
    inFlight = ValueNotifier<bool>(false);
    loading = ValueNotifier<bool>(false);
    auth = _BlockingAuth();
    addTearDown(inFlight.dispose);
    addTearDown(loading.dispose);
    final GoRouter router = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: LogoutSettingsRow(inFlight: inFlight, loading: loading),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[authProvider.overrideWith(() => auth)],
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the spinner follows `loading`', (tester) async {
    await pump(tester);
    expect(spinner, findsNothing);
    loading.value = true;
    await tester.pump();
    expect(spinner, findsOneWidget);
    loading.value = false;
    await tester.pump();
    expect(spinner, findsNothing);
  });

  testWidgets('cancelling the consent shows no spinner', (tester) async {
    await pump(tester);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-logout-cancel')));
    await tester.pumpAndSettle();
    expect(spinner, findsNothing);
    expect(auth.logoutCalls, 0);
    expect(inFlight.value, isFalse);
  });

  testWidgets('a double tap logs out once', (tester) async {
    await pump(tester);
    await tester.tap(row);
    await tester.tap(row, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('btn-logout-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn-logout-confirm')));
    // fixed-wait-ok: the spinner never settles; advance past the dialog exit.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(row, warnIfMissed: false);
    // fixed-wait-ok: advances past a transition while a spinner never settles.
    await tester.pump(const Duration(milliseconds: 100));
    expect(auth.logoutCalls, 1);
  });
}
