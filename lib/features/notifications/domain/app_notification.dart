// Phase 359 — in-app notification feed domain model.
//
// Pure Dart. Hydrated by `NotificationMapper.fromDto` off
// `GET /api/v1/notifications` (backend 334). The generated DTOs never escape
// the data layer.
//
// FORWARD COMPATIBILITY: an unrecognised `type` decodes to
// [AppNotificationType.unknown] and its target to [NoTarget] — a backend that
// ships an eleventh type must not blank the list.
//
// SCOPE: the feed is per USER, global across every salon an owner owns. Rows
// carry `params.salonName` so the UI can label which salon an item is about;
// nothing here is keyed by an "active salon".

import 'package:freezed_annotation/freezed_annotation.dart';

part 'app_notification.freezed.dart';

/// Backend notification types (mirror of `NotificationResponse.type`).
enum AppNotificationType {
  bookingCreated,
  bookingCancelledByClient,
  bookingDeclined,
  bookingNotCompleted,
  bookingRescheduled,
  reviewRequested,
  bookingCancelledSalonClosed,
  bookingCancelledMasterRemoved,
  reviewReceived,
  inviteAccepted,
  categoryRequestApproved,
  categoryRequestRejected,
  serviceTypeSuggestionApproved,
  serviceTypeSuggestionRejected,

  /// Phase 428 (backend 415) — to a REPORTER: the reported content was
  /// removed.
  reportContentRemoved,

  /// Phase 428 — to a REPORTER: no rule violation found (dismissed/restored).
  reportNoViolation,

  /// Phase 428 — to a REPORTER of a PROFILE: the report was reviewed (neutral
  /// copy — a profile outcome is never spelled out).
  reportReviewed,

  /// Phase 428 — to the AUTHOR: their content was removed by moderation. The
  /// variant is [NotificationParams.contentKind].
  contentRemoved,

  /// Phase 428 — to the SUBJECT of a review (the reviewed provider or client):
  /// a review about them was removed. `contentKind` is REVIEW / CLIENT_REVIEW;
  /// the copy is the same for both.
  reviewAboutYouRemoved,

  /// Phase 497 (backend 495) — to the booking's CLIENT: the visit is
  /// tomorrow / later today. Opens the booking detail like any booking item.
  bookingReminder,

  /// Phone-first auth (AUTH-D19) — the account's phone number was changed.
  /// `maskedContact` carries the masked new number. Leads nowhere (mark read).
  securityPhoneChanged,

  /// Phone-first auth (AUTH-D19) — the notifications email was changed.
  /// `maskedContact` carries the masked new address. Leads nowhere (mark read).
  securityEmailChanged,

  /// Phone-first hardening (AUTH-D26 a) — the account password was reset.
  /// Carries no contact value. Leads nowhere (mark read).
  securityPasswordReset,

  /// M677 (AUTH-117) — a sign-in provider was linked. `maskedContact` carries
  /// «Google o***@gmail.com» (or «Google ***»), shown verbatim. Tap opens
  /// «Вхід і безпека».
  securityIdentityLinked,

  /// M677 (AUTH-117) — a sign-in provider was unlinked (same shape).
  securityIdentityUnlinked,

  /// A wire value this build predates. Rendered as a generic row; never throws.
  unknown,
}

/// Phase 428 — the moderation-outcome types. They lead nowhere by design
/// (backend 415 D9): the mapper forces [NoTarget] for them whatever target the
/// wire carries.
extension AppNotificationTypeModeration on AppNotificationType {
  bool get isModerationOutcome => switch (this) {
    AppNotificationType.reportContentRemoved ||
    AppNotificationType.reportNoViolation ||
    AppNotificationType.reportReviewed ||
    AppNotificationType.contentRemoved ||
    AppNotificationType.reviewAboutYouRemoved => true,
    _ => false,
  };
}

/// AUTH-D19 / AUTH-D26 a — the account-security notices (phone /
/// notifications email changed, password reset). They lead nowhere: the mapper forces [NoTarget] for them whatever
/// target the wire (feed row or push) carries.
extension AppNotificationTypeSecurity on AppNotificationType {
  bool get isSecurityNotice => switch (this) {
    AppNotificationType.securityPhoneChanged ||
    AppNotificationType.securityEmailChanged ||
    AppNotificationType.securityPasswordReset ||
    AppNotificationType.securityIdentityLinked ||
    AppNotificationType.securityIdentityUnlinked => true,
    _ => false,
  };

