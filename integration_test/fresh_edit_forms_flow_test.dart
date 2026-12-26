// Phase 694 — an edit form reopened while the saved data still reloads.
//
// Each case: save one field, reopen while the reload is held, and check the
// form shows a spinner (never the old text), then the first change; a second
// save of another field keeps both.
//
// The FakeBackend is the only server; no socket.

import 'dart:async';

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/home/presentation/client_personal_info_edit_screen.dart';
import 'package:beautica_mobile/features/master/presentation/location_edit_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_about_task_screen.dart';
import 'package:beautica_mobile/features/services/presentation/service_edit_screen.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/app_harness.dart';
import '../test/helpers/overflow_guard.dart';

/// The text field under [key].
Finder _input(String key) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField));

String _text(WidgetTester tester, String key) =>
    tester.widget<TextField>(_input(key)).controller!.text;

Future<void> _type(WidgetTester tester, String key, String value) async {
  await tester.ensureVisible(_input(key));
  await AppHarness.settle(tester);
  await tester.enterText(_input(key), value);
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String key) async {
  // The previous save's snack covers the bottom button.
  await AppHarness.pumpUntilGone(tester, find.byType(VelvetSnack));
  final Finder button = find.byKey(Key(key));
  await tester.ensureVisible(button);
  await AppHarness.settle(tester);
  await tester.tap(button);
  await tester.pump();
}

/// Reopens [route] while the reload is held: a spinner and no [oldText].
Future<void> _reopenHeld(
  WidgetTester tester,
  GoRouter router, {
  required String route,
  required Type form,
  required String oldField,
}) async {
  unawaited(router.push(route));
  await AppHarness.pumpUntilFound(
    tester,
    find.descendant(
      of: find.byType(form),
      matching: find.byType(CircularProgressIndicator),
    ),
  );
  expect(find.byKey(Key(oldField)), findsNothing);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'master «Локація»: the reopened form waits for the saved street',
    (tester) async {
      final FakeBackend fb = FakeBackend()
        ..masterCity = 'Київ'
        ..masterCityId = 'city-kyiv'
        ..masterStreet = 'вул. Хрещатик'
        ..masterBuildingNo = '22';
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      router.go(RouteNames.masterMenu);
      await AppHarness.settle(tester);
      unawaited(router.push(RouteNames.masterEditLocation));
      await AppHarness.settle(tester);

      await _type(tester, 'field-street', 'вул. Липська');
      fb.holdGets('/masters/me');
      await _tap(tester, 'btn-save-location');
      await AppHarness.pumpUntilGone(tester, find.byType(LocationEditScreen));
      expect(fb.masterStreet, 'вул. Липська');

      await _reopenHeld(
        tester,
        router,
        route: RouteNames.masterEditLocation,
        form: LocationEditScreen,
        oldField: 'field-street',
      );
      fb.releaseGets();
      await AppHarness.settle(tester);

      expect(_text(tester, 'field-street'), 'вул. Липська');
      await _type(tester, 'field-buildingNo', '7');
      await _tap(tester, 'btn-save-location');
      await AppHarness.pumpUntilGone(tester, find.byType(LocationEditScreen));
      expect(fb.masterStreet, 'вул. Липська');
      expect(fb.masterBuildingNo, '7');
    },
  );

  testWidgets('client personal data: the reopened form waits for the saved '
      'name', (tester) async {
    final FakeBackend fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    router.go(RouteNames.clientHome);
    await AppHarness.settle(tester);
    unawaited(router.push(RouteNames.clientEditPersonal));
    await AppHarness.settle(tester);

    await _type(tester, 'field-firstName', 'Тарас');
    fb.holdGets('/users/me');
    await _tap(tester, 'btn-save-personal');
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.clientFirstName == 'Тарас',
      description: 'the PATCH to reach the fake backend',
    );
    // The save itself waits for the session reload, so the user leaves.
    router.pop();
    await AppHarness.pumpUntilGone(
      tester,
      find.byType(ClientPersonalInfoEditScreen),
    );

    await _reopenHeld(
      tester,
      router,
      route: RouteNames.clientEditPersonal,
      form: ClientPersonalInfoEditScreen,
      oldField: 'field-firstName',
    );
    fb.releaseGets();
    await AppHarness.settle(tester);

    expect(_text(tester, 'field-firstName'), 'Тарас');
    await _type(tester, 'field-lastName', 'Гончар');
    await _tap(tester, 'btn-save-personal');
    await AppHarness.settle(tester);
    expect(fb.clientFirstName, 'Тарас');
    expect(fb.clientLastName, 'Гончар');
  });

  testWidgets('service edit: the reopened form waits for the saved name', (
    tester,
  ) async {
    final FakeBackend fb = FakeBackend()..typedPatchPersists = true;
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
    router.go(RouteNames.services);
    await AppHarness.settle(tester);
    final String route = RouteNames.serviceEdit('assign-typed');
    unawaited(router.push(route));
    await AppHarness.settle(tester);

    await _type(tester, 'field-service-name', 'Манікюр новий');
    fb.holdGets('/independent-masters/me/services');
    await _tap(tester, 'btn-submit-service');
    await AppHarness.pumpUntilGone(tester, find.byType(ServiceEditScreen));

    await _reopenHeld(
      tester,
      router,
      route: route,
      form: ServiceEditScreen,
      oldField: 'field-service-name',
    );
    fb.releaseGets();
    await AppHarness.settle(tester);

    expect(_text(tester, 'field-service-name'), 'Манікюр новий');
    await _type(tester, 'field-service-duration', '90');
    await _tap(tester, 'btn-submit-service');
    await AppHarness.pumpUntilGone(tester, find.byType(ServiceEditScreen));
    expect(fb.lastTypedPatchBody?['name'], 'Манікюр новий');
    expect(fb.lastTypedPatchBody?['baseDurationMinutes'], 90);
    // The stored record holds both, not only the last request.
    unawaited(router.push(route));
    await AppHarness.settle(tester);
    expect(_text(tester, 'field-service-name'), 'Манікюр новий');
    expect(_text(tester, 'field-service-duration'), '90');
  });

  testWidgets('owner title in «Про салон»: the reopened section waits for the '
      'saved title', (tester) async {
    final FakeBackend fb =
        FakeBackend(masterRowId: 'owner-master-1', masterSalonId: 'salon-xyz')
          ..currentRole = UserRole.salonOwner
          ..hasMasterProfile = true;
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
    await AppHarness.settle(tester);
    unawaited(router.push(RouteNames.ownerSetupAbout));
    await AppHarness.settle(tester);

    await _type(tester, 'salon_owner_title', 'Колористка');
    fb.holdGets('/masters/me');
    await _tap(tester, 'about-save');
    await AppHarness.pumpUntilGone(tester, find.byType(SalonAboutTaskScreen));
    expect(fb.masterProfessionalTitle, 'Колористка');

    await _reopenHeld(
      tester,
      router,
      route: RouteNames.ownerSetupAbout,
      form: SalonAboutTaskScreen,
      oldField: 'salon_owner_title',
    );
    fb.releaseGets();
    await AppHarness.settle(tester);

    expect(_text(tester, 'salon_owner_title'), 'Колористка');
    await _type(tester, 'salon_owner_bio', 'Десять років досвіду');
    await _tap(tester, 'about-save');
    await AppHarness.pumpUntilGone(tester, find.byType(SalonAboutTaskScreen));
    expect(fb.masterProfessionalTitle, 'Колористка');
    expect(fb.masterBio, 'Десять років досвіду');
  });
}
