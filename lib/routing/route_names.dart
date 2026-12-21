import '../features/services/domain/category_slug.dart';

/// Route path constants for `go_router`.
///
/// Raw path strings must never appear elsewhere in `lib/` — always reference
/// this class so renaming a route is a single-point change.
abstract final class RouteNames {
  static const String splash = '/splash';
  static const String login = '/login';

  // Phase 2.16 — multi-step registration wizard. The three /register* paths
  // share a `RegisterFlowShell` chrome (status bar + brand row + role chip +
  // 4-pill progress + glass card) via a `ShellRoute`.
  /// Pre-wizard role-selection gate. The chosen role is written into the
  /// `registerDraftProvider` before the user advances to `/register`.
  static const String registerRole = '/register/role';

  /// Step 1 — phone + terms consent (M515; was email + password until the
  /// phone-first identity, AUTH-D11). Phase 2.16.
  static const String register = '/register';

  /// M515 — step 2 of the phone-first wizard: the SMS code for the phone.
  static const String registerCode = '/register/code';

  /// M515 — step 3 of the phone-first wizard: password + confirmation.
  static const String registerPassword = '/register/password';

  /// Step 4 — profile (name + surname + salonName; the phone moved to step 1
  /// in M515). Phase 2.17.
  static const String registerStep2 = '/register/step-2';

  /// Step 3 — address (oblast/city/district + street/building/note). Phase 2.19.
  static const String registerStep3 = '/register/step-3';

  // Phase 2.13 — forgot-password flow. Beautica OTP task (Phase B) replaced
  // the emailed reset-link with a 6-digit OTP code, mirroring the
  // registration email-verification pattern.
  /// Step 1 — request a reset OTP by email (anti-enumeration confirmation).
  static const String forgotPassword = '/forgot-password';

  /// M517 (AUTH-D12) — the BLOCKING «Додайте номер телефону» step for an
  /// account without a verified phone (every role). The auth redirect sends
  /// such a session here from ANY location (app open, or over an open app
  /// after a 409 `PHONE_NOT_VERIFIED`) and keeps it here until the phone is
  /// confirmed; «Вийти» is the only other action. Literal `/auth/...` paths —
  /// no dynamic sibling can shadow them.
  static const String addPhone = '/auth/add-phone';

  /// M517 — the SMS-code step of [addPhone] (code only, no current password:
  /// a first add, AUTH-D19). The phone rides in `extra`, never the URL.
  static const String addPhoneVerify = '/auth/add-phone/verify';

  /// M517 (AUTH-D13, AUTH-D19) — the SMS-code + current-password step of a
  /// phone CHANGE, pushed from every «Контакти» screen. The new phone rides
  /// in `extra` ([PhoneVerifyArgs]).
  static const String phoneChangeVerify = '/account/phone/verify';

  /// M517 (AUTH-D17) — «Email для сповіщень» entry (add / change), reached
  /// from the profile row and the two email prompt cards. Every role.
  static const String notificationEmail = '/account/notification-email';

  /// M517 (AUTH-50, AUTH-D19) — the email-code + current-password step of
  /// [notificationEmail]. The email rides in `extra`.
  static const String notificationEmailVerify =
      '/account/notification-email/verify';

  /// Step 2 — the generalized password-reset OTP screen
  /// ([ResetOtpVerificationScreen]) for the UNAUTHENTICATED forgot-password
  /// flow. Reached from [ForgotPasswordRequestScreen] with the submitted
  /// email (a bare `String`) in `GoRouterState.extra`.
  ///
  /// The AUTHENTICATED settings change-password flow reaches the SAME
  /// [ResetOtpVerificationScreen] widget via the separate [changePassword]
  /// route below instead (no email extra needed — the caller's identity
  /// comes from the session) — see `app_router.dart` for both registrations.
  static const String resetOtpVerification = '/reset-password/otp';

  /// Step 3 — set a new password. The single-use reset ticket (minted by
  /// `POST /auth/verify-password-reset-otp`) arrives via in-app navigation as
  /// a [ResetPasswordArgs] in `GoRouterState.extra` — NOT a `?token=` query
  /// parameter anymore (there is no more emailed link to deep-link from).
  static const String resetPassword = '/reset-password';

  /// Authenticated "change password" entry point, reached from the account
  /// settings screen's "Змінити пароль" row. Renders the SAME
  /// [ResetOtpVerificationScreen] as [resetOtpVerification] but binds its
  /// closures to the authenticated `requestChangePasswordOtp` /
  /// `verifyPasswordResetOtp` calls instead — see `app_router.dart`.
  static const String changePassword = '/settings/change-password';

  /// Query key of [changePassword] (M677 D3): `?create=1` runs the same flow
  /// to CREATE a first password (a social-only account). Only the titles
  /// change. Pinned by the route ledger.
  static const String changePasswordCreateParam = 'create';

  /// [changePassword] in create mode (M677 D3, AUTH-107).
  static const String changePasswordCreate =
      '$changePassword?$changePasswordCreateParam=1';

  /// M677 (D1) — «Вхід і безпека» ([SignInSecurityScreen]): the sign-in
  /// methods of the account, reached from the «Акаунт» page row by every role.
  /// A standalone literal leaf like [bookingLinks]; no role gate.
  static const String settingsSignInMethods = '/settings/sign-in-methods';

  /// Query key of [settingsSignInMethods] (M677 D11, AUTH-118): the provider
  /// name (`GOOGLE` / `APPLE`) whose unlink confirmation opens at once. Never a
  /// ticket or any credential.
  static const String signInMethodsUnlinkParam = 'unlink';

  /// [settingsSignInMethods] opening the unlink confirmation of [providerWire].
  static String settingsSignInMethodsUnlink(String providerWire) =>
      '$settingsSignInMethods?$signInMethodsUnlinkParam='
      '${Uri.encodeQueryComponent(providerWire)}';

  // Phase 2.20 — accept-invite deep link. The invite token arrives as the
  // `token` query parameter from the emailed link (`/invite/accept?token=...`).
  // Unauthenticated users may land here directly; the router guard allows it.
  static const String acceptInvite = '/invite/accept';

  // Phase 2.11 — email verification; receives email via GoRouterState.extra.
  static const String verification = '/verification';
  // Phase 2.12 — registration done screen (placeholder: redirects to home).
  static const String done = '/done';
  static const String home = '/';
  static const String settings = '/settings';

  /// Phase 414 — «Посилання для запису» ([BookingLinkScreen]). Pushed from
  /// the «Посилання для запису» row of the three roles that may share links
  /// (INDEPENDENT_MASTER `masterMenu`; SALON_OWNER / SALON_ADMIN salon
  /// «Налаштування», [salonManageSettings]). A standalone top-level literal
  /// (the [settings] route has no children); role-gated in `auth_redirect.dart`,
  /// which bounces SALON_MASTER / CLIENT to their landing.
  static const String bookingLinks = '/settings/booking-links';

  /// Phase 426 — «Заблоковані клієнти» ([BlockedClientsScreen]). Pushed from
  /// the «Акаунт» page ([settings]) row shown only to INDEPENDENT_MASTER,
  /// SALON_OWNER and SALON_ADMIN. A standalone top-level literal like
  /// [bookingLinks] (the [settings] route has no children, and no dynamic
  /// `/settings/:x` sibling exists to shadow it); role-gated in
  /// `auth_redirect.dart`, which bounces SALON_MASTER / CLIENT to their
  /// landing.
  static const String blockedClients = '/settings/blocked-clients';

  // Phase 13.1 — CLIENT 5-tab shell branches. The CLIENT post-login landing
  // is [clientHome] (Головна, branch index 0). Each path is the location of one
  // StatefulShellRoute branch; the elevated center «Пошук» disc routes to
  // [clientSearch] (branch index 2). The 5th tab «BEAUTY PASSPORT» (an
  // untranslated brand constant) lands on [clientPassport].
  //
  // The MASTER shell keeps its own existing routes (/master/*, /services,
  // /schedule) — the two shells never share branches; role gating in
  // [authRedirect] keeps CLIENT and INDEPENDENT_MASTER mutually fenced off.
  static const String clientHome = '/home';
  static const String clientFavorites = '/favorites';
  static const String clientSearch = '/search';
  static const String clientBookings = '/bookings';
  static const String clientPassport = '/passport';

  /// Phase 239 — «Усі збережені», the full BEAUTY WISH LIST. Nested under
  /// [clientPassport] so it pushes onto the passport branch's OWN navigator:
  /// swipe-back then returns to the still-scrolled passport page instead of
  /// unwinding to a branch root.
  ///
  /// ⚠ Reached with `context.push`, never `context.go`. A pushed leaf collapses
  /// to the PARENT path in `GoRouterState.fullPath`, so a `go`-based navigation
  /// test would false-pass against `/passport`.
  static const String clientWishlist = '$clientPassport/wishlist';

  /// Phase 14.3 — «Деталі запису», nested under [clientBookings] so it
  /// pushes onto that branch's own navigator (swipe-back returns to the
  /// still-scrolled list). Reached by tapping any `BookingCard`.
  static String bookingDetail(String bookingId) =>
      '$clientBookings/${Uri.encodeComponent(bookingId)}';

  /// Phase 14.6 — «Відгук про майстра» (leave-review), nested under
  /// [bookingDetail] so it pushes onto the Записи branch's own navigator. It is
  /// BOTH the detail screen's `canReview` entry target AND the backend 18.5
  /// `reviewUrl` push deep-link target. CLIENT-only via the `/bookings` prefix
  /// gate in [authRedirect].
  static String bookingReview(String bookingId) =>
      '$clientBookings/${Uri.encodeComponent(bookingId)}/review';

  /// Phase 13.3 — discovery results. Reached from the Пошук filters screen's
  /// «Показати майстрів» CTA via `context.push(..., extra: SearchFilters)`. A
  /// `push` (not a branch hop) so the swipe-back gesture returns to the filters
  /// with the keepAlive selection intact. The real paged results list ships in
  /// a later 13.x phase; for now the route renders a placeholder that echoes the
  /// received [SearchFilters].
  static const String clientSearchResults = '/search/results';

  /// Phase 13.5 — public master profile, opened from a master result card tap.
  /// The screen itself ships in Phase 13.5; until then the route may not be
  /// registered, but the path constant is the single source of truth for the
  /// card's nav target. Pushed onto the search branch navigator.
  ///
  /// [fromBooking] (MAS-39, additive, default `false`): appends
  /// `?[kMasterProfileFromBookingQuery]=1` — the booking-context entry (a
  /// CLIENT tapping the master on a booking-details / reschedule / review
  /// card). `app_router.dart` parses it into
  /// `PublicMasterProfileScreen.hideBookCta`. A query string never changes
  /// which route matches (`/masters/:masterId` vs `/masters/:masterId/reviews`
  /// is decided on the path alone), and `pushOnce`'s probe compares paths.
  static String masterPublicProfile(
    String masterId, {
    bool fromBooking = false,
  }) =>
      '/masters/${Uri.encodeComponent(masterId)}'
      '${fromBooking ? '?$kMasterProfileFromBookingQuery=1' : ''}';

  /// Phase 4.x — public master reviews. CLIENT-guarded like
  /// [masterPublicProfile] (same `clientOnlyGuard` in `app_router.dart`).
  /// Kept (D7, Phase 351). Since MAS-39 (2026-11-16) no in-app surface
  /// pushes it: the booking-screen master cards (`master_profile_tap.dart`)
  /// open [masterPublicProfile] instead — `fromBooking: true` everywhere but
  /// «Деталі запису», which keeps the book CTA — and the
  /// public master profile renders reviews inline in its «Відгуки» tab. The
  /// param-less own-master equivalent («Мої відгуки») was deleted in the
  /// same phase — its content now lives inline in the master's own profile
  /// tabs (`MasterProfileScreen` / `SalonMasterProfileScreen`).
  static String masterPublicReviews(String masterId) =>
      '/masters/${Uri.encodeComponent(masterId)}/reviews';

