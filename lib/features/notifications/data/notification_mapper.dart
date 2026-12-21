// Phase 359 — notification feed mapper (generated DTO → domain).
//
// NULLABILITY POLICY — every generated field is nullable (SpringDoc emits no
// `required` list), so this is the one place the domain's shape is decided:
//   • a row with no `id` or no `createdAt` is DROPPED (returns null): without
//     an id it cannot be marked read, without a timestamp it cannot be sorted
//     or grouped. Dropping one row beats failing the page. So is a row whose
//     `id` is not a UUID (it is interpolated into a URL path).
//   • unknown / absent `type`  → [AppNotificationType.unknown] + [NoTarget].
//   • unknown / absent `kind`, or a kind whose required id is missing
//                              → [NoTarget].
//   • absent `params`          → [NotificationParams.empty].
//   • absent `read`            → `false` (the safe side: it stays visible).

import 'dart:developer';

import 'package:beautica_api/beautica_api.dart' as api;
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart'
    show EqualUnmodifiableListView;

import '../../../core/network/api_enum_names.dart';
import '../../../shared/validators/uuid_validator.dart';
import '../domain/app_notification.dart';
import '../domain/push_tap.dart';

abstract final class NotificationMapper {
  static AppNotificationType typeFromDto(
    api.NotificationResponseTypeEnum? dto,
  ) {
    if (dto == null || isOpenApiUnknownDefault(dto)) {
      return AppNotificationType.unknown;
    }
    if (dto == api.NotificationResponseTypeEnum.BOOKING_CREATED) {
      return AppNotificationType.bookingCreated;
    }
    if (dto == api.NotificationResponseTypeEnum.BOOKING_CANCELLED_BY_CLIENT) {
      return AppNotificationType.bookingCancelledByClient;
    }
    if (dto == api.NotificationResponseTypeEnum.BOOKING_DECLINED) {
      return AppNotificationType.bookingDeclined;
    }
    if (dto == api.NotificationResponseTypeEnum.BOOKING_NOT_COMPLETED) {
      return AppNotificationType.bookingNotCompleted;
    }
    if (dto == api.NotificationResponseTypeEnum.BOOKING_RESCHEDULED) {
      return AppNotificationType.bookingRescheduled;
    }
    if (dto == api.NotificationResponseTypeEnum.REVIEW_REQUESTED) {
      return AppNotificationType.reviewRequested;
    }
    if (dto ==
        api.NotificationResponseTypeEnum.BOOKING_CANCELLED_SALON_CLOSED) {
      return AppNotificationType.bookingCancelledSalonClosed;
    }
    if (dto ==
        api.NotificationResponseTypeEnum.BOOKING_CANCELLED_MASTER_REMOVED) {
      return AppNotificationType.bookingCancelledMasterRemoved;
    }
    if (dto == api.NotificationResponseTypeEnum.REVIEW_RECEIVED) {
      return AppNotificationType.reviewReceived;
    }
    if (dto == api.NotificationResponseTypeEnum.INVITE_ACCEPTED) {
      return AppNotificationType.inviteAccepted;
    }
    if (dto == api.NotificationResponseTypeEnum.CATEGORY_REQUEST_APPROVED) {
      return AppNotificationType.categoryRequestApproved;
    }
    if (dto == api.NotificationResponseTypeEnum.CATEGORY_REQUEST_REJECTED) {
      return AppNotificationType.categoryRequestRejected;
    }
    if (dto ==
        api.NotificationResponseTypeEnum.SERVICE_TYPE_SUGGESTION_APPROVED) {
      return AppNotificationType.serviceTypeSuggestionApproved;
    }
    if (dto ==
        api.NotificationResponseTypeEnum.SERVICE_TYPE_SUGGESTION_REJECTED) {
      return AppNotificationType.serviceTypeSuggestionRejected;
    }
    // Phase 428 — moderation outcomes (backend 415).
    if (dto == api.NotificationResponseTypeEnum.REPORT_CONTENT_REMOVED) {
      return AppNotificationType.reportContentRemoved;
    }
    if (dto == api.NotificationResponseTypeEnum.REPORT_NO_VIOLATION) {
      return AppNotificationType.reportNoViolation;
    }
    if (dto == api.NotificationResponseTypeEnum.REPORT_REVIEWED) {
      return AppNotificationType.reportReviewed;
    }
    if (dto == api.NotificationResponseTypeEnum.CONTENT_REMOVED) {
      return AppNotificationType.contentRemoved;
    }
    if (dto == api.NotificationResponseTypeEnum.REVIEW_ABOUT_YOU_REMOVED) {
      return AppNotificationType.reviewAboutYouRemoved;
    }
    // Phase 497 — visit reminder (backend 495).
    if (dto == api.NotificationResponseTypeEnum.BOOKING_REMINDER) {
      return AppNotificationType.bookingReminder;
    }
    // Phone-first auth (AUTH-D19) — contact-change security notices.
    if (dto == api.NotificationResponseTypeEnum.SECURITY_PHONE_CHANGED) {
      return AppNotificationType.securityPhoneChanged;
    }
    if (dto == api.NotificationResponseTypeEnum.SECURITY_EMAIL_CHANGED) {
      return AppNotificationType.securityEmailChanged;
    }
    // Phone-first hardening (AUTH-D26 a) — password-reset security notice.
    if (dto == api.NotificationResponseTypeEnum.SECURITY_PASSWORD_RESET) {
      return AppNotificationType.securityPasswordReset;
    }
    // M677 (AUTH-117) — sign-in method link / unlink notices.
    if (dto == api.NotificationResponseTypeEnum.SECURITY_IDENTITY_LINKED) {
      return AppNotificationType.securityIdentityLinked;
    }
    if (dto == api.NotificationResponseTypeEnum.SECURITY_IDENTITY_UNLINKED) {
      return AppNotificationType.securityIdentityUnlinked;
    }
    return AppNotificationType.unknown;
  }

