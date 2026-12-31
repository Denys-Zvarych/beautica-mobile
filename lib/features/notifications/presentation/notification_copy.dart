// Phase 363 — every user-visible notification string, resolved from the ARB.
//
// Shape rules (so the copy stays scannable in a long list):
//  * the TITLE says what happened, in the reader's own terms;
//  * the BODY says to whom / what / when — a provider leads with the client
//    («Олена Коваль — Манікюр +2, пт, 3 жовтня, 14:30»), a client leads with
//    the service and ends with who provides it;
//  * `+N` = `serviceCount - 1`, appended to the first service of a visit;
//  * titles avoid gendered verbs: the API sends a display name, not a gender.
//
// AUDIENCE: the wire row carries no audience, so the types that read
// differently for a client and a provider (created, declined, rescheduled) are
// decided by the viewer's role — `isClient`.
//
// DATES: `startsAt` is a canonical-UTC instant; it is shown in Europe/Kyiv via
// the shared booking formatters (`toBeauticaTime`), never the device zone.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/booking_date_labels.dart';
import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';

import '../domain/app_notification.dart';

abstract final class NotificationCopy {
  /// Wire role name of an invited salon administrator.
  static const String _salonAdminWire = 'SALON_ADMIN';

  static String title(
    AppLocalizations l10n,
    AppNotificationType type, {
    required bool isClient,
  }) => switch (type) {
    // M528 — a client receives BOOKING_CREATED only for a link / walk-in
    // booking attached to their account (B527, NTF-67); the title matches the
    // backend push («Вас записано»). The provider copy is unchanged.
    AppNotificationType.bookingCreated =>
      isClient
          ? l10n.notificationTitleBookingCreatedClient
          : l10n.notificationTitleBookingCreated,
    AppNotificationType.bookingCancelledByClient =>
      l10n.notificationTitleCancelledByClient,
    AppNotificationType.bookingDeclined =>
      isClient
          ? l10n.notificationTitleDeclinedClient
          : l10n.notificationTitleDeclinedProvider,
    // M690 (D18) — a one-line title; the reason starts the body.
    AppNotificationType.bookingCancelledSalonClosed ||
    AppNotificationType.bookingCancelledMasterRemoved =>
      l10n.notificationTitleDeclinedClient,
    AppNotificationType.bookingRescheduled =>
      isClient
          ? l10n.notificationTitleRescheduledClient
          : l10n.notificationTitleRescheduledProvider,
    AppNotificationType.inviteAccepted => l10n.notificationTitleInviteAccepted,
    AppNotificationType.bookingNotCompleted =>
      l10n.notificationTitleNotCompleted,
    AppNotificationType.reviewRequested =>
      l10n.notificationTitleReviewRequested,
    AppNotificationType.reviewReceived => l10n.notificationTitleReviewReceived,
    AppNotificationType.categoryRequestApproved =>
      l10n.notificationTitleCategoryApproved,
    AppNotificationType.categoryRequestRejected =>
      l10n.notificationTitleCategoryRejected,
    AppNotificationType.serviceTypeSuggestionApproved =>
      l10n.notificationTitleServiceTypeApproved,
    AppNotificationType.serviceTypeSuggestionRejected =>
      l10n.notificationTitleServiceTypeRejected,
    // Phase 428 — role-agnostic (D6).
    AppNotificationType.reportContentRemoved ||
    AppNotificationType.reportNoViolation ||
    AppNotificationType.reportReviewed => l10n.notificationTitleReportReviewed,
    AppNotificationType.contentRemoved => l10n.notificationTitleContentRemoved,
    AppNotificationType.reviewAboutYouRemoved =>
      l10n.notificationTitleReviewAboutYouRemoved,
    AppNotificationType.bookingReminder =>
      l10n.notificationTitleBookingReminder,
    // Phone-first auth (AUTH-D19) — contact-change security notices.
    AppNotificationType.securityPhoneChanged =>
      l10n.notificationTitleSecurityPhoneChanged,
    AppNotificationType.securityEmailChanged =>
      l10n.notificationTitleSecurityEmailChanged,
    AppNotificationType.securityPasswordReset =>
      l10n.notificationTitleSecurityPasswordReset,
    AppNotificationType.securityIdentityLinked =>
      l10n.notificationTitleSecurityIdentityLinked,
    AppNotificationType.securityIdentityUnlinked =>
      l10n.notificationTitleSecurityIdentityUnlinked,
    AppNotificationType.securityStepUpLockout =>
      l10n.notificationTitleSecurityStepUpLockout,
    AppNotificationType.unknown => l10n.notificationTitleUnknown,
  };