  /// Phase 13.6 — public salon profile, opened from a salon result card tap.
  /// Same lifecycle note as [masterPublicProfile].
  ///
  /// Bare path only. An earlier cut accepted an optional `serviceId` that
  /// appended `?serviceId=<id>&tab=masters`, deep-linking the profile's
  /// "Майстри" tab pre-filtered to one service for the salon-arm wish-list
  /// CTA. That CTA now re-enters the salon booking flow's step-2 master picker
  /// ([salonBookingMasters]) instead — a screen that already IS "the salon's
  /// masters who perform the selected service(s)" — so the parameter, its
  /// query assembly and the screen-side seed were all deleted as redundant.
  /// The in-profile service→masters filter reachable by TAPPING a service in
  /// the "Послуги" tab is a separate, unaffected feature.
  static String salonPublicProfile(String salonId) =>
      '/salons/${Uri.encodeComponent(salonId)}';

  /// Phase 21.2 — owner/admin editable salon profile (structurally a mirror
  /// of [salonPublicProfile], with edit/staff-management/delete affordances
  /// layered on top). `SALON_OWNER` (any owned salon) / `SALON_ADMIN` (their
  /// own salon only) — gated in `app_router.dart` via `_salonManageGuard`,
  /// mirroring the `/master/*`/`/salon/*` prefix-gate convention in
  /// `auth_redirect.dart` (this route sits under `/salons/:salonId/manage`,
  /// a NESTED child of [salonPublicProfile]'s own literal-path segment, not
  /// the `/salon/*` prefix those gates cover, so it needs its own).
  static String salonManage(String salonId) =>
      '${salonPublicProfile(salonId)}/manage';

  /// Phase 21.2 — the salon settings page the management profile's top-right
  /// `Icons.tune_rounded` cover control opens. Two rows only: «Редагувати
  /// профіль» (nav — pops back to [salonManage] with edit mode toggled on)
  /// and, owner-only, the destructive «Видалити салон». Phase 21.9 later
  /// supersedes this 2-row page with a full multi-row settings hub (mirroring
  /// the preview's `salon_settings_screen.dart`) — that phase EXTENDS this
  /// route/screen rather than replacing it outright, so the path is not
  /// versioned or phase-suffixed.
  static String salonManageSettings(String salonId) =>
      '${salonManage(salonId)}/settings';

  /// Phase 21.4 — the «Запросити персонал» form (form only — the «Очікують
  /// підтвердження» pending-invites list/cancel pair is descoped to Phase
  /// 21.11, once backend Phase 23.1's `GET/DELETE /salons/{salonId}/invites/
  /// ...` endpoints exist). A literal `/invite` leaf below the
  /// ALREADY-RESOLVED [salonManage] `:salonId` capture, so declaration-order
  /// literal-vs-dynamic shadowing does not apply here (that concern is
  /// limited to a literal declared after a dynamic SIBLING at the SAME
  /// segment, e.g. `/salons/mine` vs `/salons/:salonId` — see [salonHome]'s
  /// own doc). Registered as a STANDALONE top-level route in
  /// `app_router.dart`, same "an ancestor's own redirect always runs" reason
  /// [salonManage]/[salonManageSettings] document.
  static String salonInviteStaff(String salonId) =>
      '${salonManage(salonId)}/invite';

  /// Phase 21.11 — «Надіслані запрошення», the list of sent-but-unaccepted
  /// staff invitations, reached from the Phase 21.9 settings hub's own row.
  ///
  /// Owner AND admin (that hub renders the row outside its owner-only block,
  /// and backend 23.1's `GET/DELETE /salons/{salonId}/invites/...` pair is
  /// owner+admin scoped), so `app_router.dart` gates it with
  /// `salonManageGuard` — NOT the owner-only `salonManageOwnerOnlyGuard` the
  /// three Phase 21.10 edit forms use.
  ///
  /// A literal `/pending-invites` leaf below the ALREADY-RESOLVED
  /// [salonPublicProfile] `:salonId` capture, so declaration-order
  /// literal-vs-dynamic shadowing does not apply (that concern is limited to
  /// a literal declared after a dynamic SIBLING at the SAME segment, e.g.
  /// `/salons/mine` vs `/salons/:salonId` — see [salonHome]'s own doc).
  /// Registered as a STANDALONE top-level route in `app_router.dart`, same
  /// "an ancestor's own redirect always runs" reason
  /// [salonManage]/[salonInviteStaff] document.
  static String salonPendingInvites(String salonId) =>
      '${salonPublicProfile(salonId)}/pending-invites';

  /// Phase 21.5 — the staff member (master OR admin) management profile,
  /// reached from a «Персонал» grid card tap. A literal `/staff/:memberId`
  /// leaf below the ALREADY-RESOLVED [salonManage] `:salonId` capture — same
  /// "no literal-vs-dynamic shadowing risk" reasoning [salonInviteStaff]
  /// documents. Registered as a STANDALONE top-level route in
  /// `app_router.dart`, same "an ancestor's own redirect always runs" reason
  /// [salonManage]/[salonInviteStaff] document — nesting under
  /// `/salons/:salonId` would let `clientOnlyGuard` bounce owners/admins
  /// first. Reuses `salonManageGuard` VERBATIM.
  ///
  /// [memberId] is the roster entry's `userId` (works for both a master and
  /// an admin entry — an admin has no `masterId`).
  static String salonManageStaffMember(String salonId, String memberId) =>
      '${salonManage(salonId)}/staff/${Uri.encodeComponent(memberId)}';

  /// Phase 21.6, generalized Phase 305 — «Налаштування» for ONE staff
  /// member, reached from the trailing `tune_rounded` control on that
  /// member's [salonManageStaffMember] profile. A literal `/settings` leaf
  /// below the ALREADY-RESOLVED `:salonId`/`:memberId` captures, so no
  /// literal-vs-dynamic shadowing applies (that concern is limited to a
  /// literal declared after a dynamic SIBLING at the SAME segment — see
  /// [salonHome]'s own doc). Registered as a STANDALONE top-level route in
  /// `app_router.dart` for the same "an ancestor's own redirect always runs"
  /// reason [salonManage]/[salonManageStaffMember] document, and gated by
  /// `salonManageGuard` VERBATIM: an assigned `SALON_ADMIN` may manage a
  /// fellow admin, exactly as the backend's own
  /// `hasAnyRole('SALON_OWNER','SALON_ADMIN') and @authz.canManageSalon`
  /// gate on all three endpoints this screen calls allows. As of Phase 305
  /// only the ADMIN branch of the page exists; phase 307 adds a MASTER
  /// branch behind the same route.
  ///
  /// [memberId] is the roster entry's `userId` — the same id
  /// [salonManageStaffMember] takes, and the `{userId}` path variable of
  /// `DELETE|PATCH /salons/{salonId}/admins/{userId}`.
  static String salonManageStaffSettings(String salonId, String memberId) =>
      '${salonManageStaffMember(salonId, memberId)}/settings';

  /// Phase 21.6 — the rotate-admin destination picker pushed from
  /// [salonManageStaffSettings]'s «Перемістити до іншого салону» row. A
  /// literal `/move` sibling of that route's `/settings` leaf, same gating,
  /// same standalone registration, same reasoning.
  static String salonManageAdminMove(String salonId, String memberId) =>
      '${salonManageStaffMember(salonId, memberId)}/move';

  /// Phase 312 — «Графік роботи» for a chosen MASTER on the roster,
  /// reached from the `SettingsRow` D3 adds to [salonManageStaffMember]'s
  /// profile screen. Renders the SAME `MasterScheduleScreen` widget
  /// [masterSchedule] does, pointed at a [ScheduleScope.salonMaster] instead
  /// of "me" (D1: byte-identical screen). A literal `/schedule` leaf below
  /// the ALREADY-RESOLVED `:salonId`/`:memberId` captures — same
  /// "no literal-vs-dynamic shadowing risk" reasoning [salonInviteStaff]
  /// documents — registered as a STANDALONE top-level route, same
  /// "an ancestor's own redirect always runs" reason [salonManage] /
  /// [salonManageStaffMember] document. Gated by `salonManageGuard`
  /// VERBATIM, exactly like every sibling route under this subtree.
  ///
  /// [memberId] is the roster entry's `userId` — the SAME id
  /// [salonManageStaffMember] takes. The route builder resolves the viewed
  /// master id from `state.extra` (the caller's already-resolved
  /// [ScheduleScope], the normal in-app tap path) and falls back to
  /// re-resolving it from this [memberId] via `salonStaffMemberProfileProvider`
  /// only for a genuine cold deep link with no `extra` — see
  /// `app_router.dart`'s builder for the full reasoning.
  static String salonManageStaffSchedule(String salonId, String memberId) =>
      '${salonManageStaffMember(salonId, memberId)}/schedule';

  /// Phase 610 — «Вільні години» for a salon master: a literal child of
  /// [salonManageStaffSchedule] (same `:memberId` capture, same
  /// `salonManageGuard`), pushed with the resolved `ScheduleScope` as `extra`;
  /// a cold link re-resolves it from the roster like the parent does.
  static String salonManageStaffFreeHours(String salonId, String memberId) =>
      '${salonManageStaffSchedule(salonId, memberId)}/free-hours';

  /// Phase 312 (D9) — the PARAMETERISED weekly-template editor. A SIBLING of
  /// [salonManageStaffSchedule] under the SAME `:memberId` capture (D9's own
  /// text lists `/schedule`, `/weekly`, `/day`, `/copy` as four peer
  /// suffixes on the identical base — NOT `/weekly` nested under `/schedule`;
  /// `app_router.dart` registers all four as siblings, and this helper must
  /// match that literally or `NL-R01` (`navigation_links_test.dart`) fails
  /// with a genuine unresolved-route gap).
  /// `MasterScheduleScreen._openTemplateEditor` pushes here (never the root
  /// `/schedule/weekly`, which is hard-wired to "me") whenever its resolved
  /// scope is a [ScheduleScope.salonMaster] — otherwise an admin's
  /// «Редагувати» tap would either 403 or silently edit the WRONG master's
  /// template. Always pushed with `extra:` carrying the [ScheduleScope] —
  /// the caller already has it resolved, so [memberId]'s URL VALUE is never
  /// re-resolved for this leaf (unlike [salonManageStaffSchedule] itself,
  /// which IS a genuine entry point).
  static String salonManageStaffScheduleWeekly(
    String salonId,
    String memberId,
  ) => '${salonManageStaffMember(salonId, memberId)}/weekly';

  /// Phase 312 (D9) — registered for symmetry with the root `/schedule/day`
  /// (auth-guarded but not a live UI destination — `DayHoursSheet` is a
  /// direct modal, never routed, for either scope shape). A SIBLING of
  /// [salonManageStaffSchedule], same reasoning as
  /// [salonManageStaffScheduleWeekly]'s doc.
  static String salonManageStaffScheduleDay(String salonId, String memberId) =>
      '${salonManageStaffMember(salonId, memberId)}/day';

  /// Phase 312 (D9) — registered for symmetry with the root `/schedule/copy`
  /// (auth-guarded but not a live UI destination — `ApplyScheduleSheet` is a
  /// direct modal, never routed, for either scope shape). A SIBLING of
  /// [salonManageStaffSchedule], same reasoning as
  /// [salonManageStaffScheduleWeekly]'s doc.
  static String salonManageStaffScheduleCopy(String salonId, String memberId) =>
      '${salonManageStaffMember(salonId, memberId)}/copy';