  /// M677 — the link / unlink notices lead to «Вхід і безпека» (the others
  /// lead nowhere).
  bool get isIdentityNotice =>
      this == AppNotificationType.securityIdentityLinked ||
      this == AppNotificationType.securityIdentityUnlinked;
}

/// Where tapping a notification leads.
@freezed
sealed class NotificationTarget with _$NotificationTarget {
  /// Open the booking / visit detail.
  const factory NotificationTarget.booking({
    required String bookingId,
    String? appointmentId,
    String? salonId,
  }) = BookingTarget;

  /// Open the booking detail's review affordance.
  const factory NotificationTarget.bookingReview({required String bookingId}) =
      BookingReviewTarget;

  /// Open the salon's «Команда» tab.
  const factory NotificationTarget.salonTeam({required String salonId}) =
      SalonTeamTarget;

  /// Phase 412 — open the screen where the viewer's role manages services.
  /// Carries no id: the destination is decided by role (and, for an admin,
  /// the session's bound salon).
  const factory NotificationTarget.serviceCatalog() = ServiceCatalogTarget;

  /// M677 (D11, AUTH-117, AUTH-118) — open «Вхід і безпека». [unlinkProvider]
  /// (`GOOGLE` / `APPLE`, the provider NAME only) additionally opens that
  /// provider's unlink confirmation («Це не я — відключити»).
  const factory NotificationTarget.signInMethods({String? unlinkProvider}) =
      SignInMethodsTarget;

  /// Mark-read only.
  const factory NotificationTarget.none() = NoTarget;
}

/// Phase 428 — what kind of content a moderation-outcome notification is
/// about (backend `NotificationParams.contentKind`).
enum ModeratedContentKind { review, clientReview, portfolioPhoto, profile }

/// Display parameters. Every field is nullable: the backend nulls them when the
/// recipient lost access to the subject (e.g. removed from the salon), and the
/// UI must render a params-less row instead of crashing.
@freezed
abstract class NotificationParams with _$NotificationParams {
  const factory NotificationParams({
    String? counterpartName,
    String? serviceName,

    /// Number of services in the visit; `null` when absent.
    int? serviceCount,

    /// Booking start as an absolute instant (UTC). Kyiv-day display is the
    /// caller's job (`lib/shared/time/kyiv_day.dart`).
    DateTime? startsAt,

    /// Salon the item is about — the owner-multi-salon label.
    String? salonName,
    String? subjectName,

    /// Wire role name of the subject (`CLIENT`, `SALON_MASTER`, …); `null`
    /// when absent or unrecognised.
    String? subjectRole,

    /// Performing master's name — set by the backend only for salon
    /// owner/admin recipients of booking created / cancelled-by-client /
    /// rescheduled; `null` otherwise (never an error).
    String? masterName,

    /// Phase 412 — category of a category-request / service-type decision.
    String? categoryName,

    /// Phase 412 — admin's optional reject reason. Never logged.
    String? decisionReason,

    /// Phase 428 — the moderated content's kind, set only on the 4
    /// moderation-outcome types; `null` when absent or unrecognised.
    ModeratedContentKind? contentKind,

    /// Phone-first auth — the masked new phone / email on the two security
    /// notices; `null` when absent. Already masked by the backend.
    String? maskedContact,

    /// M678 (AUTH-118) — the wire provider names (`GOOGLE`, `APPLE`) of a
    /// password-reset notice that still lists MORE than one linked provider: the
    /// tile then offers one unlink action per provider. `null` for every other
    /// notice (one provider rides the target's `unlinkProvider`).
    List<String>? unlinkProviders,
  }) = _NotificationParams;

  const NotificationParams._();

  /// Deliberately omits every field: the reject reason is free text written
  /// by an admin and names are PII, and the freezed default would print them
  /// into any log / failure message that stringifies the params.
  @override
  String toString() => 'NotificationParams(<redacted>)';

  /// All-null params (lost access / absent payload).
  static const NotificationParams empty = NotificationParams();
}

/// One row of the feed.
@freezed
abstract class AppNotification with _$AppNotification {
  const factory AppNotification({
    required String id,
    required AppNotificationType type,
    required DateTime createdAt,
    required bool read,
    required NotificationTarget target,
    @Default(NotificationParams.empty) NotificationParams params,
  }) = _AppNotification;
}

/// One page of the feed, newest first.
@freezed
abstract class NotificationPage with _$NotificationPage {
  const factory NotificationPage({
    required List<AppNotification> items,
    required int page,
    required int size,
    required int totalElements,
    required int totalPages,
  }) = _NotificationPage;

  const NotificationPage._();

  /// Whether another page exists after this one.
  bool get hasNext => page + 1 < totalPages;
}
