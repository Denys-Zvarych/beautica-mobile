// Phase 667 — master Instagram validator.
//
// PROMOTED (REUSE-FIRST) out of `ContactsEditScreen`'s private
// `_validateInstagram` so the setup-hub «Про себе» page (`PersonalInfoEditScreen`,
// `section: about`) validates the SAME way. Regexes moved verbatim (the `{1,60}`
// URL path is the MASTER rule — `MasterProfileUpdateRequest.instagram` — NOT the
// salon one in `salon_instagram_validator.dart`; do not merge them).
//
// Optional: an empty / whitespace-only value is valid.

import 'package:beautica_mobile/l10n/app_localizations.dart';

final RegExp _kMasterInstagramHandle = RegExp(r'^@?[A-Za-z0-9._]{1,30}$');
final RegExp _kMasterInstagramUrl = RegExp(
  r'^https://(?:www\.)?instagram\.com/[A-Za-z0-9._/]{1,60}$',
);

/// Returns `masterEditInstagramError` for a malformed handle/URL, else null.
String? validateMasterInstagram(String? v, AppLocalizations l10n) {
  if (v == null || v.trim().isEmpty) return null; // optional
  final String t = v.trim();
  if (!_kMasterInstagramHandle.hasMatch(t) &&
      !_kMasterInstagramUrl.hasMatch(t)) {
    return l10n.masterEditInstagramError;
  }
  return null;
}

/// Trims [v] and strips ONE leading «@» from a plain handle (URLs are left
/// untouched). `MasterInstagramField` already renders an «@» prefix, so a
/// stored «@name» would otherwise reopen as «@ @name». Used on prefill AND on
/// save by every screen that edits the master Instagram.
String normalizeMasterInstagram(String? v) {
  final String t = (v ?? '').trim();
  if (t.startsWith('@')) return t.substring(1).trim();
  return t;
}
