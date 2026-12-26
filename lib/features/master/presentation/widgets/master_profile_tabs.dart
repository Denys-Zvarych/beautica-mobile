import 'package:beautica_mobile/l10n/app_localizations.dart';

/// Phase 351 (D15) / 696 — the four sections every master profile screen tabs
/// between: «Про себе» / «Портфоліо» / «Послуги» / «Відгуки». Shared by all
/// five master profile screens so the tab vocabulary and index-to-label
/// mapping lives in exactly one place. Never write a raw tab number.
enum MasterProfileTab { about, portfolio, services, reviews }

/// Localized tab labels, in [MasterProfileTab] order — passed straight to
/// `ProfileTabBar.tabs`.
///
/// `services`/`reviews` reuse the salon profile's neutral
/// `salonTabServices`/`salonTabReviews` keys (D5) rather than forking
/// master-specific duplicates — the wording says nothing salon-specific.
List<String> masterProfileTabLabels(AppLocalizations l10n) => <String>[
  l10n.publicMasterTabAbout,
  l10n.masterPortfolioLabel,
  l10n.salonTabServices,
  l10n.salonTabReviews,
];