  /// M690 (D13) — a masked contact keeps to ONE line of the two-line security
  /// row: whole up to 21 characters, else its first 19 and «…». The full value is
  /// in the security email.
  static String? _maskedContact(String? raw) => sanitize(
    raw,
    maxLength: raw != null && raw.length <= _maxWholeContact
        ? _maxWholeContact
        : _cutContactLength,
  );

  static const int _maxWholeContact = 21;
  static const int _cutContactLength = 19;

  /// The row's second line, or `null` when there is nothing honest to say (an
  /// unknown type carries no known params shape).
  ///
  /// A known type whose params are missing any field its template needs reads
  /// «Деталі більше недоступні» — the backend nulls them when the recipient
  /// lost access to the subject, and a half-filled sentence would mislead.
  ///
  /// [today] (phase 497) is the viewer's Kyiv «today» date token
  /// (`kyivToday(clock)`); only a `BOOKING_REMINDER` body reads it, to say
  /// «сьогодні» / «завтра». `null` → the reminder names the date instead.
  static String? body(
    AppLocalizations l10n,
    AppNotification item, {
    required bool isClient,
    bool showMaster = false,
    DateTime? today,
  }) {
    final NotificationParams p = item.params;
    if (item.type == AppNotificationType.unknown) return null;
    if (item.type == AppNotificationType.bookingReminder) {
      return _reminderBody(l10n, p.startsAt, today);
    }

    // Phase 428 — moderation outcomes: fixed, role-agnostic copy (D3/D6); no
    // names or UGC are carried, so there is no «params gone» case.
    //
    // Adding a moderation type (as REVIEW_ABOUT_YOU_REMOVED was):
    // regenerate the API, then one arm each in `AppNotificationType`,
    // `NotificationMapper.typeFromDto`, [title], this switch, [glyph] and
    // `isBookingNotificationType` (false) — the compiler flags every
    // exhaustive switch — plus its ARB keys and a `moderationNotif` fixture.
    switch (item.type) {
      case AppNotificationType.reportContentRemoved:
        return l10n.notificationBodyReportContentRemoved;
      case AppNotificationType.reportNoViolation:
        return l10n.notificationBodyReportNoViolation;
      case AppNotificationType.reportReviewed:
        // A confirmed PROFILE report gets its own line (the owner is
        // contacted); every other kind keeps the neutral one.
        return p.contentKind == ModeratedContentKind.profile
            ? l10n.notificationBodyReportReviewedProfile
            : l10n.notificationBodyReportReviewed;
      case AppNotificationType.contentRemoved:
        return switch (p.contentKind) {
          ModeratedContentKind.clientReview =>
            l10n.notificationBodyContentRemovedClientReview,
          ModeratedContentKind.portfolioPhoto =>
            l10n.notificationBodyContentRemovedPhoto,
          // REVIEW, plus the D3 fallback for null / PROFILE (never sent with
          // CONTENT_REMOVED — backend 415 D1).
          ModeratedContentKind.review ||
          ModeratedContentKind.profile ||
          null => l10n.notificationBodyContentRemovedReview,
        };
      case AppNotificationType.reviewAboutYouRemoved:
        return l10n.notificationBodyReviewAboutYouRemoved;
      // Phone-first auth (AUTH-D19) — the masked new contact when the wire
      // carries it, the support line alone otherwise (never «params gone»).
      case AppNotificationType.securityPhoneChanged:
        final String? phone = _maskedContact(p.maskedContact);
        return phone == null
            ? l10n.notificationBodySecuritySupport
            : l10n.notificationBodySecurityPhoneChanged(phone);
      case AppNotificationType.securityEmailChanged:
        final String? email = _maskedContact(p.maskedContact);
        // M690 (D7) — no address: the email was removed.
        return email == null
            ? l10n.notificationBodySecurityEmailRemoved
            : l10n.notificationBodySecurityEmailChanged(email);
      case AppNotificationType.securityStepUpLockout:
        return l10n.notificationBodySecurityStepUpLockout;
      // AUTH-D26 a — fixed copy, no contact value.
      case AppNotificationType.securityPasswordReset:
        // AUTH-118 — a still-linked provider: the tap offers the unlink.
        return item.target is SignInMethodsTarget
            ? l10n.notificationBodySecurityPasswordResetLinked
            : l10n.notificationBodySecurityPasswordReset;
      // M677 (AUTH-117) — the masked provider + email, VERBATIM (never
      // parsed): «Google o***@gmail.com» / «Google ***».
      case AppNotificationType.securityIdentityLinked:
      case AppNotificationType.securityIdentityUnlinked:
        final String? provider = _maskedContact(p.maskedContact);
        return provider == null
            ? l10n.notificationBodySecuritySupport
            : l10n.notificationBodySecurityIdentity(provider);
      default:
        break;
    }

    if (item.type == AppNotificationType.inviteAccepted) {
      final String? subject = sanitize(p.subjectName);
      if (subject == null) {
        return l10n.notificationsParamsGone;
      }
      final String role = p.subjectRole == _salonAdminWire
          ? l10n.notificationRoleSalonAdmin
          : l10n.notificationRoleSalonMaster;
      return l10n.notificationBodyInviteAccepted(subject, role);
    }

    if (isCatalogDecision(item.type)) return _decisionBody(l10n, item);

    final String? counterpart = sanitize(p.counterpartName);
    final String? serviceName = sanitize(p.serviceName);
    final DateTime? startsAt = p.startsAt;
    if (counterpart == null || serviceName == null || startsAt == null) {
      return l10n.notificationsParamsGone;
    }
    final int extra = (p.serviceCount ?? 1) - 1;
    final String service = extra > 0
        ? l10n.notificationServiceWithExtra(serviceName, extra)
        : serviceName;
    final String when = startsAtLabel(startsAt, today: today);
    final bool rescheduled =
        item.type == AppNotificationType.bookingRescheduled;
    if (isClient) {
      // M690 (D18) — the reason left the title.
      if (item.type == AppNotificationType.bookingCancelledSalonClosed) {
        return l10n.notificationBodyClientSalonClosed(service, when);
      }
      if (item.type == AppNotificationType.bookingCancelledMasterRemoved) {
        return l10n.notificationBodyClientMasterRemoved(service, when);
      }
      return rescheduled
          ? l10n.notificationBodyClientRescheduled(counterpart, service, when)
          : l10n.notificationBodyClient(counterpart, service, when);
    }
    // Optional suffix: a missing master is never «params gone».
    // Defense in depth: only a salon owner / admin viewer ever sees the master
    // suffix, whatever the wire carries.
    final String? master = showMaster ? sanitize(p.masterName) : null;
    if (master != null) {
      return rescheduled
          ? l10n.notificationBodyProviderRescheduledWithMaster(
              counterpart,
              service,
              when,
              master,
            )
          : l10n.notificationBodyProviderWithMaster(
              counterpart,
              service,
              when,
              master,
            );
    }
    return rescheduled
        ? l10n.notificationBodyProviderRescheduled(counterpart, service, when)
        : l10n.notificationBodyProvider(counterpart, service, when);
  }

