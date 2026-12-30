// Phase 760 — a master's public portfolio as ONE future, the counterpart of
// `salonPortfolioProvider`: the search card asks for it only after a photo tap,
// when the portfolio is larger than the photos the search answer carried.
//
// Lives under `features/master/` because `PortfolioOwner.masterSelf` may only be
// built there (`portfolio_owner_call_sites_test.dart`).

import 'package:flutter_riverpod/misc.dart' show ProviderBase;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';

part 'public_master_portfolio_provider.g.dart';

/// [masterId]'s portfolio, newest first. A thin delegate to the shared
/// `portfolioProvider`, so it keeps that provider's cache window.
@riverpod
Future<List<PortfolioPhoto>> publicMasterPortfolio(Ref ref, String masterId) {
  keepAliveFor(ref, ref.read(portfolioCacheTtlProvider));
  return ref.watch(portfolioProvider(masterDelegateOwner(masterId)).future);
}

PortfolioOwner masterDelegateOwner(String masterId) =>
    PortfolioOwner.masterSelf(masterId);

/// Forgets a FAILED load of [masterId]'s portfolio (the cache window keeps
/// errors too), so the next read asks again. A loaded list is kept.
void forgetFailedPublicMasterPortfolio(
  ProviderContainer container,
  String masterId,
) => forgetFailedPortfolio(
  container,
  masterDelegateOwner(masterId),
  <ProviderBase<AsyncValue<List<PortfolioPhoto>>>>[
    publicMasterPortfolioProvider(masterId),
  ],
);
