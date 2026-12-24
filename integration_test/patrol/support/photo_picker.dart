// Driving the system Photo Picker on the CI emulator (phase 692 § Picker fix).
//
// On API 36 the picker process can freeze: Android shows «isn't responding»
// over it. The dialog hides the photo cells, and a back press closes the
// DIALOG, not the picker. A failed test that leaves the picker in front hangs
// the rest of the suite, so every picker step dismisses a freeze first and every
// picker test cleans up on failure.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

const String _logName = 'patrol.photo_picker';

/// debugPrint, not dart:developer `log`: only this reaches logcat and the
/// Patrol output.
void _say(String message) => debugPrint('[$_logName] $message');

/// The «Wait» button of the system «isn't responding» dialog, and its title.
const AndroidSelector _anrWait = AndroidSelector(
  resourceName: 'android:id/aerr_wait',
);
const AndroidSelector _anrTitle = AndroidSelector(
  resourceName: 'android:id/alertTitle',
);

/// `app_name` of every flavor (android/app/build.gradle.kts).
const String _appName = 'Beautica';

/// The picker grid is Compose with localised content descriptions
/// («Photo taken on …» / «Фото (знято …)»).
const List<String> _photoLabelParts = <String>['Photo taken on', 'знято'];

/// uCrop's Done (the toolbar check). It being on screen proves the pick landed.
const AndroidSelector cropDoneButton = AndroidSelector(
  resourceName: 'com.beautica.app.staging:id/menu_crop',
);

/// Taps «Wait» when a freeze dialog is on screen and returns true. A dialog
/// naming our own app fails the test: that freeze is our bug.
Future<bool> dismissPickerFreeze(PatrolIntegrationTester $) async {
  if (!await _isOnScreen($, _anrWait)) return false;
  for (final AndroidNativeView title in await _views($, _anrTitle)) {
    final String text = title.text ?? '';
    if (text.contains(_appName)) fail('our app is not responding: «$text»');
  }
  _say('the Photo Picker froze: tapping «Wait»');
  try {
    await $.platform.android.tap(_anrWait, timeout: const Duration(seconds: 5));
  } on Object catch (e) {
    _say('«Wait» was gone before the tap: ${e.runtimeType}');
  }
  return true;
}

/// Selects the newest photo and returns once uCrop is in front.
///
/// Up to 3 rounds. A miss after a freeze retries the same picker; a miss
/// without one presses back and calls [reopen] (the app's own buttons).
///
/// A tap that does not reach uCrop without a freeze means a slow API 36 picker
/// opened its PREVIEW: one back press returns to the grid.
Future<void> pickFirstPhoto(
  PatrolIntegrationTester $,
  Future<void> Function() reopen,
) async {
  const int rounds = 3;
  for (var round = 1; round <= rounds; round++) {
    var froze = await dismissPickerFreeze($);
    // The pick of the previous round may have landed late.
    if (await _isOnScreen($, cropDoneButton)) return;

    final bool tapped = await _tapPhotoCell($);
    if (tapped && await _cropDoneAppears($)) return;
    froze = await dismissPickerFreeze($) || froze;

    _say('photo pick round $round missed (tapped: $tapped)');
    if (round == rounds || froze) continue;
    await $.platform.android.pressBack();
    if (!tapped) await reopen();
  }
  if (await _cropDoneAppears($)) return;
  fail(await _pickerDiagnostics($));
}

/// Closes whatever is in front of the app: up to 4 rounds of «dismiss a
/// freeze, press back, poll 10 s». Returns whether [isDone] became true.
Future<bool> closePicker(
  PatrolIntegrationTester $,
  bool Function() isDone,
) async {
  // Real waits, not pumps: a hidden app schedules no frame, so a pump could
  // block for as long as the picker stays in front.
  const Duration step = Duration(milliseconds: 500);
  const int stepsPerRound = 20;
  for (var round = 0; round < 4 && !isDone(); round++) {
    await dismissPickerFreeze($);
    await $.platform.android.pressBack();
    for (var i = 0; i < stepsPerRound && !isDone(); i++) {
      await Future<void>.delayed(step);
    }
  }
  return isDone();
}

/// Runs [body]; on any error brings the app back to the front (best effort) and
/// rethrows, so one failure stays one red test.
Future<void> withPickerCleanup(
  PatrolIntegrationTester $,
  Future<void> Function() body,
) async {
  try {
    await body();
  } catch (_) {
    try {
      // No back press when the app is already in front: it would navigate.
      await closePicker($, () {
        final AppLifecycleState? state = $.tester.binding.lifecycleState;
        return state == null || state == AppLifecycleState.resumed;
      });
    } on Object catch (e) {
      _say('picker cleanup failed: ${e.runtimeType}');
    }
    rethrow;
  }
}

Future<List<AndroidNativeView>> _views(
  PatrolIntegrationTester $,
  AndroidSelector selector,
) async {
  try {
    return (await $.platform.android.getNativeViews(selector)).roots;
  } on Object catch (e) {
    _say('native view query failed: ${e.runtimeType}');
    return const <AndroidNativeView>[];
  }
}

Future<bool> _isOnScreen(
  PatrolIntegrationTester $,
  AndroidSelector selector,
) async => (await _views($, selector)).isNotEmpty;

Future<bool> _cropDoneAppears(PatrolIntegrationTester $) async {
  try {
    await $.platform.android.waitUntilVisible(
      cropDoneButton,
      timeout: const Duration(seconds: 15),
    );
    return true;
  } on Object {
    return false;
  }
}

Future<bool> _tapPhotoCell(PatrolIntegrationTester $) async {
  for (final String part in _photoLabelParts) {
    try {
      await $.platform.android.tap(
        AndroidSelector(contentDescriptionContains: part),
        timeout: const Duration(seconds: 15),
      );
      await _confirmPickerSelection($);
      return true;
    } on Object catch (e) {
      _say('no «$part» photo cell: ${e.runtimeType}');
    }
  }
  return false;
}

/// Some pickers (this repo's Samsung / Android 13 device) open the
/// GET_CONTENT Photo Picker in a confirm mode: the tap only CHECKS the photo
/// and a «Done» button commits it. Others return on the tap itself, so a
/// missing button is not an error.
Future<void> _confirmPickerSelection(PatrolIntegrationTester $) async {
  for (final String label in <String>['Done', 'Add', 'Готово', 'Додати']) {
    try {
      await $.platform.android.tap(
        AndroidSelector(text: label),
        timeout: const Duration(seconds: 4),
      );
      return;
    } on Object {
      // try the next label / the picker already closed
    }
  }
}

/// The failure message: what is actually on screen. Never replaces the real
/// failure with its own error. The dump holds gallery content descriptions, so
/// it is for the seeded CI fixture only (docs/ci/patrol.md § gallery seed).
Future<String> _pickerDiagnostics(PatrolIntegrationTester $) async {
  const String head = 'no photo cell found in the Photo Picker';
  try {
    final List<AndroidNativeView> pending = <AndroidNativeView>[
      ...(await $.platform.android.getNativeViews(null)).roots,
    ];
    final List<String> descriptions = <String>[];
    var count = 0;
    while (pending.isNotEmpty) {
      final AndroidNativeView view = pending.removeLast();
      count++;
      final String description = view.contentDescription ?? '';
      if (description.isNotEmpty) descriptions.add(description);
      pending.addAll(view.children.reversed);
    }
    return '$head: $count native views; first 10 content descriptions: '
        '${descriptions.take(10).toList()}';
  } on Object catch (e) {
    return '$head (native view dump failed: ${e.runtimeType})';
  }
}