  static NotificationTarget targetFromDto(api.NotificationTarget? dto) {
    final kind = dto?.kind;
    if (dto == null || kind == null || isOpenApiUnknownDefault(kind)) {
      return const NotificationTarget.none();
    }
    // Both ids are interpolated into route paths: a non-UUID value downgrades
    // the whole target to [NoTarget]. Only the REASON is logged, never the value.
    final String? bookingId = _nonBlank(dto.bookingId);
    final String? salonId = _nonBlank(dto.salonId);
    if ((bookingId != null && !isUuid(bookingId)) ||
        (salonId != null && !isUuid(salonId))) {
      if (kDebugMode) {
        log(
          'dropping notification target with a non-UUID id',
          name: 'feature.notifications.mapper',
          level: 900,
        );
      }
      return const NotificationTarget.none();
    }
    if (kind == api.NotificationTargetKindEnum.BOOKING && bookingId != null) {
      // `appointmentId` is optional and reaches routing too (untrusted FCM
      // data): a non-UUID value is dropped, the booking target itself stays.
      final String? rawAppointmentId = _nonBlank(dto.appointmentId);
      final String? appointmentId =
          rawAppointmentId != null && isUuid(rawAppointmentId)
          ? rawAppointmentId
          : null;
      if (rawAppointmentId != null && appointmentId == null && kDebugMode) {
        log(
          'dropping non-UUID appointmentId from notification target',
          name: 'feature.notifications.mapper',
          level: 900,
        );
      }
      return NotificationTarget.booking(
        bookingId: bookingId,
        appointmentId: appointmentId,
        salonId: salonId,
      );
    }
    if (kind == api.NotificationTargetKindEnum.BOOKING_REVIEW &&
        bookingId != null) {
      return NotificationTarget.bookingReview(bookingId: bookingId);
    }
    if (kind == api.NotificationTargetKindEnum.SALON_TEAM && salonId != null) {
      return NotificationTarget.salonTeam(salonId: salonId);
    }
    if (kind == api.NotificationTargetKindEnum.SERVICE_CATALOG) {
      return const NotificationTarget.serviceCatalog();
    }
    return const NotificationTarget.none();
  }