  /// Phase 317 — «Послуги» for a chosen MASTER on the roster. Renders the
  /// SAME `ServicesListScreen` [services] does, inside a `ProviderScope` that
  /// points `serviceTargetProvider` at that salon master instead of "me"
  /// (D2 — byte-identical screen, no new pixels). A literal `/services` leaf
  /// below the ALREADY-RESOLVED `:salonId`/`:memberId` captures — same
  /// "no literal-vs-dynamic shadowing risk" reasoning [salonInviteStaff]
  /// documents.
  ///
  /// Its OWN subtree rather than a widened guard on [services]: D1 rejects
  /// `/services?salonId=…&masterId=…` because a query parameter is not gated
  /// by `salonManageGuard`, which would leave an `INDEPENDENT_MASTER` free to
  /// hand-craft a URL into another salon's catalogue and rely on the backend
  /// 403 as the only fence. Registered under a `ShellRoute` (the one in
  /// `app_router.dart`) so all three leaves share ONE `ProviderScope`, but
  /// each leaf keeps its own full path and its own `redirect:
  /// salonManageGuard` VERBATIM — the flat-guard convention every sibling
  /// route in this subtree follows.
  ///
  /// ⚠️ [memberId] is the roster entry's `userId` — the SAME id
  /// [salonManageStaffMember] takes, NOT a `masters` row id. ⚠️ The route
  /// builder resolves the master row id itself, from
  /// `salonStaffMemberProfileProvider(salonId, memberId)`; a userId on
  /// `/salons/{s}/masters/{m}/...` yields 404, not 403.
  ///
  /// mobile-security audit (phase 318, cycle 1) — LOW: this builder appends a
  /// bare literal `/services` and does **not** call `Uri.encodeComponent`
  /// itself. That is correct, not an omission: both path VARIABLES are
  /// already percent-encoded by the base builders it composes —
  /// [salonId] by [salonPublicProfile] and [memberId] by
  /// [salonManageStaffMember] — so encoding again here would DOUBLE-ENCODE
  /// (`%20` → `%2520`) and break every route in this subtree. A future
  /// sibling copied from this one MUST keep composing on an encoding base
  /// (`salonManageStaffMember(...)` or [salonManageStaffServices] itself)
  /// rather than interpolating a raw [salonId]/[memberId] of its own — see
  /// `test/routing/salon_manage_staff_services_route_test.dart`'s "hostile
  /// id" group for the pinned proof.
  static String salonManageStaffServices(String salonId, String memberId) =>
      '${salonManageStaffMember(salonId, memberId)}/services';

  /// Phase 317 — the bulk service-setup screen for a chosen MASTER. Renders
  /// the SAME `ServiceSetupScreen` [serviceSetup] does, inside the same
  /// `ProviderScope` as [salonManageStaffServices]; its `bulkCreate` therefore
  /// POSTs to `/salons/{s}/masters/{m}/services/bulk`. A literal `/setup` leaf
  /// under the already-resolved [salonManageStaffServices] path, declared
  /// BEFORE the `:serviceId` sibling in `app_router.dart` so the literal wins
  /// (`project_gorouter_literal_before_dynamic_shadowing` — this is the one
  /// place in the subtree where the trap is live, since `/setup` and
  /// `/:serviceId` are peers at the same segment).
  ///
  /// ⚠️ [memberId] is the roster entry's `userId`, and ⚠️ the route builder
  /// resolves the master row id itself — same two warnings
  /// [salonManageStaffServices] carries.
  ///
  /// mobile-security audit (phase 318, cycle 1) — LOW: same inherited-not-
  /// omitted encoding as [salonManageStaffServices] — [salonId]/[memberId]
  /// are already encoded two call-levels up ([salonPublicProfile] /
  /// [salonManageStaffMember]); do not add a local `Uri.encodeComponent`
  /// here, it would double-encode.
  static String salonManageStaffServiceSetup(String salonId, String memberId) =>
      '${salonManageStaffServices(salonId, memberId)}/setup';

  /// Phase 317 — the single-service edit screen for a chosen MASTER. Renders
  /// the SAME `ServiceEditScreen` [serviceEdit] does, inside the same
  /// `ProviderScope`, so its delete button dispatches to the UNASSIGN
  /// endpoint (phase 316) rather than `DELETE /services/{id}` — which on a
  /// salon-owned definition would destroy it for every master who performs it.
  ///
  /// ⚠️ [memberId] is the roster entry's `userId`, and ⚠️ the route builder
  /// resolves the master row id itself — same two warnings
  /// [salonManageStaffServices] carries. [serviceId] is the master-service id,
  /// exactly what [serviceEdit] takes.
  ///
  /// mobile-security audit (phase 318, cycle 1) — LOW: unlike its two
  /// siblings above, this builder DOES call `Uri.encodeComponent` itself —
  /// on [serviceId], the one segment it adds that no base builder already
  /// covers. [salonId]/[memberId] remain inherited from
  /// [salonManageStaffServices] and must NOT be re-encoded here for the same
  /// double-encoding reason.
  static String salonManageStaffServiceEdit(
    String salonId,
    String memberId,
    String serviceId,
  ) =>
      '${salonManageStaffServices(salonId, memberId)}'
      '/${Uri.encodeComponent(serviceId)}/edit';

  /// Phase 21.10 — dedicated «Назва та опис» edit screen (name +
  /// description), reached from the Phase 21.9 settings hub's own
  /// navigational row. A literal child of [salonManageSettings], gated by the
  /// SAME `salonManageGuard` (registered as a standalone top-level route in
  /// `app_router.dart`, mirroring [salonManage]/[salonManageSettings]'s own
  /// "an ancestor's own redirect always runs" rationale). No in-app entry
  /// point exists yet — Phase 21.9 (the settings hub) is what wires a row to
  /// this route; that phase is unbuilt.
  static String salonProfileEdit(String salonId) =>
      '${salonManageSettings(salonId)}/profile-edit';

  /// Phase 21.10 — dedicated «Локація» edit screen (locality cascade +
  /// street/buildingNo/locationNote). Sibling of [salonProfileEdit] — same
  /// gating, same "no entry point yet" caveat.
  static String salonAddressEdit(String salonId) =>
      '${salonManageSettings(salonId)}/address-edit';

  /// Phase 21.10 — dedicated «Контакти» edit screen (phone + Instagram).
  /// Sibling of [salonProfileEdit] — same gating, same "no entry point yet"
  /// caveat.
  static String salonContactsEdit(String salonId) =>
      '${salonManageSettings(salonId)}/contacts-edit';

  /// Phase 21.8 — the SHARED `SALON_OWNER`/`SALON_ADMIN` landing
  /// (`roleHomePath`), rendering [SalonHomeResolverScreen]. A transient
  /// stopover, not a destination the viewer lingers on: it resolves which
  /// salon's shell ([salonShell]) to enter and forwards there (a
  /// `SALON_ADMIN` reads `session.user.salonId` synchronously; a
  /// `SALON_OWNER` picks the primary salon from `mySalonsProvider`, falling
  /// back to the My Salons hub when they own none).
  ///
  /// A LITERAL top-level path under the SAME `/salons/` prefix as
  /// [salonPublicProfile] (`/salons/:salonId`, dynamic) — registered BEFORE
  /// that dynamic route, same "declaration order, not specificity" rationale
  /// [mySalons] documents (a second literal under this prefix would
  /// otherwise be swallowed as a `:salonId` value: `/salons/home` would
  /// resolve to the public-profile route with `salonId == 'home'`).
  static const String salonHome = '/salons/home';

  /// Phase 21.8 — the salon-scoped bottom-nav shell
  /// ([SalonHomeResolverScreen] forwards here). `SALON_OWNER`/`SALON_ADMIN`
  /// only — gated by `salonHomeGuard`'s route-level role check plus
  /// `salonManageGuard` (reused VERBATIM from [salonManage]/
  /// [salonManageSettings] — it already binds ownership for both roles) on
  /// the route itself.
  ///
  /// A literal `/shell` suffix on the same `/salons/:salonId` segment
  /// [salonManage]/[salonManageSettings] extend — registered as a STANDALONE
  /// top-level route for the identical "an ancestor's own redirect always
  /// runs" reason those two document, LAST among the four `/salons/:salonId`-
  /// prefixed siblings (declaration order does not matter among them, since
  /// none is a literal that a dynamic sibling could shadow — only [mySalons]
  /// and [salonHome] have that concern, both literals under the shorter
  /// `/salons/` prefix).
  ///
  /// Phase 391 — `openReviews` opens it on «Відгуки» (`?tab=reviews`);
  /// mutually exclusive with `openTeam`.
  static String salonShell(
    String salonId, {
    bool openTeam = false,
    bool openReviews = false,
  }) {
    assert(
      !(openTeam && openReviews),
      'openTeam and openReviews are exclusive',
    );
    final String? tab = openTeam
        ? kSalonShellTabTeam
        : (openReviews ? kSalonShellTabReviews : null);
    return '${salonPublicProfile(salonId)}/shell${tab != null ? '?$kSalonShellTabQuery=$tab' : ''}';
  }

  /// Phase 21.1 — My Salons Hub, the `SALON_OWNER` landing (see
  /// `role_home.dart`'s `roleHomePath`): every salon the owner holds, listed
  /// as a tappable card, plus the "+ Додати салон" CTA. `SALON_OWNER`-only —
  /// a `SALON_ADMIN` belongs to exactly one salon and lands straight on
  /// [salonManage] instead.
  ///
  /// A LITERAL path under the same `/salons/` prefix as [salonPublicProfile]
  /// (`/salons/:salonId`, dynamic). Registered in `app_router.dart` as a
  /// standalone top-level `GoRoute` (same "cannot nest under `:salonId`"
  /// rationale as [salonManage]) and declared BEFORE the dynamic
  /// `/salons/:salonId` route so the literal wins the match instead of being
  /// shadowed by it — go_router resolves literal-vs-dynamic purely by
  /// declaration order, not specificity.
  static const String mySalons = '/salons/mine';

  /// Phase 21.3 — the «+ Додати салон» form, reached from the [mySalons]
  /// hub's own CTA. `SALON_OWNER`-only.
  ///
  /// A THIRD literal under the same `/salons/` prefix as [salonPublicProfile]
  /// (`/salons/:salonId`, dynamic) — mirrors [mySalons]/[salonHome]'s own
  /// "declaration order, not specificity" rationale: `app_router.dart`
  /// registers this route BEFORE the dynamic `/salons/:salonId` route so the
  /// literal `register` segment is never swallowed as a `:salonId` value
  /// (otherwise `/salons/register` would resolve to the public-profile route
  /// with `salonId == 'register'`). Gated by `mySalonsGuard` REUSED VERBATIM
  /// — identical "SALON_OWNER only, bounce every other authenticated role to
  /// its own landing" semantics [mySalons] already needs, so no second guard
  /// closure was written.
  static const String registerSalon = '/salons/register';

  /// Phase 21.14 — the `SALON_OWNER`'s own first-person profile
  /// (`OwnerOwnProfileScreen`), pushed STAND-ALONE with a back button. The
  /// same screen is ALSO hosted, without a route of its own, as the «Профіль»
  /// tab of `SalonShellScreen`'s owner branch (`embedded: true`) — the tab is
  /// an `IndexedStack` slot, not a nested route, so this constant is only ever
  /// the stand-alone entry.
  ///
  /// SHADOWING — unlike [mySalons]/[registerSalon]/[salonHome], this path has
  /// NO dynamic sibling to lose a match to: `/profile` is a fresh top-level
  /// prefix and `app_router.dart` registers no `/:something` route at the root
  /// level, so there is nothing for go_router's declaration-order
  /// literal-vs-dynamic resolution to shadow it with. Adding any future
  /// `/profile/:id` route WOULD reintroduce that hazard and must be declared
  /// AFTER this one.
  ///
  /// Gated by `mySalonsGuard` REUSED VERBATIM — identical "SALON_OWNER only,
  /// bounce every other authenticated role to its own landing" semantics, so
  /// no second guard closure was written.
  static const String ownerOwnProfile = '/profile/owner';

