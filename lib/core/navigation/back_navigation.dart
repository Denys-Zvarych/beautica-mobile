/// Back affordances that survive a lone page (phase 684).
///
/// A page reached by `context.go` or an app link is the only page in its
/// stack: `pop()` there throws `GoError`, and system back leaves the app.
/// A button uses [PopOrGo.popOrGo]; the same page wraps itself in a
/// [PopOrGoScope] with the SAME fallback so system back cannot drift.
library;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The elements that already navigated back in the current frame.
final Expando<bool> _backLock = Expando<bool>('popOrGo');

extension PopOrGo on BuildContext {
  /// Pops when there is a page to return to, otherwise goes to [fallback].
  ///
  /// A second call from the same element in the same frame is dropped, so a
  /// double tap goes back one page. The lock is frame-scoped (not route-scoped)
  /// because a back button living in a shell survives the pop.
  void popOrGo(String fallback) {
    final GoRouter router = GoRouter.of(this);
    if (_backLock[this] ?? false) return;
    _backLock[this] = true;
    final SchedulerBinding scheduler = SchedulerBinding.instance;
    scheduler.addPostFrameCallback((_) => _backLock[this] = null);
    // A post-frame callback schedules no frame by itself: without this, a `go`
    // that changes nothing would leave the lock held past this frame.
    scheduler.ensureVisualUpdate();
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(fallback);
    }
  }
}

/// Sends system back to [fallback] when this page is the only one. A pushed
/// page pops as usual (predictive back kept). `fallback: null` never
/// intercepts.
class PopOrGoScope extends StatelessWidget {
  const PopOrGoScope({
    super.key,
    required this.fallback,
    this.blocked = false,
    required this.child,
  });

  final String? fallback;

  /// Phase 780 (D7) — `true` swallows system back (a write is running and the
  /// page must get its answer).
  final bool blocked;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final String? target = fallback;
    return PopScope<Object?>(
      // No router above (router-less widget tests): nothing to intercept.
      canPop:
          !blocked &&
          (target == null || (GoRouter.maybeOf(context)?.canPop() ?? true)),
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop && !blocked && target != null) context.go(target);
      },
      child: child,
    );
  }
}