  /// Phase 068 — builds the target from an FCM `data` map (backend 339) and
  /// DELEGATES to [targetFromDto], so feed and push share one validation path
  /// (UUID checks, [NoTarget] fallback). Non-string / absent / unknown
  /// `targetKind` → [NoTarget]. Never throws.
  static NotificationTarget targetFromPushData(Map<String, dynamic> d) {
    final String? kindName = _pushString(d['targetKind']);
    if (kindName == null) return const NotificationTarget.none();
    // Wire name → generated member by lookup (never `valueOf`, whose
    // fallback member would masquerade as data). Unknown → [NoTarget].
    final api.NotificationTargetKindEnum? kind = api
        .NotificationTargetKindEnum
        .values
        .where((e) => knownEnumName(e) == kindName)
        .firstOrNull;
    if (kind == null) return const NotificationTarget.none();
    final api.NotificationTarget dto = api.NotificationTarget(
      (b) => b
        ..kind = kind
        ..bookingId = _pushString(d['bookingId'])
        ..appointmentId = _pushString(d['appointmentId'])
        ..salonId = _pushString(d['salonId']),
    );
    return targetFromDto(dto);
  }

  /// Phase 068 — decodes an FCM `data` map. `null` (ignore the message) when
  /// `notificationId` is absent / not a UUID. `v` is not gated: known keys are
  /// always parsed, an unknown `type` / `targetKind` degrades to
  /// [AppNotificationType.unknown] / [NoTarget] (same rule as [fromDto]).
  static PushTap? pushTapFromData(Map<String, dynamic> d) {
    final String? id = _pushString(d['notificationId']);
    if (id == null || !isUuid(id)) return null;
    final String? typeName = _pushString(d['type']);
    final AppNotificationType type = typeFromDto(
      api.NotificationResponseTypeEnum.values
          .where((e) => knownEnumName(e) == typeName)
          .firstOrNull,
    );
    return PushTap(
      notificationId: id,
      type: type,
      // Unknown types, moderation outcomes (phase 428) AND security notices
      // (AUTH-D19) never navigate, whatever target the wire carries.
      target: type.isIdentityNotice
          ? const NotificationTarget.signInMethods()
          : type == AppNotificationType.unknown ||
                type.isModerationOutcome ||
                type.isSecurityNotice
          ? const NotificationTarget.none()
          : targetFromPushData(d),
    );
  }

  static String? _pushString(Object? v) => v is String ? _nonBlank(v) : null;

  static NotificationParams paramsFromDto(api.NotificationParams? dto) {
    if (dto == null) return NotificationParams.empty;
    return NotificationParams(
      counterpartName: _nonBlank(dto.counterpartName),
      serviceName: _nonBlank(dto.serviceName),
      serviceCount: dto.serviceCount,
      startsAt: dto.startsAt?.toUtc(),
      salonName: _nonBlank(dto.salonName),
      subjectName: _nonBlank(dto.subjectName),
      subjectRole: knownEnumName(dto.subjectRole),
      masterName: _nonBlank(dto.masterName),
      categoryName: _nonBlank(dto.categoryName),
      decisionReason: _nonBlank(dto.decisionReason),
      contentKind: contentKindFromDto(dto.contentKind),
      maskedContact: _nonBlank(dto.maskedContact),
      unlinkProviders: _manyUnlinkProviders(dto.unlinkActions),
    );
  }

  /// M678 (AUTH-118) — the known providers of a reset notice's `unlinkActions`
  /// in wire order, de-duplicated; only when MORE than one is still linked (a
  /// single provider keeps the one-tap target). Only the provider NAME is read,
  /// never the wire `path`.
  static List<String>? _manyUnlinkProviders(
    Iterable<api.UnlinkAction>? actions,
  ) {
    final List<String> names = _unlinkNames(actions);
    return names.length > 1 ? List<String>.unmodifiable(names) : null;
  }

  static List<String> _unlinkNames(Iterable<api.UnlinkAction>? actions) {
    final List<String> names = <String>[];
    for (final api.UnlinkAction a in actions ?? const <api.UnlinkAction>[]) {
      final String? wire = knownEnumName(a.provider);
      if (wire != null && !names.contains(wire)) names.add(wire);
    }
    return names;
  }

