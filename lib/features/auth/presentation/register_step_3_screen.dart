// Phase 2.19 — Registration wizard Step 3 (Address / Locality) — VelvetTouch redesign.
//
// Design source of truth:
//   docs/signup-designs/VelvetTouchDesign/lib/screens/address_screen.dart
//
// This screen renders ONLY the card body — the outer chrome (brand row, role
// chip, per-role hero headline, 4-dot progress, back link, glass card wrapper)
// is owned by [RegisterFlowShell]. The role-aware sub-text sits at the top of
// the card body (the HTML places it directly under the headline; the shell does
// not render sub-text, so the screen owns it for Step 3).
//
// Role variants:
//   CLIENT             → 3 locality rows (optional, tip-icon on Oblast),
//                        NO street/building/note,
//                        bottomBar: NeumorphicButton ("Далі") + GestureDetector skip link.
//   INDEPENDENT_MASTER → 3 locality rows (required, tip-icon on Oblast), divider,
//                        Вулиця + Будинок (two-column) + Примітка,
//                        bottomBar: NeumorphicButton ("Далі").
//   SALON_OWNER        → identical to MASTER (headline reframes to "Адреса салону"
//                        in the shell).
//
// Submit flow (unchanged from glassmorphism version):
//   1. Validate per role (manual errorText, no Form).
//   2. Write the Step 3 slice into registerDraftProvider.
//   3. register(draft) → POST /auth/register/<role>.
//   4. Navigate to /verification carrying the email via `extra`.
//
// Profile/salon save deliberately does NOT run here (Defect 8 fix): register()
// returns VerificationRequired with no access token. Address is stashed in the
// keepAlive draft and saved by VerificationScreen after OTP issues a session.
//
// VelvetTouch constraints (no glassmorphism, no BackdropFilter):
//   - Background: BrandColors.base (#E6DDD0) via AuthScaffold.
//   - Fields:     NeumorphicTextField.
//   - CTA:        NeumorphicButton pinned to AuthScaffold.bottomBar.
//   - Skip link:  GestureDetector + VelvetText.link() (CLIENT only).
//   - Colors:     BrandColors.* only — no raw Color(0xFF…) dark literals.
//   - Spacing:    VelvetSpacing.* only — no raw dp literals.

import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/failures.dart';
import '../../../core/icons/app_icon.dart';
import '../../../core/icons/beautica_asset_icons.dart';
import '../../../core/theme/brand_colors.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';
import '../../../core/widgets/neumorphic.dart';
import '../../../l10n/app_localizations.dart';
import '../../../routing/role_home.dart';
import '../../../routing/route_names.dart';
import '../../../shared/feedback/show_velvet_snack.dart';
import '../../../shared/validators/building_validator.dart';
import '../../../shared/validators/server_field_error_banner.dart';
import '../../../shared/validators/locality_validator.dart';
import '../../../shared/validators/location_note_validator.dart';
import '../../../shared/validators/street_validator.dart';
import '../../location/domain/city_district.dart';
import '../../location/presentation/widgets/settlement_locality_field.dart';
import '../../location/state/location_providers.dart';
import '../domain/register_result.dart';
import '../domain/social_provider.dart';
import '../domain/social_sign_in_result.dart';
import '../domain/user.dart';
import '../domain/user_role.dart';
import '../state/pending_locality.dart';
import '../state/pending_locality_store.dart';
import '../state/register_draft_notifier.dart';
import '../domain/auth_session.dart';
import 'auth_notifier.dart';
import 'social_flow_provider.dart';
import 'widgets/social_account_exists_dialog.dart';
import 'register_flow_shell.dart';
import 'registration_locality_save.dart';
import 'widgets/auth_scaffold.dart';

// ---------------------------------------------------------------------------
// Pre-allocated constants — tip icon (VelvetTouch light palette)
// ---------------------------------------------------------------------------

/// Tip-icon ring colour — camel accent at 40% opacity on light taupe.
/// `BrandColors.accent` is 0xFFB89A7A; 40% opacity → 0x66B89A7A.
const _kTipBorder = Color(0x66B89A7A);

const _kTipTextStyle = VelvetText.authFieldTip;

/// Optional-tag style for the oblast label (CLIENT only) — muted camel.
const _kOptionalTagStyle = VelvetText.authOptionalTag;

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

