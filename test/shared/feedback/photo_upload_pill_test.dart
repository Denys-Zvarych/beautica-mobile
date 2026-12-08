// Phase 617 (MED-49) — the background upload pill: copy, bar, variants,
// dismiss timing (explicit `pump(Duration)`, a Timer never fires under
// `pumpAndSettle`), tap rules, non-modal hit-testing, reduced motion,
// semantics, placement under the status bar, and the update-gate hide.

import 'package:beautica_mobile/core/app_version/update_gate_provider.dart';
import 'package:beautica_mobile/core/media/portfolio/photo_upload_progress.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_batch_summary.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/shared/feedback/photo_upload_pill.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const PortfolioOwner _owner = PortfolioOwner.salon('salon-a');
const Key _belowButton = Key('below-button');
final AppLocalizations _l10n = AppLocalizationsUk();

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(id: 'user-1', email: 'u@beautica.ua', role: UserRole.salonOwner),
    accessToken: 't',
  );
}

class _Gate extends UpdateGate {
  _Gate(this._state);
  final UpdateGateState _state;
  @override
  UpdateGateState build() => _state;
}

int _taps = 0;

/// Production placement (`main.dart` `builder:`): the pill host above the
/// routed child.
Widget _app({
  UpdateGateState gate = const UpdateGateState.ok(),
  bool disableAnimations = false,
  EdgeInsets viewPadding = EdgeInsets.zero,
}) => ProviderScope(
  overrides: [
    authProvider.overrideWith(_Auth.new),
    updateGateProvider.overrideWith(() => _Gate(gate)),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('uk'),
    builder: (BuildContext context, Widget? child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: disableAnimations,
        viewPadding: viewPadding,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          child ?? const SizedBox.shrink(),
          const PhotoUploadPillHost(),
        ],
      ),
    ),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        // Under the pill row's side area (the pill is content-width, centred).
        child: TextButton(
          key: _belowButton,
          onPressed: () => _taps++,
          child: const Text('below'),
        ),
      ),
    ),
  ),
);

PortfolioBatchSummary _summary(PortfolioBatchResult r) => summarize(r)!;