  /// Whether [body] already names the salon, so the row needs no salon label:
  /// a client's created / cancelled / moved / review request / not completed
  /// row whose counterpart IS the salon. False when a field the sentence needs
  /// is missing («params gone» names nobody).
  static bool bodyNamesSalon(AppNotification item, {required bool isClient}) {
    final NotificationParams p = item.params;
    final String? salon = p.salonName;
    if (salon == null || !isClient) return false;
    final bool endsWithCounterpart = switch (item.type) {
      AppNotificationType.bookingCreated ||
      AppNotificationType.bookingDeclined ||
      AppNotificationType.bookingRescheduled ||
      AppNotificationType.reviewRequested ||
      AppNotificationType.bookingNotCompleted => true,
      _ => false,
    };
    if (!endsWithCounterpart || p.startsAt == null) return false;
    final String? counterpart = sanitize(p.counterpartName);
    if (counterpart == null || sanitize(p.serviceName) == null) return false;
    // Equal raw strings clean to the same value: no second pass.
    return p.counterpartName == salon || counterpart == sanitize(salon);
  }

  /// Phase 497 — «Ваш візит завтра о 14:00». The day word is computed HERE, at
  /// render time (D2), so a row read days later never says «завтра» wrongly.
  /// A null `startsAt` (the client lost access) reads «params gone».
  static String _reminderBody(
    AppLocalizations l10n,
    DateTime? startsAt,
    DateTime? today,
  ) {
    if (startsAt == null) return l10n.notificationsParamsGone;
    final DateTime visitDay = kyivDayOf(startsAt);
    final int? offset = today == null ? null : kyivDaysBetween(today, visitDay);
    final String day = switch (offset) {
      0 => l10n.notificationReminderDayToday,
      1 => l10n.notificationReminderDayTomorrow,
      _ => _dateLabel(visitDay, today),
    };
    return l10n.notificationBodyBookingReminder(day, formatSlotTime(startsAt));
  }

