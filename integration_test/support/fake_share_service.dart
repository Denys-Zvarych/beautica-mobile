// Phase 608 — the recording [ShareService] fake integration flows share
// (promoted from `booking_links_flow_test.dart`'s private `_FakeShare`).

import 'package:beautica_mobile/core/share/share_service.dart';
import 'package:share_plus/share_plus.dart';

/// One recorded [ShareService.shareFiles] call.
class SharedFiles {
  const SharedFiles({required this.files, required this.text});

  final List<XFile> files;
  final String? text;
}

class FakeShareService implements ShareService {
  /// Texts passed to [shareText], in order.
  final List<String> shared = <String>[];

  /// Calls to [shareFiles], in order.
  final List<SharedFiles> sharedFiles = <SharedFiles>[];

  @override
  Future<ShareOutcome> shareText(String text, {String? subject}) async {
    shared.add(text);
    return ShareOutcome.shared;
  }

  @override
  Future<ShareOutcome> shareFiles(
    List<XFile> files, {
    String? text,
    String? subject,
  }) async {
    sharedFiles.add(SharedFiles(files: files, text: text));
    return ShareOutcome.shared;
  }
}