  /// Phase 428 — `null` for an absent or unrecognised wire value (the copy
  /// then falls back to the review text).
  static ModeratedContentKind? contentKindFromDto(
    api.NotificationParamsContentKindEnum? dto,
  ) {
    if (dto == null || isOpenApiUnknownDefault(dto)) return null;
    if (dto == api.NotificationParamsContentKindEnum.REVIEW) {
      return ModeratedContentKind.review;
    }
    if (dto == api.NotificationParamsContentKindEnum.CLIENT_REVIEW) {
      return ModeratedContentKind.clientReview;
    }
    if (dto == api.NotificationParamsContentKindEnum.PORTFOLIO_PHOTO) {
      return ModeratedContentKind.portfolioPhoto;
    }
    if (dto == api.NotificationParamsContentKindEnum.PROFILE) {
      return ModeratedContentKind.profile;
    }
    return null;
  }

  /// `null` when the row is unusable (no id / no createdAt).
  static AppNotification? fromDto(api.NotificationResponse dto) {
    final String? id = _nonBlank(dto.id);
    final DateTime? createdAt = dto.createdAt;
    if (id == null || createdAt == null) {
      if (kDebugMode) {
        log(
          'dropping notification row without id/createdAt',
          name: 'feature.notifications.mapper',
          level: 900,
        );
      }
      return null;
    }
    // The id is interpolated into `PATCH /notifications/{id}/read`: anything
    // that is not a UUID is dropped here rather than ever reaching a path.
    // Only the REASON is logged, never the value.
    if (!isUuid(id)) {
      if (kDebugMode) {
        log(
          'dropping notification row with a non-UUID id',
          name: 'feature.notifications.mapper',
          level: 900,
        );
      }
      return null;
    }
    final AppNotificationType type = typeFromDto(dto.type);
    return AppNotification(
      id: id,
      type: type,
      createdAt: createdAt.toUtc(),
      read: dto.read ?? false,
      // An unknown type has no known destination even if `kind` is known; a
      // moderation outcome (phase 428) or security notice (AUTH-D19) never
      // navigates, whatever it carries.
      target:
          _securityTarget(type, dto.params) ??
          (type == AppNotificationType.unknown ||
                  type.isModerationOutcome ||
                  type.isSecurityNotice
              ? const NotificationTarget.none()
              : targetFromDto(dto.target)),
      params: paramsFromDto(dto.params),
    );
  }

  /// M677 — the destination of the sign-in security notices, whatever target
  /// the wire carries: a link / unlink notice opens «Вхід і безпека»; a
  /// password-reset notice that still lists ONE linked provider opens it with
  /// that provider's unlink confirmation (AUTH-118; only the provider NAME is
  /// read, never the wire `path`). With MORE than one provider (M678) the body
  /// tap opens «Вхід і безпека» with no sheet and the tile offers one action per
  /// provider ([NotificationParams.unlinkProviders]). `null` for every other
  /// type.
  static NotificationTarget? _securityTarget(
    AppNotificationType type,
    api.NotificationParams? params,
  ) {
    if (type.isIdentityNotice) return const NotificationTarget.signInMethods();
    if (type != AppNotificationType.securityPasswordReset) return null;
    final List<String> names = _unlinkNames(params?.unlinkActions);
    if (names.isEmpty) return null;
    if (names.length > 1) return const NotificationTarget.signInMethods();
    return NotificationTarget.signInMethods(unlinkProvider: names.first);
  }

  static NotificationPage pageFromDto(
    api.PageResponseNotificationResponse dto,
  ) {
    // Built ONCE and stored as an [EqualUnmodifiableListView]: freezed's
    // getter returns it as-is, so `identical(page.items, page.items)` holds
    // (a bare `List.unmodifiable` would be re-wrapped on every access).
    final List<AppNotification> items = EqualUnmodifiableListView(
      (dto.data ?? const <api.NotificationResponse>[])
          .map(fromDto)
          .nonNulls
          .toList(growable: false),
    );
    return NotificationPage(
      items: items,
      page: dto.page ?? 0,
      size: dto.size ?? items.length,
      totalElements: dto.totalElements ?? items.length,
      totalPages: dto.totalPages ?? 1,
    );
  }

  static String? _nonBlank(String? v) {
    final t = v?.trim();
    return t == null || t.isEmpty ? null : t;
  }
}
