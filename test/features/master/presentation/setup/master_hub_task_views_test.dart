// Phase 668 (D3) — the master adapter maps every hub state to the same title,
// summary and fill the former `hubTaskTitle` / `hubTaskCaption` /
// `hubTaskSummary` / `SetupHubState.fill` produced.

import 'package:beautica_mobile/features/master/domain/setup_hub.dart';
import 'package:beautica_mobile/features/master/presentation/setup/master_hub_task_views.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

SetupHubState _state({
  bool schedule = false,
  bool services = false,
  bool avatar = false,
  int portfolio = 0,
  String? bio,
  String? title,
  ScheduleSummary? scheduleSummary,
  ServicesSummary? servicesSummary,
}) => SetupHubState.derive(
  scheduleDone: schedule,
  servicesDone: services,
  hasAvatar: avatar,
  bio: bio,
  title: title,
  portfolioCount: portfolio,
  scheduleSummary: scheduleSummary,
  servicesSummary: servicesSummary,
);

void main() {
  final AppLocalizationsUk l10n = AppLocalizationsUk();

  group('masterHubTaskViews', () {
    test('four views in HubTask order with stable ids and required flags', () {
      final List<HubTaskView> v = masterHubTaskViews(_state(), l10n);
      expect(v.map((HubTaskView e) => e.id), <String>[
        'schedule',
        'services',
        'photos',
        'about',
      ]);
      expect(v.map((HubTaskView e) => e.required), <bool>[
        true,
        true,
        false,
        false,
      ]);
      expect(v.map((HubTaskView e) => e.title), <String>[
        l10n.setupHubTaskScheduleTitle,
        l10n.setupHubTaskServicesTitle,
        l10n.setupHubTaskPhotosTitle,
        l10n.setupHubTaskAboutTitle,
      ]);
    });

    test('nothing done: open captions, fill 0', () {
      final List<HubTaskView> v = masterHubTaskViews(_state(), l10n);
      expect(v.map((HubTaskView e) => e.summary), <String>[
        l10n.setupHubTaskScheduleCaption,
        l10n.setupHubTaskServicesCaption,
        l10n.setupHubTaskPhotosCaption,
        l10n.setupHubTaskAboutCaption,
      ]);
      expect(v.map((HubTaskView e) => e.fill), <double>[0, 0, 0, 0]);
      expect(v.every((HubTaskView e) => !e.done), isTrue);
    });

    test('MAS-61: a title alone is the «Про себе» line, fill 0, not done', () {
      final HubTaskView a = masterHubTaskViews(
        _state(title: ' Колорист '),
        l10n,
      )[3];
      expect(a.summary, 'Колорист');
      expect(a.fill, 0);
      expect(a.done, isFalse);
    });

    test('«Фото» half: avatar only names the missing works, fill 0.5', () {
      final HubTaskView p = masterHubTaskViews(_state(avatar: true), l10n)[2];
      expect(p.fill, 0.5);
      expect(p.done, isFalse);
      expect(p.summary, l10n.setupHubTaskPhotosNeedWorks);
    });

    test('«Фото» half: portfolio only names the missing avatar, fill 0.5', () {
      final HubTaskView p = masterHubTaskViews(_state(portfolio: 2), l10n)[2];
      expect(p.fill, 0.5);
      expect(p.done, isFalse);
      expect(p.summary, l10n.setupHubTaskPhotosNeedAvatar);
    });

    test('«Фото» full: done summary with the photo count', () {
      final HubTaskView p = masterHubTaskViews(
        _state(avatar: true, portfolio: 3),
        l10n,
      )[2];
      expect(p.fill, 1);
      expect(p.done, isTrue);
      expect(p.summary, l10n.setupHubSummaryPhotos(3));
    });

    test('schedule done without a summary falls back to «налаштовано»', () {
      final HubTaskView s = masterHubTaskViews(_state(schedule: true), l10n)[0];
      expect(s.fill, 1);
      expect(s.summary, l10n.setupHubSummaryScheduleSet);
    });

    test('schedule done with a uniform range summary', () {
      final HubTaskView s = masterHubTaskViews(
        _state(
          schedule: true,
          scheduleSummary: const ScheduleSummary(
            days: <int>[0, 1, 2, 3, 4],
            hours: ScheduleHoursKind.uniform,
            startMinutes: 540,
            endMinutes: 1080,
          ),
        ),
        l10n,
      )[0];
      expect(
        s.summary,
        l10n.setupHubScheduleSummary(
          l10n.setupHubScheduleDaysRange(
            l10n.weekdayShortMon,
            l10n.weekdayShortFri,
          ),
          l10n.setupHubScheduleHoursRange('9:00', '18:00'),
        ),
      );
    });

    test('services done: no summary → title; count only; count + floor', () {
      expect(
        masterHubTaskViews(_state(services: true), l10n)[1].summary,
        l10n.setupHubTaskServicesTitle,
      );
      expect(
        masterHubTaskViews(
          _state(
            services: true,
            servicesSummary: const ServicesSummary(count: 3),
          ),
          l10n,
        )[1].summary,
        l10n.setupHubSummaryServices(3),
      );
      final String withFloor = masterHubTaskViews(
        _state(
          services: true,
          servicesSummary: const ServicesSummary(count: 2, minPrice: 350),
        ),
        l10n,
      )[1].summary;
      expect(
        withFloor,
        startsWith(l10n.setupHubSummaryServices(2).split('2').first),
      );
      expect(withFloor, isNot(l10n.setupHubSummaryServices(2)));
    });

    test('ONE priced service shows its server price, never a «від» floor', () {
      final String one = masterHubTaskViews(
        _state(
          services: true,
          servicesSummary: const ServicesSummary(
            count: 1,
            minPrice: 800,
            singlePriceDisplay: '800 ₴',
          ),
        ),
        l10n,
      )[1].summary;
      expect(one, l10n.setupHubSummaryServicesPrice(1, '800 ₴'));
      expect(one, isNot(contains(l10n.setupHubSummaryServicesFrom(1, ''))));
    });

    test('about done shows the title, else the bio', () {
      expect(
        masterHubTaskViews(
          _state(bio: 'Bio', title: 'Майстер'),
          l10n,
        )[3].summary,
        'Майстер',
      );
      expect(masterHubTaskViews(_state(bio: 'Bio'), l10n)[3].summary, 'Bio');
      expect(masterHubTaskViews(_state(title: 'Майстер'), l10n)[3].fill, 0);
    });

    test('every view carries an Icon', () {
      for (final HubTaskView v in masterHubTaskViews(_state(), l10n)) {
        expect(v.icon, isA<Icon>());
      }
    });
  });

  group('masterRingSegments', () {
    test('four segments, required flags and fills follow the state', () {
      final List<SetupRingSegment> s = masterRingSegments(
        _state(schedule: true, avatar: true),
      );
      expect(s.map((SetupRingSegment e) => e.required), <bool>[
        true,
        true,
        false,
        false,
      ]);
      expect(s.map((SetupRingSegment e) => e.fill), <double>[1, 0, 0.5, 0]);
    });

    test('complete → all 1', () {
      final List<SetupRingSegment> s = masterRingSegments(
        _state(
          schedule: true,
          services: true,
          avatar: true,
          portfolio: 1,
          bio: 'b',
        ),
      );
      expect(s.map((SetupRingSegment e) => e.fill), <double>[1, 1, 1, 1]);
    });
  });
}
