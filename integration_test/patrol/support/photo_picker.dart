// Driving the system Photo Picker on the CI emulator (phase 692 § Picker fix).
//
// On API 36 the picker process can freeze. CI runs `am monitor -k`
// (pr-validate.yml), so Android kills the frozen picker before any «isn't
// responding» dialog, our app is back in front with «cancelled», and the picker
// is simply opened again. A failed test that leaves the picker in front hangs
// the rest of the suite, so every picker test cleans up on failure.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

const String _logName = 'patrol.photo_picker';

/// debugPrint, not dart:developer `log`: only this reaches logcat and the
/// Patrol output.
void _say(String message) => debugPrint('[$_logName] $message');

/// The system pickers: API 36, then the media module (AOSP, Google builds).
const List<String> _pickerPackages = <String>[
  'com.google.android.photopicker',
  'com.android.providers.media.module',
  'com.google.android.providers.media.module',
];

/// The picker grid is Compose with localised content descriptions
/// («Photo taken on …» / «Фото (знято …)»).
const List<String> _photoLabelParts = <String>['Photo taken on', 'знято'];

/// uCrop's Done (the toolbar check). It being on screen proves the pick landed.
const AndroidSelector cropDoneButton = AndroidSelector(
  resourceName: 'com.beautica.app.staging:id/menu_crop',
);

/// Selects the newest photo and returns once uCrop is in front.
///
/// Up to 3 rounds. After a miss: our app in front (the picker was killed) ->
/// [reopen] (the app's own buttons) without a back press, which would leave the
/// page; the picker in front -> back, then [reopen]; anything else -> fail at
/// once.
///
/// A tap that does not reach uCrop with the picker still in front means a slow
/// API 36 picker opened its PREVIEW: one back press returns to the grid.
Future<void> pickFirstPhoto(
  PatrolIntegrationTester $,
  Future<void> Function() reopen,
) async {
  const int rounds = 3;
  for (var round = 1; round <= rounds; round++) {
    // The pick of the previous round may have landed late.
    if (await _isOnScreen($, cropDoneButton)) return;

    final bool tapped = await _tapPhotoCell($);
    if (tapped && await _cropDoneAppears($)) return;

    _say('photo pick round $round missed (tapped: $tapped)');
    if (round == rounds) break;
    if (_appInFront($)) {
      _say('the picker is gone: opening it again');
      await reopen();
      continue;
    }
    if (!await _pickerInFront($)) {
      fail(
        await _screenDiagnostics(
          $,
          'neither the app nor the picker is in front',
        ),
      );
    }
    await $.platform.android.pressBack();
    if (!tapped) await reopen();
  }
  if (await _cropDoneAppears($)) return;
  fail(await _screenDiagnostics($, 'no photo cell found in the Photo Picker'));
}

/// Whether the Flutter activity is in front: not the picker, not uCrop.
bool _appInFront(PatrolIntegrationTester $) {
  final AppLifecycleState? state = $.tester.binding.lifecycleState;
  return state == null || state == AppLifecycleState.resumed;
}

Future<bool> _pickerInFront(PatrolIntegrationTester $) async {
  for (final String package in _pickerPackages) {
    if (await _isOnScreen($, AndroidSelector(applicationPackage: package))) {
      return true;
    }
  }
  return false;
}

/// Closes whatever is in front of the app: up to 4 rounds of «press back,
/// poll 10 s». Returns whether [isDone] became true.
Future<bool> closePicker(
  PatrolIntegrationTester $,
  bool Function() isDone,
) async {
  // Real waits, not pumps: a hidden app schedules no frame, so a pump could
  // block for as long as the picker stays in front.
  const Duration step = Duration(milliseconds: 500);
  const int stepsPerRound = 20;
  for (var round = 0; round < 4 && !isDone(); round++) {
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
      await closePicker($, () => _appInFront($));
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
Future<String> _screenDiagnostics(
  PatrolIntegrationTester $,
  String head,
) async {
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