  /// Phase 21.16 — the `SALON_ADMIN`'s own first-person profile
  /// ([AdminOwnProfileScreen]), pushed STAND-ALONE with a back button. The
  /// same screen is ALSO hosted, without a route of its own, as the «Профіль»
  /// tab of `SalonShellScreen`'s admin branch (`embedded: true`) — the tab is
  /// an `IndexedStack` slot, not a nested route, so this constant is only ever
  /// the stand-alone entry.
  ///
  /// SHADOWING — a second literal under the `/profile/` prefix, sibling to
  /// [ownerOwnProfile]. Neither can shadow the other (two literals at the same
  /// segment match exactly one path each), and `app_router.dart` still
  /// registers no `/profile/:something` route. Adding any future
  /// `/profile/:id` WOULD reintroduce that hazard for BOTH of these and must
  /// be declared AFTER them.
  ///
  /// Gated by `salonAdminOnlyGuard` — the SALON_ADMIN mirror of the
  /// SALON_OWNER-only `mySalonsGuard` [ownerOwnProfile] reuses. A separate
  /// closure is unavoidable here: no shipped guard admits SALON_ADMIN and only
  /// SALON_ADMIN (`salonManageGuard` admits both salon roles and binds them to
  /// a `:salonId` path param this route does not have).
  static const String adminOwnProfile = '/profile/admin';

  /// DEBUG-chain fix (2026-09-26) — the `SALON_ADMIN`'s own settings hub,
  /// reached from [adminOwnProfile]'s trailing `tune_rounded` action. Renders
  /// the SAME [SettingsHubScreen] widget [masterMenu] and
  /// [salonMasterSettings] do, via its additive `showLocation` (`false` — no
  /// personal location) and `fallbackHomeRoute` ([adminOwnProfile]) params —
  /// see `settings_hub_screen.dart`'s class doc.
  ///
  /// Before this route existed, [adminOwnProfile]'s tune button pushed
  /// [settings] directly — the shared «Акаунт» sub-screen — so a SALON_ADMIN
  /// had NO sign-out affordance anywhere on that path and «Видалити акаунт»,
  /// at the bottom of [settings], read as the terminal action (the reported
  /// bug). This hub's own `row-account` still pushes [settings] unchanged,
  /// so «Видалити акаунт» stays exactly where it already was; «Вийти» is now
  /// the hub's terminal row, exactly as it already is for CLIENT and both
  /// master roles. Phase 21.17's originally-planned dedicated Admin Personal
  /// Settings screen remains unbuilt — this reuses the shared hub instead of
  /// waiting on it.
  ///
  /// Phase 356 — «Особисті дані» and «Контакти» are now LIVE rows: the hub
  /// is wired with `personalInfoRoute: adminEditPersonal` and
  /// `contactsRoute: adminEditContacts` (both below), replacing the
  /// `contactsEnabled: false` this route used to pass for «Контакти» while
  /// neither destination existed. «Особисті дані» used a matching
  /// `personalInfoEnabled: false` switch at the time; that param was removed
  /// entirely (audit-fix cycle 1, 2026-09-26) once no caller anywhere passed
  /// it `false` — the row is now unconditionally live, see
  /// `settings_hub_screen.dart`'s class doc.
  ///
  /// Gated by `salonAdminOnlyGuard`, reused VERBATIM — see
  /// [adminOwnProfile]'s own doc for why no other shipped guard expresses
  /// "SALON_ADMIN only".
  static const String adminSettings = '/profile/admin/settings';

  /// Phase 137 (21.15) — the SALON_OWNER's own settings hub, opened by the
  /// trailing tune on the owner own-profile (`/profile/owner` and master-mode
  /// `/owner/master/profile`). REUSES `SettingsHubScreen` in a third
  /// configuration (no «Локація», no «Контакти»). A flat top-level literal
  /// (no dynamic `/profile/owner/:x` sibling to shadow it), gated by the
  /// SALON_OWNER-only `mySalonsGuard`.
  static const String ownerSettings = '/profile/owner/settings';

  /// Phase 356 — «Особисті дані» edit for a SALON_ADMIN. An admin is a
  /// `User`, not a `Master`: this reuses [ClientPersonalInfoEditScreen]
  /// VERBATIM (firstName + lastName through `PATCH /users/me`) rather than
  /// the master `PersonalInfoEditScreen`, which calls a Master-only endpoint
  /// (`PATCH /independent-masters/me/profile` / `PATCH /masters/me/profile`)
  /// an admin session 403s on and which edits Master-only fields (bio).
  ///
  /// A NEW top-level sibling rather than a reuse of [clientEditPersonal]:
  /// `auth_redirect.dart`'s `/client/*` role gate sends every non-CLIENT
  /// user away from that path, so the existing CLIENT route cannot be
  /// reused as-is. Registered the SAME way [adminSettings] is — a top-level
  /// literal, not nested — gated by `salonAdminOnlyGuard`.
  ///
  /// [ClientPersonalInfoEditScreen]'s additive `doneRoute` param is passed
  /// as [adminSettings] here, so saving returns to the admin hub instead of
  /// the CLIENT default ([clientHome]).
  static const String adminEditPersonal = '/profile/admin/settings/personal';

  /// Phase 356 — «Контакти» edit for a SALON_ADMIN — phone only. Reuses
  /// [ClientContactsEditScreen] VERBATIM (Instagram is already removed from
  /// that screen, matching the admin profile, which deliberately has no
  /// Instagram tile either). See [adminEditPersonal]'s doc for why this is a
  /// new top-level sibling rather than a reuse of [clientEditContacts], and
  /// why `doneRoute: adminSettings` is passed.
  static const String adminEditContacts = '/profile/admin/settings/contacts';

  /// Phase 367 (9.6, D6) / 399 — «Особисті дані» edit for a SALON_OWNER:
  /// name, professional label, bio and the live own-avatar editor. REUSES
  /// the master `PersonalInfoEditScreen` (the owner's save goes to
  /// `PATCH /independent-masters/me/profile`, admitted for the owner by
  /// backend 361) with `doneRoute: ownerMasterProfile` (Phase 137 — the hub
  /// is reached from master mode, so saving must not drop the owner out of
  /// it) and `backFallbackRoute: ownerSettings`. A top-level
  /// literal (no dynamic `/owner/:x` sibling exists to shadow it), gated by
  /// the SALON_OWNER-only `mySalonsGuard` [ownerOwnProfile] reuses.
  ///
  /// Pushed by the «Особисті дані» row of the Phase 137 Owner Settings Hub
  /// ([ownerSettings]). The owner's avatar itself is already live on the
  /// own-profile identity card.
  static const String ownerEditPersonal = '/owner/edit/personal';

  /// Phase 669 — the SALON_OWNER setup hub «Налаштування салону» (SAL-57).
  /// A literal `/owner/*` path (no dynamic `/owner/:x` sibling exists to shadow
  /// it; sub-routes `/owner/setup/photos|about|team` follow in 671-672),
  /// fenced to SALON_OWNER in `auth_redirect.dart`. Opened once, from the
  /// registration «Готово» screen ([ownerSetupFromRegistration]).
  static const String ownerSetup = '/owner/setup';

  /// Phase 671 — the salon hub's «Фото» task (salon cover / logo / gallery +
  /// the owner's own avatar / works). Literal, under the [ownerSetup]
  /// SALON_OWNER fence; saves on pick, back / «Зберегти» pop `true`.
  static const String ownerSetupPhotos = '$ownerSetup/photos';

  /// Phase 671 — the salon hub's «Про салон» task (description + Instagram,
  /// one `PATCH /salons/{id}`); a successful save pops `true`.
  static const String ownerSetupAbout = '$ownerSetup/about';

  /// Phase 672 — the salon hub's «Команда» task (several invites in one go,
  /// SAL-59); closing / «Готово» pops `true`.
  static const String ownerSetupTeam = '$ownerSetup/team';

  /// [ownerSetup] opened from the registration «Готово» screen (AUTH-95).
  static const String ownerSetupFromRegistration =
      '$ownerSetup?$setupEntryParam=$setupEntryRegistration';

  /// Phase 379 (24.1b) — the SALON_OWNER's «master mode» «Профіль» tab: the
  /// owner's own profile ([OwnerOwnProfileScreen], reused verbatim) mounted
  /// with the INDEPENDENT_MASTER bottom nav («Профіль» active) and a
  /// top-left «‹ Салон» back that `go`es to [salonHome] (the last-visited
  /// salon resolver), so the owner returns to the salon they came from.
  ///
  /// THE `/owner/master/*` NAMESPACE. Owner-only, enforced by a prefix gate
  /// in `auth_redirect.dart` (every other role → `roleHomePath`). A separate
  /// subtree rather than a widened `/master/*` (INDEPENDENT_MASTER-only),
  /// `/staff/*` (SALON_MASTER-only) or `/salon/*` (owner + admin) fence —
  /// widening any of those would leak surfaces across roles. All literals;
  /// no dynamic `/owner/:x` sibling exists to shadow them. The one dynamic
  /// segment (380's `services/:serviceId/edit`) sits UNDER the literal
  /// `services/setup`, which is declared first. Each phase adds
  /// only its own constants, so `navigation_links_test` NL-R01 never sees an
  /// unregistered one:
  ///
  /// | Constant | Path | Phase |
  /// |---|---|---|
  /// | `ownerMasterProfile` | `/owner/master/profile` | 379 |
  /// | `ownerMasterServices`, `ownerMasterServiceSetup`, `ownerMasterServiceEdit(id)` | `/owner/master/services`, `/owner/master/services/setup`, `/owner/master/services/$id/edit` | 380 |
  /// | `ownerMasterSchedule` | `/owner/master/schedule` | 381 |
  /// | `ownerMasterBookings`, `ownerMasterBookingsArchive` | `/owner/master/bookings`, `/owner/master/bookings/archive` | 383 |
  /// | `ownerMasterBookingNew`, `ownerMasterBookingNewServices` | `/owner/master/bookings/new`, `/owner/master/bookings/new/services` | 383 |
  ///
  /// Booking detail / client review reuse the owner's existing
  /// [salonStaffBookingDetail] / [salonStaffClientReview] (`/salon/*`,
  /// owner-admitted) — no new dynamic segment.
  ///
  /// Not yet reachable from the UI — phase 384 adds the salon-shell entry.
  static const String ownerMasterProfile = '/owner/master/profile';

  /// Phase 380 (24.1c) — the owner master-mode «Послуги» tab: the owner's
  /// OWN master-row services (primary salon), writable, rendered by the
  /// shipped `ServicesListScreen` behind the owner shell's
  /// `ServiceTarget.salonMaster(primarySalonId, ownerMasterId)` scope.
  static const String ownerMasterServices = '/owner/master/services';

  /// Phase 388 (24.5a) — [ownerMasterServices] with [slug]'s category
  /// pre-expanded. Built with [Uri] so the slug is query-encoded.
  ///
  /// Callers MUST pass a wire category slug (upper-case, e.g. `NAILS`);
  /// debug builds assert [isValidCategorySlug].
  static String ownerMasterServicesExpanded(String slug) {
    assert(
      isValidCategorySlug(slug),
      'ownerMasterServicesExpanded expects a wire category slug, got: $slug',
    );
    return Uri(
      path: ownerMasterServices,
      queryParameters: <String, String>{'expandCategory': slug},
    ).toString();
  }

