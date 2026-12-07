// Phase 367 (9.6) — PROMOTED out of `master_avatar_upload_test.dart` (Phase
// 073) so the owner / admin / client own-avatar E2E reuses the SAME headless
// pick → crop → compress stand-in instead of copying it.

import 'dart:io';

import 'package:beautica_mobile/core/media/pick/crop_labels.dart';
import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:beautica_mobile/core/media/pick/media_kind.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_backend.dart';
import 'fixture_avatar_bytes.dart';

/// Materialises the embedded fixture JPEG into the system temp dir (once per
/// run) and returns its ABSOLUTE path. A relative `integration_test/...` path
/// does not exist on a device (only the host working tree has it).
String ensureAvatarFixtureFile() {
  final File f = File(
    '${Directory.systemTemp.path}/beautica_avatar_fixture.jpg',
  );
  if (!f.existsSync() || f.lengthSync() == 0) {
    f.writeAsBytesSync(decodeAvatarFixtureBytes(), flush: true);
  }
  return f.absolute.path;
}

/// Headless stand-in for the native pick → crop → compress plugins: hands the
/// fixture JPEG through the REAL `MediaPickService` pipeline.
final class FixtureAvatarGateway implements ImagePickGateway {
  int picks = 0;
  bool cancelPick = false;

  /// Phase 613 — how many copies of the fixture `pickMultiImage` returns, and
  /// the `limit` it was last asked for. Defaults to ONE photo: the portfolio
  /// «Галерея» path is now a multi-pick, so a flow that taps the gallery once
  /// models a user picking one photo (0 would read as a silent cancel).
  int multiPickCount = 1;
  int? lastLimit;

  /// How many times the crop screen was reached (portfolio must stay at 0).
  int cropCalls = 0;
  CropLabels? lastCropLabels;

  @override
  Future<String?> pickImage(
    MediaPickSource source, {
    required int maxDimension,
  }) async {
    picks++;
    if (cancelPick) return null;
    return ensureAvatarFixtureFile();
  }

  @override
  Future<List<String>> pickMultiImage({
    required int maxDimension,
    required int limit,
  }) async {
    lastLimit = limit;
    if (cancelPick) return <String>[];
    // The real pipeline deletes each picked scratch file after compressing,
    // so every pick gets its OWN copy of the fixture.
    final String src = ensureAvatarFixtureFile();
    return <String>[
      for (var i = 0; i < multiPickCount; i++)
        (await File(src).copy(
          '${Directory.systemTemp.path}/beautica_multi_${DateTime.now().microsecondsSinceEpoch}_$i.jpg',
        )).path,
    ];
  }

  @override
  Future<String?> cropImage(
    String sourcePath, {
    required MediaSpec spec,
    required int quality,
    CropLabels? labels,
  }) async {
    cropCalls++;
    lastCropLabels = labels;
    return sourcePath;
  }

  @override
  Future<String?> compress(
    String sourcePath,
    String targetPath, {
    required int maxWidth,
    required int maxHeight,
    required int quality,
    required bool keepExif,
  }) async {
    await File(sourcePath).copy(targetPath);
    return targetPath;
  }

  @override
  Future<List<String>> retrieveLostData() async => const <String>[];
}

/// Phase 367 QA — the locked rule "a personal avatar is set only by the person
/// themselves", asserted on the WIRE for every own-avatar request [fb] saw:
///
/// * `POST /api/v1/media/avatar` — exact path, no query, and a multipart body
///   whose ONLY part is `file` (no `userId` / `targetUserId` / `user_id`
///   form field, no second file part);
/// * `DELETE /api/v1/media/avatar` — exact path, no query, no body.
///
/// [uploads] / [deletes] pin how many requests were inspected, so a run that
/// never reached the server cannot pass vacuously.
void expectSelfOnlyAvatarRequests(
  FakeBackend fb, {
  required int uploads,
  int deletes = 0,
}) {
  expect(fb.mediaAvatarUploadUris, hasLength(uploads));
  expect(fb.mediaAvatarUploadPartNames, hasLength(uploads));
  expect(fb.mediaAvatarDeleteUris, hasLength(deletes));
  for (final Uri u in fb.mediaAvatarUploadUris) {
    expect(u.path, '/api/v1/media/avatar');
    expect(u.query, isEmpty, reason: 'POST names no target user (query)');
  }
  for (final List<String> parts in fb.mediaAvatarUploadPartNames) {
    expect(parts, <String>[
      'file',
    ], reason: 'the multipart body carries ONLY the file part — no user id');
  }
  for (final Uri u in fb.mediaAvatarDeleteUris) {
    expect(u.path, '/api/v1/media/avatar');
    expect(u.query, isEmpty, reason: 'DELETE names no target user (query)');
  }
  for (final Object? body in fb.mediaAvatarDeleteBodies) {
    expect(body, isNull, reason: 'DELETE carries no body (no user id)');
  }
}
