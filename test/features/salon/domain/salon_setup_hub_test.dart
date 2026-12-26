// Phase 669 (D4) — the salon hub's pure derivation rules.

import 'package:beautica_mobile/features/salon/domain/salon_setup_hub.dart';
import 'package:flutter_test/flutter_test.dart';

SalonSetupHubState _derive({
  bool scheduleDone = false,
  bool servicesDone = false,
  bool hasLogo = false,
  bool hasCover = false,
  bool ownerHasAvatar = false,
  String? ownerTitle,
  String? description,
  int staffCount = 0,
  int pendingInvites = 0,
}) => SalonSetupHubState.derive(
  scheduleDone: scheduleDone,
  servicesDone: servicesDone,
  hasLogo: hasLogo,
  hasCover: hasCover,
  ownerHasAvatar: ownerHasAvatar,
  ownerTitle: ownerTitle,
  description: description,
  staffCount: staffCount,
  pendingInvites: pendingInvites,
);

void main() {
  test('ring order is schedule, services, photos, about, team', () {
    expect(SalonHubTask.values, <SalonHubTask>[
      SalonHubTask.schedule,
      SalonHubTask.services,
      SalonHubTask.photos,
      SalonHubTask.about,
      SalonHubTask.team,
    ]);
    expect(
      SalonHubTask.values.where((SalonHubTask t) => t.isRequired).toList(),
      <SalonHubTask>[SalonHubTask.schedule, SalonHubTask.services],
    );
  });

  group('bookable = schedule AND services', () {
    for (final bool s in <bool>[false, true]) {
      for (final bool v in <bool>[false, true]) {
        test('schedule=$s services=$v', () {
          final SalonSetupHubState st = _derive(
            scheduleDone: s,
            servicesDone: v,
          );
          expect(st.bookable, s && v);
          expect(st.requiredDone, (s ? 1 : 0) + (v ? 1 : 0));
        });
      }
    }
  });

  group('photos = logo AND cover (one whole segment)', () {
    test('logo only → not done', () {
      final SalonSetupHubState st = _derive(hasLogo: true);
      expect(st.isDone(SalonHubTask.photos), isFalse);
      expect(st.fill(SalonHubTask.photos), 0);
    });

    test('cover only → not done', () {
      final SalonSetupHubState st = _derive(hasCover: true);
      expect(st.isDone(SalonHubTask.photos), isFalse);
      expect(st.fill(SalonHubTask.photos), 0);
    });

    test('both → done, fill 1', () {
      final SalonSetupHubState st = _derive(hasLogo: true, hasCover: true);
      expect(st.isDone(SalonHubTask.photos), isTrue);
      expect(st.fill(SalonHubTask.photos), 1);
    });

    test('the owner avatar alone never counts', () {
      expect(
        _derive(ownerHasAvatar: true).isDone(SalonHubTask.photos),
        isFalse,
      );
    });

    test('no fill is ever 0.5', () {
      for (final bool l in <bool>[false, true]) {
        for (final bool c in <bool>[false, true]) {
          final SalonSetupHubState st = _derive(hasLogo: l, hasCover: c);
          for (final SalonHubTask t in SalonHubTask.values) {
            expect(<double>[0, 1], contains(st.fill(t)));
          }
        }
      }
    });
  });

  group('about = non-blank description', () {
    test('null / blank → not done', () {
      expect(_derive().isDone(SalonHubTask.about), isFalse);
      expect(_derive(description: '  \n ').isDone(SalonHubTask.about), isFalse);
    });

    test('text → done, trimmed', () {
      final SalonSetupHubState st = _derive(description: '  Затишний салон ');
      expect(st.isDone(SalonHubTask.about), isTrue);
      expect(st.description, 'Затишний салон');
    });
  });

  group('owner title (SAL-60)', () {
    test('a title alone never marks «Про салон» done or fills its ring', () {
      final SalonSetupHubState st = _derive(ownerTitle: ' Колорист ');
      expect(st.ownerTitle, 'Колорист');
      expect(st.isDone(SalonHubTask.about), isFalse);
      expect(st.fill(SalonHubTask.about), 0);
      expect(st.doneCount, 0);
    });

    test('blank / null title → null', () {
      expect(_derive().ownerTitle, isNull);
      expect(_derive(ownerTitle: '   ').ownerTitle, isNull);
    });
  });

  group('team = live invite OR a staff member other than the owner', () {
    test('owner alone → not done', () {
      expect(_derive().isDone(SalonHubTask.team), isFalse);
    });

    test('invite only → done', () {
      expect(_derive(pendingInvites: 1).isDone(SalonHubTask.team), isTrue);
    });

    test('staff only → done', () {
      expect(_derive(staffCount: 1).isDone(SalonHubTask.team), isTrue);
    });
  });

  group('doneCount', () {
    test('0 of 5', () => expect(_derive().doneCount, 0));

    test('schedule only → 1', () {
      expect(_derive(scheduleDone: true).doneCount, 1);
    });

    test('everything → 5', () {
      final SalonSetupHubState st = _derive(
        scheduleDone: true,
        servicesDone: true,
        hasLogo: true,
        hasCover: true,
        description: 'x',
        pendingInvites: 1,
      );
      expect(st.doneCount, 5);
      expect(st.bookable, isTrue);
    });

    test('bookable with photos missing the cover → 2 (preview ?s=3)', () {
      final SalonSetupHubState st = _derive(
        scheduleDone: true,
        servicesDone: true,
        hasLogo: true,
      );
      expect(st.doneCount, 2);
      expect(st.bookable, isTrue);
    });
  });
}