/// Step 3 of the multi-step registration wizard — Address / Locality.
///
/// Provides its own [AuthScaffold] (Scaffold + scroll + back button + bottom
/// CTA bar). [RegisterFlowShell] owns the outer header, role chip, hero
/// headline, and 4-dot progress — this screen must NOT duplicate those.
class RegisterStep3Screen extends ConsumerStatefulWidget {
  const RegisterStep3Screen({super.key});

  @override
  ConsumerState<RegisterStep3Screen> createState() =>
      _RegisterStep3ScreenState();
}

class _RegisterStep3ScreenState extends ConsumerState<RegisterStep3Screen> {
  final TextEditingController _streetController = TextEditingController();
  final TextEditingController _buildingController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  final FocusNode _streetFocusNode = FocusNode();
  final FocusNode _buildingFocusNode = FocusNode();
  final FocusNode _noteFocusNode = FocusNode();

  // Local selection mirror, mirrored into the draft on submit.
  //
  // Phase 346 — the three cascade objects collapsed to one settlement id. The
  // settlement's display name is owned by [SettlementLocalityField] itself
  // (D3), and "does it subdivide" is answered by [districtsOf] rather than by
  // the `City.hasDistricts` flag the settlement response does not carry.
  String? _settlementId;
  CityDistrict? _district;

  /// True while register + navigate is in flight. Passed as null to
  /// NeumorphicButton.onPressed and to GestureDetector.onTap to disable them.
  bool _submitting = false;

  /// Set when provider submits with an unsatisfied locality — routes to the
  /// failing cascade row only (Defect 7 per-row error placement).
  LocalityValidationError? _localityError;

  /// Inline errors for the address fields (manual, not Form-based).
  String? _streetError;
  String? _buildingError;

  /// True when the last submit returned [EmailAlreadyRegisteredFailure] (backend
  /// 409 + data.code == EMAIL_ALREADY_REGISTERED, dev `disclose-duplicate-
  /// registration=true`). When set, the screen renders an inline AuthBanner
  /// with a localized message + Sign In CTA so the user can navigate to /login
  /// instead of re-submitting. Cleared on any subsequent field edit / picker
  /// change so the banner does not persist past the next interaction.
  bool _emailAlreadyRegistered = false;

