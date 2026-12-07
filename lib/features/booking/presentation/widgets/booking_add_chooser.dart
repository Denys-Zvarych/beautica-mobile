// Phase 612 — the (+) chooser on «Записи»: «Запис» or «Нотатка».
//
// A plain `showVelvetSheet` with two shipped `VelvetSheetOptionRow`s — no new
// chrome. Shown only to roles that may write a note
// (`timeBlockWriteEnabled`); everyone else keeps (+) → booking create
// directly, and the empty-slot tap always opens booking create directly.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/navigation/overlay_navigation.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/velvet_sheet.dart';

/// What the user picked in the (+) chooser.
enum BookingAddChoice { booking, note }

/// Opens the chooser; resolves to the pick, or `null` when dismissed.
Future<BookingAddChoice?> showBookingAddChooser(BuildContext context) {
  return showVelvetSheet<BookingAddChoice>(
    context,
    builder: (BuildContext sheetContext) {
      final AppLocalizations l10n = AppLocalizations.of(sheetContext);
      return VelvetSheetChrome(
        title: l10n.timeBlockChooserTitle,
        children: <Widget>[
          VelvetSheetOptionRow(
            tapKey: bookingAddChooserBookingKey,
            label: l10n.timeBlockChooserBooking,
            leading: const Icon(Icons.event_available_rounded),
            onTap: () => dismissOverlay(sheetContext, BookingAddChoice.booking),
          ),
          VelvetSheetOptionRow(
            tapKey: bookingAddChooserNoteKey,
            label: l10n.timeBlockChooserNote,
            leading: const Icon(Icons.sticky_note_2_outlined),
            onTap: () => dismissOverlay(sheetContext, BookingAddChoice.note),
          ),
        ],
      );
    },
  );
}

/// «Запис» row.
const Key bookingAddChooserBookingKey = Key('booking-add-chooser-booking');

/// «Нотатка» row.
const Key bookingAddChooserNoteKey = Key('booking-add-chooser-note');