  /// Phase 380 (24.1c) — «Додати послуги» for the owner's own row. LITERAL
  /// peer of [ownerMasterServiceEdit]'s `:serviceId` segment, so it is
  /// declared BEFORE it in `app_router.dart` (literal-before-dynamic).
  static const String ownerMasterServiceSetup = '$ownerMasterServices/setup';

  /// Phase 380 (24.1c) — «Редагувати послугу» for the owner's own row.
  /// [id] is percent-encoded (it is the only dynamic segment).
  static String ownerMasterServiceEdit(String id) =>
      '$ownerMasterServices/${Uri.encodeComponent(id)}/edit';

  /// Phase 381 (24.1d) — the owner master-mode «Графік» tab: the owner's OWN
  /// master-row weekly schedule + overrides (primary salon), owner-editable,
  /// rendered by the shipped `MasterScheduleScreen` with a
  /// `ScheduleScope.salonMaster(primarySalonId, ownerMasterId)` scope — never
  /// the INDEPENDENT_MASTER-only `/schedule` (whose gate is not widened). The
  /// weekly editor is the owner-admitted
  /// [salonManageStaffScheduleWeekly] push, so no sub-route is needed here.
  /// No `?date=` variant (out of scope).
  static const String ownerMasterSchedule = '/owner/master/schedule';

  /// Phase 610 — «Вільні години» of the owner's own master mode: a literal
  /// child of [ownerMasterSchedule] (the `/owner/master/` SALON_OWNER gate and
  /// `_OwnMasterRowGate` cover it).
  static const String ownerMasterFreeHours =
      '/owner/master/schedule/free-hours';

  /// Phase 383 (24.1f) — the owner master-mode «Записи» tab: ONLY the
  /// bookings on the owner's OWN master row (`GET /bookings/me?asMaster=true`,
  /// backend 354) in the shipped `MasterBookingsScreen` — never the
  /// INDEPENDENT_MASTER-only `/master/bookings` (whose gate is not widened)
  /// and never the salon-wide board. Detail pushes reuse the owner-admitted
  /// [salonStaffBookingDetail]; no dynamic segment lives under this path.
  static const String ownerMasterBookings = '/owner/master/bookings';

  /// Phase 383 (24.1f) — the owner master-mode «Архів»: the owner's own-row
  /// history (`MasterArchiveQuery.of(asOwnerMaster: true)`). A LITERAL with
  /// no dynamic sibling, so nothing can shadow it.
  static const String ownerMasterBookingsArchive =
      '$ownerMasterBookings/archive';

  /// Phase 383 (24.1f, decision 2026-10-07) — owner master mode «Новий
  /// запис»: the independent master's walk-in chain (guest → services →
  /// slot → confirm) mounted INSIDE the owner shell, so the service step
  /// reads the shell's `ServiceTarget.salonMaster(salonId, ownerRowId)`
  /// scope. Literal only — `/owner/master/bookings/` has no dynamic segment,
  /// so nothing can shadow it. Admission is the `/owner/master/` prefix gate.
  static const String ownerMasterBookingNew = '$ownerMasterBookings/new';

  /// Phase 383 — the walk-in service step under [ownerMasterBookingNew],
  /// pushed by `WalkInGuestStepScreen(servicesRoute:)` with the minted
  /// `WalkInGuest` in `extra`.
  static const String ownerMasterBookingNewServices =
      '$ownerMasterBookingNew/services';

  /// Phase 14.1 — booking flow Step 1 (service selection), opened from the
  /// public master profile's «Записатись до майстра» CTA with the
  /// target master id (a bare `String`) in `GoRouterState.extra`. Renders
  /// `ServiceSelectorSheet`, CLIENT-guarded. This constant is the single
  /// source of truth for the CTA's nav target.
  static const String bookingNew = '/booking/new';

  /// Phase 14.1 — booking flow Step 2a (date picker). Pushed from
  /// `ServiceSelectorSheet`'s «Далі» CTA with a `BookingSlotPickerArgs` in
  /// `extra`. Renders `SlotDateScreen`, CLIENT-guarded.
  static const String bookingSlots = '/booking/slots';

  /// The time sub-step of [bookingSlots], nested under it. Pushed from
  /// `SlotDateScreen`'s «Далі» CTA carrying the SAME `BookingSlotPickerArgs`
  /// — the chosen date lives in the shared `slotPickerProvider`, not in this
  /// route's extra. Renders `SlotTimeScreen`.
  static const String bookingSlotsTime = '/booking/slots/time';

  /// Phase 14.2 — booking confirmation (final review before submit). Pushed
  /// from `SlotTimeScreen`'s «Підтвердити» CTA with a `BookingConfirmArgs` in
  /// `extra`. Renders `BookingConfirmScreen`, CLIENT-guarded; a missing/
  /// wrong-typed `extra` redirects to [bookingNew] (mirrors [bookingSlots]'s
  /// guard). Replaced the Phase 14.1 `BookingConfirmPlaceholderScreen` stub
  /// at this same path.
  static const String bookingConfirm = '/booking/confirm';

  /// Phase 14.2 — booking success celebration screen. Reached ONLY via
  /// `BookingConfirmScreen`'s «Записатись» CTA `pushReplacement`ing here with
  /// a `BookingSuccessArgs` in `extra` once `POST /bookings` succeeds —
  /// REPLACING [bookingConfirm] in the nav stack (not pushing on top of it),
  /// so the confirmation screen can never be reached again via back/swipe
  /// from here. `BookingSuccessScreen` additionally wraps itself in
  /// `PopScope(canPop: false)`, fully blocking any back gesture on this
  /// screen. Between those two, there is no code path back to
  /// [bookingConfirm] — see `app_router.dart`'s route registration comment
  /// for why no extra `redirect` guard is layered on top for that specific
  /// concern. This route's OWN `redirect` only guards role + a missing/
  /// invalid `extra` (mirrors every other booking route), bouncing to
  /// [clientHome] on either.
  static const String bookingSuccess = '/booking/success';

  // Phase 14.12/14.13 — salon booking flow. A salon booking is fundamentally
  // different from the single-master flow above: the client multi-selects
  // services from the salon's FULL catalogue, then assigns each selected
  // service to one of potentially several masters (never a single
  // `masterId`), producing N appointments. These three routes are the entry
  // point for that flow, replacing the old (buggy) CTA that pushed
  // [bookingNew] with `salon.id` misused as a `masterId`.
  /// Step 1 — service selection. Pushed from the public salon profile's
  /// «Записатись на послугу» CTA with the target salon id (a bare `String`)
  /// in `GoRouterState.extra`. Renders `SalonServiceSelectionScreen`,
  /// CLIENT-guarded.
  static const String salonBookingServices = '/booking/salon/services';

  /// Step 2 — master assignment. Pushed from `SalonServiceSelectionScreen`'s
  /// «Далі» CTA with a `SalonBookingMasterSelectionArgs` in `extra`. Renders
  /// `SalonMasterSelectionScreen`, CLIENT-guarded.
  static const String salonBookingMasters = '/booking/salon/masters';

  /// Step 3 — single date/time picker ("Час"), MO-4. Pushed from
  /// `SalonMasterSelectionScreen`'s «Далі» CTA with a `SalonBookingTimeArgs`
  /// (the resolved single-master visit) in `extra`. Renders `SalonTimeScreen`,
  /// CLIENT-guarded. (The pre-MO-4 `/booking/salon/coming-soon` placeholder
  /// route is retired.)
  static const String salonBookingTime = '/booking/salon/time';

  /// Step 4 — salon booking confirmation (review + submit), MO-4. Pushed from
  /// `SalonTimeScreen`'s «Далі» CTA with a `SalonBookingConfirmArgs` (the
  /// single resolved visit) in `extra`. Renders `SalonBookingConfirmScreen`,
  /// CLIENT-guarded; submits ONE `POST /appointments` via the shared
  /// `AppointmentSubmit`.
  static const String salonBookingConfirm = '/booking/salon/confirm';

  /// Step 4b — salon booking success recap, MO-4. Reached ONLY via
  /// `SalonBookingConfirmScreen`'s `pushReplacement` once the single
  /// `POST /appointments` succeeded, carrying a `SalonBookingSuccessArgs` in
  /// `extra`.
  /// Renders `SalonBookingSuccessScreen` (`PopScope(canPop: false)`),
  /// CLIENT-guarded; a missing/invalid `extra` bounces to [clientHome].
  static const String salonBookingSuccess = '/booking/salon/success';

  // CLIENT settings hub + per-section edit pages. Pushed from the home-hub
  // burger icon (mirrors the master `/master/menu` + `/master/edit/*` block).
  // The three edit pages all PATCH /users/me via ClientProfileRepository,
  // merging only the slice they own onto the cached profile so sibling fields
  // are never cleared. Role-gated to CLIENT in [authRedirect].
  static const String clientMenu = '/client/menu';
  static const String clientEditPersonal = '/client/edit/personal';
  static const String clientEditContacts = '/client/edit/contacts';
  static const String clientEditLocation = '/client/edit/location';

  /// Support / contact-us screen («Напишіть нам»). Pushed from the master
  /// settings hub's "Допомога / Напишіть нам" row. Authenticated users submit a
  /// free-text message (+ optional subject + attachments) to
  /// `POST /api/v1/support/contact`.
  static const String contactSupport = '/support/contact';

  /// Phase 361 — the notification feed («Сповіщення»), pushed from the shared
  /// bell on EVERY role's header. A literal top-level leaf with no role gate:
  /// the feed is per user, not per role or salon.
  static const String notifications = '/notifications';

  /// Phase 364 — CLIENT booking detail reached FROM the feed. A feed-scoped
  /// alias of [bookingDetail]: the client's own `/bookings/:id` lives inside
  /// the client `StatefulShellRoute`, and pushing it from the root-level feed
  /// appends a second copy of the shell (go_router asserts). Same screen, same
  /// props; CLIENT-only via the `/notifications/bookings` gate in
  /// [authRedirect].
  static String notificationBookingDetail(String bookingId) =>
      '$notifications/bookings/${Uri.encodeComponent(bookingId)}';

  /// Phase 364 — the feed-scoped alias of [bookingReview], nested under
  /// [notificationBookingDetail].
  static String notificationBookingReview(String bookingId) =>
      '$notifications/bookings/${Uri.encodeComponent(bookingId)}/review';

  // Phase 4.2 — Master profile (read-only).
  static const String masterProfile = '/master/profile';

  /// Phase 663 — the INDEPENDENT_MASTER setup hub «Налаштування профілю».
  /// A literal `/master/*` path, so the existing `/master/` role fence admits
  /// INDEPENDENT_MASTER only (D1). Registered BEFORE any dynamic `/master/:x`.
  static const String masterSetup = '/master/setup';

  /// Query key + value marking the one-time registration entry (D5/D6):
  /// no back arrow, «Пізніше» visible while not bookable.
  static const String setupEntryParam = 'entry';
  static const String setupEntryRegistration = 'registration';

  /// [masterSetup] opened from the registration «Готово» screen (MAS-50).
  static const String masterSetupFromRegistration =
      '$masterSetup?$setupEntryParam=$setupEntryRegistration';

  /// Query marking a task screen opened FROM the setup hub: a successful
  /// save pops `true` back to the hub instead of its usual post-save
  /// navigation (D4). Absent → the screen behaves exactly as before.
  static const String setupFromParam = 'from';
  static const String setupFromValue = 'setup';

  /// [route] opened from the setup hub (`?from=setup`).
  static String fromSetup(String route) =>
      '$route?$setupFromParam=$setupFromValue';

  /// True when [uri] carries `from=setup`.
  static bool isFromSetup(Uri uri) =>
      uri.queryParameters[setupFromParam] == setupFromValue;

  /// Phase 666 — the hub's one «Фото» task (avatar + own portfolio;
  /// INDEPENDENT_MASTER, the `/master/` prefix fence in `auth_redirect.dart`
  /// admits only that role). Replaces 664's `/master/setup/portfolio`. A
  /// literal path; a successful «Зберегти» pops `true` back to the hub.
  static const String masterSetupPhotos = '/master/setup/photos';