  /// Body line clamp for a decision row: the sentence (up to 2 lines) plus the
  /// reason line.
  static const int decisionBodyMaxLines = 3;

  /// Whether [type] is a phase-412 category-request / service-type decision
  /// (its body may carry a second «Причина: …» line).
  static bool isCatalogDecision(AppNotificationType type) => switch (type) {
    AppNotificationType.categoryRequestApproved ||
    AppNotificationType.categoryRequestRejected ||
    AppNotificationType.serviceTypeSuggestionApproved ||
    AppNotificationType.serviceTypeSuggestionRejected => true,
    _ => false,
  };

  /// Phase 412 — body of a category-request / service-type decision. A null
  /// required name (the request row was deleted) reads «params gone». The
  /// reason line («Причина: …») is added only on a `*Rejected` type with a
  /// non-blank reason; the reason is sanitised like every server string and is
  /// never logged.
  static String _decisionBody(AppLocalizations l10n, AppNotification item) {
    final NotificationParams p = item.params;
    final String? category = sanitize(p.categoryName);
    final String? serviceType = sanitize(p.serviceName);
    final String sentence;
    switch (item.type) {
      case AppNotificationType.categoryRequestApproved:
        if (category == null) return l10n.notificationsParamsGone;
        sentence = l10n.notificationBodyCategoryApproved(category);
      case AppNotificationType.categoryRequestRejected:
        if (category == null) return l10n.notificationsParamsGone;
        sentence = l10n.notificationBodyCategoryRejected(category);
      case AppNotificationType.serviceTypeSuggestionApproved:
        if (category == null || serviceType == null) {
          return l10n.notificationsParamsGone;
        }
        sentence = l10n.notificationBodyServiceTypeApproved(
          serviceType,
          category,
        );
      case AppNotificationType.serviceTypeSuggestionRejected:
        if (category == null || serviceType == null) {
          return l10n.notificationsParamsGone;
        }
        sentence = l10n.notificationBodyServiceTypeRejected(
          serviceType,
          category,
        );
      default:
        return l10n.notificationsParamsGone;
    }
    final bool rejected =
        item.type == AppNotificationType.categoryRequestRejected ||
        item.type == AppNotificationType.serviceTypeSuggestionRejected;
    final String? reason = rejected
        ? sanitize(
            p.decisionReason,
            maxLength: maxReasonLength,
            maxUnits: maxReasonOutputUnits,
          )
        : null;
    return reason == null
        ? sentence
        : '$sentence\n${l10n.notificationDecisionReason(reason)}';
  }

