// Phase 694 (D6 + D7) — which fields of an edit form the server may hold a
// different value of than the form was filled with.
//
// A form sends only what differs from its start values. After a save with an
// UNKNOWN outcome (anything but a [ValidationFailure]) the server may have
// saved it, so the start values of the sent fields can no longer be trusted:
// they count as changed (Save enabled, always sent) until a save succeeds.

import '../errors/failures.dart';

/// The sent fields of the saves whose outcome is unknown. One per form.
class UnconfirmedFields {
  final Set<String> _fields = <String>{};

  bool get isNotEmpty => _fields.isNotEmpty;

  /// [value] to send for [field], or `null` (omit) when it is still the
  /// [start] value and the server is known to hold that.
  String? changed(String field, String value, String start) =>
      value != start || _fields.contains(field) ? value : null;

  /// Records how a save of [sent] ended; `null` [failure] = it was saved.
  void settle(Failure? failure, Iterable<String> sent) {
    if (failure == null) {
      _fields.clear();
    } else if (failure is! ValidationFailure) {
      _fields.addAll(sent);
    }
  }

  /// [settle] around a [write] of [sent] that throws on failure.
  Future<T> track<T>(Iterable<String> sent, Future<T> Function() write) async {
    final T result;
    try {
      result = await write();
    } on Failure catch (failure) {
      settle(failure, sent);
      rethrow;
    } catch (_) {
      _fields.addAll(sent);
      rethrow;
    }
    settle(null, sent);
    return result;
  }
}
