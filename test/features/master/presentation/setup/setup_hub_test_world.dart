// Phase 663 — shared fake "world" for the setup-hub provider and screen tests.
//
// REAL providers end to end: the real `setupHubProvider`, the real
// `bookingLinkSetupHintsProvider`, over fakes for the data sources they read
// (own master row, effective schedule, service catalogue, portfolio, weekly
// template). One mutable [HubWorld] per user id, so a test can flip "what the
// backend says" and re-read — and prove account isolation.

import 'dart:async';

import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/schedule/application/own_schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_schedule_notifier.dart';
import 'package:beautica_mobile/features/services/data/master_service_catalog_provider.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../helpers/clock_instant.dart';

/// What the "backend" says for ONE user.
class HubWorld {
  HubWorld({
    this.hasSchedule = false,
    this.hasServices = false,
    this.avatarUrl,
    this.bio,
    this.title,
    this.portfolio = 0,
    this.servicePrice = 500,
    this.failPortfolio = false,
    this.failWeekly = false,
    this.failCatalog = false,
    this.failProfile = false,
    this.failReadiness = false,
    this.hangCatalog = false,
    this.hangPortfolio = false,
    this.readinessGate,
    this.profileGate,
  });

  bool hasSchedule;
  bool hasServices;
  String? avatarUrl;
  String? bio;
  String? title;
  int portfolio;
  double servicePrice;
  bool failPortfolio;
  bool failWeekly;
  bool failCatalog;
  bool failProfile;
  bool failReadiness;

  /// The source never completes (a hung request).
  bool hangCatalog;
  bool hangPortfolio;

  /// When set, the readiness read waits on it, then fails (a LATE failure).
  Completer<void>? readinessGate;

  /// When set, the own-master-row read waits on it, then fails.
  Completer<void>? profileGate;
}

/// The Kyiv "today" every hub test pins.
final DateTime hubToday = DateTime(2026, 12, 15);

String _masterIdOf(String? userId) => 'm-${userId ?? ''}';

class _FakeProfile extends MasterProfile {
  _FakeProfile(this._worldOf);
  final HubWorld Function(String userId) _worldOf;

  @override
  Future<Master> build() async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final HubWorld w = _worldOf(userId);
    if (w.profileGate != null) {
      await w.profileGate!.future;
      throw const NetworkFailure();
    }
    if (w.failProfile) throw const NetworkFailure();
    return Master(
      id: _masterIdOf(userId),
      firstName: 'Олена',
      lastName: 'Т',
      reviewCount: 0,
      type: MasterType.independentMaster,
      avatarUrl: w.avatarUrl,
      bio: w.bio,
      professionalTitle: w.title,
    );
  }
}

class _FakeEffective extends EffectiveScheduleNotifier {
  _FakeEffective(this._worldOf);
  final HubWorld Function(String userId) _worldOf;

  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final Completer<void>? gate = _worldOf(userId).readinessGate;
    if (gate != null) {
      await gate.future;
      throw const NetworkFailure();
    }
    if (_worldOf(userId).failReadiness) throw const NetworkFailure();
    final bool working = _worldOf(userId).hasSchedule;
    return <EffectiveDay>[
      EffectiveDay(
        date: hubToday,
        source: working ? EffectiveSource.template : EffectiveSource.noSchedule,
        intervals: working
            ? <WorkInterval>[
                WorkInterval(
                  start: const TimeOfDay(hour: 9, minute: 0),
                  end: const TimeOfDay(hour: 18, minute: 0),
                ),
              ]
            : const <WorkInterval>[],
      ),
    ];
  }
}

class _FakeWeekly extends WeeklyScheduleNotifier {
  _FakeWeekly(this._worldOf);
  final HubWorld Function(String userId) _worldOf;

  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final HubWorld w = _worldOf(userId);
    if (w.failWeekly) throw const NetworkFailure();
    if (!w.hasSchedule) return const <WeeklySchedule>[];
    return <WeeklySchedule>[
      WeeklySchedule(
        validFrom: DateTime(2026),
        validTo: null,
        days: <TemplateDay>[
          for (int d = 1; d <= 7; d++)
            TemplateDay(
              dayOfWeek: d,
              label: 'd$d',
              intervals: d <= 5
                  ? <WorkInterval>[
                      WorkInterval(
                        start: const TimeOfDay(hour: 9, minute: 0),
                        end: const TimeOfDay(hour: 18, minute: 0),
                      ),
                    ]
                  : <WorkInterval>[],
            ),
        ],
      ),
    ];
  }
}

class _FakePortfolio extends PortfolioNotifier {
  _FakePortfolio(this._worldOf);
  final HubWorld Function(String userId) _worldOf;

  @override
  Future<List<PortfolioPhoto>> build(PortfolioOwner owner) async {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final HubWorld w = _worldOf(userId);
    if (w.failPortfolio) throw const NetworkFailure();
    if (w.hangPortfolio) return Completer<List<PortfolioPhoto>>().future;
    return <PortfolioPhoto>[
      for (int i = 0; i < w.portfolio; i++)
        PortfolioPhoto(id: 'p$i', url: 'https://x.test/$i.jpg'),
    ];
  }
}

/// Overrides that put every source the hub reads under [worldOf].
List<Object> hubWorldOverrides(HubWorld Function(String userId) worldOf) =>
    <Object>[
      clockProvider.overrideWithValue(() => asClockInstant(hubToday)),
      ownScheduleScopeProvider.overrideWith((Ref ref) {
        final String? userId = ref.watch(authProvider.select(authUserIdOrNull));
        return ScheduleScope.own(masterId: _masterIdOf(userId));
      }),
      masterProfileProvider.overrideWith(() => _FakeProfile(worldOf)),
      effectiveScheduleProvider.overrideWith2((_) => _FakeEffective(worldOf)),
      weeklyScheduleProvider.overrideWith2((_) => _FakeWeekly(worldOf)),
      portfolioProvider.overrideWith2((_) => _FakePortfolio(worldOf)),
      masterServiceCatalogProvider.overrideWith((Ref ref) async {
        final String userId =
            ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
        final HubWorld w = worldOf(userId);
        if (w.failCatalog) throw const NetworkFailure();
        if (w.hangCatalog) return Completer<List<MasterService>>().future;
        if (!w.hasServices) return const <MasterService>[];
        return <MasterService>[
          MasterService(
            id: 'ms-1',
            serviceDefId: 'sd-1',
            name: 'Манікюр',
            durationMinutes: 60,
            priceMin: w.servicePrice,
            priceDisplay: '${w.servicePrice.round()} ₴',
          ),
        ];
      }),
    ];