  // The code points are spelled as doubled-backslash escapes / char codes so
  // the SOURCE stays plain ASCII: a literal bidi character in a Dart string is
  // exactly what `text_direction_code_point_in_literal` forbids.
  static final RegExp _spaceLike = RegExp('[\\s\\u0085\\u2028\\u2029]+');

  /// Every control (`Cc`) and format (`Cf`) character — bidi controls and
  /// isolates, zero-width characters, soft hyphen, BOM, the tag block, the
  /// Egyptian / shorthand format controls — by Unicode category, EXCEPT ZWNJ /
  /// ZWJ (U+200C / U+200D), which emoji and several scripts need. Plus the
  /// blank-looking code points that are NOT `Cf`: Hangul fillers (U+115F,
  /// U+1160, U+3164, U+FFA0), braille blank (U+2800), U+FFF9..FFFC, combining
  /// grapheme joiner (U+034F) and the Khmer inherent vowels (U+17B4 / U+17B5).
  /// The escapes are doubled backslashes so the SOURCE stays plain ASCII.
  static final RegExp _invisible = RegExp(
    '(?![\\u200C\\u200D])[\\p{Cc}\\p{Cf}]'
    '|[\\u115F\\u1160\\u3164\\uFFA0\\u2800\\uFFF9-\\uFFFC\\u034F\\u17B4\\u17B5\\u{1D159}]',
    unicode: true,
  );

  /// A visible base character. A name with none is missing.
  static final RegExp _visible = RegExp(
    r'[\p{L}\p{N}\p{S}\p{P}]',
    unicode: true,
  );

  /// Longest value (in user-perceived characters) spliced into a sentence.
  static const int maxNameLength = 80;

  /// Longest admin reject reason (user-perceived characters); the backend
  /// allows 300 code points. The tile's line clamp bounds the display.
  static const int maxReasonLength = 300;

  /// UTF-16 budget for a reason — proportional to [maxReasonLength]
  /// (the name ratio is 320 / 80, relaxed to 2 units per grapheme).
  static const int maxReasonOutputUnits = 600;

  /// Most combining marks kept after one base character (zalgo defence).
  static const int maxCombiningRun = 2;

  /// Any mark (Mn / Mc / Me) by Unicode category, not by block, so Hebrew,
  /// Arabic, Cyrillic, Tibetan... marks are capped too. Variation selectors
  /// are also Mn; callers test [_isSelector] first.
  static final RegExp _mark = RegExp(r'\p{M}', unicode: true);

  static bool _isCombining(int r) => _mark.hasMatch(String.fromCharCode(r));

  static bool _isJoiner(int r) => r == 0x200C || r == 0x200D;

  /// Variation selectors: FE00..FE0F, Mongolian FVS (U+180B..180D) and the
  /// ideographic supplement (U+E0100..E01EF).
  static bool _isSelector(int r) =>
      (r >= 0xFE00 && r <= 0xFE0F) ||
      (r >= 0x180B && r <= 0x180D) ||
      (r >= 0xE0100 && r <= 0xE01EF);

