// Phase 617 (D3, MED-48..50, MED-E13) — the read model behind the top
// «Завантаження 6 з 18…» pill. NOT a second queue: the portfolio edit
// controller (kept alive while it holds photos) is the one queue and the only
// writer here; this only mirrors counts so a widget WITHOUT a
// [PortfolioOwner] can render them.
//
// Several owners' batches at once (an owner with two salons) add up into ONE
// pill; `result` appears only when the last active owner has finished. A
// sign-out / account switch resets everything to idle with no result.

import 'dart:developer';

import 'package:beautica_mobile/core/media/portfolio/portfolio_batch_summary.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderListenableSelect;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'photo_upload_progress.freezed.dart';
part 'photo_upload_progress.g.dart';

/// What the pill renders. Idle = `total == 0 && result == null`.
@freezed
abstract class PhotoUploadProgress with _$PhotoUploadProgress {
  const factory PhotoUploadProgress({
    @Default(0) int done,
    @Default(0) int total,

    /// Set only when no owner is still uploading.
    PortfolioBatchSummary? result,
  }) = _PhotoUploadProgress;

  const PhotoUploadProgress._();

  bool get isIdle => total == 0 && result == null;

  /// A batch is running (no result yet).
  bool get isActive => total > 0 && result == null;

  /// The photo being sent now (1-based), clamped to [total].
  int get current => done + 1 > total ? total : done + 1;

  /// 0.0–1.0 for the determinate bar.
  double get fraction => total == 0 ? 0 : (done / total).clamp(0.0, 1.0);
}

class _OwnerEntry {
  _OwnerEntry({required this.total});

  int total;
  int done = 0;
  PortfolioBatchSummary? summary;
}

/// Phase 617 (MED-50) — the logout hook. A running portfolio queue registers
/// how to stop itself here; `AuthNotifier._runLogout` calls [abortAll] FIRST
/// THING. Deliberately NOT part of [PhotoUploadProgressNotifier]: that one
/// watches `authProvider`, and `authProvider` reading it would be a provider
/// cycle (Riverpod's debug assert). This holder watches nothing.
final class PortfolioUploadAborts {
  final Map<Object, void Function()> _aborts = <Object, void Function()>{};

  /// [abort] stops [owner]'s queue (replaces an older registration). [owner]
  /// is a [PortfolioOwner], or any other stable key (M626: the client-note
  /// photo queue registers itself here, so logout stops it too).
  void register(Object owner, void Function() abort) => _aborts[owner] = abort;

  /// Drops [owner]'s registration, only if it is still [abort] (an old batch
  /// must not unregister a newer one).
  void unregister(Object owner, void Function() abort) {
    if (_aborts[owner] == abort) _aborts.remove(owner);
  }

  /// Stops every registered queue (logout started).
  void abortAll() {
    final List<void Function()> all = _aborts.values.toList();
    _aborts.clear();
    for (final void Function() abort in all) {
      // One failing callback must not skip the rest (nor stop logout).
      try {
        abort();
      } on Object catch (e) {
        if (kDebugMode) {
          log(
            'Portfolio upload abort failed (tolerated): ${e.runtimeType}',
            name: 'media.portfolio',
            level: 900,
          );
        }
      }
    }
  }
}

@Riverpod(keepAlive: true)
PortfolioUploadAborts portfolioUploadAborts(Ref ref) => PortfolioUploadAborts();

@Riverpod(keepAlive: true)
class PhotoUploadProgressNotifier extends _$PhotoUploadProgressNotifier {
  final Map<Object, _OwnerEntry> _entries = <Object, _OwnerEntry>{};

  @override
  PhotoUploadProgress build() {
    // Sign-out / account switch → rebuild → idle, no result (MED-50).
    ref.watch(authProvider.select(authUserIdOrNull));
    _entries.clear();
    return const PhotoUploadProgress();
  }

  /// A batch of [total] uploads for [owner] starts. Drops a result still
  /// showing from an earlier batch. [owner] is a [PortfolioOwner] or, for
  /// client-note photo batches (M626), a per-batch key: batches under
  /// different keys that overlap add up into ONE pill.
  void begin(Object owner, int total) {
    _entries.removeWhere((_, _OwnerEntry e) => e.summary != null);
    _entries[owner] = _OwnerEntry(total: total);
    _publish();
  }

  /// One upload of [owner]'s batch settled.
  void step(Object owner) {
    final _OwnerEntry? e = _entries[owner];
    if (e == null || e.summary != null) return;
    if (e.done < e.total) e.done++;
    _publish();
  }

  /// [owner]'s batch ended with [summary] (`null` = nothing to say). Works
  /// without a prior [begin] (a batch whose photos were all skipped).
  void finish(Object owner, PortfolioBatchSummary? summary) {
    final _OwnerEntry? e = _entries[owner];
    if (summary == null) {
      _entries.remove(owner);
    } else {
      final _OwnerEntry entry = e ?? _OwnerEntry(total: summary.total);
      entry.done = entry.total;
      entry.summary = summary;
      _entries[owner] = entry;
    }
    _publish();
  }

  /// [owner]'s UNFINISHED queue was cancelled: no result shown. A finished
  /// entry (its summary still on the pill, MED-49) is never removed here — only
  /// the pill's own dismiss clears it.
  void cancel(Object owner) {
    final _OwnerEntry? e = _entries[owner];
    if (e == null || e.summary != null) return;
    _entries.remove(owner);
    _publish();
  }

  /// The pill's dismiss (timer or tap): clears a shown result.
  void dismissResult() {
    final int before = _entries.length;
    _entries.removeWhere((_, _OwnerEntry e) => e.summary != null);
    if (_entries.length != before) _publish();
  }

  void _publish() {
    if (_entries.isEmpty) {
      state = const PhotoUploadProgress();
      return;
    }
    final Iterable<_OwnerEntry> all = _entries.values;
    final int total = all.fold(0, (int s, _OwnerEntry e) => s + e.total);
    final int done = all.fold(0, (int s, _OwnerEntry e) => s + e.done);
    final bool active = all.any((_OwnerEntry e) => e.summary == null);
    state = PhotoUploadProgress(
      done: done,
      total: total,
      result: active ? null : _merge(all.map((e) => e.summary!).toList()),
    );
  }

  /// One summary → as is. Several → the worst outcome (priority 403 > failed
  /// > 409 > truncated > success) shows its OWN text and variant (MED-E13);
  /// only when every owner succeeded is the text the summed «Додано фото: N».
  PortfolioBatchSummary _merge(List<PortfolioBatchSummary> all) {
    if (all.length == 1) return all.single;
    PortfolioBatchSummary worst = all.first;
    for (final PortfolioBatchSummary s in all) {
      if (s.priority > worst.priority) worst = s;
    }
    final int added = all.fold(
      0,
      (int s, PortfolioBatchSummary e) => s + e.added,
    );
    final int failed = all.fold(
      0,
      (int s, PortfolioBatchSummary e) => s + e.failed,
    );
    final int total = all.fold(
      0,
      (int s, PortfolioBatchSummary e) => s + e.total,
    );
    return PortfolioBatchSummary(
      variant: worst.variant,
      text: worst.priority > 0
          ? worst.text
          : (AppLocalizations l) => l.portfolioPhotosAdded(added),
      added: added,
      failed: failed,
      total: total,
      priority: worst.priority,
    );
  }
}
