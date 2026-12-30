// Phase 758 (D21) — the photo FILES on the phone. flutter_cache_manager 3.4.1
// dropped its list entry but deleted the wrong path, so files stayed: they are
// swept once after the update, and every logout empties both folders.
//
// Only regular files directly in the two cache folders; links are never
// followed; nothing here throws or logs a path.

import 'dart:developer';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../storage/ios_reinstall_guard.dart';

/// Cache key, and folder name under the temporary directory, of the public
/// photo cache.
const String kPublicPhotoCacheFolder = 'beauticaImages';

/// The same for the private client-note photo cache.
const String kNotePhotoCacheFolder = 'beauticaNoteImages';

const List<String> _folders = <String>[
  kPublicPhotoCacheFolder,
  kNotePhotoCacheFolder,
];

/// Zero-byte "sweep done" mark in the application-support directory: a cleared
/// cache or a logout does not repeat the sweep.
const String kMediaFilesSweptMarkerName = 'beautica_media_files_swept';

/// File times come in whole seconds: without this margin a photo written just
/// after the start could count as older than it.
const Duration kMediaSweepCutoffMargin = Duration(seconds: 2);

/// How long after the first frame `main` starts the sweep.
const Duration kMediaSweepDelay = Duration(seconds: 5);

/// Deletes, once per installation, the photo files last modified before
/// [processStart] (minus [kMediaSweepCutoffMargin]). The mark is set only when
/// every such file is gone; otherwise the next start tries again. [delete] is a
/// test seam.
Future<void> sweepOldMediaCacheFiles(
  DateTime processStart, {
  @visibleForTesting Future<void> Function(File file)? delete,
}) async {
  try {
    final InstallMarker marker = FileInstallMarker(
      () async => (await getApplicationSupportDirectory()).path,
      name: kMediaFilesSweptMarkerName,
    );
    if (await marker.exists()) return;
    final DateTime cutoff = processStart.subtract(kMediaSweepCutoffMargin);
    final bool complete = await _deleteFiles(
      (File file) async => (await file.stat()).modified.isBefore(cutoff),
      delete,
    );
    if (complete) await marker.create();
  } on Object catch (e) {
    _logFailure('sweep', e);
  }
}

/// Deletes every photo file in both folders, listed by the cache or not,
/// whatever its time. Files written after the listing stay. [delete] is a test
/// seam.
Future<void> deleteAllMediaCacheFiles({
  @visibleForTesting Future<void> Function(File file)? delete,
}) async {
  try {
    final bool complete = await _deleteFiles((File _) async => true, delete);
    if (complete) return;
    // A file stayed: drop the sweep mark so that the next start sweeps again.
    final File mark = File(
      '${(await getApplicationSupportDirectory()).path}'
      '${Platform.pathSeparator}$kMediaFilesSweptMarkerName',
    );
    if (await mark.exists()) await mark.delete();
  } on Object catch (e) {
    _logFailure('delete', e);
  }
}

/// Lists both folders first, then deletes what [wanted] accepts. One failed
/// file does not stop the others. `false` when anything could not be done.
Future<bool> _deleteFiles(
  Future<bool> Function(File file) wanted,
  Future<void> Function(File file)? delete,
) async {
  final String temp = (await getTemporaryDirectory()).path;
  bool complete = true;
  final List<File> files = <File>[];
  for (final String name in _folders) {
    try {
      final String path = '$temp${Platform.pathSeparator}$name';
      final FileSystemEntityType type = await FileSystemEntity.type(
        path,
        followLinks: false,
      );
      // Missing (or not a real folder): nothing of ours to delete.
      if (type != FileSystemEntityType.directory) continue;
      await for (final FileSystemEntity entry in Directory(
        path,
      ).list(followLinks: false)) {
        if (entry is File) files.add(entry);
      }
    } on Object catch (e) {
      complete = false;
      _logFailure('list', e);
    }
  }
  for (final File file in files) {
    try {
      if (!await wanted(file)) continue;
      await (delete == null ? file.delete() : delete(file));
    } on PathNotFoundException {
      // Already gone (the cache's own clean-up).
    } on Object catch (e) {
      complete = false;
      _logFailure('delete', e);
    }
  }
  return complete;
}

/// The type only: an IO error message carries file paths.
void _logFailure(String step, Object error) => log(
  'photo file $step failed (${error.runtimeType})',
  name: 'core.media',
  level: 900,
);
