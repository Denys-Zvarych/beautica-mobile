// Phase 785 D6 — all services of the chosen category. Ported from
// `docs/signup-designs/SearchResults/lib/widgets/services_sheet.dart`: the
// shared [VelvetSheetChrome] around the service chips and one button. A tap
// counts at once (no copy of the choice), so closing the sheet in any way
// keeps it.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/overlay_navigation.dart';

import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/widgets/neumorphic.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/velvet_sheet.dart';
import '../../domain/category_service_option.dart';
import '../state/search_filters_controller.dart';
import 'service_chip.dart';

Future<void> showServicesSheet(
  BuildContext context, {
  required String title,
  required List<CategoryServiceOption> services,
}) {
  final GoRouter? router = GoRouter.maybeOf(context);
  return showVelvetSheet<void>(
    context,
    isScrollControlled: true,
    // Over the nav bar: it would hide two rows of chips (D7).
    useRootNavigator: true,
    builder: (BuildContext _) => _CloseOnLeave(
      router: router,
      child: ServicesSheet(title: title, services: services),
    ),
  );
}

/// Closes the sheet when the app moves to another location (an App Link, a push
/// tap). On the root navigator it would otherwise stay over the new page.
class _CloseOnLeave extends StatefulWidget {
  const _CloseOnLeave({required this.router, required this.child});

  final GoRouter? router;
  final Widget child;

  @override
  State<_CloseOnLeave> createState() => _CloseOnLeaveState();
}

class _CloseOnLeaveState extends State<_CloseOnLeave> {
  String? _openedAt;

  String? get _location => widget.router?.state.matchedLocation;

  @override
  void initState() {
    super.initState();
    _openedAt = _location;
    widget.router?.routerDelegate.addListener(_onRoute);
  }

  @override
  void dispose() {
    widget.router?.routerDelegate.removeListener(_onRoute);
    super.dispose();
  }

  // A router listener can fire mid-build: act in a microtask.
  void _onRoute() => scheduleMicrotask(() {
    if (!mounted || _location == _openedAt) return;
    // Only the top route: a page already above the sheet is left alone.
    if (ModalRoute.of(context)?.isCurrent ?? false) dismissOverlay(context);
  });

  @override
  Widget build(BuildContext context) => widget.child;
}

class ServicesSheet extends StatelessWidget {
  const ServicesSheet({super.key, required this.title, required this.services});

  final String title;
  final List<CategoryServiceOption> services;

  /// The tallest the sheet grows, as a part of the screen.
  static const double maxHeightFactor = 0.85;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor,
      ),
      child: VelvetSheetChrome(
        title: title,
        subtitle: l10n.searchServicesMultiHint,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Flexible(
              child: SingleChildScrollView(
                key: const Key('services_sheet_list'),
                // Room for the chip shadows of the first and last rows.
                padding: const EdgeInsets.symmetric(
                  horizontal: VelvetSpacing.lg,
                  vertical: VelvetSpacing.sm,
                ),
                child: RepaintBoundary(
                  child: Wrap(
                    spacing: VelvetSpacing.sm,
                    children: <Widget>[
                      for (final CategoryServiceOption s in services)
                        _SheetChip(service: s),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                VelvetSpacing.lg,
                VelvetSpacing.sm,
                VelvetSpacing.lg,
                VelvetSpacing.lg,
              ),
              child: NeumorphicButton(
                key: const Key('services_sheet_done'),
                label: l10n.searchServicesDone,
                icon: Icons.check_rounded,
                onPressed: () => dismissOverlay(context),
              ),
            ),
          ],
        ),
        children: const <Widget>[],
      ),
    );
  }
}

/// One chip, rebuilt only when its own state changes.
class _SheetChip extends ConsumerWidget {
  const _SheetChip({required this.service});

  final CategoryServiceOption service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool selected = ref.watch(
      searchServiceSelectionControllerProvider.select(
        (Set<String> s) => s.contains(service.key),
      ),
    );
    return ServiceChip(
      key: Key('search_service_chip_${service.key}'),
      label: service.displayName,
      selected: selected,
      onTap: () => ref
          .read(searchServiceSelectionControllerProvider.notifier)
          .toggle(service.key),
    );
  }
}
