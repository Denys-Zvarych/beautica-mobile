// Phase 663 — pure-domain tests: derivation of [SetupHubState], the schedule /
// services summaries (D11) and the template pick. The ICU plural forms of the
// services line (1 / 2 / 5 / 21) are pinned through the generated uk/en
// localisations.

import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_summaries.dart';
import 'package:beautica_mobile/features/master/domain/setup_hub.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations_en.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';

TemplateDay _day(
  int dow, {
  int? from,
  int? to,
  WeekdayMode mode = WeekdayMode.interval,
  List<TimeOfDay> times = const <TimeOfDay>[],
  WorkInterval? window,
}) => TemplateDay(
  dayOfWeek: dow,
  label: 'd$dow',
  mode: mode,
  times: times,
  window: window,
  intervals: from == null || to == null
      ? <WorkInterval>[]
      : <WorkInterval>[
          WorkInterval(
            start: TimeOfDay(hour: from ~/ 60, minute: from % 60),
            end: TimeOfDay(hour: to ~/ 60, minute: to % 60),
          ),
        ],
);

const int _nine = 9 * 60;
const int _eighteen = 18 * 60;

MasterService _svc({
  String id = 's',
  double priceMin = 500,
  bool isActive = true,
  String priceDisplay = '',
  ServicePriceType priceType = ServicePriceType.fixed,
  double? priceMax,
}) => MasterService(
  id: id,
  serviceDefId: 'd$id',
  name: 'n$id',
  durationMinutes: 60,
  priceMin: priceMin,
  isActive: isActive,
  priceDisplay: priceDisplay,
  priceType: priceType,
  priceMax: priceMax,
);

SetupHubState _derive({
  bool schedule = false,
  bool services = false,
  bool avatar = false,
  String? bio,
  String? title,
  int portfolio = 0,
}) => SetupHubState.derive(
  scheduleDone: schedule,
  servicesDone: services,
  hasAvatar: avatar,
  bio: bio,
  title: title,
  portfolioCount: portfolio,
);

