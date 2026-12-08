// Phase 621 — the promoted read-only `PublicPortfolioRail` (was the private
// `_PublicPortfolioRail` of the public master profile; now also the staff
// profile's «Про майстра» rail, MED-60).

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/public_portfolio_rail.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/fake_media_cache.dart';
import '../../../../helpers/fakes/fake_media_upload_repository.dart';
import '../../../../helpers/pump_app.dart';

const List<PortfolioPhoto> _photos = <PortfolioPhoto>[
  PortfolioPhoto(id: 'a', url: 'https://media.test/a.webp'),
  PortfolioPhoto(id: 'b', url: 'https://media.test/b.webp'),
];

Future<void> _pump(
  WidgetTester tester,
  FakeMediaUploadRepository media, {
  Key? railKey,
}) async {
  MediaConfig.debugAllowedHosts = <String>{'media.test'};
  debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
  addTearDown(() {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
  });
  await tester.pumpApp(
    Scaffold(
      body: railKey == null
          ? const PublicPortfolioRail(masterId: 'm-1')
          : PublicPortfolioRail(masterId: 'm-1', railKey: railKey),
    ),
    overrides: <Object>[mediaUploadRepositoryProvider.overrideWithValue(media)],
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('data: one tile per photo, no add tile, default railKey is the '
      'public profile key', (tester) async {
    final FakeMediaUploadRepository media = FakeMediaUploadRepository(
      masterPortfolio: _photos,
    );
    await _pump(tester, media);

    expect(media.masterPortfolioReads, <String>['m-1']);
    expect(
      find.byKey(const Key('public-master-profile-portfolio')),
      findsOneWidget,
    );
    for (final PortfolioPhoto p in _photos) {
      expect(find.byKey(Key('portfolio-photo-${p.id}')), findsOneWidget);
    }
    expect(find.byKey(const Key('portfolio-add-tile')), findsNothing);
  });

  testWidgets('a custom railKey is honoured and the default is gone', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeMediaUploadRepository(masterPortfolio: _photos),
      railKey: const Key('custom-rail'),
    );

    expect(find.byKey(const Key('custom-rail')), findsOneWidget);
    expect(
      find.byKey(const Key('public-master-profile-portfolio')),
      findsNothing,
    );
  });

  testWidgets('empty → nothing at all (no rail, no gap)', (tester) async {
    await _pump(tester, FakeMediaUploadRepository());

    expect(find.byType(PortfolioRail), findsNothing);
    expect(
      tester.getSize(find.byType(PublicPortfolioRail)).height,
      0,
      reason: 'the section gap is hidden too',
    );
  });

  testWidgets('error → nothing at all', (tester) async {
    await _pump(
      tester,
      FakeMediaUploadRepository(masterPortfolioError: Exception('boom')),
    );

    expect(find.byType(PortfolioRail), findsNothing);
    expect(find.byKey(const Key('portfolio-rail-error')), findsNothing);
  });
}
