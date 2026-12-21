// Phase 361 — THE way a test builds its own `ProviderContainer`.
//
// Every header/shell now mounts the live notification bell, whose REAL notifier
// starts a 60 s poll timer for an authenticated session. A test that owns its
// container disposes it in `addTearDown` (AFTER flutter_test's pending-timer
// invariant), so an un-overridden bell leaks that timer. [makeTestContainer]
// bakes in the zero-unread default ([withDefaultNoUnread]) so no test has to
// remember the rule; a test that passes its OWN `unreadNotificationsProvider`
// override still wins (no double override).
//
// Phase 384 — it ALSO defaults `salonManagementProfileCacheWindowProvider` to
// [Duration.zero] ([withDefaultNoSalonProfileCacheWindow]): the production
// 60 s timed keepAlive on `salonManagementProfileProvider` would otherwise be
// a pending timer at the same invariant check. Same rule as the unread
// default — a test passing its OWN override for that provider wins (e.g. a
// cache-window test pinning the real 60 s).
//
// Phase 404 (CI fix) — it ALSO defaults `portfolioCacheTtlProvider` to
// [Duration.zero] ([withDefaultNoPortfolioCacheTtl]): the master profile and
// salon management screens now watch `portfolioProvider`, whose production
// 5-minute keepAlive timer would otherwise be pending at the same invariant
// check. Only the TIMER goes — the real read path (fake repositories) still
// feeds the rail. A test overriding `portfolioCacheTtlProvider` itself, or
// `portfolioProvider` wholesale (e.g. `FixedPortfolioNotifier`), wins.
//
// PR #131 (CI fix) — it ALSO defaults `pendingBookingActionsCountProvider` to
// `0` ([withDefaultNoPendingActions], the same pin `pumpApp` /
// `pumpRoutedApp` apply): the master nav bar's «Записи» tile and
// `SalonShellScreen` now watch the count, and the real provider's Dio request
// leaves a timer pending at the same invariant check. A test overriding the
// count family or `bookingRepositoryProvider` itself wins.
//
// It also installs [beauticaProviderRetry] — the production retry predicate,
// the same default `pumpApp` / `pumpRoutedApp` use — and registers
// `container.dispose` via `addTearDown`, so the caller must NOT dispose again.
//
// Guarded by `scripts/forbid_raw_container_with_header.sh`: a raw
// `ProviderContainer(` in a test that imports a header/shell widget fails CI.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';

import 'no_free_hours_entry.dart';
import 'no_pending_booking_actions.dart';
import 'no_reported_targets.dart';
import 'no_social_providers.dart';
import 'no_unread_notifications.dart';

/// [overrides] is `List<Object>` — the same shape `pumpApp` takes — so callers
/// can pass plain override lists without importing Riverpod's internal type.
///
/// [retry] mirrors `pumpApp`'s knob (default [beauticaProviderRetry]); pass
/// `(_, _) => null` to disable retry for a test asserting an exact call count.
ProviderContainer makeTestContainer({
  List<Object> overrides = const <Object>[],
  Duration? Function(int retryCount, Object error)? retry =
      beauticaProviderRetry,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: withDefaultNoPendingActions(
      withDefaultNoPortfolioCacheTtl(
        withDefaultNoSalonProfileCacheWindow(
          withDefaultNoFreeHoursEntry(
            withDefaultNoReportedTargets(
              withDefaultNoUnread(withDefaultNoSocialProviders(overrides)),
            ),
          ),
        ),
      ),
    ).cast<Override>(),
    retry: retry,
  );
  addTearDown(container.dispose);
  return container;
}

/// Prepends a zero `salonManagementProfileCacheWindowProvider` override to
/// [overrides] UNLESS the caller already overrides that provider (Riverpod
/// asserts on a provider overridden twice in one container).
List<Object> withDefaultNoSalonProfileCacheWindow(List<Object> overrides) {
  final bool callerOverrides = overrides.any(
    (Object o) =>
        o is Override && o.origin == salonManagementProfileCacheWindowProvider,
  );
  return callerOverrides
      ? overrides
      : <Object>[
          salonManagementProfileCacheWindowProvider.overrideWithValue(
            Duration.zero,
          ),
          ...overrides,
        ];
}

/// Prepends a zero `portfolioCacheTtlProvider` override to [overrides] UNLESS
/// the caller already overrides that provider.
List<Object> withDefaultNoPortfolioCacheTtl(List<Object> overrides) {
  final bool callerOverrides = overrides.any(
    (Object o) => o is Override && o.origin == portfolioCacheTtlProvider,
  );
  return callerOverrides
      ? overrides
      : <Object>[
          portfolioCacheTtlProvider.overrideWithValue(Duration.zero),
          ...overrides,
        ];
}
