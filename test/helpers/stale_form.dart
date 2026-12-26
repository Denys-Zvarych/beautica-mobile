// Phase 694 — the shared harness for «an edit form never fills from stale data».
//
// The form is opened over a home page while the test keeps a live listener on
// the provider, so the provider can be reloaded (and the answer held) before
// the form exists, exactly as after a save.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'pump_app.dart';
import 'velvet_snack_matchers.dart';

/// A repository read the test can hold, then answer or fail.
final class HeldRead<T> {
  HeldRead(this.value);

  T value;
  int calls = 0;
  Completer<T>? _gate;

  void hold() => _gate = Completer<T>();

  void release(T next) {
    value = next;
    _gate!.complete(next);
    _gate = null;
  }

  /// The held answer fails, asynchronously.
  void fail(Object error) {
    _gate!.completeError(error);
    _gate = null;
  }

  Future<T> call() {
    calls++;
    return _gate?.future ?? Future<T>.value(value);
  }
}

/// One edit form under test.
final class StaleForm {
  StaleForm(
    this.tester, {
    required this.form,
    required this.provider,
    required this.overrides,
    this.transitions = false,
  });

  /// The form route animates in and out (default: none).
  final bool transitions;

  final WidgetTester tester;
  final Widget Function() form;

  /// The load the form waits for.
  final ProviderListenable<AsyncValue<Object?>> provider;
  final List<Object> overrides;

  late final GoRouter router;
  late final ProviderContainer container;

  static const Key home = Key('stale-home');

  AsyncValue<Object?> get state => container.read(provider);

  Future<void> start() async {
    tester.view
      ..physicalSize = const Size(800, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Page<void> page(Widget child) => NoTransitionPage<void>(child: child);
    router = GoRouter(
      initialLocation: '/',
      // Whatever a save navigates to is a stub.
      errorPageBuilder: (_, _) => page(const Scaffold(key: home)),
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          pageBuilder: (_, _) => page(
            Consumer(
              builder: (BuildContext context, WidgetRef ref, _) {
                ref.watch(authProvider);
                return const Scaffold(key: home);
              },
            ),
          ),
        ),
        GoRoute(
          path: '/form',
          pageBuilder: (_, _) =>
              transitions ? MaterialPage<void>(child: form()) : page(form()),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpRoutedApp(
      router,
      overrides: overrides,
      // Settled errors at once.
      retry: (_, _) => null,
    );
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(tester.element(find.byKey(home)));
    final ProviderSubscription<AsyncValue<Object?>> sub = container.listen(
      provider,
      (_, _) {},
    );
    addTearDown(sub.close);
    await tester.pumpAndSettle();
  }

  /// Pushes the form. A spinner never settles, so only frames are pumped then.
  Future<void> open({bool settle = true}) async {
    unawaited(router.push('/form'));
    await frames();
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> frames() async {
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  /// The precondition of the held-reload case: an old value, still loading.
  void expectReloading() {
    final AsyncValue<Object?> s = state;
    expect(s.hasValue && s.isLoading, isTrue, reason: 'precondition: $s');
  }

  /// The precondition of the failed-reload case.
  void expectFailedWithOldValue() {
    final AsyncValue<Object?> s = state;
    expect(
      s.hasValue && s.hasError && !s.isLoading,
      isTrue,
      reason: 'precondition: $s',
    );
  }

  void expectSpinnerWithBack(Finder back) {
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(back, findsOneWidget);
    expect(find.byType(ErrorState), findsNothing);
  }

  Finder field(String key) => find.descendant(
    of: find.byKey(Key(key)),
    matching: find.byType(EditableText),
  );

  String text(String key) =>
      tester.widget<EditableText>(field(key)).controller.text;

  Future<void> type(String key, String value) async {
    await tester.enterText(field(key), value);
    await tester.pump();
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await frames();
  }

  Future<void> retry() async {
    await tap(
      find.descendant(
        of: find.byType(ErrorState),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Fails the held reload with a settled error.
  Future<void> failHeld<T>(HeldRead<T> read) async {
    // Reading flushes the rebuild, so the held answer has its listener.
    expectReloading();
    read.fail(const NetworkFailure());
    await tester.pumpAndSettle();
  }

  /// Lets a save's snack leave.
  Future<void> drainSnack() => pumpPastVelvetSnack(tester);
}
