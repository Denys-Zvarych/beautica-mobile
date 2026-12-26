// Phase 661 (SCH-85) — the weekly template editor on a FIRST-CREATE with every
// day off, so the «Заповнити Пн–Пт 9:00–18:00» quick-fill is visible.
//
// Matrix: {360, 414} dp x text scale 1.0 = 2 golden PNGs. The existing
// with-template scenarios are covered by the widget suite; this file adds the
// one state the editor had no pixel coverage for.
//
// Self-referential tripwire (generated from the current build), NOT acceptance
// evidence.

import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_template_editor_screen.dart';

import '../helpers/clock_instant.dart';
import 'helpers/golden_pump.dart';

const ScheduleScope _kScope = ScheduleScope.own(masterId: 'master-1');

/// Fixed Kyiv DATE TOKEN; the editor clock is injected, never the host.
final DateTime _today = DateTime(2026, 6, 9);

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'master-1',
      email: 'master1@beautica.ua',
      role: UserRole.independentMaster,
    ),
    accessToken: 'tkn',
  );
}

/// No template yet → first-create.
class _NoTemplate extends WeeklyScheduleNotifier {
  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async =>
      const <WeeklySchedule>[];
}

class _NoDays extends EffectiveScheduleNotifier {
  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async => const <EffectiveDay>[];
}

List<Object> _overrides() => <Object>[
  authProvider.overrideWith(_Auth.new),
  weeklyScheduleProvider.overrideWith2((_) => _NoTemplate()),
  effectiveScheduleProvider.overrideWith2((_) => _NoDays()),
];

void main() {
  for (final double width in <double>[360, 414]) {
    final String suffix = widthScaleSuffix(width, 1.0);
    goldenTest(
      'weekly editor first-create all off, quick-fill visible $suffix',
      fileName: 'weekly_template_editor_quick_fill_$suffix',
      constraints: BoxConstraints.tight(Size(width, kGoldenHeight)),
      pumpWidget: goldenPumpWidget(overrides: _overrides(), width: width),
      builder: () => WeeklyTemplateEditorScreen(
        clock: () => asClockInstant(_today),
        scope: _kScope,
      ),
    );
  }
}