  /// Phase 664 — [masterEditPersonal] opened by the hub as the «Про себе»
  /// (`section=about`) task.
  static const String setupSectionParam = 'section';
  static const String setupSectionAbout = 'about';
  static String masterEditPersonalFromSetup(String section) =>
      '${fromSetup(masterEditPersonal)}&$setupSectionParam=$section';

  /// Phase 7.6 — the independent master's «Мої записи», the destination of the
  /// master bottom-nav tab at index 1 (which had no route until this phase).
  ///
  /// ## Deliberately NOT [clientBookings] (`/bookings`)
  ///
  /// `/bookings` is the CLIENT «Мої записи» (Phase 14.3). It lives inside the
  /// client `StatefulShellRoute` branch and is gated CLIENT-only by
  /// `authRedirect`'s prefix rules — sending a master there would put them
  /// inside the client shell (client bottom nav, client guard) looking at a
  /// list built from the client's own query. The two screens share a NAME and
  /// nothing else: different provider, different query object, different card,
  /// different perspective.
  static const String masterBookings = '/master/bookings';

  /// Phase 7.2 — the provider view of one booking, pushed from a
  /// [masterBookings] card tap.
  ///
  /// A CHILD of [masterBookings], so it pushes onto the master's own stack and
  /// pops back to the still-scrolled list. It resolves to the SAME
  /// `BookingDetailScreen` as [bookingDetail] — one screen, role-branched
  /// (locked decision D5) — but it must keep its own path for the same
  /// shell/guard reason [masterBookings] does.
  ///
  /// Navigate with `context.push`. Note the go_router gotcha: a pushed route
  /// yields an `ImperativeRouteMatch` that go_router drops from
  /// `currentConfiguration.fullPath`, so this path reads as its PARENT
  /// (`/master/bookings`) to any nav-detection logic — inspect
  /// `leaf.matches.fullPath` instead.
  static String masterBookingDetail(String bookingId) =>
      '$masterBookings/${Uri.encodeComponent(bookingId)}';

  /// Phase 231 — the master «Архів» page: a paginated, filterable list of
  /// PAST bookings reached from a header button on [masterBookings], from
  /// which a not-yet-closed visit can be closed in place.
  ///
  /// A CHILD of [masterBookings] (`/master/bookings/archive`), NOT a sibling
  /// top-level route — same reasoning as [masterBookingDetail]: it inherits
  /// the `/master/*` prefix role gate in `auth_redirect.dart` (currently
  /// INDEPENDENT_MASTER-only — see that file's own comment on why no other
  /// provider role is carved into `/master/*` yet) for free, and pushes onto
  /// the master's own stack so back returns to the still-scrolled day
  /// timeline. `archive`, not `:something`, because there is exactly one —
  /// no id to parametrise.
  static const String masterBookingsArchive = '$masterBookings/archive';

  /// Phase 247 — the INDEPENDENT_MASTER «Новий запис» wizard: a walk-in
  /// booking the master creates on their own calendar (client → service →
  /// dateTime → confirm → done).
  ///
  /// A CHILD of [masterBookings] (`/master/bookings/new`), registered
  /// BEFORE the `:bookingId` sibling in `app_router.dart` (mirrors
  /// [masterBookingsArchive]'s own reasoning — the literal `new` segment
  /// must never be shadowed by the dynamic one) — inherits the `/master/*`
  /// INDEPENDENT_MASTER role gate for free. Rendered as a fullscreen-dialog
  /// page. Reached with `context.push`, never `Navigator` — CI fails on
  /// `Navigator` in `lib/features/`. The Phase 248 «+» entry point is the
  /// only planned caller so far.
  static const String masterBookingNew = '$masterBookings/new';

  /// Phase 264 — the walk-in chain's second screen: service multi-selection,
  /// reached with a [WalkInGuest] in `extra` (minted by
  /// `WalkInGuestStepScreen`'s «Далі»). A CHILD of [masterBookingNew] (`
  /// /master/bookings/new/services`), registered as a nested `routes:` child
  /// in `app_router.dart` — NOT a second top-level literal — so the
  /// `archive` / `new` / `:bookingId` literal-before-dynamic ordering under
  /// [masterBookings] is not perturbed at all (mirrors how `time` nests
  /// under [bookingSlots] above). Derived from [masterBookingNew] itself so
  /// the two constants can never drift apart.
  static const String masterBookingNewServices = '$masterBookingNew/services';

  /// Phase 250 — the STAFF-side salon booking surfaces (`/salon/bookings/…`),
  /// `SALON_OWNER`/`SALON_ADMIN` only.
  ///
  /// NOT to be confused with [salonBookingServices]/[salonBookingMasters]/
  /// [salonBookingTime]/[salonBookingConfirm]/[salonBookingSuccess] above
  /// (all under `/booking/salon/…`, CLIENT-guarded) — those are a CLIENT
  /// booking AT a salon. This is SALON STAFF creating a walk-in booking ON
  /// BEHALF of the salon, mirroring [masterBookings]'s own shape one level
  /// up (`/master/bookings/…`, INDEPENDENT_MASTER-only) for the salon role
  /// pair instead.
  static const String salonStaffBookings = '/salon/bookings';

  /// Phase 250 — the SALON «Новий запис» 6-step wizard (client → service →
  /// dateTime → masters → confirm → done): a walk-in booking a
  /// `SALON_OWNER`/`SALON_ADMIN` creates on behalf of the salon, choosing
  /// which of the salon's masters performs it.
  ///
  /// A literal child of [salonStaffBookings] — today it is the ONLY route
  /// registered under that prefix (`app_router.dart` registers it as a
  /// STANDALONE top-level `GoRoute`, mirroring [RouteNames.clientReview]'s
  /// own "no shell to nest under" reasoning; see that route's registration
  /// comment). If a future phase adds a dynamic sibling — most likely a
  /// `/salon/bookings/:bookingId` detail route, mirroring
  /// [masterBookingDetail] — it MUST be declared AFTER this literal `new`
  /// segment wherever the two become siblings under one parent `GoRoute`,
  /// exactly like [masterBookingNew]'s own doc explains (go_router resolves
  /// literal-before-dynamic ONLY by declaration order among siblings; see
  /// `test/routing/master_bookings_route_shadowing_test.dart`, mirrored here
  /// by `test/routing/salon_bookings_route_shadowing_test.dart`).
  ///
  /// Inherits the `/salon/*` `SALON_OWNER`/`SALON_ADMIN` role gate added to
  /// `auth_redirect.dart` for this phase — see that file's own comment.
  /// Rendered as a fullscreen dialog. Reached with `context.push`, carrying
  /// the target salon id (a bare `String`) in `extra` — mirrors
  /// [salonBookingServices]'s own "no natural upstream salon id" shape, since
  /// nothing on this route's own path carries it. Never `Navigator` — CI
  /// fails on `Navigator` in `lib/features/`.
  static const String salonStaffBookingNew = '$salonStaffBookings/new';

  /// Phase 344 — the SALON_OWNER/SALON_ADMIN's «Архів», pushed from the salon
  /// «Записи» board header ([SalonBookingsScreen]).
  ///
  /// Renders the SAME [MasterArchiveScreen] that [masterBookingsArchive] and
  /// [salonMasterBookingsArchive] render, parameterised by phase 343 with
  /// `salonId` (scope = this salon's whole history, across every master) and
  /// `showMasterAttribution: true` (each row names who performed it). No new
  /// screen and no new strings — the title is `masterArchiveTitle` («Архів»),
  /// reused verbatim (phase 344 D6), because the surrounding salon shell
  /// already says whose archive it is.
  ///
  /// ⚠ DECLARATION ORDER: a second literal sibling of [salonStaffBookingNew]
  /// under `/salon/bookings`, and therefore — exactly like it — it MUST be
  /// registered BEFORE the dynamic [salonStaffBookingDetail]:
  /// `/salon/bookings/:bookingId` matches `/salon/bookings/archive` perfectly
  /// happily with `bookingId == 'archive'`, and go_router takes the FIRST
  /// sibling hit in declaration order. Pinned by
  /// `test/routing/salon_bookings_route_shadowing_test.dart`, which asserts
  /// the resolved page TYPE, not the location string (a location assertion
  /// passes while the wrong screen renders).
  ///
  /// ⚠ NOT DEEP-LINKABLE. Like [salonStaffBookingNew], the target salon id
  /// rides `state.extra` as a bare non-empty `String` — nothing on this
  /// route's own path carries it, and [SalonBookingsScreen] receives its own
  /// `salonId` by constructor from [SalonShellScreen] rather than from a path
  /// parameter. `extra` does not survive a cold link, so the route's redirect
  /// bounces a link-in to the role home instead of rendering an unscoped
  /// archive. Accepted (phase 344 D2): this screen is one tap from the board.
  ///
  /// Inherits the `/salon/*` `SALON_OWNER`/`SALON_ADMIN` role gate in
  /// `auth_redirect.dart` (a `startsWith('/salon/')` PREFIX match, verified —
  /// not an exact-path list, so no gate edit was needed). `SALON_MASTER` is
  /// bounced here and keeps its own unchanged archive at
  /// [salonMasterBookingsArchive]; `/master/*` is NOT widened.
  ///
  /// Reached with `context.push` (never `Navigator`, never `go` — `go`
  /// excludes `fullPath` from the match, which nav-detection tests need).
  static const String salonStaffBookingsArchive = '$salonStaffBookings/archive';

  /// Phase 21.12 — the SALON_OWNER/SALON_ADMIN's «Деталі запису», pushed from
  /// a card tap on the salon «Записи» board ([SalonBookingsScreen]).
  ///
  /// ⚠ THIS ROUTE EXISTS BECAUSE [bookingDetail] CANNOT BE USED HERE.
  /// `bookingDetail` resolves to `/bookings/:id`, and `/bookings` is
  /// `clientBranchPrefixes[3]` in `auth_redirect.dart` — every non-CLIENT
  /// role that reaches it is redirected to `roleHomePath(role)`. An owner
  /// tapping a card on their own salon board was therefore bounced clean out
  /// of the salon shell to the owner home, never reaching a detail screen.
  /// The `/salon/*` gate admits exactly SALON_OWNER + SALON_ADMIN, which is
  /// the audience of the board this is pushed from.
  ///
  /// Resolves to the SAME [BookingDetailScreen] as [bookingDetail] and
  /// [masterBookingDetail] — one screen, role-branched off
  /// `bookingViewerRoleProvider` (locked decision D5) — exactly as
  /// [salonMasterBookingDetail] does for the `/staff/*` audience.
  ///
  /// ⚠ DECLARATION ORDER: it is the dynamic sibling of the literal
  /// [salonStaffBookingNew] under `/salon/bookings`, so it MUST be registered
  /// AFTER it — `/salon/bookings/:bookingId` matches `/salon/bookings/new`
  /// perfectly happily with `bookingId == 'new'`. Pinned by
  /// `test/routing/salon_bookings_route_shadowing_test.dart`, which asserts
  /// the resolved page TYPE, not the location string.
  ///
  /// Navigate with `context.push` (never `Navigator`); note that a pushed
  /// leaf collapses to its PARENT in `GoRouterState.fullPath`, so
  /// nav-detection must inspect `leaf.matches.fullPath`.
  static String salonStaffBookingDetail(String bookingId) =>
      '$salonStaffBookings/${Uri.encodeComponent(bookingId)}';

