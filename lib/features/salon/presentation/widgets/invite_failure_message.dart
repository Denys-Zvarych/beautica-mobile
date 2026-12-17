// The ONE mapping of a failed `POST /salons/{salonId}/invite` to its copy,
// shared by `InviteStaffScreen` (single invite) and the salon setup hub's
// «Команда» rows (phase 672). Lifted verbatim from the screen's private
// `_errorMessage`; the phone-field cases stay in the callers' own switch.

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

/// Maps a submit [Failure] to the screen's own copy — 403/429 get distinct
/// text, everything else falls back to the generic message. Deliberately
/// NOT `failure.userMessage(context)`: [ServerFailure.userMessage] is a
/// single generic "server error" string for every status code.
///
/// [ErrorMapperInterceptor] only maps a handful of EXPLICITLY listed status
/// codes to [ServerFailure] (locked behaviour), so a bare 403/429 from the
/// invite endpoint arrives as [UnknownFailure], never [ServerFailure]. The
/// underlying [DioException]'s `response?.statusCode` is still available via
/// [Failure.cause] on EITHER failure shape, so read it from there.
String inviteStaffErrorMessage(Failure failure, AppLocalizations l10n) {
  final int? statusCode = switch (failure) {
    ServerFailure(:final statusCode) => statusCode,
    _ => switch (failure.cause) {
      DioException(:final response) => response?.statusCode,
      _ => null,
    },
  };
  switch (statusCode) {
    case 403:
      return l10n.inviteStaffErrorForbidden;
    case 429:
      return l10n.inviteStaffErrorRateLimited;
  }
  return l10n.inviteStaffErrorGeneric;
}

/// The inline copy of one failed «Команда» row: the phone-identity codes read
/// as the single-invite form reads them; everything else as
/// [inviteStaffErrorMessage].
String inviteRowFailureMessage(
  BuildContext context,
  Failure failure,
  AppLocalizations l10n,
) {
  if (failure is PhoneIdentityFailure) {
    return switch (failure.code) {
      PhoneIdentityErrorCode.phoneNotUaMobile => l10n.errPhoneNotUaMobile,
      PhoneIdentityErrorCode.phoneAlreadyRegistered =>
        l10n.inviteStaffErrorPhoneAlreadyRegistered,
      PhoneIdentityErrorCode.inviteSmsLimit => l10n.errInviteSmsLimit,
      PhoneIdentityErrorCode.invalidCode ||
      PhoneIdentityErrorCode.registrationTicketInvalid ||
      PhoneIdentityErrorCode.rateLimited ||
      PhoneIdentityErrorCode.appCheckFailed ||
      PhoneIdentityErrorCode.appCheckUnavailable ||
      PhoneIdentityErrorCode.invitePhoneMismatch => failure.userMessage(
        context,
      ),
    };
  }
  return inviteStaffErrorMessage(failure, l10n);
}
