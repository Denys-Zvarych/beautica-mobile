// Phase 639 (D3) — the App Store listing id of the iPhone app.
//
// `BEAUTICA_APP_STORE_ID` comes from `config/env/{staging,prod}.json`
// (`--dart-define-from-file`). Empty until the App Store Connect record
// exists (phase 652 fills it): an empty value means no App Store link can
// open, which is safe because the backend `ios` block is null until then, so
// the forced-update gate never shows. `EnvGuard` kills a release / profile
// build whose value is neither empty nor digits only.

/// Raw define; empty when absent.
const String kAppStoreIdDefine = String.fromEnvironment(
  'BEAUTICA_APP_STORE_ID',
);

/// Digits-only shape of an App Store numeric id.
final RegExp kAppStoreIdPattern = RegExp(r'^\d+$');
