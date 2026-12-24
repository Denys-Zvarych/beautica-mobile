// Phase 671 (D2) — the salon setup hub's «Про салон» task
// (`SalonAboutTaskScreen`): description + Instagram, ONE `PATCH /salons/{id}`.
//
// REAL management-profile notifier over the shared `FakeSalonRepository`, which
// records every `UpdateSalonRequest` — the wire body is what is asserted.
// Finders are Keys / ARB strings, never raw Ukrainian literals.

import 'package:beautica_api/beautica_api.dart' show UpdateSalonRequest;
import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/master/data/master_repository.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/domain/master_review.dart';
import 'package:beautica_mobile/features/master/domain/master_update.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_about_task_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/about_me_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/fakes/fake_salon_repository.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/velvet_snack_matchers.dart';
import '../../../../helpers/stale_form.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const String _kSalonId = 'salon-1';

const User _owner = User(
  id: 'owner-1',
  email: 'owner@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Оксана',
  lastName: 'Швець',
);

class _CountingClientEdit extends ClientEditProfile {
  static int builds = 0;

  @override
  Future<User> build() async {
    builds++;
    return _owner;
  }
}

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _owner, accessToken: 'tok');
}

const Salon _bare = Salon(
  id: _kSalonId,
  name: 'Студія Лум’єр',
  cityId: 'city-01',
  city: 'Київ',
  street: 'вул. Велика Васильківська',
  buildingNo: '44',
  phone: '+380501234567',
);

/// Records every owner PATCH and the order it lands in relative to the salon's.
final class _RecMasterRepo implements MasterRepository {
  _RecMasterRepo(this.profile, {required this.log, required this.salonCount});

  Master profile;
  final List<String> log;
  final int Function() salonCount;
  final List<MasterUpdate> updates = <MasterUpdate>[];
  Failure? updateError;

  /// When set, `updateMyProfile` waits on it (a PATCH in flight).
  Completer<void>? updateGate;

  /// Read failure / hang for the owner profile (loading / error states).
  Failure? getError;
  Completer<Master>? getGate;
  int getCalls = 0;

  @override
  Future<Master> getMyProfile(String masterId) async {
    getCalls++;
    final Completer<Master>? gate = getGate;
    if (gate != null) return gate.future;
    final Failure? error = getError;
    if (error != null) throw error;
    return profile;
  }

  @override
  Future<Master> getMasterById(String masterId) async => profile;

  @override
  Future<void> updateMyProfile(MasterUpdate update) async {
    log.add('owner after ${salonCount()} salon PATCH');
    updates.add(update);
    await updateGate?.future;
    final Failure? error = updateError;
    if (error != null) throw error;
    profile = profile.copyWith(
      professionalTitle: update.professionalTitle ?? profile.professionalTitle,
      bio: update.bio ?? profile.bio,
    );
  }

  @override
  Future<void> updateLocality({
    required String cityId,
    String? districtId,
    required String street,
    required String buildingNo,
    String? locationNote,
  }) async => throw UnimplementedError();

  @override
  Future<MasterReviewSummary> getMasterReviewSummary(String masterId) async =>
      const MasterReviewSummary();

  @override
  Future<List<MasterReviewItem>> getMasterReviews({
    required String masterId,
    required MasterReviewSort sort,
    int page = 0,
    int size = kMasterReviewsPageSize,
  }) async => const <MasterReviewItem>[];
}

const Master _ownerMaster = Master(
  id: 'owner-1',
  firstName: 'Оксана',
  lastName: 'Швець',
  avgRating: 0,
  reviewCount: 0,
  type: MasterType.salonOwner,
  professionalTitle: 'Стиліст',
  bio: 'Стара біографія',
);

const Key _desc = Key('salon_description');
const Key _ownerTitle = Key('salon_owner_title');
const Key _ownerBio = Key('salon_owner_bio');
const Key _insta = Key('salon_instagram');
const Key _save = Key('about-save');