void main() {
  group('SetupHubState.derive', () {
    test('every required combination: bookable only when BOTH are done', () {
      for (final bool s in <bool>[false, true]) {
        for (final bool v in <bool>[false, true]) {
          final SetupHubState st = _derive(schedule: s, services: v);
          expect(st.bookable, s && v, reason: 'schedule=$s services=$v');
          expect(st.requiredDone, (s ? 1 : 0) + (v ? 1 : 0));
          expect(st.doneCount, (s ? 1 : 0) + (v ? 1 : 0));
        }
      }
    });

    test(
      '«Про себе» is done by a non-blank bio only — a title alone is not',
      () {
        expect(
          _derive(title: 'Майстер манікюру').isDone(HubTask.about),
          isFalse,
        );
        expect(_derive(bio: '   ').isDone(HubTask.about), isFalse);
        expect(_derive(bio: ' Досвід ').isDone(HubTask.about), isTrue);
      },
    );

    test('about summary = title when set (MAS-61: even while open), else the '
        'trimmed bio once done', () {
      expect(
        _derive(bio: ' Досвід ', title: 'Стиліст').aboutSummary,
        'Стиліст',
      );
      expect(_derive(bio: ' Досвід ').aboutSummary, 'Досвід');
      // MAS-61: a title alone shows as the caption but never marks it done.
      expect(_derive(title: 'Стиліст').aboutSummary, 'Стиліст');
      expect(_derive(title: 'Стиліст').isDone(HubTask.about), isFalse);
      expect(_derive(title: 'Стиліст').fill(HubTask.about), 0);
      expect(_derive().aboutSummary, isNull);
    });

    test('«Фото» is done only with BOTH an avatar and a portfolio photo', () {
      expect(_derive().isDone(HubTask.photos), isFalse);
      expect(_derive(avatar: true).isDone(HubTask.photos), isFalse);
      expect(_derive(portfolio: 3).isDone(HubTask.photos), isFalse);
      final SetupHubState both = _derive(avatar: true, portfolio: 3);
      expect(both.isDone(HubTask.photos), isTrue);
      expect(both.portfolioCount, 3);
      expect(both.hasAvatar, isTrue);
    });

    test('there are four tasks, «Фото» third and optional', () {
      expect(HubTask.values, <HubTask>[
        HubTask.schedule,
        HubTask.services,
        HubTask.photos,
        HubTask.about,
      ]);
      expect(HubTask.photos.isRequired, isFalse);
    });

    test('fill: 0 / 0.5 / 1 — only «Фото» can be half', () {
      expect(_derive().fill(HubTask.photos), 0);
      expect(_derive(avatar: true).fill(HubTask.photos), 0.5);
      expect(_derive(portfolio: 2).fill(HubTask.photos), 0.5);
      expect(_derive(avatar: true, portfolio: 2).fill(HubTask.photos), 1);
      for (final HubTask t in <HubTask>[
        HubTask.schedule,
        HubTask.services,
        HubTask.about,
      ]) {
        expect(_derive().fill(t), 0);
      }
      final SetupHubState all = _derive(
        schedule: true,
        services: true,
        bio: 'b',
      );
      expect(all.fill(HubTask.schedule), 1);
      expect(all.fill(HubTask.services), 1);
      expect(all.fill(HubTask.about), 1);
    });

    test('a half «Фото» does not count toward doneCount («N з 4»)', () {
      expect(_derive(avatar: true).doneCount, 0);
      expect(_derive(portfolio: 1).doneCount, 0);
      expect(_derive(avatar: true, portfolio: 1).doneCount, 1);
    });

    test('doneCount and complete', () {
      expect(_derive().doneCount, 0);
      expect(_derive().complete, isFalse);
      final SetupHubState all = _derive(
        schedule: true,
        services: true,
        avatar: true,
        bio: 'b',
        portfolio: 1,
      );
      expect(all.doneCount, 4);
      expect(all.complete, isTrue);
    });
  });

  group('summarizeSchedule', () {
    test('«Пн–Пт 9:00–18:00»: contiguous working days, one window', () {
      final ScheduleSummary? s = summarizeSchedule(<TemplateDay>[
        for (int d = 1; d <= 5; d++) _day(d, from: _nine, to: _eighteen),
        _day(6),
        _day(7),
      ]);
      expect(s, isNotNull);
      expect(s!.days, <int>[0, 1, 2, 3, 4]);
      expect(s.isRange, isTrue);
      expect(s.hours, ScheduleHoursKind.uniform);
      expect(formatHubMinutes(s.startMinutes!), '9:00');
      expect(formatHubMinutes(s.endMinutes!), '18:00');
    });

    test('day-off days are ignored (preview item 12)', () {
      final ScheduleSummary s = summarizeSchedule(<TemplateDay>[
        _day(1, from: _nine, to: _eighteen),
        _day(2),
        _day(3, from: _nine, to: _eighteen),
      ])!;
      expect(s.days, <int>[0, 2]);
      expect(s.isRange, isFalse);
      expect(s.hours, ScheduleHoursKind.uniform);
    });

    test('a single day is not a range', () {
      final ScheduleSummary s = summarizeSchedule(<TemplateDay>[
        _day(3, from: _nine, to: _eighteen),
      ])!;
      expect(s.days, <int>[2]);
      expect(s.isRange, isFalse);
    });

    test('mixed hours', () {
      final ScheduleSummary s = summarizeSchedule(<TemplateDay>[
        _day(1, from: _nine, to: _eighteen),
        _day(2, from: 10 * 60, to: 20 * 60),
      ])!;
      expect(s.hours, ScheduleHoursKind.mixed);
      expect(s.startMinutes, isNull);
    });

    test('any explicit-times working day → «окремі години»', () {
      final ScheduleSummary s = summarizeSchedule(<TemplateDay>[
        _day(1, from: _nine, to: _eighteen),
        _day(
          2,
          mode: WeekdayMode.explicitTimes,
          times: const <TimeOfDay>[TimeOfDay(hour: 10, minute: 0)],
        ),
      ])!;
      expect(s.hours, ScheduleHoursKind.explicitTimes);
    });

    test('the stored window wins over the intervals (breaks do not split)', () {
      final TemplateDay d = TemplateDay(
        dayOfWeek: 1,
        label: 'Пн',
        intervals: <WorkInterval>[
          WorkInterval(
            start: const TimeOfDay(hour: 9, minute: 0),
            end: const TimeOfDay(hour: 13, minute: 0),
          ),
          WorkInterval(
            start: const TimeOfDay(hour: 14, minute: 0),
            end: const TimeOfDay(hour: 18, minute: 0),
          ),
        ],
        window: WorkInterval(
          start: const TimeOfDay(hour: 9, minute: 0),
          end: const TimeOfDay(hour: 18, minute: 0),
        ),
      );
      final ScheduleSummary s = summarizeSchedule(<TemplateDay>[d])!;
      expect((s.startMinutes, s.endMinutes), (_nine, _eighteen));
    });

    test('without a window the span is min start .. max end', () {
      final TemplateDay d = TemplateDay(
        dayOfWeek: 1,
        label: 'Пн',
        intervals: <WorkInterval>[
          WorkInterval(
            start: const TimeOfDay(hour: 14, minute: 0),
            end: const TimeOfDay(hour: 18, minute: 0),
          ),
          WorkInterval(
            start: const TimeOfDay(hour: 9, minute: 0),
            end: const TimeOfDay(hour: 13, minute: 0),
          ),
        ],
      );
      final ScheduleSummary s = summarizeSchedule(<TemplateDay>[d])!;
      expect((s.startMinutes, s.endMinutes), (_nine, _eighteen));
    });

    test('all days off → null', () {
      expect(summarizeSchedule(<TemplateDay>[_day(1), _day(2)]), isNull);
    });
  });

  group('pickSummaryTemplate', () {
    WeeklySchedule t(DateTime from, DateTime? to) => WeeklySchedule(
      validFrom: from,
      validTo: to,
      days: const <TemplateDay>[],
    );
    final DateTime today = DateTime(2026, 12, 15);

    test('the template valid today wins', () {
      final WeeklySchedule past = t(DateTime(2026), DateTime(2026, 6, 1));
      final WeeklySchedule active = t(DateTime(2026, 12, 1), null);
      expect(
        pickSummaryTemplate(<WeeklySchedule>[past, active], today),
        active,
      );
    });

    test('one template: valid today, upcoming, or expired', () {
      final WeeklySchedule active = t(DateTime(2026), null);
      final WeeklySchedule upcoming = t(DateTime(2027, 2, 1), null);
      final WeeklySchedule expired = t(DateTime(2026), DateTime(2026, 6, 1));
      expect(pickSummaryTemplate(<WeeklySchedule>[active], today), active);
      expect(pickSummaryTemplate(<WeeklySchedule>[upcoming], today), upcoming);
      expect(pickSummaryTemplate(<WeeklySchedule>[expired], today), isNull);
    });

    test('several: a valid one beats an earlier upcoming one, any order', () {
      final WeeklySchedule active = t(DateTime(2026, 12, 1), null);
      final WeeklySchedule soon = t(DateTime(2026, 12, 20), null);
      final WeeklySchedule later = t(DateTime(2027, 3, 1), null);
      expect(
        pickSummaryTemplate(<WeeklySchedule>[later, soon, active], today),
        active,
      );
      expect(
        pickSummaryTemplate(<WeeklySchedule>[active, later, soon], today),
        active,
      );
    });

    test('validTo is inclusive', () {
      final WeeklySchedule edge = t(DateTime(2026), today);
      expect(pickSummaryTemplate(<WeeklySchedule>[edge], today), edge);
    });

    test('else the earliest upcoming one; expired-only → null', () {
      final WeeklySchedule later = t(DateTime(2027, 3, 1), null);
      final WeeklySchedule soon = t(DateTime(2027, 1, 1), null);
      expect(pickSummaryTemplate(<WeeklySchedule>[later, soon], today), soon);
      expect(
        pickSummaryTemplate(<WeeklySchedule>[
          t(DateTime(2026), DateTime(2026, 6, 1)),
        ], today),
        isNull,
      );
      expect(pickSummaryTemplate(const <WeeklySchedule>[], today), isNull);
    });
  });

  group('summarizeServices', () {
    test('counts active services and takes the lowest price floor', () {
      final ServicesSummary s = summarizeServices(<MasterService>[
        _svc(id: 'a', priceMin: 800),
        _svc(id: 'b', priceMin: 350),
        _svc(id: 'c', priceMin: 100, isActive: false),
      ]);
      expect(s.count, 2);
      expect(s.minPrice, 350);
    });

    test('count-only fallback when no usable price bound exists', () {
      expect(
        summarizeServices(<MasterService>[_svc(priceMin: 0)]).minPrice,
        isNull,
      );
      expect(
        summarizeServices(<MasterService>[
          _svc(priceMin: double.infinity),
        ]).minPrice,
        isNull,
      );
      expect(summarizeServices(const <MasterService>[]).count, 0);
    });
  });

  group('summarizeServices — singlePriceDisplay (R2, SVC-10)', () {
    test('one FIXED service: the server display, not a rebuilt floor', () {
      final ServicesSummary s = summarizeServices(<MasterService>[
        _svc(priceMin: 800, priceDisplay: '800 ₴'),
      ]);
      expect(s.count, 1);
      expect(s.singlePriceDisplay, '800 ₴');
    });

    test('one RANGE service: the server display of the band', () {
      final ServicesSummary s = summarizeServices(<MasterService>[
        _svc(
          priceMin: 500,
          priceMax: 900,
          priceType: ServicePriceType.range,
          priceDisplay: '500 - 900 ₴',
        ),
      ]);
      expect(s.singlePriceDisplay, '500 - 900 ₴');
    });

    test('two services: no single display, the lowest floor stays', () {
      final ServicesSummary s = summarizeServices(<MasterService>[
        _svc(id: 'a', priceMin: 800, priceDisplay: '800 ₴'),
        _svc(id: 'b', priceMin: 350, priceDisplay: '350 ₴'),
      ]);
      expect(s.singlePriceDisplay, isNull);
      expect(s.minPrice, 350);
    });

    test('an inactive extra service does not make it «two»', () {
      final ServicesSummary s = summarizeServices(<MasterService>[
        _svc(id: 'a', priceMin: 800, priceDisplay: '800 ₴'),
        _svc(id: 'b', priceMin: 100, isActive: false, priceDisplay: '100 ₴'),
      ]);
      expect(s.singlePriceDisplay, '800 ₴');
    });

    test('0 priced (or a blank display): count only', () {
      expect(
        summarizeServices(<MasterService>[
          _svc(priceMin: 0),
        ]).singlePriceDisplay,
        isNull,
      );
      expect(
        summarizeServices(<MasterService>[
          _svc(priceMin: 500),
        ]).singlePriceDisplay,
        isNull,
      );
    });

    test('a zero-priced single service with a non-blank display: no single '
        'display (pins the usable-price guard)', () {
      final ServicesSummary s = summarizeServices(<MasterService>[
        _svc(priceMin: 0, priceDisplay: '0 ₴'),
      ]);
      expect(s.count, 1);
      expect(s.singlePriceDisplay, isNull);
    });

    test(
      'hubServicesSummaryLine: one → «1 послуга, 800 ₴» (no від); two → від',
      () {
        final AppLocalizationsUk uk = AppLocalizationsUk();
        expect(
          hubServicesSummaryLine(
            uk,
            const ServicesSummary(
              count: 1,
              minPrice: 800,
              singlePriceDisplay: '800 ₴',
            ),
          ),
          '1 послуга, 800 ₴',
        );
        expect(
          hubServicesSummaryLine(
            uk,
            const ServicesSummary(count: 2, minPrice: 350),
          ),
          '2 послуги, від 350 ₴',
        );
      },
    );
  });

  group('services line plural forms', () {
    final AppLocalizationsUk uk = AppLocalizationsUk();
    test('uk: 1 / 2 / 5 / 21 and the teens', () {
      expect(uk.setupHubSummaryServices(1), '1 послуга');
      expect(uk.setupHubSummaryServices(2), '2 послуги');
      expect(uk.setupHubSummaryServices(5), '5 послуг');
      expect(uk.setupHubSummaryServices(21), '21 послуга');
      expect(uk.setupHubSummaryServices(12), '12 послуг');
    });

    test('uk: with the price floor', () {
      expect(
        uk.setupHubSummaryServicesFrom(2, '350 ₴'),
        '2 послуги, від 350 ₴',
      );
    });

    test('en has the same keys (parity) and singular/plural', () {
      final AppLocalizationsEn en = AppLocalizationsEn();
      expect(en.setupHubSummaryServices(1), '1 service');
      expect(en.setupHubSummaryServices(5), '5 services');
    });
  });
}
