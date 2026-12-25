// A signed-out, always-succeeding own-avatar upload, for tests that only care
// about what the editor does AFTER a change (the result snack).

import 'package:beautica_mobile/core/media/pick/crop_labels.dart';
import 'package:beautica_mobile/core/media/pick/image_source_sheet.dart';
import 'package:beautica_mobile/core/media/upload/avatar_upload_controller.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pump_app.dart';
import 'velvet_snack_matchers.dart';

class _SignedOutAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.unauthenticated();
}

class _SucceedingAvatarUpload extends AvatarUploadController {
  @override
  AvatarUploadState build() => const AvatarUploadState.idle();

  @override
  Future<AvatarChangeResult> change(
    ImageSourceChoice source, {
    CropLabels? labels,
    AvatarPrecache? precache,
  }) async => const AvatarChangeSucceeded();
}

/// The provider overrides the flow needs.
List<Object> get scriptedAvatarOverrides => <Object>[
  authProvider.overrideWith(_SignedOutAuth.new),
  avatarUploadControllerProvider.overrideWith(_SucceedingAvatarUpload.new),
];

/// Badge tap -> source sheet -> gallery, leaving the result snack fully shown.
Future<void> changeAvatarFromGallery(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('avatar-edit-badge')));
  await tester.pumpUntilFound(find.byKey(const Key('image-source-gallery')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('image-source-gallery')));
  await tester.pumpAndSettle();
  await pumpVelvetSnackIn(tester);
}