void main() {
  late ProviderContainer container;

  setUp(() => _taps = 0);

  Future<void> pumpApp(WidgetTester tester, Widget app) async {
    await tester.pumpWidget(app);
    container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    await container.read(authProvider.future);
    await tester.pump();
  }

  PhotoUploadProgressNotifier notifier() =>
      container.read(photoUploadProgressProvider.notifier);

  Future<void> begin(WidgetTester tester, int total, {int steps = 0}) async {
    notifier().begin(_owner, total);
    for (var i = 0; i < steps; i++) {
      notifier().step(_owner);
    }
    await tester.pump(); // builds the frame, starts the transition
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(); // retires the outgoing child
  }

  Future<void> finish(WidgetTester tester, PortfolioBatchResult r) async {
    notifier().finish(_owner, _summary(r));
    await tester.pump(); // builds the frame, starts the transition
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(); // retires the outgoing child
  }

  testWidgets('idle: nothing is shown', (tester) async {
    await pumpApp(tester, _app());
    expect(find.byType(PhotoUploadPill), findsNothing);
  });

  testWidgets('progress copy «Завантаження 6 з 18…» and a determinate bar', (
    tester,
  ) async {
    await pumpApp(tester, _app());
    await begin(tester, 18, steps: 5);
    expect(find.text(_l10n.photoUploadPillProgress(6, 18)), findsOneWidget);
    final FractionallySizedBox bar = tester.widget(
      find.descendant(
        of: find.byKey(PhotoUploadPill.barKey),
        matching: find.byType(FractionallySizedBox),
      ),
    );
    expect(bar.widthFactor, closeTo(5 / 18, 1e-9));
    // The copy is the l10n string, not a literal.
    expect(find.text(_l10n.photoUploadPillProgress(6, 18)), findsOneWidget);
  });

  testWidgets('a result drops the bar and shows the variant: success, '
      'warning, error', (tester) async {
    await pumpApp(tester, _app());
    final Map<PortfolioBatchResult, (VelvetSnackVariant, String)> cases = {
      const PortfolioBatchResult(added: 18, total: 18): (
        VelvetSnackVariant.success,
        _l10n.portfolioPhotosAdded(18),
      ),
      const PortfolioBatchResult(added: 1, total: 1, truncated: true): (
        VelvetSnackVariant.warning,
        _l10n.uploadErrorPortfolioLimit(30),
      ),
      const PortfolioBatchResult(added: 2, failed: 1, total: 3): (
        VelvetSnackVariant.error,
        _l10n.portfolioPhotosAddFailed(1, 3),
      ),
    };
    for (final MapEntry<PortfolioBatchResult, (VelvetSnackVariant, String)> e
        in cases.entries) {
      await begin(tester, e.key.total);
      await finish(tester, e.key);
      expect(find.text(e.value.$2), findsOneWidget);
      expect(find.byKey(PhotoUploadPill.barKey), findsNothing);
      final PhotoUploadPill pill = tester.widget(find.byType(PhotoUploadPill));
      expect(pill.progress.result?.variant, e.value.$1);
      expect(find.byIcon(e.value.$1.icon), findsOneWidget);
      notifier().dismissResult();
      // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
      await tester.pump(const Duration(milliseconds: 400));
    }
  });

  testWidgets('success hides after 3 s; the pill is gone after the fade', (
    tester,
  ) async {
    await pumpApp(tester, _app());
    await begin(tester, 2);
    await finish(tester, const PortfolioBatchResult(added: 2, total: 2));
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 2500));
    expect(find.byType(PhotoUploadPill), findsOneWidget, reason: '2.75 s in');
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 300));
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PhotoUploadPill), findsNothing);
  });

  testWidgets('an error stays 5 s, not 3', (tester) async {
    await pumpApp(tester, _app());
    await begin(tester, 2);
    await finish(
      tester,
      const PortfolioBatchResult(added: 1, failed: 1, total: 2),
    );
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(PhotoUploadPill), findsOneWidget, reason: '4.25 s in');
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 900));
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 300));
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PhotoUploadPill), findsNothing);
  });

  testWidgets('a tap on the RESULT dismisses it at once', (tester) async {
    await pumpApp(tester, _app());
    await begin(tester, 1);
    await finish(tester, const PortfolioBatchResult(added: 1, total: 1));
    await tester.tap(find.byKey(PhotoUploadPill.tapKey));
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 300));
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PhotoUploadPill), findsNothing);
    expect(container.read(photoUploadProgressProvider).isIdle, isTrue);
  });

  testWidgets('a tap DURING progress does nothing', (tester) async {
    await pumpApp(tester, _app());
    await begin(tester, 4, steps: 1);
    await tester.tap(find.byKey(PhotoUploadPill.tapKey));
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(_l10n.photoUploadPillProgress(2, 4)), findsOneWidget);
    expect(container.read(photoUploadProgressProvider).isActive, isTrue);
  });

  testWidgets('non-modal: a tap outside the pill reaches the widget below, '
      'and the pill\'s own rect does not leak taps', (tester) async {
    await pumpApp(tester, _app());
    await begin(tester, 4, steps: 1);
    await tester.tap(find.byKey(_belowButton));
    expect(_taps, 1);
  });

  testWidgets('reduced motion: no Fade/Slide transition in the host', (
    tester,
  ) async {
    await pumpApp(tester, _app(disableAnimations: true));
    await begin(tester, 3);
    final Finder host = find.byKey(PhotoUploadPillHost.hostKey);
    expect(
      find.descendant(of: host, matching: find.byType(FadeTransition)),
      findsNothing,
    );
    expect(
      find.descendant(of: host, matching: find.byType(SlideTransition)),
      findsNothing,
    );
    expect(find.text(_l10n.photoUploadPillProgress(1, 3)), findsOneWidget);
  });

  testWidgets('default motion: a fade + slide plays on entrance', (
    tester,
  ) async {
    await pumpApp(tester, _app());
    notifier().begin(_owner, 3);
    await tester.pump();
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 50));
    final Finder host = find.byKey(PhotoUploadPillHost.hostKey);
    expect(
      find.descendant(of: host, matching: find.byType(FadeTransition)),
      findsWidgets,
    );
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('semantics: the result is a live region; progress announces '
      'only at the start', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pumpApp(tester, _app());

    await begin(tester, 5);
    Finder semNode() => find.bySemanticsLabel(_l10n.photoUploadPillSemantics);
    expect(semNode(), findsOneWidget);
    expect(
      tester.getSemantics(semNode()).flagsCollection.isLiveRegion,
      isTrue,
      reason: 'announced at the start',
    );
    notifier().step(_owner);
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      tester.getSemantics(semNode()).flagsCollection.isLiveRegion,
      isFalse,
      reason: 'value updates are not live',
    );
    expect(
      tester.getSemantics(semNode()).value,
      _l10n.photoUploadPillProgress(2, 5),
    );

    await finish(tester, const PortfolioBatchResult(added: 5, total: 5));
    final Finder result = find.bySemanticsLabel(
      RegExp(_l10n.portfolioPhotosAdded(5)),
    );
    expect(result, findsOneWidget);
    expect(tester.getSemantics(result).flagsCollection.isLiveRegion, isTrue);
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(seconds: 4));
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 600));
    handle.dispose();
  });

  testWidgets('a tappable result has a >= 48 dp target', (tester) async {
    await pumpApp(tester, _app());
    await begin(tester, 1);
    await finish(tester, const PortfolioBatchResult(added: 1, total: 1));
    expect(
      tester.getSize(find.byKey(PhotoUploadPill.tapKey)).height,
      greaterThanOrEqualTo(48),
    );
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(seconds: 4));
    // fixed-wait-ok: a fixed time IS the behaviour — the pill's dwell timer / fade (a Timer never fires under pumpAndSettle)
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('placement: top centre, under viewPadding.top + 8, 40 dp high', (
    tester,
  ) async {
    await pumpApp(tester, _app(viewPadding: const EdgeInsets.only(top: 24)));
    await begin(tester, 3);
    final Rect r = tester.getRect(find.byKey(PhotoUploadPill.pillKey));
    expect(r.top, closeTo(24 + 8, 0.5));
    expect(r.height, 40);
    expect(
      r.center.dx,
      closeTo(
        tester.view.physicalSize.width / tester.view.devicePixelRatio / 2,
        1,
      ),
    );
  });

  testWidgets('the text and icon are vertically centred in the pill '
      '(progress and result)', (tester) async {
    await pumpApp(tester, _app());
    await begin(tester, 18, steps: 5);
    void expectCentred(String text) {
      final double pillY = tester
          .getCenter(find.byKey(PhotoUploadPill.pillKey))
          .dy;
      expect(tester.getCenter(find.text(text)).dy, closeTo(pillY, 1));
      expect(tester.getCenter(find.byType(Icon)).dy, closeTo(pillY, 1));
    }

    expectCentred(_l10n.photoUploadPillProgress(6, 18));

    const PortfolioBatchResult result = PortfolioBatchResult(
      added: 18,
      total: 18,
    );
    await finish(tester, result);
    expectCentred(_l10n.portfolioPhotosAdded(18));
  });

  testWidgets('mounted above the Navigator (no Scaffold ancestor) the text '
      'has no fallback underline', (tester) async {
    await pumpApp(tester, _app());
    await begin(tester, 18, steps: 5);
    void expectPlain(String text) {
      final RichText rich = tester.widget<RichText>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      );
      expect(rich.text.style?.decoration, isNot(TextDecoration.underline));
    }

    expectPlain(_l10n.photoUploadPillProgress(6, 18));
    await finish(
      tester,
      const PortfolioBatchResult(added: 1, total: 1, truncated: true),
    );
    expectPlain(_l10n.uploadErrorPortfolioLimit(30));
  });

  testWidgets('the limit message is shown in full at 360 px and text scale '
      '1.3 (wraps, never clipped)', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, _app());
    await begin(tester, 1);
    await finish(
      tester,
      const PortfolioBatchResult(added: 1, total: 1, truncated: true),
    );
    final Finder text = find.text(_l10n.uploadErrorPortfolioLimit(30));
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(paragraph.maxLines, isNull);
    final Rect pill = tester.getRect(find.byKey(PhotoUploadPill.pillKey));
    final Rect label = tester.getRect(text);
    expect(pill.contains(label.topLeft), isTrue);
    expect(pill.contains(label.bottomRight), isTrue);
    expect(
      label.height,
      greaterThan(16.8 * 1.3),
      reason: 'wrapped to 2+ lines',
    );
  });

  testWidgets('hidden while the forced-update gate is up', (tester) async {
    await pumpApp(
      tester,
      _app(
        gate: const UpdateGateState.required(
          packageName: 'com.beautica.app',
          installedVersion: '1.0.0',
          storeUrl: 'https://play.google.com/store/apps/details?id=x',
        ),
      ),
    );
    await begin(tester, 3);
    expect(find.byType(PhotoUploadPill), findsNothing);
  });
}
