// Phase 676 (D6, D8, D14; AUTH-112, AUTH-123) — socialFlowProvider: the
// in-memory ticket state, the single-flight exchange and every clearing rule.
import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import 'package:beautica_mobile/features/auth/presentation/social_flow_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_social_ticket_clock.dart';
import 'package:beautica_mobile/core/time/social_ticket_clock.dart';
import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_social_sign_in_service.dart';

const SocialSignupRequired _signup = SocialSignupRequired(
  ticket: 't-signup',
  firstName: 'Олена',
  lastName: 'Коваль',
  maskedEmail: 'o***@gmail.com',
);

const SocialAccountExists _exists = SocialAccountExists(
  ticket: 't-link',
  maskedEmail: 'o***@gmail.com',
);

void _lifecycle(AppLifecycleState s) =>
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(s);

void _background() {
  _lifecycle(AppLifecycleState.inactive);
  _lifecycle(AppLifecycleState.hidden);
  _lifecycle(AppLifecycleState.paused);
}

void _foreground() {
  _lifecycle(AppLifecycleState.hidden);
  _lifecycle(AppLifecycleState.inactive);
  _lifecycle(AppLifecycleState.resumed);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSocialSignInService service;
  late FakeAuthRepository repo;
  late ProviderContainer container;
  late FakeSocialTicketClock ticketClock;

  SocialFlow flow() => container.read(socialFlowProvider.notifier);
  SocialFlowState st() => container.read(socialFlowProvider);

  setUp(() {
    _foreground();
    ticketClock = FakeSocialTicketClock();
    service = FakeSocialSignInService();
    repo = FakeAuthRepository()..socialSignInResult = _signup;
    container = ProviderContainer(
      overrides: [
        socialTicketClockProvider.overrideWithValue(ticketClock),
        socialSignInServiceProvider.overrideWithValue(service),
        authRepositoryProvider.overrideWith((_) => repo),
      ],
    );
    addTearDown(container.dispose);
    container.read(socialFlowProvider);
  });

  group('exchange (D3, D10, D14)', () {
    test('a credential is exchanged and the outcome returned', () async {
      service.enqueue(googleCredential('tok-A'));

      final SocialAttempt a = await flow().exchange();

      expect(a, isA<SocialAttemptResult>());
      expect(repo.socialSignInCalls.single.idToken, 'tok-A');
      // exchange never changes the flow state itself.
      expect(st().isIdle, isTrue);
    });

    test('cancel -> SocialAttemptCancelled, nothing sent', () async {
      service.enqueue(const SocialSignInCancelled());

      expect(await flow().exchange(), isA<SocialAttemptCancelled>());
      expect(repo.socialSignInCalls, isEmpty);
    });

    test('unavailable -> deviceUnavailable failure', () async {
      service.enqueue(const SocialSignInUnavailable());

      final SocialAttemptError e =
          await flow().exchange() as SocialAttemptError;

      expect(
        (e.failure as SocialAuthFailure).code,
        SocialAuthErrorCode.deviceUnavailable,
      );
    });

    test('a sheet failure -> failed, code text never leaks', () async {
      service.enqueue(const SocialSignInFailed('interrupted'));

      final SocialAttemptError e =
          await flow().exchange() as SocialAttemptError;

      expect((e.failure as SocialAuthFailure).code, SocialAuthErrorCode.failed);
    });

    test('a backend Failure is returned as SocialAttemptError', () async {
      repo.socialSignInResult = const NetworkFailure();

      final SocialAttemptError e =
          await flow().exchange() as SocialAttemptError;

      expect(e.failure, isA<NetworkFailure>());
    });

    test('an unexpected exception becomes failed, never thrown', () async {
      repo.socialSignInResult = null; // FakeAuthRepository throws Unimplemented

      final SocialAttemptError e =
          await flow().exchange() as SocialAttemptError;

      expect((e.failure as SocialAuthFailure).code, SocialAuthErrorCode.failed);
    });

    test('double tap: the second call is Busy, one authenticate', () async {
      service.hold = Completer<void>();

      final Future<SocialAttempt> first = flow().exchange();
      await pumpEventQueue();
      final SocialAttempt second = await flow().exchange();

      expect(second, isA<SocialAttemptBusy>());
      expect(flow().inFlight, isTrue);
      service.hold!.complete();
      await first;
      expect(service.authenticateCalls, 1);
      expect(flow().inFlight, isFalse);
    });

    test('after a network error a re-tap re-runs authenticate with a FRESH '
        'token (a used one is never resent)', () async {
      service
        ..enqueue(googleCredential('tok-1'))
        ..enqueue(googleCredential('tok-2'));
      repo.socialSignInResult = const NetworkFailure();
      expect(await flow().exchange(), isA<SocialAttemptError>());

      repo.socialSignInResult = _signup;
      expect(await flow().exchange(), isA<SocialAttemptResult>());

      expect(service.authenticateCalls, 2);
      expect(repo.socialSignInCalls.map((c) => c.idToken), <String>[
        'tok-1',
        'tok-2',
      ]);
    });
  });

  group('state', () {
    test('beginSignup holds ticket, names, masked email', () {
      flow().beginSignup(_signup);

      expect(st().isSignup, isTrue);
      expect(st().ticket, 't-signup');
      expect(st().firstName, 'Олена');
      expect(st().maskedEmail, 'o***@gmail.com');
    });

    test('beginLink: link phase, no locked identifier', () {
      flow().beginLink(_exists);

      expect(st().isLink, isTrue);
      expect(st().ticket, 't-link');
      expect(st().linkIdentifier, isNull);
    });

    test('toString never prints the ticket', () {
      flow().beginSignup(_signup);

      expect(st().toString(), isNot(contains('t-signup')));
      expect(st().toString(), contains('<redacted>'));
    });

    test('promoteToLink keeps the ticket and locks the phone', () {
      flow().beginSignup(_signup);

      final bool ok = flow().promoteToLink(phone: '+380501234567');

      expect(ok, isTrue);
      expect(st().isLink, isTrue);
      expect(st().isSignup, isFalse);
      expect(st().ticket, 't-signup');
      expect(st().linkIdentifier, '+380501234567');
    });

    test('promoteToLink false path: no ticket -> no-op, state unchanged', () {
      flow().beginSignup(_signup);
      flow().dropTicket();

      final bool ok = flow().promoteToLink(phone: '+380501234567');

      expect(ok, isFalse);
      expect(st().isSignup, isTrue);
      expect(st().isLink, isFalse);
      expect(st().linkIdentifier, isNull);
    });

    test('replaceTicket updates ticket + maskedEmail, keeps entered names', () {
      flow().beginSignup(_signup);
      flow().replaceTicket(
        const SocialSignupRequired(
          ticket: 't-new',
          firstName: 'Інна',
          lastName: 'Інша',
          maskedEmail: 'i***@gmail.com',
        ),
      );

      expect(st().ticket, 't-new');
      expect(st().maskedEmail, 'i***@gmail.com');
      expect(st().firstName, 'Олена');
      expect(st().lastName, 'Коваль');
      expect(st().isSignup, isTrue);
    });

    test('replaceTicket fills names that are still empty', () {
      flow().beginSignup(
        const SocialSignupRequired(
          ticket: 't',
          firstName: '',
          lastName: '',
          maskedEmail: 'o***@gmail.com',
        ),
      );
      flow().replaceTicket(_signup);

      expect(st().firstName, 'Олена');
      expect(st().lastName, 'Коваль');
    });

    test('replaceTicket on an idle flow is a no-op', () {
      flow().replaceTicket(_signup);

      expect(st().isIdle, isTrue);
      expect(st().ticket, isNull);
    });
  });

  group('D6 clearing triggers', () {
    test(
      'abandon (back out / cancel): ticket + phase cleared, signOut once',
      () async {
        flow().beginSignup(_signup);

        await flow().abandon();

        expect(st().isIdle, isTrue);
        expect(st().ticket, isNull);
        expect(service.signOutCalls, 1);
      },
    );

    test('abandon from link mode clears and signs out once', () async {
      flow().beginLink(_exists);

      await flow().abandon();

      expect(st().isIdle, isTrue);
      expect(service.signOutCalls, 1);
    });

    test('clear (success): ticket + phase cleared, NO provider signOut', () {
      flow().beginSignup(_signup);

      flow().clear();

      expect(st().isIdle, isTrue);
      expect(st().ticket, isNull);
      expect(service.signOutCalls, 0);
    });

    test('dropTicket (SOCIAL_TICKET_INVALID): ticket gone, draft stays', () {
      flow().beginSignup(_signup);

      flow().dropTicket();

      expect(st().ticket, isNull);
      expect(st().isSignup, isTrue);
      expect(st().firstName, 'Олена');
    });

    for (final (String name, void Function() go) in <(String, void Function())>[
      ('paused', () => _lifecycle(AppLifecycleState.paused)),
      ('hidden', () => _lifecycle(AppLifecycleState.hidden)),
      (
        'a background and resume',
        () {
          _background();
          _foreground();
        },
      ),
    ]) {
      test('$name within the TTL KEEPS the ticket (M688 D1)', () {
        flow().beginSignup(_signup);
        ticketClock.advance(kSocialTicketTtl - const Duration(seconds: 1));

        go();

        expect(st().ticket, 't-signup');
        expect(flow().liveTicket(), 't-signup');
      });
    }

    test('resume past the TTL drops the ticket only; names stay', () {
      flow().beginSignup(_signup);
      _background();
      ticketClock.advance(kSocialTicketTtl);
      _foreground();

      expect(st().ticket, isNull);
      expect(st().isSignup, isTrue);
      expect(st().firstName, 'Олена');
    });

    test('a device that slept (wall clock only) still expires the ticket', () {
      flow().beginLink(_exists);
      ticketClock.advanceWall(kSocialTicketTtl);

      expect(flow().liveTicket(), isNull);
      expect(st().isLink, isTrue);
    });

    test('a wall clock moved back cannot extend the ticket', () {
      flow().beginSignup(_signup);
      ticketClock
        ..advanceMonotonic(kSocialTicketTtl)
        ..advanceWall(const Duration(hours: -1));

      expect(flow().liveTicket(), isNull);
    });

    test('a replaced ticket restarts the TTL', () {
      flow().beginSignup(_signup);
      ticketClock.advance(const Duration(minutes: 14));
      flow().replaceTicket(_signup);
      ticketClock.advance(const Duration(minutes: 14));

      expect(flow().liveTicket(), 't-signup');
    });

    test(
      'inactive does NOT clear the ticket (system dialogs, split screen)',
      () {
        flow().beginSignup(_signup);

        _lifecycle(AppLifecycleState.inactive);

        expect(st().ticket, 't-signup');
      },
    );

    test('after clear() a later paused does nothing (observer removed)', () {
      flow().beginSignup(_signup);
      flow().clear();

      _background();

      expect(st().isIdle, isTrue);
    });
  });

  group('signOut is best effort', () {
    testWidgets('M691 D13: a hung signOut is dropped after 3 s; the flow is '
        'idle at once', (tester) async {
      flow().beginSignup(_signup);
      service.signOutHangs = true;
      bool done = false;

      unawaited(flow().abandon().then((_) => done = true));

      expect(st().isIdle, isTrue);
      // fixed-wait-ok: the 3 s limit itself is under test.
      await tester.pump(const Duration(milliseconds: 2999));
      expect(done, isFalse);
      // fixed-wait-ok: the 3 s limit itself is under test.
      await tester.pump(const Duration(milliseconds: 1));
      expect(done, isTrue);
    });

    test('abandon completes when signOut throws', () async {
      service.signOutError = StateError('boom');
      flow().beginSignup(_signup);

      await expectLater(flow().abandon(), completes);

      expect(st().isIdle, isTrue);
    });
  });
}
