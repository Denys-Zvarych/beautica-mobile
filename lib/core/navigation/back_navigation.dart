/// Back affordances that survive a lone page (phase 684).
///
/// A page reached by `context.go` or an app link is the only page in its
/// stack: `pop()` there throws `GoError`, and system back leaves the app.
/// A button uses [PopOrGo.popOrGo]; the same page wraps itself in a
/// [PopOrGoScope] with the SAME fallback so system back cannot drift.
library;

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

extension PopOrGo on BuildContext {
  /// Pops when there is a page to return to, otherwise goes to [fallback].
  void popOrGo(String fallback) {
    final GoRouter router = GoRouter.of(this);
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
  const PopOrGoScope({super.key, required this.fallback, required this.child});

  final String? fallback;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final String? target = fallback;
    return PopScope<Object?>(
      // No router above (router-less widget tests): nothing to intercept.
      canPop: target == null || (GoRouter.maybeOf(context)?.canPop() ?? true),
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop && target != null) context.go(target);
      },
      child: child,
    );
  }
}