  /// Phase 21.12 — «ВІДГУК ПРО КЛІЄНТА» reached from
  /// [salonStaffBookingDetail]'s COMPLETED footer. The SAME
  /// [LeaveClientFeedbackScreen] [clientReview] and [salonMasterClientReview]
  /// render.
  ///
  /// ⚠ AUDIENCE (B547 / REV-D06, superseding Phase 320's "owner-as-master
  /// only"): the salon's OWNER and ADMIN reach this route — in a salon the
  /// owner, the admin or the SALON_MASTER who performed the booking may rate
  /// its client, one salon-side rating per booking (first writer wins, the
  /// second gets 409), as the server's `Booking.providerCanReviewClient` says.
  /// The SALON_MASTER uses [salonMasterClientReview]. Without this route
  /// `clientReviewRouteBuilder` falls back to [clientReview]
  /// (`/master/bookings/:id/review`), whose INDEPENDENT_MASTER-only gate in
  /// `auth_redirect.dart` bounces them clean out of the salon shell to
  /// `/salons/mine`.
  ///
  /// `BookingDetailScreen._providerActions` renders the CTA above the
  /// `bookingTransitionsEnabledProvider` gate, so read-only-ness does not
  /// suppress it either — the server flag is the only gate.
  ///
  /// STANDALONE top-level `GoRoute`, mirroring [clientReview] and
  /// [salonMasterClientReview] for the identical reason (nesting under a plain
  /// content screen mounts a shadow detail page underneath it).
  static String salonStaffClientReview(String bookingId) =>
      '${salonStaffBookingDetail(bookingId)}/review';

  /// Track 7.x Wave B — «ВІДГУК ПРО КЛІЄНТА» (leave-client-feedback).
  ///
  /// Same URL shape as [masterBookingDetail]'s `/review` child would be, but
  /// registered in `app_router.dart` as a STANDALONE top-level `GoRoute`
  /// (mirroring the `/masters/:masterId` + `/masters/:masterId/reviews`
  /// sibling pair), NOT nested under it — nesting under a plain content
  /// screen (not a shell) made go_router insert the detail route's own match
  /// into every push, silently mounting a shadow `BookingDetailScreen`
  /// underneath the review screen and breaking pop-back for the archive
  /// entry path. See the route registration's own comment in
  /// `app_router.dart` for the full investigation. A push here therefore
  /// pops back to whatever the caller actually had on the stack: the
  /// [masterBookingDetail] screen when reached from its COMPLETED-provider-
  /// booking entry CTA (`_DetailBody._providerActions`), or the
  /// `/master/bookings/archive` list when reached from there
  /// (`master_archive_screen.dart`).
  ///
  /// GATING — like [bookingReview]'s `canReview`, both entry points gate their
  /// CTA on a server-computed flag: `Booking.providerCanReviewClient`, which
  /// carries a real per-row value on `GET /bookings/{id}` AND on the provider
  /// rows of `GET /bookings/me` (backend `fix/list-provider-can-review-client`,
  /// 2026-08-17). The destination then RE-GATES on its own
  /// `GET /bookings/{id}`, pre-empting a stale list row before the form is ever
  /// built, and a duplicate submit's 409 remains the last backstop — see
  /// `LeaveClientFeedbackScreen`'s file header.
  ///
  /// (The earlier note here — "there is no server-computed canReview-equivalent
  /// flag for the provider side yet, so the CTA is offered on every COMPLETED
  /// provider booking" — was false on both halves by 2026-08-17 and is
  /// deleted rather than softened: it read as an instruction to re-widen the
  /// gate that fixed the already-reviewed-row bug.)
  ///
  /// `extra` on a push here carries the ENTRY POINT (`ClientReviewEntry`) — see
  /// the route's registration comment in `app_router.dart`. It never appears in
  /// the path this method builds.
  static String clientReview(String bookingId) =>
      '${masterBookingDetail(bookingId)}/review';

  // Master profile settings hub (INDEPENDENT_MASTER). Pushed from the profile
  // screen's top-right menu icon. Lists edit sections, each pushing its own
  // dedicated page; the terminal logout row raises the logout confirm dialog.
  static const String masterMenu = '/master/menu';

  // Master profile section edit pages — each edits one slice of the profile.
  // Personal-info and Contacts both call updateMyProfile (merging onto the
  // cached master so sibling fields are never cleared); Location calls
  // updateLocality. The old monolithic /master/edit form they replace is
  // retired.
  static const String masterEditPersonal = '/master/edit/personal';
  static const String masterEditContacts = '/master/edit/contacts';
  static const String masterEditLocation = '/master/edit/location';

  // SALON_MASTER's own personal-profile surface — fixes the "blank home"
  // landing bug (an invited SALON_MASTER previously fell through
  // `roleHomePath`'s wildcard onto the bare `/` placeholder; see
  // `role_home.dart`). Read-only self-view ONLY: no salon profile, no
  // «Команда»/team surface — those are a later increment (product decision,
  // see the phase doc). Hosts the same `VelvetBottomNavBar` shell as
  // INDEPENDENT_MASTER (2026-09-01) — see
  // `salon_master_profile_screen.dart`'s header for the gated-tile caveat.
  //
  // Deliberately its OWN `/staff/*` subtree, not a widened `/master/*`
  // (INDEPENDENT_MASTER-only — bookings/schedule/services must stay fenced
  // off from SALON_MASTER) and not `/salons/*` (salon management,
  // owner/admin-only). Gated to SALON_MASTER exclusively in
  // `auth_redirect.dart`.
  static const String salonMasterProfile = '/staff/profile';

  /// Settings hub reached from [salonMasterProfile]'s trailing
  /// `tune_rounded` action. Renders the SAME [SettingsHubScreen] widget
  /// [masterMenu] does (additive `showLocation: false` — a SALON_MASTER has
  /// no personal location — plus `contactsEnabled: true` +
  /// `contactsRoute: salonMasterEditContacts`, a phone-only «Контакти» edit
  /// — see `settings_hub_screen.dart`).
  static const String salonMasterSettings = '/staff/settings';

  /// «Особисті дані» edit for a SALON_MASTER. Reuses [PersonalInfoEditScreen]
  /// VERBATIM — the same widget [masterEditPersonal] pushes. The screen
  /// itself picks the endpoint that admits SALON_MASTER: `PATCH
  /// /masters/me/profile` (`MasterController.java:486-487`), NOT the
  /// `/independent-masters/me/profile` endpoint [masterEditPersonal]'s
  /// INDEPENDENT_MASTER save uses — see [MasterUpdate.masterType] /
  /// [HttpMasterRepository.updateMyProfile] for the branch (a HIGH bug fixed
  /// 2026-09-01: the repository used to hardcode the independent-master path
  /// for every caller, 403ing every SALON_MASTER save). Registered under its
  /// own `/staff/*` path rather than widening [masterEditPersonal]'s guard,
  /// so the rest of `/master/*` stays fenced to INDEPENDENT_MASTER exactly as
  /// before.
  static const String salonMasterEditPersonal = '/staff/edit/personal';

  /// «Контакти» edit for a SALON_MASTER — phone only (product decision: no
  /// Instagram, no location, for this role). Reuses [ContactsEditScreen] via
  /// its additive `showInstagram: false` param — the same widget
  /// [masterEditContacts] pushes for INDEPENDENT_MASTER, same shape as
  /// [salonMasterEditPersonal] above. Registered under its own `/staff/*`
  /// path rather than widening [masterEditContacts]'s guard.
  static const String salonMasterEditContacts = '/staff/edit/contacts';

  /// «Графік роботи» read-only view for a SALON_MASTER. Renders the SAME
  /// [MasterScheduleScreen] widget [masterSchedule] does — every edit
  /// affordance on that screen is already gated on `scheduleEditableProvider`
  /// (which already resolves `SALON_MASTER → false`), so this route reuses it
  /// verbatim rather than forking a read-only variant. Registered under its
  /// own `/staff/*` subtree rather than widening [masterSchedule]'s guard, so
  /// `/schedule/weekly`, `/schedule/day` and `/schedule/copy` — full edit
  /// surfaces — stay fenced to INDEPENDENT_MASTER exactly as before; see
  /// `auth_redirect.dart`'s `/schedule` gate comment. No `?date=` query
  /// param: [masterSchedule]'s param has exactly one producer
  /// (`master_bookings_screen.dart`, an INDEPENDENT_MASTER-only surface), so
  /// there is no producer for this role and nothing to parse.
  static const String salonMasterSchedule = '/staff/schedule';

  /// Phase 321 — «Послуги» read-only view for a SALON_MASTER. Renders the
  /// SAME [ServicesListScreen] widget [services] does, `writable: false`
  /// (phase 320's D1 flag) — every write affordance is already hidden by that
  /// flag, so this route reuses the screen verbatim rather than forking a
  /// read-only variant. Registered under its own `/staff/*` subtree rather
  /// than widening [services]'s guard, mirroring [salonMasterSchedule]'s
  /// reasoning immediately above: `/services/setup` and `/services/:id/edit`
  /// — full write surfaces — stay fenced to INDEPENDENT_MASTER exactly as
  /// before; see `auth_redirect.dart`'s `/services` gate comment. The route
  /// resolves the viewer's own salon + `masters` row id from
  /// `masterProfileProvider` and overrides `serviceTargetProvider` with a
  /// `SalonMasterTarget` for the subtree — see `app_router.dart`'s
  /// `_SalonMasterOwnServicesRoute`.
  static const String salonMasterServices = '/staff/services';

  /// Phase 330 — «Записи» read-only view for a SALON_MASTER. Renders the SAME
  /// [MasterBookingsScreen] widget [masterBookings] does; every write
  /// affordance on it is already hidden by phase 328's capability resolvers
  /// (`bookingCreationEnabledProvider` hides the header's (+) add button,
  /// `bookingTransitionsEnabledProvider` empties the detail footer), so this
  /// route reuses the screen verbatim rather than forking a read-only
  /// variant. Registered under its own `/staff/*` subtree rather than
  /// widening [masterBookings]'s guard, mirroring [salonMasterSchedule] and
  /// [salonMasterServices] above: `/master/bookings/new` — the walk-in
  /// creation chain — stays fenced to INDEPENDENT_MASTER exactly as before
  /// (and carries its own `independentMasterOnlyGuard` on top, so a hidden
  /// button is never the only thing standing between a read-only master and
  /// a write). A TOP-LEVEL tab root, as every [VelvetBottomNavBar] target
  /// must be.
  static const String salonMasterBookings = '/staff/bookings';

  /// Phase 330 — the SALON_MASTER's read-only «Деталі запису». The SAME
  /// [BookingDetailScreen] [masterBookingDetail] renders; the viewer role is
  /// still derived from the session (`booking_viewer_role.dart`, locked
  /// decision D5), never from this route.
  ///
  /// Registered as a STANDALONE top-level `GoRoute`, NOT nested under
  /// [salonMasterBookings] — that path is a leaf of the `ShellRoute` holding
  /// the role's three (now four) bottom-nav tab roots, and nesting a pushed
  /// drill-in inside it would put the detail page on the SHELL's navigator
  /// (breaking `ModalRoute.impliesAppBarDismissal`, exactly the failure
  /// `_SalonManageServicesListRoute` documents) instead of the root one.
  /// `/staff/settings` and `/staff/edit/*` sit outside the shell for the same
  /// reason.
  ///
  /// ⚠ ORDERING — declared AFTER [salonMasterBookingsArchive] in
  /// `app_router.dart`. `:bookingId` matches the literal `archive` happily;
  /// only declaration order keeps it from swallowing it. See
  /// `test/routing/salon_master_bookings_route_shadowing_test.dart`.
  static String salonMasterBookingDetail(String bookingId) =>
      '$salonMasterBookings/${Uri.encodeComponent(bookingId)}';

