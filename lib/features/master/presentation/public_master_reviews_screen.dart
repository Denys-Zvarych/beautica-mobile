// Phase 4.x — Public master reviews screen (CLIENT-facing, read-only).
//
// The CLIENT-facing reviews list for the master identified by [masterId],
// reached by tapping the «Відгуки» stat tile on [PublicMasterProfileScreen].
//
// Deliberately not keyed off the AUTHENTICATED session
// (`masterProfileProvider` → `GET /masters/me`) — pointing a CLIENT there
// would 403, and pointing a different master's viewer there would silently
// show the VIEWER's own reviews. This screen instead receives [masterId]
// directly from the route param and threads it straight into
// [MasterReviewsBody] — no profile-loading step, no session dependency.
//
// Shares [MasterReviewsBody] (rating-summary card + sortable review list)
// with the «Відгуки» tab on every master's OWN profile
// (`MasterProfileScreen` / `SalonMasterProfileScreen`, Phase 351) so all
// three reviews surfaces stay visually identical — no new styling
// introduced here.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';

import 'widgets/master_reviews_body.dart';
import 'widgets/profile_scaffold.dart';

/// CLIENT-facing read-only reviews list for the master identified by
/// [masterId].
class PublicMasterReviewsScreen extends ConsumerStatefulWidget {
  const PublicMasterReviewsScreen({super.key, required this.masterId});

  /// Backend Master-row UUID whose reviews are being viewed.
  final String masterId;

  @override
  ConsumerState<PublicMasterReviewsScreen> createState() =>
      _PublicMasterReviewsScreenState();
}

class _PublicMasterReviewsScreenState
    extends ConsumerState<PublicMasterReviewsScreen> {
  // Captured in initState so dispose() never touches `ref` (Riverpod 3.x
  // throws when `ref` is used after the widget is unmounted).
  late final ScreenProtectionManager _screenProtection;

  @override
  void initState() {
    super.initState();
    // SEC: this screen renders another master's review comments (PII) —
    // guard against screenshots / app-switcher snapshots while it is mounted,
    // mirroring [PublicMasterProfileScreen]. The manager is ref-counted and
    // !kDebugMode-guarded internally.
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
  }

  @override
  void dispose() {
    _screenProtection.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final String fallback = RouteNames.masterPublicProfile(widget.masterId);
    return PopOrGoScope(
      fallback: fallback,
      child: ProfileScaffold(
        title: l10n.publicMasterReviewsTitle,
        backKey: const Key('public-master-reviews-back'),
        onBack: () => context.popOrGo(fallback),
        child: MasterReviewsBody(masterId: widget.masterId, reportable: true),
      ),
    );
  }
}