void main() {
  late FakeSalonRepository repo;
  late GoRouter router;
  late _RecMasterRepo masterRepo;
  late List<String> callLog;
  late bool? popResult;
  late bool popped;

  Future<void> pump(
    WidgetTester tester, {
    Salon salon = _bare,
    Master master = _ownerMaster,
    void Function(_RecMasterRepo)? configureOwner,
    // A never-ending spinner (loading state) cannot settle.
    bool settle = true,
    List<Object> extraOverrides = const <Object>[],
  }) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    callLog = <String>[];
    repo = FakeSalonRepository(salon: salon);
    masterRepo = _RecMasterRepo(
      master,
      log: callLog,
      salonCount: () => repo.updateRequests.length,
    );
    popResult = null;
    popped = false;
    router = GoRouter(
      initialLocation: '/start',
      routes: <RouteBase>[
        GoRoute(
          path: '/start',
          builder: (_, _) => Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                key: const Key('start'),
                onPressed: () async {
                  popResult = await context.push<bool>(
                    RouteNames.ownerSetupAbout,
                  );
                  popped = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: RouteNames.ownerSetupAbout,
          builder: (_, _) => const SalonAboutTaskScreen(salonId: _kSalonId),
        ),
      ],
    );
    addTearDown(router.dispose);
    configureOwner?.call(masterRepo);
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        authProvider.overrideWith(_Auth.new),
        salonRepositoryProvider.overrideWithValue(repo),
        masterRepositoryProvider.overrideWithValue(masterRepo),
        ...extraOverrides,
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start')));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      // fixed-wait-ok: the loading spinner never settles, so the route
      // transition is driven by one fixed frame step instead.
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  /// The promoted owner fields carry the Key on the wrapper, not the TextField.
  Finder fieldOf(Key k) => (k == _ownerTitle || k == _ownerBio)
      ? find.descendant(of: find.byKey(k), matching: find.byType(TextField))
      : find.byKey(k);

  Future<void> type(WidgetTester tester, Key field, String text) async {
    await tester.enterText(fieldOf(field), text);
    await tester.pump();
  }

  /// The CTA is live only while a field differs from what the salon has.
  bool saveEnabled(WidgetTester tester) =>
      tester.widget<NeumorphicButton>(find.byKey(_save)).onPressedAsync != null;

  testWidgets('opens with the intro, an empty description + Instagram, and '
      'Save disabled (nothing changed)', (tester) async {
    await pump(tester);

    expect(find.text(_l10n.salonSetupAboutIntroTitle), findsOneWidget);
    expect(find.text(_l10n.salonSetupAboutIntroLead), findsOneWidget);
    expect(find.text(_l10n.salonSetupAboutDescriptionHint), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(_desc)).controller!.text,
      isEmpty,
    );
    expect(find.byKey(const Key('salon_phone')), findsNothing);
    expect(saveEnabled(tester), isFalse);

    await tester.tap(find.byKey(_save), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repo.updateRequests, isEmpty);
    expect(popped, isFalse);
  });

  testWidgets(
    'a stored «@name» reopens as «name» (the field has its own «@»)',
    (tester) async {
      await pump(tester, salon: _bare.copyWith(instagramUrl: '@velvet_salon'));

      expect(
        tester.widget<TextField>(find.byKey(_insta)).controller!.text,
        'velvet_salon',
      );
      expect(saveEnabled(tester), isFalse);
    },
  );

  testWidgets('description + Instagram → ONE PATCH carrying both; name '
      'omitted; pops true', (tester) async {
    await pump(tester);

    await type(tester, _desc, 'Затишна студія манікюру');
    await type(tester, _insta, '@velvet_salon');
    expect(saveEnabled(tester), isTrue);
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    expect(repo.updateRequests, hasLength(1));
    final UpdateSalonRequest sent = repo.updateRequests.single;
    expect(sent.description, 'Затишна студія манікюру');
    // One leading «@» is stripped, as in the master «Про себе».
    expect(sent.instagramUrl, 'velvet_salon');
    expect(sent.name, isNull);
    expect(sent.phone, isNull);
    // The locality echo every salon PATCH carries, unchanged.
    expect(sent.street, _bare.street);
    expect(sent.buildingNo, _bare.buildingNo);
    expect(popped, isTrue);
    expect(popResult, isTrue);
  });

  testWidgets('Instagram alone is a valid save (description omitted)', (
    tester,
  ) async {
    await pump(tester);

    await type(tester, _insta, 'velvet_salon');
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    final UpdateSalonRequest sent = repo.updateRequests.single;
    expect(sent.instagramUrl, 'velvet_salon');
    expect(sent.description, isNull);
    expect(popResult, isTrue);
  });

  testWidgets('an emptied Instagram sends an empty string = clear', (
    tester,
  ) async {
    await pump(tester, salon: _bare.copyWith(instagramUrl: 'velvet_salon'));

    await type(tester, _insta, '');
    expect(saveEnabled(tester), isTrue);
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    expect(repo.updateRequests.single.instagramUrl, '');
    expect(popResult, isTrue);
  });

  testWidgets('an invalid Instagram shows the https copy and blocks the save', (
    tester,
  ) async {
    await pump(tester);

    await type(tester, _desc, 'Опис');
    await type(tester, _insta, 'not a handle!!');
    expect(find.text(_l10n.salonSetupAboutInstagramError), findsOneWidget);
    // The copy names the scheme the validator requires.
    expect(_l10n.salonSetupAboutInstagramError, contains('https://'));

    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    expect(repo.updateRequests, isEmpty);
    expect(popped, isFalse);
    expect(find.text(_l10n.salonSetupAboutInstagramError), findsOneWidget);

    // Fixing it clears the error and lets the save through.
    await type(tester, _insta, 'velvet_salon');
    expect(find.text(_l10n.salonSetupAboutInstagramError), findsNothing);
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();
    expect(repo.updateRequests, hasLength(1));
  });

  testWidgets('R8: with the keyboard open the Instagram error clears the '
      'pinned «Зберегти»', (tester) async {
    await pump(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    await type(tester, _desc, 'Опис');
    await type(tester, _insta, 'not a handle!!');
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    final Rect error = tester.getRect(
      find.text(_l10n.salonSetupAboutInstagramError),
    );
    expect(
      error.bottom,
      lessThanOrEqualTo(tester.getRect(find.byKey(_save)).top),
    );
  });

  testWidgets('the description is capped at 2000 characters', (tester) async {
    await pump(tester);

    await type(tester, _desc, 'а' * 2100);

    expect(
      tester.widget<TextField>(find.byKey(_desc)).controller!.text.length,
      kSalonAboutDescriptionMax,
    );
  });

  testWidgets('a failed save stays on the page with the error', (tester) async {
    await pump(tester);
    repo.updateError = const NetworkFailure();

    await type(tester, _desc, 'Опис');
    await tester.tap(find.byKey(_save));
    await tester.pump();
    await pumpVelvetSnackIn(tester);

    expect(popped, isFalse);
    expect(find.byKey(_desc), findsOneWidget);
    expect(repo.updateRequests, hasLength(1));
    // The typed text survives for a retry.
    expect(
      tester.widget<TextField>(find.byKey(_desc)).controller!.text,
      'Опис',
    );
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('closing without saving pops with no result', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('btn-back-salon-about-task')));
    await tester.pumpAndSettle();

    expect(popped, isTrue);
    expect(popResult, isNull);
    expect(repo.updateRequests, isEmpty);
  });

  // Security INFO (phase 671): a hostile scheme / host never reaches the wire.
  for (final String hostile in <String>[
    'javascript:alert(1)',
    'http://instagram.com/velvet_salon',
    'https://evil.com@instagram.com/velvet_salon',
    'https://instagram.com.evil.com/velvet_salon',
  ]) {
    testWidgets('hostile Instagram «$hostile» shows the error and sends no '
        'PATCH', (tester) async {
      await pump(tester);

      await type(tester, _desc, 'Опис');
      await type(tester, _insta, hostile);
      expect(find.text(_l10n.salonSetupAboutInstagramError), findsOneWidget);
      await tester.tap(find.byKey(_save));
      await tester.pumpAndSettle();

      expect(repo.updateRequests, isEmpty);
      expect(popped, isFalse);
      expect(find.text(_l10n.salonSetupAboutInstagramError), findsOneWidget);
    });
  }

  testWidgets('the dirty gate: editing then restoring the stored values '
      're-disables Save; whitespace alone is not a change', (tester) async {
    await pump(
      tester,
      salon: _bare.copyWith(
        description: 'Стара',
        instagramUrl: '@velvet_salon',
      ),
    );
    expect(saveEnabled(tester), isFalse);

    await type(tester, _desc, 'Нова');
    expect(saveEnabled(tester), isTrue);
    await type(tester, _desc, 'Стара');
    expect(saveEnabled(tester), isFalse);

    await type(tester, _desc, 'Стара   ');
    expect(saveEnabled(tester), isFalse);

    await type(tester, _insta, 'other');
    expect(saveEnabled(tester), isTrue);
    await type(tester, _insta, '@velvet_salon');
    expect(saveEnabled(tester), isFalse);
  });

  testWidgets('editing only the stored description → PATCH carries the '
      'description alone (Instagram omitted)', (tester) async {
    await pump(
      tester,
      salon: _bare.copyWith(description: 'Стара', instagramUrl: 'velvet_salon'),
    );

    await type(tester, _desc, 'Нова');
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    final UpdateSalonRequest sent = repo.updateRequests.single;
    expect(sent.description, 'Нова');
    expect(sent.instagramUrl, isNull);
    expect(sent.name, isNull);
    expect(popResult, isTrue);
  });

  testWidgets('a stored «@handle» with only the description changed is NOT '
      'resent (diffed against the NORMALISED stored value)', (tester) async {
    await pump(
      tester,
      salon: _bare.copyWith(
        description: 'Стара',
        instagramUrl: '@velvet_salon',
      ),
    );

    await type(tester, _desc, 'Нова');
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    final UpdateSalonRequest sent = repo.updateRequests.single;
    expect(sent.description, 'Нова');
    expect(sent.instagramUrl, isNull);
    expect(popResult, isTrue);
  });

  group('«Про вас як майстра» (674)', () {
    String textOf(WidgetTester t, Key k) =>
        t.widget<TextField>(fieldOf(k)).controller!.text;

    testWidgets('sits below Instagram, pre-filled from the owner profile; '
        'Save stays off', (tester) async {
      await pump(tester);

      expect(find.text(_l10n.salonSetupAboutOwnerSection), findsOneWidget);
      expect(textOf(tester, _ownerTitle), 'Стиліст');
      expect(textOf(tester, _ownerBio), 'Стара біографія');
      expect(
        tester.getTopLeft(find.byKey(_ownerTitle)).dy,
        greaterThan(tester.getBottomLeft(find.byKey(_insta)).dy),
      );
      expect(saveEnabled(tester), isFalse);
    });

    testWidgets('a title-only edit → ONE owner PATCH (title only, no bio / '
        'name / instagram / phone) and NO salon update', (tester) async {
      await pump(tester);

      await type(tester, _ownerTitle, 'Колорист');
      expect(saveEnabled(tester), isTrue);
      await tester.tap(find.byKey(_save));
      await tester.pumpAndSettle();

      expect(repo.updateRequests, isEmpty);
      expect(masterRepo.updates, hasLength(1));
      final MasterUpdate sent = masterRepo.updates.single;
      expect(sent.professionalTitle, 'Колорист');
      expect(sent.bio, isNull, reason: 'untouched (694 D7)');
      expect(sent.firstName, isNull);
      expect(sent.lastName, isNull);
      expect(sent.instagram, isNull);
      expect(sent.contactPhone, isNull);
      expect(sent.masterType, MasterType.salonOwner);
      expect(popResult, isTrue);
    });

    testWidgets('both sections changed → the salon save goes first, then '
        'the owner one', (tester) async {
      await pump(tester);
      await type(tester, _desc, 'Новий опис');
      await type(tester, _ownerTitle, 'Колорист');
      await tester.tap(find.byKey(_save));
      await tester.pumpAndSettle();

      expect(repo.updateRequests, hasLength(1));
      expect(masterRepo.updates, hasLength(1));
      // The salon PATCH had landed before the owner one started.
      expect(repo.updateRequests.single.description, 'Новий опис');
      expect(callLog, <String>['owner after 1 salon PATCH']);
      expect(popResult, isTrue);
    });

    testWidgets('a failed second save keeps the page open; the retry sends '
        'ONLY the owner fields', (tester) async {
      await pump(tester);
      masterRepo.updateError = const NetworkFailure();

      await type(tester, _desc, 'Новий опис');
      await type(tester, _ownerTitle, 'Колорист');
      await tester.tap(find.byKey(_save));
      await tester.pump();
      await pumpVelvetSnackIn(tester);

      expect(popped, isFalse);
      expect(repo.updateRequests, hasLength(1));
      expect(masterRepo.updates, hasLength(1));
      expect(textOf(tester, _ownerTitle), 'Колорист');
      expect(saveEnabled(tester), isTrue);
      await pumpPastVelvetSnack(tester);

      masterRepo.updateError = null;
      await tester.tap(find.byKey(_save));
      await tester.pumpAndSettle();

      // The salon was NOT sent again.
      expect(repo.updateRequests, hasLength(1));
      expect(masterRepo.updates, hasLength(2));
      expect(masterRepo.updates.last.professionalTitle, 'Колорист');
      expect(masterRepo.updates.last.instagram, isNull);
      expect(popResult, isTrue);
    });

    testWidgets('while the owner profile loads: a loading placeholder, the '
        'salon fields stay usable', (tester) async {
      final Completer<Master> gate = Completer<Master>();
      await pump(
        tester,
        configureOwner: (_RecMasterRepo r) => r.getGate = gate,
        settle: false,
      );

      expect(find.text(_l10n.salonSetupAboutOwnerSection), findsOneWidget);
      expect(find.byKey(const Key('about-owner-loading')), findsOneWidget);
      expect(find.byKey(_ownerTitle), findsNothing);
      expect(find.byKey(_desc), findsOneWidget);

      gate.complete(_ownerMaster);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('about-owner-loading')), findsNothing);
      expect(textOf(tester, _ownerTitle), 'Стиліст');
    });

    testWidgets('an owner profile read error shows the inline error; retry '
        'loads the fields', (tester) async {
      await pump(
        tester,
        configureOwner: (_RecMasterRepo r) =>
            r.getError = const NetworkFailure(),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('about-owner-error')), findsOneWidget);
      expect(find.byKey(_ownerTitle), findsNothing);

      masterRepo.getError = null;
      await tester.ensureVisible(
        find.byKey(const Key('error_state_retry_button')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('error_state_retry_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('about-owner-error')), findsNothing);
      expect(textOf(tester, _ownerTitle), 'Стиліст');
    });

    /// Opens the page, starts an owner save held on a gate, leaves the page
    /// while the PATCH is pending, then lets it finish. [reads] counts how
    /// often the probed provider was (re)read; returns it before and after.
    Future<(int, int)> closeMidOwnerSave(
      WidgetTester tester, {
      required ProviderListenable<Object?> probe,
      required int Function() reads,
      List<Object> extraOverrides = const <Object>[],
    }) async {
      final Completer<void> gate = Completer<void>();
      await pump(tester, extraOverrides: extraOverrides);
      masterRepo.updateGate = gate;
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(SalonAboutTaskScreen)),
      );
      final ProviderSubscription<Object?> keep = container.listen(
        probe,
        (_, _) {},
      );
      addTearDown(keep.close);
      await tester.pumpAndSettle();
      final int before = reads();
      expect(before, greaterThan(0));

      await type(tester, _ownerTitle, 'Колорист');
      await tester.tap(find.byKey(_save));
      await tester.pump();
      expect(masterRepo.updates, hasLength(1));

      // Leave the page (system back) while the PATCH is still pending.
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(SalonAboutTaskScreen), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();
      return (before, reads());
    }

    testWidgets('closing the page while the owner PATCH is in flight still '
        'refreshes the owner profile', (tester) async {
      final (int before, int after) = await closeMidOwnerSave(
        tester,
        probe: masterProfileProvider,
        reads: () => masterRepo.getCalls,
      );
      expect(after, greaterThan(before));
    });

    testWidgets('closing the page while the owner PATCH is in flight still '
        're-fetches /users/me (clientEditProfileProvider)', (tester) async {
      _CountingClientEdit.builds = 0;
      final (int before, int after) = await closeMidOwnerSave(
        tester,
        probe: clientEditProfileProvider,
        reads: () => _CountingClientEdit.builds,
        extraOverrides: <Object>[
          clientEditProfileProvider.overrideWith(_CountingClientEdit.new),
        ],
      );
      expect(after, greaterThan(before));
    });

    testWidgets('the owner fields are capped (title 100)', (tester) async {
      await pump(tester);
      await type(tester, _ownerTitle, 'а' * 150);
      expect(textOf(tester, _ownerTitle).length, kAboutMeTitleMax);
    });
  });

  group('694 — fresh data only', () {
    final Finder back = find.byKey(const Key('btn-back-salon-about-task'));
    final Finder save = find.byKey(_save);
    late HeldRead<Salon> salonRead;
    late _RecMasterRepo owner;
    late FakeSalonRepository salons;

    Future<StaleForm> start(
      WidgetTester tester,
      ProviderListenable<AsyncValue<Object?>> provider,
    ) async {
      salonRead = HeldRead<Salon>(_bare);
      salons = FakeSalonRepository(salon: _bare)
        ..getSalonOverride = salonRead.call;
      owner = _RecMasterRepo(
        _ownerMaster,
        log: <String>[],
        salonCount: () => salons.updateRequests.length,
      );
      final StaleForm form = StaleForm(
        tester,
        form: () => const SalonAboutTaskScreen(salonId: _kSalonId),
        provider: provider,
        overrides: <Object>[
          authProvider.overrideWith(_Auth.new),
          salonRepositoryProvider.overrideWithValue(salons),
          masterRepositoryProvider.overrideWithValue(owner),
        ],
      );
      await form.start();
      return form;
    }

    group('owner section', () {
      final Master b = _ownerMaster.copyWith(
        professionalTitle: 'Колорист',
        bio: 'Нова біографія',
      );

      Future<Completer<Master>> hold(
        WidgetTester tester,
        StaleForm form,
      ) async {
        final Completer<Master> gate = owner.getGate = Completer<Master>();
        form.container.invalidate(masterProfileProvider);
        await tester.pump();
        form.expectReloading();
        return gate;
      }

      void release(Completer<Master> gate, Master next) {
        owner
          ..profile = next
          ..getGate = null;
        gate.complete(next);
      }

      testWidgets(
        'a held reload: spinner, then only the edited field is sent',
        (tester) async {
          final StaleForm form = await start(tester, masterProfileProvider);
          final Completer<Master> gate = await hold(tester, form);

          await form.open(settle: false);
          expect(find.byKey(const Key('about-owner-loading')), findsOneWidget);
          expect(find.byKey(_ownerTitle), findsNothing);
          expect(back, findsOneWidget);

          release(gate, b);
          await tester.pumpAndSettle();
          expect(form.text('salon_owner_title'), 'Колорист');
          await form.type('salon_owner_bio', 'Моє');
          await form.tap(save);
          await tester.pumpAndSettle();
          expect(owner.updates.single.bio, 'Моє');
          expect(owner.updates.single.professionalTitle, isNull);
        },
      );

      testWidgets('a failed reload with an old value: error in the section', (
        tester,
      ) async {
        final StaleForm form = await start(tester, masterProfileProvider);
        final Completer<Master> gate = await hold(tester, form);
        owner.getGate = null;
        gate.completeError(const NetworkFailure());
        await tester.pumpAndSettle();
        form.expectFailedWithOldValue();

        await form.open();
        expect(find.byKey(const Key('about-owner-error')), findsOneWidget);
        expect(find.byKey(_ownerTitle), findsNothing);
      });

      testWidgets('a filled section keeps the typed text through a later '
          'reload and failure', (tester) async {
        final StaleForm form = await start(tester, masterProfileProvider);
        await form.open();
        await form.type('salon_owner_title', 'Моє');
        release(await hold(tester, form), b);
        await tester.pumpAndSettle();
        expect(form.text('salon_owner_title'), 'Моє');
        final Completer<Master> gate = await hold(tester, form);
        owner.getGate = null;
        gate.completeError(const NetworkFailure());
        await tester.pumpAndSettle();
        expect(form.text('salon_owner_title'), 'Моє');
        expect(find.byKey(const Key('about-owner-error')), findsNothing);
      });

      testWidgets('back during the PATCH: the reload still runs', (
        tester,
      ) async {
        final StaleForm form = await start(tester, masterProfileProvider);
        final Completer<void> patch = owner.updateGate = Completer<void>();
        await form.open();
        await form.type('salon_owner_title', 'Колорист');
        await form.tap(save);
        await form.tap(back);
        expect(find.byType(SalonAboutTaskScreen), findsNothing);

        patch.complete();
        await tester.pumpAndSettle();
        await form.open();
        expect(form.text('salon_owner_title'), 'Колорист');
      });

      testWidgets('an unknown outcome (timeout): one reload, the typed text '
          'stays', (tester) async {
        final StaleForm form = await start(tester, masterProfileProvider);
        owner.updateError = const NetworkFailure();
        await form.open();
        await form.type('salon_owner_title', 'Моє');
        final int before = owner.getCalls;
        await form.tap(save);
        await tester.pumpAndSettle();
        expect(owner.getCalls, before + 1);
        expect(form.text('salon_owner_title'), 'Моє');
        await form.drainSnack();
      });
    });

    group('salon section', () {
      final Salon b = _bare.copyWith(
        description: 'Свіжий опис',
        instagramUrl: 'fresh_salon',
      );
      final ProviderListenable<AsyncValue<Object?>> provider =
          salonManagementProfileProvider(_kSalonId);

      Future<void> hold(WidgetTester tester, StaleForm form) async {
        salonRead.hold();
        form.container.invalidate(salonManagementProfileProvider(_kSalonId));
        await tester.pump();
      }

      testWidgets(
        'a held reload: spinner, then only the edited field is sent',
        (tester) async {
          final StaleForm form = await start(tester, provider);
          await hold(tester, form);
          form.expectReloading();

          await form.open(settle: false);
          expect(find.byKey(const Key('salon-about-loading')), findsOneWidget);
          expect(find.byKey(_desc), findsNothing);
          expect(back, findsOneWidget);

          salonRead.release(b);
          await tester.pumpAndSettle();
          expect(form.text('salon_description'), 'Свіжий опис');
          await form.type('salon_instagram', 'mine');
          await form.tap(save);
          await tester.pumpAndSettle();
          expect(salons.updateRequests.single.instagramUrl, 'mine');
          expect(salons.updateRequests.single.description, isNull);
        },
      );

      testWidgets('a failed reload with an old value: error, back, retry', (
        tester,
      ) async {
        final StaleForm form = await start(tester, provider);
        await hold(tester, form);
        await form.failHeld(salonRead);
        form.expectFailedWithOldValue();

        await form.open();
        expect(find.byKey(const Key('salon-about-error')), findsOneWidget);
        expect(find.byKey(_desc), findsNothing);
        expect(back, findsOneWidget);
        salonRead.value = b;
        await form.retry();
        expect(form.text('salon_description'), 'Свіжий опис');
      });

      testWidgets('a filled form keeps the typed text through a later reload '
          'and failure', (tester) async {
        final StaleForm form = await start(tester, provider);
        await form.open();
        await form.type('salon_description', 'Моє');
        await hold(tester, form);
        salonRead.release(b);
        await tester.pumpAndSettle();
        expect(form.text('salon_description'), 'Моє');
        await hold(tester, form);
        await form.failHeld(salonRead);
        expect(form.text('salon_description'), 'Моє');
        expect(find.byKey(const Key('salon-about-error')), findsNothing);
      });
    });

    testWidgets('audit S1: salon part, after an unknown outcome the restored '
        'old description is sent', (tester) async {
      final StaleForm form = await start(
        tester,
        salonManagementProfileProvider(_kSalonId),
      );
      salons.updateError = const NetworkFailure();
      await form.open();
      await form.type('salon_description', 'Новий опис');
      await form.tap(save);
      await tester.pumpAndSettle();
      await form.drainSnack();

      salons.updateError = null;
      await form.type('salon_description', '');
      await form.tap(save);
      await tester.pumpAndSettle();

      expect(salons.updateRequests, hasLength(2));
      expect(salons.updateRequests.last.description, '');
    });

    testWidgets('audit S1: owner part, after an unknown outcome the restored '
        'old title is sent', (tester) async {
      final StaleForm form = await start(tester, masterProfileProvider);
      owner.updateError = const NetworkFailure();
      await form.open();
      final String old = form.text('salon_owner_title');
      await form.type('salon_owner_title', 'Колорист');
      await form.tap(save);
      await tester.pumpAndSettle();
      await form.drainSnack();

      owner.updateError = null;
      await form.type('salon_owner_title', old);
      await form.tap(save);
      await tester.pumpAndSettle();

      expect(owner.updates, hasLength(2));
      expect(owner.updates.last.professionalTitle, old);
    });
  });
}
