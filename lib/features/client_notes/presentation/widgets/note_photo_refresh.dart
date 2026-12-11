// M623 (D6) — signed photo URLs expire (15 min) and change on every fetch. A
// scope around a note's photos refetches the owning provider ONCE when the
// URLs are past `photoUrlsExpireAt`, or when a photo fails to load; a fresh
// note (new expiry) re-arms it. Never a refetch loop.

import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class NotePhotoRefreshScope extends ConsumerStatefulWidget {
  const NotePhotoRefreshScope({
    super.key,
    required this.note,
    required this.onRefresh,
    required this.child,
  });

  final ClientNote note;

  /// Invalidates the provider that owns [note].
  final VoidCallback onRefresh;
  final Widget child;

  /// The scope above [context], or `null` (a thumb outside a scope).
  static NotePhotoRefreshScopeState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<NotePhotoRefreshScopeState>();

  @override
  ConsumerState<NotePhotoRefreshScope> createState() =>
      NotePhotoRefreshScopeState();
}

class NotePhotoRefreshScopeState extends ConsumerState<NotePhotoRefreshScope> {
  /// Note ids already refetched in THIS scope's lifetime: one refetch per note,
  /// ever — a clock running ahead or a photo that always fails must not loop
  /// (each refetch brings a new expiry, so a flag reset on it would re-arm).
  final Set<String> _refreshed = <String>{};

  @override
  void initState() {
    super.initState();
    _checkExpiry();
  }

  @override
  void didUpdateWidget(NotePhotoRefreshScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Never re-armed by a new expiry alone; only an expired URL set that this
    // scope has not refetched yet (another note id) triggers a refresh.
    if (oldWidget.note.photoUrlsExpireAt != widget.note.photoUrlsExpireAt ||
        oldWidget.note.id != widget.note.id) {
      _checkExpiry();
    }
  }

  void _checkExpiry() {
    final DateTime? at = widget.note.photoUrlsExpireAt;
    if (at == null || widget.note.photos.isEmpty) return;
    // instant-ok: compares the signed-URL expiry INSTANT with now.
    if (!at.isAfter(ref.read(clockProvider)())) _refresh();
  }

  /// A photo failed to load.
  void reportLoadError() => _refresh();

  void _refresh() {
    if (!_refreshed.add(widget.note.id)) return;
    // Never mid-build: a thumb reports from its error builder.
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (mounted) widget.onRefresh();
    });
    // An idle screen schedules no frame of its own: without one the callback
    // above would wait for the next unrelated frame.
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
