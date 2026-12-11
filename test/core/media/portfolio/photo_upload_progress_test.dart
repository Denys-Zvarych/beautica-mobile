// Phase 617 (D3, MED-49/50, MED-E13) — the pill's read model: begin / step /
// finish counts, the `current` clamp, two owners summed into one pill, worst
// variant wins, a sign-out resets to idle with no result, cancel shows no
// result.

import 'package:beautica_mobile/core/media/portfolio/photo_upload_progress.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_batch_summary.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const PortfolioOwner _a = PortfolioOwner.salon('salon-a');
const PortfolioOwner _b = PortfolioOwner.salon('salon-b');

final AppLocalizations _l10n = AppLocalizationsUk();

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(id: 'user-1', email: 'u@beautica.ua', role: UserRole.salonOwner),
    accessToken: 't',
  );

  void signOut() =>
      state = const AsyncData<AuthSession>(AuthSession.unauthenticated());
}

PortfolioBatchSummary _summary(PortfolioBatchResult r) => summarize(r)!;

void main() {
  late ProviderContainer container;

  setUp(() async {
    container = ProviderContainer(
      overrides: [authProvider.overrideWith(_Auth.new)],
    );
    addTearDown(container.dispose);
    await container.read(authProvider.future);
    container.listen(photoUploadProgressProvider, (_, _) {});
  });

  PhotoUploadProgress state() => container.read(photoUploadProgressProvider);
  PhotoUploadProgressNotifier notifier() =>
      container.read(photoUploadProgressProvider.notifier);

  test('idle by default', () {
    expect(state().isIdle, isTrue);
    expect(state().isActive, isFalse);
  });

  test('begin / step count up; current = done + 1, clamped to total', () {
    notifier().begin(_a, 3);
    expect((state().done, state().total, state().current), (0, 3, 1));
    expect(state().isActive, isTrue);
    expect(state().fraction, 0);
    notifier().step(_a);
    expect((state().done, state().current), (1, 2));
    notifier().step(_a);
    notifier().step(_a);
    expect(state().done, 3);
    expect(state().current, 3, reason: 'never past total');
    expect(state().fraction, 1);
    notifier().step(_a); // extra step is ignored
    expect(state().done, 3);
  });

  test('finish shows the result and ends the active state', () {
    notifier().begin(_a, 2);
    notifier().step(_a);
    notifier().step(_a);
    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(added: 2, total: 2)),
    );
    expect(state().isActive, isFalse);
    expect(state().result?.variant, VelvetSnackVariant.success);
    expect(state().result?.text(_l10n), _l10n.portfolioPhotosAdded(2));
  });

  test('finish(null) (nothing to say) goes idle', () {
    notifier().begin(_a, 1);
    notifier().finish(_a, null);
    expect(state().isIdle, isTrue);
  });

  test('two owners add up into ONE pill; the result waits for the last '
      '(MED-E13)', () {
    notifier().begin(_a, 3);
    notifier().begin(_b, 2);
    expect(state().total, 5);
    notifier().step(_a);
    notifier().step(_b);
    expect((state().done, state().total), (2, 5));

    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(added: 3, total: 3)),
    );
    expect(state().result, isNull, reason: 'B is still uploading');
    expect(state().isActive, isTrue);

    notifier().finish(
      _b,
      _summary(const PortfolioBatchResult(added: 2, total: 2)),
    );
    expect(state().result?.text(_l10n), _l10n.portfolioPhotosAdded(5));
    expect(state().result?.variant, VelvetSnackVariant.success);
  });

  test('M626: a client-note batch (any key) overlapping a portfolio batch adds '
      'up; a problem result wins', () {
    notifier().begin(_a, 2);
    notifier().begin('client-note-batch-1', 2);
    notifier().begin('client-note-batch-2', 1);
    expect(state().total, 5);
    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(added: 2, total: 2)),
    );
    notifier().finish(
      'client-note-batch-1',
      _summary(const PortfolioBatchResult(failed: 1, added: 1, total: 2)),
    );
    expect(state().result, isNull, reason: 'one batch still runs');
    notifier().finish(
      'client-note-batch-2',
      _summary(const PortfolioBatchResult(added: 1, total: 1)),
    );
    expect(state().result?.variant, VelvetSnackVariant.error);
    expect(state().result?.text(_l10n), _l10n.portfolioPhotosAddFailed(1, 2));
  });

  test('M626: abortAll also stops a registration under a non-owner key', () {
    final PortfolioUploadAborts aborts = container.read(
      portfolioUploadAbortsProvider,
    );
    var stopped = 0;
    aborts.register('client-note-photo-queue', () => stopped++);
    aborts.abortAll();
    expect(stopped, 1);
  });

  test('worst outcome wins with ITS OWN text (failed 1 of 2)', () {
    notifier().begin(_a, 3);
    notifier().begin(_b, 2);
    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(added: 3, total: 3)),
    );
    notifier().finish(
      _b,
      _summary(const PortfolioBatchResult(added: 1, failed: 1, total: 2)),
    );
    expect(state().result?.variant, VelvetSnackVariant.error);
    expect(state().result?.text(_l10n), _l10n.portfolioPhotosAddFailed(1, 2));
  });

  test('merged 2 owners, one 409: the pill shows the limit text itself, not '
      'the summed «Додано фото: N» (MED-E13, MED-39: a 409 is an error)', () {
    notifier().begin(_a, 3);
    notifier().begin(_b, 2);
    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(added: 3, total: 3)),
    );
    notifier().finish(
      _b,
      _summary(
        const PortfolioBatchResult(
          added: 1,
          total: 2,
          stop: PortfolioLimitReachedFailure(),
        ),
      ),
    );
    expect(
      state().result?.text(_l10n),
      const PortfolioLimitReachedFailure().message(_l10n),
    );
    expect(state().result?.variant, VelvetSnackVariant.error);
  });

  test('merged 2 owners, one truncated: the limit warning text + warning '
      'variant win over the summed success text', () {
    notifier().begin(_a, 3);
    notifier().begin(_b, 2);
    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(added: 3, total: 3)),
    );
    notifier().finish(
      _b,
      _summary(const PortfolioBatchResult(added: 2, total: 2, truncated: true)),
    );
    expect(
      state().result?.text(_l10n),
      const PortfolioLimitReachedFailure().message(_l10n),
    );
    expect(state().result?.variant, VelvetSnackVariant.warning);
  });

  test('merged 2 owners: 403 beats failed beats 409', () {
    notifier().begin(_a, 2);
    notifier().begin(_b, 2);
    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(failed: 1, total: 2)),
    );
    notifier().finish(
      _b,
      _summary(
        const PortfolioBatchResult(total: 2, stop: UploadForbiddenFailure()),
      ),
    );
    expect(
      state().result?.text(_l10n),
      const UploadForbiddenFailure().message(_l10n),
    );
  });

  test('cancel never removes a FINISHED entry (its summary stays until the '
      'pill dismisses it, MED-49)', () {
    notifier().begin(_a, 1);
    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(added: 1, total: 1)),
    );
    notifier().cancel(_a);
    expect(state().result, isNotNull);
    notifier().dismissResult();
    expect(state().isIdle, isTrue);
  });

  test('PortfolioUploadAborts.abortAll calls every registration once; an '
      'old batch cannot unregister a newer one', () {
    final PortfolioUploadAborts aborts = container.read(
      portfolioUploadAbortsProvider,
    );
    var a = 0;
    var b = 0;
    void abortA() => a++;
    void abortB() => b++;
    aborts.register(_a, abortA);
    aborts.register(_b, abortB);
    aborts.unregister(_a, abortB); // not A's current callback → no-op
    aborts.abortAll();
    aborts.abortAll();
    expect((a, b), (1, 1));
  });

  test('abortAll: a throwing callback does not skip the others', () {
    final PortfolioUploadAborts aborts = container.read(
      portfolioUploadAbortsProvider,
    );
    var b = 0;
    aborts.register(_a, () => throw StateError('boom'));
    aborts.register(_b, () => b++);
    aborts.abortAll();
    expect(b, 1);
  });

  test('one owner → its own summary as is (a limit warning stays a '
      'warning)', () {
    notifier().begin(_a, 1);
    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(added: 1, total: 1, truncated: true)),
    );
    expect(state().result?.variant, VelvetSnackVariant.warning);
  });

  test('a new batch drops a result still showing', () {
    notifier().begin(_a, 1);
    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(added: 1, total: 1)),
    );
    notifier().begin(_a, 4);
    expect(state().result, isNull);
    expect(state().total, 4);
  });

  test('dismissResult clears a shown result; it never clears a running '
      'batch', () {
    notifier().begin(_a, 2);
    notifier().dismissResult();
    expect(state().isActive, isTrue);
    notifier().finish(
      _a,
      _summary(const PortfolioBatchResult(added: 2, total: 2)),
    );
    notifier().dismissResult();
    expect(state().isIdle, isTrue);
  });

  test('cancel shows NO result (idle again)', () {
    notifier().begin(_a, 3);
    notifier().step(_a);
    notifier().cancel(_a);
    expect(state().isIdle, isTrue);
    expect(state().result, isNull);
  });

  test('cancel of one owner leaves the other running', () {
    notifier().begin(_a, 3);
    notifier().begin(_b, 2);
    notifier().cancel(_a);
    expect((state().total, state().isActive), (2, true));
  });

  test(
    'an auth change (sign-out) resets to idle, no result (MED-50)',
    () async {
      notifier().begin(_a, 3);
      notifier().step(_a);
      (container.read(authProvider.notifier) as _Auth).signOut();
      await container.pump();
      expect(state().isIdle, isTrue);
      expect(state().result, isNull);
    },
  );
}
