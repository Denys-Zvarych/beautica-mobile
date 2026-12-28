import 'package:flutter/material.dart';

/// The page of a bottom-bar tab root (phase 752).
///
/// Every master-bar tab screen mounts its own bar at the same rect, so the bar
/// stands still only if the page itself does not move when a tab is switched:
///
///  * reached by `go` (its page is the FIRST in its Navigator) — the transition
///    is instant;
///  * reached by `push` (`/services` from the profile, a notification …) — the
///    theme's transition, so it slides and swipes back exactly as before;
///  * a pushed tab page dropped by a `go` to the tab beneath it (bar tap on a
///    pushed «Усі послуги») — instant too: that is also a tab switch.
///
/// Everything else is [MaterialPage].
class TabRootPage<T> extends MaterialPage<T> {
  const TabRootPage({
    required super.child,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  @override
  Route<T> createRoute(BuildContext context) => _TabRootRoute<T>(this);
}

class _TabRootRoute<T> extends PageRoute<T>
    with MaterialRouteTransitionMixin<T> {
  _TabRootRoute(TabRootPage<T> page)
    : super(settings: page, allowSnapshotting: page.allowSnapshotting);

  TabRootPage<T> get _page => settings as TabRootPage<T>;

  @override
  Widget buildContent(BuildContext context) => _page.child;

  @override
  bool get maintainState => _page.maintainState;

  @override
  bool get fullscreenDialog => _page.fullscreenDialog;

  @override
  String get debugLabel => '${super.debugLabel}(${_page.name})';

  // NOT `isFirst`: while this route is being pushed the outgoing one still
  // counts as present, so `isFirst` is false. The Navigator's page list is
  // already the new one.
  @override
  Duration get transitionDuration =>
      identical(navigator?.widget.pages.firstOrNull, settings)
      ? Duration.zero
      : super.transitionDuration;

  // Read by `didPop`. A user back (button, swipe) pops while the page is still
  // listed; a `go` removes it from the list first.
  @override
  Duration get reverseTransitionDuration =>
      _droppedByTabSwitch ? Duration.zero : super.reverseTransitionDuration;

  bool get _droppedByTabSwitch {
    final List<Page<Object?>>? pages = navigator?.widget.pages;
    if (pages == null || pages.isEmpty || pages.last is! TabRootPage) {
      return false;
    }
    return !pages.any((Page<Object?> page) => identical(page, settings));
  }
}