  /// Phase 332 — the SALON_MASTER's «Архів». The SAME [MasterArchiveScreen]
  /// [masterBookingsArchive] renders, with «Виконано» gated off
  /// `bookingTransitionsEnabledProvider` at the row's call site (the card is
  /// unchanged — `MasterBookingCard.onComplete` has always been nullable).
  ///
  /// Not optional for this track: a COMPLETED booking is where
  /// `Booking.providerCanReviewClient` becomes true, and the archive is where
  /// a salon master's COMPLETED bookings live — so without this route the
  /// «Залишити відгук про клієнта» capability backend phase 316 just shipped
  /// is unreachable in practice.
  ///
  /// ⚠ ORDERING — declared BEFORE [salonMasterBookingDetail] in
  /// `app_router.dart`, for the same literal-before-dynamic reason
  /// [masterBookingsArchive] documents one level up.
  static const String salonMasterBookingsArchive =
      '$salonMasterBookings/archive';

  /// Phase 330 — «ВІДГУК ПРО КЛІЄНТА» for a SALON_MASTER. The SAME
  /// [LeaveClientFeedbackScreen] [clientReview] renders, reached from the
  /// same two entry points ([BookingDetailScreen]'s COMPLETED footer and the
  /// archive row's «Відгук» slot), both of which stay gated on the
  /// server-computed `Booking.providerCanReviewClient`.
  ///
  /// This route exists because backend phase 316 (✅ COMPLETE 2026-09-15)
  /// grants a `SALON_MASTER` exactly ONE write on their own booking: leaving
  /// feedback about its client. Without a `/staff/*` counterpart the CTA
  /// would render and then bounce off the `/master/*` gate — the dead-end tap
  /// this whole track exists to remove.
  ///
  /// STANDALONE top-level `GoRoute`, mirroring [clientReview]'s own
  /// registration and for the identical reason (nesting under a plain content
  /// screen mounts a shadow detail page underneath and breaks pop-back from
  /// the archive entry path).
  static String salonMasterClientReview(String bookingId) =>
      '${salonMasterBookingDetail(bookingId)}/review';

  // Phase 5.2 — Service catalogue (INDEPENDENT_MASTER).
  static const String services = '/services';
  static String serviceEdit(String id) => '/services/$id/edit';

  /// Service setup (INDEPENDENT_MASTER) — the ONE "add services" surface.
  ///
  /// The multi-select menu builder, reached from BOTH the services-list empty
  /// state and the «Додати послугу» FAB on a populated list. Saves via
  /// `POST /independent-masters/me/services/bulk`, which the backend made
  /// additive (`beautica-backend` c5e420f) — so it appends to an existing
  /// catalogue just as well as it seeds an empty one.
  ///
  /// The former single-create form (`/services/create`) was removed when the
  /// two flows were collapsed onto this screen; do not reintroduce it.
  static const String serviceSetup = '/services/setup';

  // Phase 6.2 — legacy working-hours editor path. The route is NO LONGER
  // registered in [app_router] (it was orphaned + deep-link-reachable, writing
  // the deprecated `working_hours` table; the live edit path is
  // [scheduleWeeklyEditor]). The constant is retained ONLY because the SEC
  // role-gate regression tests in auth_redirect_test.dart use it as a
  // representative `/master/*` location to pin the prefix guard. Do not wire a
  // GoRoute back onto it.
  static const String workingHours = '/master/working-hours';

  // Phase 15.2 — Master schedule («Графік роботи»). The destination of the
  // Календар bottom-nav tile: a calendar-first availability view (read path).
  //
  // Optional `?date=yyyy-MM-dd` query param (added alongside the master
  // bookings screen's "no working hours" empty state): pre-selects that date
  // instead of today (`MasterScheduleScreen.initialDate`, parsed in
  // `app_router.dart` via `parseApiDate`). Built ad hoc at its one call site
  // (`master_bookings_screen.dart`'s `onAddWorkingHours`, mirroring
  // [services]'s `?expandCategory=` precedent below) rather than a dedicated
  // helper here — a second call site should promote it to one.
  static const String masterSchedule = '/schedule';

  // Phase 15.5 — the weekly-template editor («Робочі дні та години»). The
  // schedule screen's empty-state CTA and «Редагувати» affordance route here;
  // the editor saves via the `weekly-schedules` data path (the one the calendar
  // reads) — NOT the deprecated `working_hours` editor at [workingHours].
  static const String scheduleWeeklyEditor = '/schedule/weekly';

  // Phase 15.2 — routed editor stubs (real placeholder screens until the
  // corresponding phase lands; they replace these at the same paths):
  //   • 15.4 — per-date override sheet (day pencil / + Додати час / + Time Off)
  //   • 15.5 — copy/propagate range surface
  static const String scheduleDayOverride = '/schedule/day';

  /// Phase 608 — «Вільні години»: pick days and share the free-hours picture.
  /// Under `/schedule`, so the INDEPENDENT_MASTER-only gate in
  /// `auth_redirect.dart` already covers it. A literal sibling of
  /// [scheduleWeeklyEditor] — no dynamic `/schedule/:x` route exists to shadow
  /// it.
  static const String scheduleFreeHours = '/schedule/free-hours';
  static const String schedulePropagate = '/schedule/copy';

  // ─── M509 — «Клієнти» tab (provider client list, CLI-46 / CLI-47) ────────
  //
  // One list screen, four hosts. Each is a TOP-LEVEL tab root (a
  // `VelvetBottomNavBar` precondition: `context.go` replaces the stack) and
  // rides the prefix gate of its siblings — `/master/*` INDEPENDENT_MASTER,
  // `/staff/*` SALON_MASTER, `/owner/master/*` SALON_OWNER — so no new role
  // rule exists. The fourth host, the salon shell's «Клієнти» tab (owner /
  // admin), is an in-screen index of `SalonShellScreen` (like «Команда») and
  // has no route of its own.

  /// INDEPENDENT_MASTER «Клієнти» — `GET /masters/me/clients`.
  static const String masterClients = '/master/clients';

  /// SALON_MASTER «Клієнти» (inside the `/staff/*` shell) —
  /// `GET /masters/me/clients`, never the salon endpoint.
  static const String salonMasterClients = '/staff/clients';

  /// Owner master mode «Клієнти» (inside the `/owner/master/*` shell) — the
  /// salon endpoint with `masterId` = the owner's own master row (B507 D2).
  static const String ownerMasterClients = '/owner/master/clients';

  /// A client's card, below the list route [listRoute] ([masterClients] /
  /// [salonMasterClients], or [salonClients] for the salon shell and owner
  /// master mode). Literal `user` / `guest` segments, then the id — a row
  /// carries exactly one of `userId` / `guestBookingId`.
  static String clientCardUser(String listRoute, String userId) =>
      '$listRoute/user/${Uri.encodeComponent(userId)}';

  /// M623 (D8) — «Нотатки про клієнта» of a registered client (independent
  /// master only): `/master/clients/user/:userId/notes`. Literal `notes`
  /// after the dynamic id, a sibling of the card — nothing shadows it.
  static String masterClientNotesUser(String userId) =>
      '${clientCardUser(masterClients, userId)}/notes';

  /// See [masterClientNotesUser]; the id is the guest's latest `bookingId`.
  static String masterClientNotesGuest(String bookingId) =>
      '${clientCardGuest(masterClients, bookingId)}/notes';

  /// M625 (D1) — «Нотатки про клієнта» of the salon-wide page (owner / admin):
  /// `/salons/:salonId/clients/user/:userId/notes`. A sibling of the card
  /// route — the literal `notes` is one segment longer, nothing shadows it.
  static String salonClientNotesUser(String salonId, String userId) =>
      '${clientCardUser(salonClients(salonId), userId)}/notes';

  /// See [salonClientNotesUser]; the id is the guest's latest `bookingId`.
  static String salonClientNotesGuest(String salonId, String bookingId) =>
      '${clientCardGuest(salonClients(salonId), bookingId)}/notes';

  /// M625 (D1) — the client-note screens living under the `/master/` prefix
  /// that every provider role shares (view, editor, the master's own list):
  /// the router's `/master/*` gate admits them to the salon provider roles.
  static bool isClientNotesLocation(String location) =>
      _clientNotesLocation.hasMatch(location);

  static final RegExp _clientNotesLocation = RegExp(
    r'^/master/(bookings/[^/]+/note(/edit)?|clients/(user|guest)/[^/]+/notes)/?$',
  );

  /// M623 (D8) — the note view `/master/bookings/:bookingId/note`.
  /// Registered as a STANDALONE sibling (not a child of the detail route, so
  /// no shadow `BookingDetailScreen` is mounted under it — the `review` route's
  /// reasoning). `note` has two segments after the id; `:bookingId` has none.
  static String masterBookingNote(String bookingId) =>
      '${masterBookingDetail(bookingId)}/note';

  /// M623 (D8) — the note editor `/master/bookings/:bookingId/note/edit`
  /// (add vs edit comes from the block payload).
  static String masterBookingNoteEdit(String bookingId) =>
      '${masterBookingNote(bookingId)}/edit';

  /// See [clientCardUser]; the id is the guest's latest `bookingId`.
  static String clientCardGuest(String listRoute, String bookingId) =>
      '$listRoute/guest/${Uri.encodeComponent(bookingId)}';

  /// «Рейтинг клієнта» of a registered client — below [clientCardUser]. A
  /// literal `rating` segment after the dynamic id (nothing can shadow it).
  static String clientRatingUser(String listRoute, String userId) =>
      '${clientCardUser(listRoute, userId)}/rating';

  /// See [clientRatingUser]; the id is the guest's latest `bookingId`.
  static String clientRatingGuest(String listRoute, String bookingId) =>
      '${clientCardGuest(listRoute, bookingId)}/rating';

  /// The salon-scoped list base `/salons/{salonId}/clients` the salon shell
  /// and owner master mode hang their card routes under (the list itself is
  /// an in-shell tab, so this base is not a route). Owner master mode appends
  /// `?masterId=` via [kClientCardMasterIdQuery].
  static String salonClients(String salonId) =>
      '${salonPublicProfile(salonId)}/clients';

  // Phase 13.7 (revised) — CLIENT rating screen.
  //   • /rating — CLIENT's aggregate two-sided rating (★ n.n or empty).
  //     Backend GET /clients/me/rating is not yet shipped; the screen shows
  //     the empty state. Client comments are never shown (two-sided ratings only).
  static const String myRating = '/rating';
}

/// Phase 364 — optional query on [RouteNames.salonShell] that opens the shell
/// on «Команда». Route state consumed once by the shell on its first frame.
const String kSalonShellTabQuery = 'tab';
const String kSalonShellTabTeam = 'team';

/// Phase 391 — `?tab=reviews` opens the shell on «Відгуки».
const String kSalonShellTabReviews = 'reviews';

/// MAS-39 — query key [RouteNames.masterPublicProfile] appends when
/// `fromBooking: true`; `app_router.dart` reads it into
/// `PublicMasterProfileScreen.hideBookCta`. Top-level (not a `RouteNames`
/// member) because it is a query KEY, not a route — `navigation_links_test`'s
/// NL-R01 ledger checks every `RouteNames` member resolves to a GoRoute.
const String kMasterProfileFromBookingQuery = 'fromBooking';

/// M509 — query key the salon-scoped client card carries in owner master mode
/// (`?masterId=<own master row>`), narrowing the salon endpoint to the owner's
/// own clients. Top-level (a query KEY, not a route) like
/// [kMasterProfileFromBookingQuery].
const String kClientCardMasterIdQuery = 'masterId';

/// Client-profile audit (2026-11-22) — query flag (`?fromClientCard=1`) a
/// client card appends to the booking-detail push of a visit; the detail's
/// client strip then pops back to that card instead of pushing a new one.
/// Top-level (a query KEY, not a route) like [kClientCardMasterIdQuery].
const String kBookingFromClientCardQuery = 'fromClientCard';
