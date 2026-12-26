// Normalizes a UA phone to E.164 at the screen boundary (promoted from the
// booking wizard, M676: the Google sign-up compares the draft phone with the
// account phone). Pure Dart.

/// Normalizes a Ukrainian phone number typed in ANY shape the client accepts
/// (`+380 XX XXX XX XX`, `380XXXXXXXXX`, `0XXXXXXXXX`, or a bare 9-digit
/// subscriber number) to the bare E.164 shape `WalkInGuest.phone`'s wire
/// CHECK (`kWalkInGuestPhonePattern`) requires — `+380XXXXXXXXX`, no
/// separators. Returns `null` when [raw] does not resolve to exactly 9
/// Ukrainian subscriber digits.
///
/// Deliberately NOT added to `shared/validators/phone_validator.dart`: this
/// wizard's domain rule (`create_master_booking_request.dart`'s doc) is that
/// phone normalization happens AT THE SCREEN BOUNDARY, not in a shared
/// validator or the repository. This mirrors `validatePhone`'s own branch
/// structure (the exact same accepted/rejected shapes) but returns the
/// normalized string instead of a validity verdict — a different output
/// contract that validator was never built to carry, so the two coexist
/// rather than one wrapping the other.
String? toE164UaPhone(String raw) {
  final String stripped = raw.trim().replaceAll(RegExp(r'[\s\-]'), '');
  final String subscriber;
  if (stripped.startsWith('+380')) {
    subscriber = stripped.substring(4);
  } else if (stripped.startsWith('380')) {
    subscriber = stripped.substring(3);
  } else if (stripped.startsWith('0') && stripped.length == 10) {
    subscriber = stripped.substring(1);
  } else if (stripped.startsWith('38') && !stripped.startsWith('380')) {
    // Paste-guard, mirrors validatePhone: "38" without the "0" is rejected
    // rather than silently becoming "338...".
    return null;
  } else {
    subscriber = stripped;
  }
  if (!RegExp(r'^\d{9}$').hasMatch(subscriber)) return null;
  return '+380$subscriber';
}