  /// Drops every combining mark beyond [maxCombiningRun] in a row. ZWNJ / ZWJ
  /// and variation selectors are transparent to the run counter (they neither
  /// extend nor reset it), so interleaving them cannot defeat the cap;
  /// consecutive joiners collapse to one, and a base keeps one selector.
  static String _capMarks(String s) {
    final StringBuffer out = StringBuffer();
    int run = 0;
    bool prevJoiner = false;
    bool selectorSeen = false;
    // False at the start and right after a space: a mark there has no base
    // to attach to and would otherwise bind to the FSI / a separator.
    bool hasBase = false;
    for (final int r in s.runes) {
      if (_isJoiner(r)) {
        if (out.isEmpty || prevJoiner) continue;
        prevJoiner = true;
        out.writeCharCode(r);
        continue;
      }
      if (_isSelector(r)) {
        // At most one variation selector per base character.
        if (out.isEmpty || selectorSeen) continue;
        selectorSeen = true;
        out.writeCharCode(r);
        continue;
      }
      if (_isCombining(r)) {
        // A baseless mark is dropped outright and never counts toward the run.
        if (!hasBase) continue;
        run++;
        // A dropped mark writes nothing, so it must not separate two joiners.
        if (run > maxCombiningRun) continue;
      } else {
        run = 0;
        selectorSeen = false;
        hasBase = r != 0x20;
      }
      prevJoiner = false;
      out.writeCharCode(r);
    }
    return out.toString();
  }

  static final String _fsi = String.fromCharCode(0x2068);
  static final String _pdi = String.fromCharCode(0x2069);

  /// Cleans a SERVER-supplied name before it is spliced into a sentence.
  ///
  /// Pipeline: raw unit cap, strip control / format / filler characters,
  /// collapse whitespace and trim, cap marks / joiners / selectors, then cap
  /// to [maxNameLength] graphemes and [maxOutputUnits] units (whole graphemes,
  /// «…» re-appended within the budget), and only THEN check the final text
  /// has a visible base character. Wraps the result in FSI…PDI so even a
  /// legitimate right-to-left name cannot reorder the sentence. `null` when
  /// nothing visible is left (the caller treats that like a missing field).
  ///
  /// [maxLength] / [maxUnits] override the grapheme and UTF-16 caps (default:
  /// the name caps); only the admin reject reason passes larger ones.
  static String? sanitize(
    String? raw, {
    int maxLength = maxNameLength,
    int maxUnits = maxOutputUnits,
  }) {
    if (raw == null) return null;
    final String clean = _capMarks(
      _truncateUnits(raw, maxRawUnits)
          .replaceAll(_spaceLike, ' ')
          .replaceAll(_invisible, '')
          .replaceAll(_spaceLike, ' ')
          .trim(),
    );
    final String? capped = _capDisplay(clean, maxLength, maxUnits);
    if (capped == null) return null;
    return '$_fsi$capped$_pdi';
  }

  /// Caps [s] to [maxNameLength] graphemes and [maxOutputUnits] UTF-16 units,
  /// cutting only between graphemes. A cut re-appends «…» inside the budget
  /// and never leaves a dangling joiner / selector / mark before it. `null`
  /// when the kept text has no visible base (a lone «…» does not count).
  static String? _capDisplay(String s, int maxLength, int maxUnits) {
    String head = s;
    bool cut = false;
    // Graphemes never outnumber UTF-16 units, so a short string needs no scan.
    if (s.length > maxLength) {
      final List<String> kept = <String>[];
      int units = 0;
      for (final String g in s.characters) {
        if (kept.length == maxLength || units + g.length > maxUnits) {
          cut = true;
          break;
        }
        kept.add(g);
        units += g.length;
      }
      if (cut) {
        while (kept.isNotEmpty && units > maxUnits - 1) {
          units -= kept.removeLast().length;
        }
        head = _trimDangling(kept.join()).trimRight();
      }
    }
    if (!_visible.hasMatch(head)) return null;
    return cut ? '$head…' : head;
  }

  /// Drops trailing joiners, variation selectors and combining marks.
  static String _trimDangling(String s) {
    final List<int> r = s.runes.toList();
    while (r.isNotEmpty &&
        (_isJoiner(r.last) || _isSelector(r.last) || _isCombining(r.last))) {
      r.removeLast();
    }
    return String.fromCharCodes(r);
  }

  /// Hard bound on the raw input, in UTF-16 code units, before any pass runs.
  static const int maxRawUnits = 1024;

  /// Hard bound on the output: 80 graphemes x 4 UTF-16 units.
  static const int maxOutputUnits = 320;