  @override
  void initState() {
    super.initState();
    // Eagerly warm the pre-typing major-settlement list (the blank-query key)
    // so the picker sheet opens with content on the first tap instead of a
    // spinner. That key is the ONE `settlementSearchProvider` family entry
    // pinned keepAlive, so this read is memoized for the app's lifetime. Fired
    // after the first frame so the tree is mounted before `ref` is touched.
    //
    // Phase 346 — this replaces the identical warm-up of `oblastListProvider`,
    // which no longer has a picker to open.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(settlementSearchProvider(''));
    });
  }

  @override
  void dispose() {
    _streetController.dispose();
    _buildingController.dispose();
    _noteController.dispose();
    _streetFocusNode.dispose();
    _buildingFocusNode.dispose();
    _noteFocusNode.dispose();
    super.dispose();
  }

  // ── Locality callbacks ─────────────────────────────────────────────────────

  /// A new settlement always clears the district: a `CityDistrict` belongs to
  /// exactly one settlement, so carrying one across would submit a district
  /// that is not a child of the submitted city.
  void _onSettlement(String id, String _) => setState(() {
    _settlementId = id;
    _district = null;
    _localityError = null;
  });

  void _onDistrict(CityDistrict? d) => setState(() {
    _district = d;
    _localityError = null;
  });

  // ── Submit helpers ─────────────────────────────────────────────────────────

  /// Whether the currently selected settlement subdivides into districts.
  ///
  /// The SAME [districtsOf] read [SettlementLocalityField] uses to decide
  /// whether to render the District row, so the form and the row can never
  /// disagree about whether a district is owed.
  ///
  /// Read with `listen: false` — this is only ever consulted from [_submit],
  /// a callback, never from `build`. [_submit] awaits
  /// [pendingDistrictLookup] first so an in-flight lookup is never mistaken
  /// for "no districts".
  bool get _cityHasDistricts =>
      districtsOf(ref, _settlementId, listen: false).isNotEmpty;

  /// Both CLIENT and provider CTAs use "Далі".
  Future<void> _submit(AppLocalizations l10n, UserRole role) async {
    if (_submitting) return;

    final bool isProvider = role != UserRole.client;

    if (isProvider) {
      final Future<void>? districtLookup = pendingDistrictLookup(
        ref,
        _settlementId,
      );
      if (districtLookup != null) {
        // Busy BEFORE the await (perf N1): the CTA disables and a second tap
        // hits the `_submitting` guard instead of starting a second submit. Reset
        // straight after — everything from here to the submit's own
        // `_submitting = true` is synchronous, so no tap can slip in between, and
        // every early return below leaves the flag clear.
        setState(() => _submitting = true);
        await districtLookup;
        if (!mounted) return;
        setState(() => _submitting = false);
      }
      final LocalityValidationError? localityErr = validateProviderLocality(
        cityId: _settlementId,
        districtId: _district?.id,
        cityHasDistricts: _cityHasDistricts,
        l10n: l10n,
      );
      final String? streetErr = validateStreet(_streetController.text, l10n);
      final String? buildingErr = validateBuilding(
        _buildingController.text,
        l10n,
      );

      if (localityErr != null || streetErr != null || buildingErr != null) {
        setState(() {
          _localityError = localityErr;
          _streetError = streetErr;
          _buildingError = buildingErr;
        });
        // Focus the first invalid address field once locality is satisfied.
        if (localityErr == null) {
          if (streetErr != null) {
            _streetFocusNode.requestFocus();
          } else if (buildingErr != null) {
            _buildingFocusNode.requestFocus();
          }
        }
        return;
      }
    }
    // CLIENT "Далі" is always valid — a partial/empty selection is
    // tolerated and persists whatever was chosen.

    await _runRegisterAndSave(l10n: l10n, role: role, skipLocality: false);
  }

  /// CLIENT "Пропустити" — null out locality, register, navigate, no save.
  Future<void> _skip(AppLocalizations l10n, UserRole role) async {
    if (_submitting) return;
    assert(
      role == UserRole.client,
      'Skip CTA must never be shown to MASTER/OWNER',
    );
    await _runRegisterAndSave(l10n: l10n, role: role, skipLocality: true);
  }

  /// M691 (D10) — no leaving the step while the submit is in flight: the answer
  /// must find the screen mounted.
  void _onBack() {
    if (_submitting) return;
    context.go(RouteNames.registerStep2);
  }

  /// Shared register + navigate pipeline.
  ///
  /// [skipLocality] true for CLIENT "Пропустити": locality is nulled out.
  ///
  /// Defect 8 — profile/salon save deferred to VerificationScreen after OTP
  /// issues a session (POST /independent-masters/me and POST /salons need a
  /// valid access token; register() returns VerificationRequired with none).
  ///
  /// Defect 2 — try/finally guarantees _submitting resets even on a throw /
  /// early return so both CTAs never stick permanently disabled.
  Future<void> _runRegisterAndSave({
    required AppLocalizations l10n,
    required UserRole role,
    required bool skipLocality,
  }) async {
    final draftNotifier = ref.read(registerDraftProvider.notifier);

    if (skipLocality) {
      draftNotifier.updateStep3();
    } else {
      draftNotifier.updateStep3(
        cityId: _settlementId,
        districtId: _district?.id,
        street: _streetController.text.trim(),
        buildingNo: _buildingController.text.trim(),
        locationNote: _noteController.text.trim(),
      );
    }

    final draft = ref.read(registerDraftProvider);
    if (draft == null) return; // guard: router guard should prevent this

    // Already-registered guard — clearCredentials() wipes draft.password to ''
    // after the first successful submit. If the user navigates back from the
    // verification screen and re-taps "Далі", skip the duplicate register()
    // call and go straight to verification (Phase 2.19 fix, bug #1).
    // Phase 676 — a Google sign-up has no password in the draft by design, so
    // the guard must not read "empty password" as "already registered". There,
    // "already registered" is a live session (the account was created at the
    // previous attempt and only the locality save is left to retry).
    final bool social = ref.read(socialFlowProvider).isSignup;
    if (social && ref.read(authProvider).value is Authenticated) {
      await _saveLocalityAndFinish(role: role, skipLocality: skipLocality);
      return;
    }
    if (!social && draft.password.isEmpty) {
      if (!mounted) return;
      // M515 — the phone-first account (no email in the draft) already
      // exists and the session is live: only the locality / salon save is
      // left to retry. The legacy email path keeps going to /verification.
      if (draft.email.isEmpty &&
          ref.read(authProvider).value is Authenticated) {
        await _saveLocalityAndFinish(role: role, skipLocality: skipLocality);
        return;
      }
      context.go(RouteNames.verification, extra: draft.email);
      return;
    }

    // M515 — captured BEFORE clearCredentials() wipes the ticket.
    final bool phoneFirst = draft.registrationTicket != null;

    setState(() {
      _submitting = true;
      // Clear any banner from a previous duplicate-email attempt so the user
      // is not visually penalised for retrying with a different email.
      _emailAlreadyRegistered = false;
    });

    try {
      if (kDebugMode) {
        log(
          'Step 3 submit: role=${role.toWire} skipLocality=$skipLocality '
          'isProvider=${role != UserRole.client}',
          name: 'auth.register.step3',
          level: 800,
        );
      }

      // 1. Register the account. A Google sign-up registers through the social
      // endpoint (the phone-proof ticket + the Google ticket, no password).
      final registrationTicket = draft.registrationTicket;
      final RegisterResult? result;
      // M691 (D3) — read BEFORE the submit: `abandon()` resets it, and the
      // copy of a refusal would then name the wrong provider.
      final SocialProvider provider = ref.read(socialFlowProvider).provider;
      if (social && registrationTicket != null) {
        final SocialRegisterOutcome? outcome = await ref
            .read(authProvider.notifier)
            .socialRegister(
              registrationTicket: registrationTicket,
              draftPhone: draft.phone,
              firstName: draft.firstName,
              lastName: draft.lastName,
              role: role,
              businessName: role == UserRole.salonOwner
                  ? draft.salonName
                  : null,
              termsAccepted: draft.termsAccepted,
            );
        switch (outcome) {
          case SocialRegisterExistingAccount(:final User user):
            // Ruling S-Q1: the in-place re-run signed in an account that is
            // not this draft's — save nothing onto it, end the wizard, go to
            // that account's home. `clear()`, not `abandon()`: the session
            // stays signed in.
            if (!mounted) return;
            ref.read(registerDraftProvider.notifier).reset();
            ref.read(socialFlowProvider.notifier).clear();
            context.go(roleHomePath(user.role));
            return;
          case SocialRegisterSameAccount(result: final RegisterResult r):
            result = r;
          case null:
            result = null;
        }
      } else {
        result = await ref
            .read(authProvider.notifier)
            .register(
              // M515 (AUTH-D11) — the phone-first shape sends the ticket and
              // no email; the legacy email shape is kept for old drafts.
              email: draft.registrationTicket == null ? draft.email : null,
              registrationTicket: draft.registrationTicket,
              password: draft.password,
              firstName: draft.firstName,
              lastName: draft.lastName,
              role: role,
              businessName: role == UserRole.salonOwner
                  ? draft.salonName
                  : null,
              phone: draft.phone,
              termsAccepted: draft.termsAccepted,
            );
      }

      if (!mounted) return;

      // register() returns null only when an AsyncError was captured.
      if (result == null) {
        final Object? raw = ref.read(authProvider).error;
        final Object? error = raw is SocialAuthFailure
            ? raw.withProvider(provider)
            : raw;
        // Phase 676 — a dismissed Google sheet (the in-place ticket re-run) is
        // not an error: stay on the form, show nothing.
        if (error is SocialAuthFailure && error.isSilent) return;
        // D-dev2b: the re-run found the account (ACCOUNT_EXISTS): the sign-up
        // was abandoned — account-exists dialog.
        final String? existsEmail = error is SocialAuthFailure
            ? error.maskedEmail
            : null;
        if (error is SocialAuthFailure &&
            error.code == SocialAuthErrorCode.identityInUse &&
            existsEmail != null) {
          await showSocialAccountExistsAndRoute(
            context,
            flow: ref.read(socialFlowProvider.notifier),
            draft: draftNotifier,
            match: SocialExistsMatch.email,
            target: existsEmail,
          );
          return;
        }
        if (error is SocialAuthFailure &&
            (error.code == SocialAuthErrorCode.ticketInvalid ||
                error.code == SocialAuthErrorCode.identityInUse)) {
          showErrorSnack(context, error.userMessage(context));
          // M691 (D3) — refused for good: (a) the fresh ticket was refused too
          // (`socialRegister` already abandoned the flow); (b) the server's 409
          // for an identity that belongs to another account, which would repeat
          // on every retry while the flow lives.
          final bool inUse = error.code == SocialAuthErrorCode.identityInUse;
          if (inUse || ref.read(socialFlowProvider).isIdle) {
            if (inUse) {
              unawaited(ref.read(socialFlowProvider.notifier).abandon());
            }
            // Navigate BEFORE nulling the draft: the shell's null-role guard.
            context.go(RouteNames.login);
            draftNotifier.reset();
          }
          return;
        }
        // Phase / backlog — the backend returns 409 + data.code ==
        // EMAIL_ALREADY_REGISTERED for a duplicate email in every profile
        // (prod included). Surface as an inline AuthBanner with a localised message + a
        // Sign In CTA so the user can navigate to /login without re-submitting
        // the form. The duplicate-email signal is intentionally NOT a snackbar
        // because the recovery action (Sign In) is a primary affordance, not a
        // throwaway notice.
        if (error is EmailAlreadyRegisteredFailure) {
          setState(() => _emailAlreadyRegistered = true);
          return;
        }
        // M515 — the ticket expired (15 min) or was used, or the phone got
        // registered meanwhile: the phone must be proven again on step 1.
        if (error is PhoneIdentityFailure &&
            (error.code == PhoneIdentityErrorCode.registrationTicketInvalid ||
                error.code == PhoneIdentityErrorCode.phoneAlreadyRegistered)) {
          draftNotifier.setRegistrationTicket(null);
          if (error.code == PhoneIdentityErrorCode.registrationTicketInvalid) {
            showErrorSnack(context, error.userMessage(context));
          }
          context.go(RouteNames.register, extra: error.code);
          return;
        }
        // Map a 400/422 ValidationFailure to a banner naming the failed
        // field(s) — the offending fields (firstName/lastName/phone/salonName)
        // live on step 2, so a generic snackbar gives the user no clue what to
        // fix. The banner names the field(s) but never the backend's raw
        // per-field message (mobile-security, 2026-08 — see
        // `buildFieldErrorBanner`'s doc); falls back to the localized generic
        // copy when the field map is empty.
        if (error is ValidationFailure) {
          final banner = buildFieldErrorBanner(error.fieldErrors, l10n);
          showErrorSnack(context, banner ?? error.userMessage(context));
          return;
        }
        showErrorSnack(
          context,
          error is Failure ? error.userMessage(context) : l10n.errUnknown,
        );
        return;
      }

      // Security (MEDIUM-1) — wipe plaintext password from the keepAlive draft
      // immediately after registration, before navigation. The locality/address
      // slice stays in the draft for the post-verification save.
      draftNotifier.clearCredentials();

      // M515 — phone-first: the session exists already, so save the locality
      // / salon now and finish (no email verification step).
      if (phoneFirst && result is AuthenticatedRegisterResult) {
        await _saveLocalityAndFinish(role: role, skipLocality: skipLocality);
        return;
      }

      // Silent-data-loss fix — durably stash the Step 3 locality slice keyed by
      // email. The in-memory draft is routinely lost when the user backgrounds
      // the app to read the OTP email (or is OS-killed under memory pressure);
      // this minimal blob lets the verification screen re-hydrate the locality
      // and run the post-OTP PATCH even after the draft is gone. It carries ONLY
      // the locality slice + email + role — NEVER the password or the OTP.
      // [localityProvided] is the discriminator that distinguishes a genuine
      // CLIENT "skip" from a lost-draft case downstream.
      final email = result is VerificationRequired ? result.email : draft.email;
      await _persistPendingLocality(
        email: email,
        role: role,
        skipLocality: skipLocality,
      );

      // 2. Navigate to verification carrying the email for the OTP screen.
      if (!mounted) return;
      context.go(RouteNames.verification, extra: email);
    } finally {
      // Defect 2 — always re-enable CTAs.
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// M515 — persists the Step 3 slice with the live phone-first session
  /// (shared [saveRegistrationLocality], the same implementation the legacy
  /// verification screen uses) and goes to /done. A failure keeps the user
  /// here with the error; «Далі» then retries only the save (the account
  /// exists — see the already-registered guard in [_runRegisterAndSave]).
  Future<void> _saveLocalityAndFinish({
    required UserRole role,
    required bool skipLocality,
  }) async {
    final draft = ref.read(registerDraftProvider);
    if (draft == null) return;
    final String? cityId = skipLocality ? null : draft.cityId;
    setState(() => _submitting = true);
    try {
      await saveRegistrationLocality(
        ref,
        RegistrationLocality(
          role: role,
          localityProvided: cityId != null && cityId.isNotEmpty,
          cityId: cityId,
          districtId: skipLocality ? null : draft.districtId,
          street: draft.street,
          buildingNo: draft.buildingNo,
          locationNote: draft.locationNote,
          salonName: draft.salonName,
          phone: draft.phone,
        ),
      );
      if (!mounted) return;
      // Phase 676 — the Google sign-up is complete: end the flow.
      ref.read(socialFlowProvider.notifier).clear();
      context.go(RouteNames.done);
    } on Failure catch (f) {
      if (!mounted) return;
      showErrorSnack(context, f.userMessage(context));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Writes the durable [PendingLocality] blob from the current draft.
  ///
  /// Called after a successful `register()` and `clearCredentials()`, when the
  /// draft still holds the locality slice (Step 3 just wrote it). Best-effort:
  /// a storage write failure must never block the user from reaching the OTP
  /// screen — it is logged in debug builds so the loss is not invisible.
  Future<void> _persistPendingLocality({
    required String email,
    required UserRole role,
    required bool skipLocality,
  }) async {
    final draft = ref.read(registerDraftProvider);
    if (draft == null) return; // guard: should not happen post-register

    final cityId = draft.cityId;
    final bool localityProvided =
        !skipLocality && cityId != null && cityId.isNotEmpty;

    // salonName / phone are provider-only contact data, meaningful ONLY for
    // SALON_OWNER (POST /salons). Persist them at rest only for that role to
    // minimise PII in the durable blob; other roles leave them empty.
    final bool isSalonOwner = role == UserRole.salonOwner;

    final pending = PendingLocality(
      email: email,
      role: role,
      localityProvided: localityProvided,
      cityId: localityProvided ? cityId : null,
      districtId: localityProvided ? draft.districtId : null,
      // Provider-only address slice; empty for CLIENT (490febc dropped these).
      street: draft.street,
      buildingNo: draft.buildingNo,
      locationNote: draft.locationNote,
      salonName: isSalonOwner ? draft.salonName : '',
      phone: isSalonOwner ? draft.phone : '',
    );

    try {
      await ref.read(pendingLocalityStoreProvider).save(pending);
    } catch (e) {
      if (kDebugMode) {
        log(
          'Failed to stash pending locality (tolerated): ${e.runtimeType}',
          name: 'auth.register.step3',
          level: 900,
        );
      }
    }
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final role =
        ref.watch(registerDraftProvider.select((d) => d?.role)) ??
        UserRole.client;

    final bool isClient = role == UserRole.client;
    final bool isProvider = !isClient;

    // M691 (D10) — system back waits for the submit too.
    return PopScope(
      canPop: !_submitting,
      child: _scaffold(context, l10n, role, isClient, isProvider),
    );
  }

  Widget _scaffold(
    BuildContext context,
    AppLocalizations l10n,
    UserRole role,
    bool isClient,
    bool isProvider,
  ) {
    return AuthScaffold(
      showBack: true,
      onBack: _onBack,
      bottomBar: _buildBottomBar(isClient, l10n, role),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // ── Location icon tile (72×72 neumorphic) + wizard chrome ─────────
          Center(
            child: Container(
              // Stable discriminator for the hero tile. The hero glyph shares
              // the locationMarker asset with the locality field's pins, so the
              // key (not the size) is what tests anchor on. The glyph itself is
              // centred at size 30 to match the steps 1 & 2 hero tiles.
              key: const Key('register-step3-location-hero'),
              height: 72,
              width: 72,
              decoration: const BoxDecoration(
                color: BrandColors.base,
                borderRadius: BorderRadius.all(
                  Radius.circular(VelvetRadii.logoTile),
                ),
                boxShadow: VelvetShadows.extrudedSmall,
              ),
              child: const Center(
                child: AppIcon(
                  BeauticaAssetIcons.locationMarker,
                  color: BrandColors.accent,
                  size: 30,
                ),
              ),
            ),
          ),
          const SizedBox(height: VelvetSpacing.lg),
          WizardStepChrome(
            // M515 — the address continues dot 4 of the phone-first wizard.
            step: kPhoneFirstRegisterSteps,
            totalSteps: kPhoneFirstRegisterSteps,
            headline: switch (role) {
              UserRole.client => l10n.registerStep3ShellHeadlineClient,
              UserRole.salonOwner => l10n.registerStep3ShellHeadlineOwner,
              _ => l10n.registerStep3ShellHeadlineMaster,
            },
          ),

          // ── Role-aware sub-text (shell owns the headline; screen owns context)
          Text(
            _subTextFor(role, l10n),
            key: const Key('step3-subtext'),
            style: VelvetText.body(),
          ),
          const SizedBox(height: VelvetSpacing.sm),

          // ── Email-already-registered banner (409 + EMAIL_ALREADY_REGISTERED)
          // Rendered only when the last submit returned the typed failure.
          // The CTA navigates to /login — it does NOT re-submit the form.
          if (_emailAlreadyRegistered) ...<Widget>[
            AuthBanner(
              key: const Key('step3-email-already-registered'),
              icon: Icons.error_outline_rounded,
              color: BrandColors.error,
              message: l10n.errEmailAlreadyRegistered,
              actionLabel: l10n.errEmailAlreadyRegisteredAction,
              onAction: () {
                // Clear the in-progress draft (password) before navigating so
                // the plaintext credential does not linger past the abort
                // (matches the step1 Sign In link's reset() semantics).
                ref.read(registerDraftProvider.notifier).reset();
                context.go(RouteNames.login);
              },
            ),
            const SizedBox(height: VelvetSpacing.md),
          ],

          // ── Locality ───────────────────────────────────────────────────────
          _LocalityBlock(
            isClient: isClient,
            settlementId: _settlementId,
            district: _district,
            localityError: _localityError,
            onSettlement: _onSettlement,
            onDistrict: _onDistrict,
            l10n: l10n,
            // Locked while a submit is in flight — including the await on a
            // pending district lookup — so the settlement cannot change under
            // the validation that is about to read its districts (perf LOW-A).
            // Same guard the other four address screens already pass.
            enabled: !_submitting,
          ),

          // ── Provider-only address fields ───────────────────────────────────
          if (isProvider) ...<Widget>[
            const SizedBox(height: VelvetSpacing.md),
            const Divider(
              key: Key('step3-address-divider'),
              color: BrandColors.faint,
              height: 1,
              thickness: 1,
            ),
            const SizedBox(height: VelvetSpacing.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  flex: 2,
                  child: NeumorphicTextField(
                    key: const ValueKey<String>('address_street'),
                    label: l10n.step3FieldStreetLabel,
                    controller: _streetController,
                    hintText: l10n.step3FieldStreetPlaceholder,
                    keyboardType: TextInputType.streetAddress,
                    textInputAction: TextInputAction.next,
                    maxLength: kStreetMaxLength,
                    prefixIcon: const Icon(Icons.signpost_outlined),
                    focusNode: _streetFocusNode,
                    onSubmitted: (_) => _buildingFocusNode.requestFocus(),
                    errorText: _streetError,
                    onChanged: (_) => setState(() => _streetError = null),
                    inputFormatters: <TextInputFormatter>[
                      LengthLimitingTextInputFormatter(kStreetMaxLength),
                    ],
                    // autofillHints intentionally omitted — street address data is not autofilled by policy
                  ),
                ),
                const SizedBox(width: VelvetSpacing.md),
                Expanded(
                  child: NeumorphicTextField(
                    key: const ValueKey<String>('address_building'),
                    label: l10n.step3FieldBuildingLabel,
                    controller: _buildingController,
                    hintText: l10n.step3FieldBuildingPlaceholder,
                    textInputAction: TextInputAction.next,
                    maxLength: kBuildingMaxLength,
                    prefixIcon: const Icon(Icons.home_outlined),
                    focusNode: _buildingFocusNode,
                    onSubmitted: (_) => _noteFocusNode.requestFocus(),
                    errorText: _buildingError,
                    onChanged: (_) => setState(() => _buildingError = null),
                    inputFormatters: <TextInputFormatter>[
                      LengthLimitingTextInputFormatter(kBuildingMaxLength),
                    ],
                    // autofillHints intentionally omitted — street address data is not autofilled by policy
                  ),
                ),
              ],
            ),
            const SizedBox(height: VelvetSpacing.md),
            NeumorphicTextField(
              key: const ValueKey<String>('address_note'),
              label: l10n.step3FieldNoteLabel,
              controller: _noteController,
              hintText: l10n.step3FieldNotePlaceholder,
              textInputAction: TextInputAction.done,
              maxLength: kLocationNoteMaxLength,
              prefixIcon: const Icon(Icons.sticky_note_2_outlined),
              focusNode: _noteFocusNode,
              helperText: l10n.step3FieldNoteHelper,
              inputFormatters: <TextInputFormatter>[
                LengthLimitingTextInputFormatter(kLocationNoteMaxLength),
              ],
            ),
          ],

          const SizedBox(height: VelvetSpacing.md),
        ],
      ),
    );
  }

  Widget _buildBottomBar(bool isClient, AppLocalizations l10n, UserRole role) {
    if (isClient) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          NeumorphicButton(
            key: const ValueKey<String>('address_submit'),
            label: l10n.step2CtaContinue,
            onPressed: _submitting ? null : () => _submit(l10n, role),
          ),
          const SizedBox(height: VelvetSpacing.sm),
          Semantics(
            button: true,
            label: l10n.step3CtaSkip,
            child: GestureDetector(
              key: const ValueKey<String>('address_skip'),
              onTap: _submitting ? null : () => _skip(l10n, role),
              behavior: HitTestBehavior.opaque,
              child: SizedBox(
                height: VelvetSizes.field,
                child: Center(
                  child: Text(
                    l10n.step3CtaSkip,
                    style: VelvetText.link(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    return NeumorphicButton(
      key: const ValueKey<String>('address_submit'),
      label: l10n.step2CtaContinue,
      onPressed: _submitting ? null : () => _submit(l10n, role),
    );
  }

  static String _subTextFor(UserRole role, AppLocalizations l10n) =>
      switch (role) {
        UserRole.client => l10n.step3SubtextClient,
        UserRole.salonOwner => l10n.step3SubtextOwner,
        _ => l10n.step3SubtextMaster,
      };
}

// ---------------------------------------------------------------------------
// _LocalityBlock — settlement autocomplete + per-role label suffix + error
// ---------------------------------------------------------------------------

class _LocalityBlock extends StatelessWidget {
  const _LocalityBlock({
    required this.isClient,
    required this.settlementId,
    required this.district,
    required this.localityError,
    required this.onSettlement,
    required this.onDistrict,
    required this.l10n,
    this.enabled = true,
  });

  final bool isClient;
  final String? settlementId;
  final CityDistrict? district;
  final LocalityValidationError? localityError;
  final void Function(String settlementId, String label) onSettlement;
  final ValueChanged<CityDistrict?> onDistrict;
  final AppLocalizations l10n;

  /// Forwarded to [SettlementLocalityField], which applies it to BOTH the
  /// settlement field and the district row.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    // Defect 7 — route the single first-unsatisfied message to the FAILING
    // row only, so e.g. «Оберіть населений пункт» renders under the settlement
    // field instead of once below the whole block.
    final LocalityValidationError? err = localityError;
    return SettlementLocalityField(
      key: const Key('locality-cascade'),
      settlementId: settlementId,
      selectedDistrict: district,
      onSettlement: onSettlement,
      onDistrict: onDistrict,
      settlementError: err?.level == LocalityLevel.city ? err!.message : null,
      districtError: err?.level == LocalityLevel.district ? err!.message : null,
      // The CLIENT optional tag + "?" tip-icon used to ride on the Область
      // label; with that row gone it moves to the settlement label, which is
      // now the first (and only) locality control the caption can explain.
      labelSuffix: _OblastLabelSuffix(isClient: isClient, l10n: l10n),
      enabled: enabled,
    );
  }
}

// ---------------------------------------------------------------------------
// _OblastLabelSuffix — CLIENT optional tag + "?" tip-icon
// ---------------------------------------------------------------------------

class _OblastLabelSuffix extends StatelessWidget {
  const _OblastLabelSuffix({required this.isClient, required this.l10n});

  final bool isClient;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (isClient) ...<Widget>[
          const SizedBox(width: 5),
          Text(l10n.localityLabelOptional, style: _kOptionalTagStyle),
        ],
        const SizedBox(width: 5),
        _TipIcon(
          tooltip: isClient
              ? l10n.localityOblastTipClient
              : l10n.localityOblastTipProvider,
          semanticLabel: l10n.localityOblastTipSemanticLabel,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// _TipIcon — circular "?" affordance, tap shows a tooltip (a11y)
// ---------------------------------------------------------------------------

class _TipIcon extends StatelessWidget {
  const _TipIcon({required this.tooltip, required this.semanticLabel});

  final String tooltip;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      triggerMode: TooltipTriggerMode.tap,
      preferBelow: true,
      child: Semantics(
        button: true,
        label: semanticLabel,
        child: SizedBox(
          width: 24,
          height: 24,
          child: Center(
            child: Container(
              width: 16,
              height: 16,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                border: Border.fromBorderSide(
                  BorderSide(color: _kTipBorder, width: 1),
                ),
              ),
              child: const Text(
                // ignore: no_raw_ui_strings
                // Single-glyph affordance marker — exempt from l10n (same as
                // brand monogram). Meaning is carried by [semanticLabel] and
                // the localised [tooltip].
                '?',
                style: _kTipTextStyle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
