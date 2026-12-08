// Phase 608 — the recording [ClipboardService] fake integration flows share
// (promoted from `booking_links_flow_test.dart`'s private `_FakeClipboard`).

import 'package:beautica_mobile/core/share/clipboard_service.dart';

class FakeClipboardService implements ClipboardService {
  /// Texts passed to [copyText], in order.
  final List<String> copied = <String>[];

  @override
  Future<bool> copyText(String text) async {
    copied.add(text);
    return true;
  }
}
