// Phase 2.1 — Storage key constants for flutter_secure_storage.
//
// Access token is intentionally absent — it lives in AuthNotifier's in-memory
// state only and is NEVER persisted to disk. Only the refresh token (long-lived)
// and the serialised user JSON (for offline bootstrap) touch secure storage.
//
// Key strings use SCREAMING_SNAKE_CASE with a "BEAUTICA_" namespace prefix to
// avoid collisions when the app shares a Keystore namespace with other apps on
// the same device (rare, but valid on work-profile setups).

/// Namespaced keys for [flutter_secure_storage] reads and writes.
///
/// Do not use bare string literals in repository or notifier code — always
/// reference this class so a key rename is a single-site change.
abstract final class StorageKeys {
  /// Key under which the JWT refresh token is stored.
  ///
  /// Written on successful login / token refresh; deleted on logout or when
  /// the refresh call itself returns 401.
  static const String refreshToken = 'BEAUTICA_REFRESH_TOKEN';

  /// Key under which the serialised [User] JSON is cached.
  ///
  /// Written after login and profile updates; read during cold-start to
  /// restore the session without a round-trip to the server.
  static const String userJson = 'BEAUTICA_USER_JSON';

  /// Key under which the durable post-OTP locality slice is stashed.
  ///
  /// Registration collects the locality on Step 3, but it can only be persisted
  /// AFTER email verification (the PATCH needs a Bearer token). The in-memory
  /// [RegisterDraft] is routinely lost while the user backgrounds the app to
  /// read the OTP email (or is OS-killed under memory pressure), so the minimal
  /// locality slice — email, role, cityId/districtId (+ provider address) — is
  /// mirrored here so the verification screen can re-hydrate it. NEVER stores
  /// the password or the OTP. Cleared on `/done` arrival and on logout
  /// ([SecureStorage.deleteAll]).
  static const String pendingLocality = 'BEAUTICA_PENDING_LOCALITY';

  /// Key under which the last-visited salon pointer is stashed.
  ///
  /// Phase 286 — storage slot only; nothing reads or writes it yet (Phase 287
  /// adds the writer, Phase 288 the reader). Per-device, client-side (D1):
  /// deliberately NOT a backend field — see
  /// `docs/mobile-phases/phase-286-last-visited-salon-secure-storage-slot.md`.
  ///
  /// The value is `{userId, salonId}` JSON (D2), NOT a bare salon id, so a
  /// session restored from cached [userJson] for a *different* account on
  /// the same device cannot read the previous owner's salon id — a `userId`
  /// mismatch is treated exactly like "no value stored". Two opaque UUIDs,
  /// no PII (D3). Cleared on logout ([SecureStorage.deleteAll]).
  static const String lastSalon = 'BEAUTICA_LAST_SALON';

  /// Phase 067 — per-DEVICE flag: the Android notification-permission prompt
  /// has already been shown once ("ask once, never re-ask"). Value is the
  /// literal `'1'`; no PII. Deliberately SURVIVES [SecureStorage.deleteAll]
  /// (logout) — the prompt belongs to the device, not the account, so the
  /// next user on the same device is not nagged either.
  static const String pushPermissionAsked = 'BEAUTICA_PUSH_PERMISSION_ASKED';

  /// Phase 067 — per-DEVICE flag: a push revocation (server DELETE and/or
  /// local `deleteToken()`) is owed. Set BEFORE logout cleanup, cleared only
  /// once `deleteToken()` succeeds; a start that finds it set retries the
  /// revoke before any `getToken()`. Value is the literal `'1'`; no PII.
  /// Deliberately SURVIVES [SecureStorage.deleteAll] (logout wipes the
  /// session right after the cleanup that may have failed).
  static const String pushRevokePending = 'BEAUTICA_PUSH_REVOKE_PENDING';

  /// Phase 073 audit — the media pick in flight (`{ownerId, kind}` JSON), so a
  /// pick the OS killed mid-way (Android lost data) is only ever resumed by the
  /// SAME account for the SAME media kind. Opaque user id + enum name, no PII.
  /// Cleared when the pick settles and on logout ([SecureStorage.deleteAll]).
  static const String pendingPick = 'BEAUTICA_PENDING_PICK';

  /// Phase 410 (R.3 D8) — anonymous crash-reporting install ID: random 128-bit
  /// hex, never the backend user ID, never sent to the backend. Per-DEVICE:
  /// survives logout ([deviceScoped]); regenerated on an off→on toggle.
  static const String diagnosticsInstallId = 'diagnostics.install_id';

  /// Phase 410 (R.3 D8) — crash-report opt-out. `'true'` / `'false'`; absent
  /// means ON (the decided default). Per-DEVICE: survives logout.
  static const String diagnosticsEnabled = 'diagnostics.enabled';

  /// M517 (AUTH-D17) — the email-prompt state, JSON `{userId: {...}}`: per
  /// user id, whether the client booking-success card was shown and when the
  /// provider home card was hidden. Device-local by design (B516 D7) and
  /// per-DEVICE: survives logout ([deviceScoped]) so «shown once» holds across
  /// a re-login. Opaque user ids + an instant, no contact data.
  static const String emailPrompts = 'BEAUTICA_EMAIL_PROMPTS';

  /// M517 (AUTH-D19) — the client-side current-password lockout tally, JSON
  /// `{userId: {failures, lastFailureAt}}`: per user id, so a second account
  /// never inherits it. Per-DEVICE ([deviceScoped]), like [emailPrompts]: a
  /// logout + re-login inside the 15-minute window must not reset it. Opaque
  /// user ids + a count + an instant, no credential or contact data.
  static const String passwordLockout = 'BEAUTICA_PASSWORD_LOCKOUT';

  /// Phase 676 (D4) — the last-known-good social providers list from
  /// `GET /app/config` (`GOOGLE,APPLE` — public, no PII), so the login screen
  /// keeps the right buttons when the config fetch fails. Per-DEVICE
  /// ([deviceScoped], Q1): it is public data and is read on the logged-out
  /// login screen, so a logout wipe must not defeat it; `wipeForReinstall`
  /// (iOS reinstall guard) still clears it. (Stored through the key-value seam
  /// over secure storage — `forbid_shared_preferences.sh` bans SharedPreferences.)
  static const String socialProvidersLkg = 'BEAUTICA_SOCIAL_PROVIDERS_LKG';

  /// Phase 678 (D3, AUTH-E10) — the Apple name (first authorization only),
  /// kept so the sign-up name step can pre-fill when the social ticket expired
  /// before sign-up finished. JSON `{f, l, t}`; PII. NOT [deviceScoped]: a logout
  /// wipe and the iOS reinstall wipe ([SecureStorage.wipeForReinstall]) take it;
  /// it is also cleared when the ticket resolves and after 24 h.
  static const String socialPendingNameApple = 'social_pending_name_apple';

  /// Keys that belong to the DEVICE, not the account: [SecureStorage.deleteAll]
  /// restores them after the wipe. ONE mechanism for every such flag.
  static const List<String> deviceScoped = <String>[
    pushPermissionAsked,
    pushRevokePending,
    diagnosticsInstallId,
    diagnosticsEnabled,
    emailPrompts,
    passwordLockout,
    socialProvidersLkg,
  ];
}
