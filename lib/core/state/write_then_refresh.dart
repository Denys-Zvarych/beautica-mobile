// Phase 694 (D6) — the one way a save reloads what it changed.
//
// The reload must not depend on the page that started the save: the user may
// press Back during the PATCH, and a timeout / 5xx / lost connection leaves the
// outcome unknown (the server may have saved it). So it runs straight after the
// write, before any `mounted` check, through a container that outlives the page.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../errors/failures.dart';

/// Runs [write], then [refresh] exactly once.
///
/// [refresh] also runs when [write] throws, and the error is rethrown. Only a
/// [ValidationFailure] skips it: the server rejected the input, nothing was
/// saved — unless it says [ValidationFailure.partiallySaved]. On the error path
/// the refresh is started but not waited for, so the error reaches the user at
/// once.
Future<T> writeThenRefresh<T>(
  Future<T> Function() write, {
  required FutureOr<void> Function() refresh,
  bool refreshOnSuccess = true,
}) async {
  final T result;
  try {
    result = await write();
  } on ValidationFailure catch (failure) {
    if (failure.partiallySaved) unawaited(Future<void>.sync(refresh));
    rethrow;
  } catch (_) {
    unawaited(Future<void>.sync(refresh));
    rethrow;
  }
  if (refreshOnSuccess) await refresh();
  return result;
}

/// [writeThenRefresh] for a write that RETURNS its [Failure], where success is
/// handled by the caller: [refresh] runs only when the write failed with
/// anything but a [ValidationFailure].
Future<Failure?> refreshOnFailedWrite(
  Future<Failure?> Function() write, {
  required FutureOr<void> Function() refresh,
}) async {
  try {
    await writeThenRefresh<void>(
      () async {
        final Failure? failure = await write();
        if (failure != null) throw failure;
      },
      refresh: refresh,
      refreshOnSuccess: false,
    );
    return null;
  } on Failure catch (failure) {
    return failure;
  }
}

/// The app's root [ProviderContainer], taken through the root navigator's
/// context. Call it BEFORE the await: it outlives the calling page and every
/// nested `ProviderScope` (e.g. the salon's `serviceTargetProvider` scope).
ProviderContainer rootContainerOf(BuildContext context) =>
    ProviderScope.containerOf(
      Navigator.maybeOf(context, rootNavigator: true)?.context ?? context,
      listen: false,
    );
