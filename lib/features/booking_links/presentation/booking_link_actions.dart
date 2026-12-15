// Phase 663 (D8) — the booking-link «Копіювати» / «Поділитися» handlers,
// PROMOTED out of `booking_link_screen.dart` so the setup hub's inline
// `BookingLinkCard` runs the very same code (one fix, every page).
//
// Moved verbatim — behaviour is unchanged: only `BookingLinkUrl.forSharing`
// output ever reaches the clipboard or the share sheet (413 audits), Copy
// sends `?s=c`, Share `?s=s` (phase 419).

import 'dart:developer';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/config/app_config.dart';
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/core/share/share_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/formatters/server_field_message.dart';

import '../domain/booking_link.dart';
import '../domain/booking_link_url.dart';

/// Copies [link]'s shareable URL (`?s=c`) and reports the outcome with a snack.
/// Resolves `true` once the link is on the clipboard.
Future<bool> copyBookingLink(
  BuildContext context,
  WidgetRef ref,
  BookingLink link,
) async {
  final AppLocalizations l10n = AppLocalizations.of(context);
  final String? raw = link.url;
  if (raw == null) return false;
  final String url = BookingLinkUrl.forSharing(
    raw,
    origin: AppConfig.publicWebOrigin,
    channel: BookingLinkChannel.copy,
  );
  final bool ok = await ref.read(clipboardServiceProvider).copyText(url);
  if (!context.mounted) return false;
  if (ok) {
    showSuccessSnack(context, l10n.bookingLinkCopied);
  } else {
    showErrorSnack(context, l10n.bookingLinkCopyFailed);
  }
  return ok;
}

/// Opens the system share sheet for [link] (`?s=s`).
Future<void> shareBookingLink(
  BuildContext context,
  WidgetRef ref,
  BookingLink link,
) async {
  final AppLocalizations l10n = AppLocalizations.of(context);
  final String? raw = link.url;
  if (raw == null) return;
  final String url = BookingLinkUrl.forSharing(
    raw,
    origin: AppConfig.publicWebOrigin,
    channel: BookingLinkChannel.share,
  );
  final String text = switch (link.kind) {
    BookingLinkKind.master => l10n.bookingLinkShareTextMaster(url),
    // The server-supplied name is stripped of bidi / control characters
    // so it cannot reorder or split the share text (MASVS-CODE-4).
    BookingLinkKind.salon => l10n.bookingLinkShareTextSalon(
      stripUnrenderableChars(link.displayName),
      url,
    ),
  };
  final ShareOutcome outcome = await ref
      .read(shareServiceProvider)
      .shareText(text);
  log('share outcome: ${outcome.name}', name: 'feature.booking_links');
  if (!context.mounted) return;
  if (outcome == ShareOutcome.failed) {
    showErrorSnack(context, l10n.bookingLinkShareFailed);
  }
}
