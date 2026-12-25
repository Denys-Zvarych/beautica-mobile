// Phase 694 (D3) — what an unfilled edit page shows.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/section_load_scaffold.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

void main() {
  late int backs;
  late int retries;

  Future<void> pump(WidgetTester tester, AsyncValue<Object?> state) async {
    backs = 0;
    retries = 0;
    await tester.pumpApp(
      SectionLoadScaffold(
        title: 'T',
        backKey: const Key('back'),
        backSemanticLabel: 'back',
        onBack: () => backs++,
        state: state,
        onRetry: () => retries++,
      ),
    );
  }

  /// An error that still carries the old value, as a failed reload does.
  Future<AsyncValue<Object?>> failedWithOldValue() async {
    final ProviderContainer container = ProviderContainer(
      retry: (_, _) => null,
    );
    bool fail = false;
    final FutureProvider<int> p = FutureProvider<int>((_) async {
      if (fail) throw const NetworkFailure();
      return 1;
    });
    container.listen(p, (_, _) {});
    await container.read(p.future);
    fail = true;
    container.invalidate(p);
    await expectLater(container.read(p.future), throwsA(isA<NetworkFailure>()));
    final AsyncValue<Object?> state = container.read(p);
    container.dispose();
    return state;
  }

  Future<void> expectSpinner(WidgetTester tester) async {
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(ErrorState), findsNothing);
    expect(find.text('T'), findsOneWidget);
    await tester.tap(find.byKey(const Key('back')));
    expect(backs, 1);
  }

  testWidgets('loading: spinner, title and back', (tester) async {
    await pump(tester, const AsyncLoading<Object?>());
    await expectSpinner(tester);
    expect(
      tester.getCenter(find.byType(CircularProgressIndicator)).dy,
      greaterThan(200),
      reason: 'centred in the body, not under the title bar',
    );
  });

  testWidgets('a retry in flight (error + loading): spinner', (tester) async {
    final ProviderContainer container = ProviderContainer(
      retry: (_, _) => const Duration(minutes: 1),
    );
    addTearDown(container.dispose);
    final FutureProvider<int> p = FutureProvider<int>(
      (_) async => throw const NetworkFailure(),
    );
    AsyncValue<int>? seen;
    container.listen(p, (_, AsyncValue<int> next) => seen = next);
    await tester.pump();
    expect(seen!.hasError && seen!.isLoading, isTrue, reason: '$seen');
    await pump(tester, seen!);
    await expectSpinner(tester);
    container.dispose();
  });

  testWidgets('a settled error: ErrorState with retry and back', (
    tester,
  ) async {
    await pump(
      tester,
      const AsyncError<Object?>(NetworkFailure(), StackTrace.empty),
    );
    expect(find.byType(ErrorState), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.byType(FilledButton));
    expect(retries, 1);
    await tester.tap(find.byKey(const Key('back')));
    expect(backs, 1);
  });

  testWidgets('an error with an old value is still an error', (tester) async {
    final AsyncValue<Object?> state = (await tester.runAsync(
      failedWithOldValue,
    ))!;
    expect(state.hasValue && state.hasError && !state.isLoading, isTrue);
    await pump(tester, state);
    expect(find.byType(ErrorState), findsOneWidget);
  });

  testWidgets('not a Failure becomes UnknownFailure', (tester) async {
    await pump(tester, AsyncError<Object?>(StateError('x'), StackTrace.empty));
    expect(
      tester.widget<ErrorState>(find.byType(ErrorState)).failure,
      isA<UnknownFailure>(),
    );
  });
}