  /// Cuts [s] to at most [max] UTF-16 units, never splitting a surrogate pair.
  static String _truncateUnits(String s, int max) {
    if (s.length <= max) return s;
    int end = max;
    final int last = s.codeUnitAt(end - 1);
    if (last >= 0xD800 && last <= 0xDBFF) end--;
    return s.substring(0, end);
  }

  /// «пт, 3 жовтня, 14:30», in Europe/Kyiv.
  static String startsAtLabel(DateTime startsAt, {DateTime? today}) {
    final DateTime local = toBeauticaTime(startsAt);
    return '${weekdayAbbrev(local.weekday)}, ${local.day} '
        '${monthGenitive(local.month)}${_year(local, today)}, '
        '${formatSlotTime(startsAt)}';
  }

  /// «пт, 3 жовтня» for a Kyiv calendar day token.
  static String _dateLabel(DateTime day, DateTime? today) =>
      '${weekdayAbbrev(day.weekday)}, ${day.day} ${monthGenitive(day.month)}'
      '${_year(day, today)}';

  /// [today] is a `kyivToday` date token: only its year is read.
  static String _year(DateTime local, DateTime? today) =>
      today == null ? '' : yearSuffixFor(local, today.year);

  /// The row timestamp, `HH:mm` in Europe/Kyiv.
  static String time(DateTime createdAt) => formatSlotTime(createdAt);

  /// Solid-fill rounded glyph per type (the nav/icon convention is solid,
  /// never stroked).
  static IconData glyph(AppNotificationType type) => switch (type) {
    AppNotificationType.bookingCreated => Icons.event_available_rounded,
    AppNotificationType.bookingCancelledByClient => Icons.event_busy_rounded,
    AppNotificationType.bookingDeclined => Icons.event_busy_rounded,
    AppNotificationType.bookingRescheduled => Icons.update_rounded,
    AppNotificationType.inviteAccepted => Icons.group_add_rounded,
    AppNotificationType.bookingNotCompleted => Icons.person_off_rounded,
    AppNotificationType.reviewRequested => Icons.rate_review_rounded,
    AppNotificationType.reviewReceived => Icons.star_rounded,
    AppNotificationType.bookingCancelledSalonClosed => Icons.storefront_rounded,
    AppNotificationType.bookingCancelledMasterRemoved =>
      Icons.person_remove_rounded,
    AppNotificationType.categoryRequestApproved ||
    AppNotificationType.serviceTypeSuggestionApproved =>
      Icons.check_circle_rounded,
    AppNotificationType.categoryRequestRejected ||
    AppNotificationType.serviceTypeSuggestionRejected => Icons.cancel_rounded,
    AppNotificationType.reportContentRemoved ||
    AppNotificationType.reportNoViolation ||
    AppNotificationType.reportReviewed => Icons.fact_check_rounded,
    AppNotificationType.contentRemoved => Icons.gpp_maybe_rounded,
    AppNotificationType.reviewAboutYouRemoved => Icons.reviews_rounded,
    AppNotificationType.bookingReminder => Icons.alarm_rounded,
    AppNotificationType.securityPhoneChanged ||
    AppNotificationType.securityEmailChanged ||
    AppNotificationType.securityPasswordReset ||
    AppNotificationType.securityIdentityLinked ||
    AppNotificationType.securityIdentityUnlinked ||
    AppNotificationType.securityStepUpLockout => Icons.security_rounded,
    AppNotificationType.unknown => Icons.notifications_rounded,
  };

  /// «Сьогодні» / «Вчора» / «Пн, 28 вересня» for a Kyiv calendar day token
  /// ([day] and [today] come from `kyivDayOf` / `kyivToday`).
  static String dayHeader(AppLocalizations l10n, DateTime day, DateTime today) {
    if (day == today) return l10n.relativeDateToday;
    if (day == DateTime(today.year, today.month, today.day - 1)) {
      return l10n.relativeDateYesterday;
    }
    return '${ukCapitalize(weekdayAbbrev(day.weekday))}, ${day.day} '
        '${monthGenitive(day.month)}';
  }
}
