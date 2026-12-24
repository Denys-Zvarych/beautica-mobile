// Особисті дані — the personal-info slice of the retired monolithic edit form:
// avatar editor + "Змінити фото" caption, then Ім'я (required), Прізвище
// (required) and Про себе (multiline bio, max 2000, live counter). A pinned
// "Зберегти" CTA sits at the bottom.
//
// CRITICAL correctness constraint — do NOT clear sibling fields:
//   on [MasterRepository.updateMyProfile] an empty string CLEARS the field
//   server-side and an absent key leaves it alone, so a save sends only the
//   fields that differ from what the form was filled with (694 D7). The phone
//   is never sent: this page does not edit it.
//
// Save flow: validate → updateMyProfile(changed fields) → reload through
// [writeThenRefresh] → saved VelvetSnack → pop.
//
// Multi-role reuse (SALON_MASTER's own «Особисті дані», `/staff/edit/
// personal`): this screen is pushed by BOTH the INDEPENDENT_MASTER settings
// hub (`/master/edit/personal`) and the SALON_MASTER one (`/staff/edit/
// personal`) — same widget, same `MasterUpdate` shape. The backend has TWO
// single-role endpoints, not one shared one: `PATCH
// /independent-masters/me/profile` admits only INDEPENDENT_MASTER
// (`IndependentMasterController.java:93-94`) and `PATCH /masters/me/profile`
// admits only SALON_MASTER (`MasterController.java:486-487`) — the ONLY
// thing "admits both roles" is `UserService.updateMasterProfile`'s
// defence-in-depth role union, which neither `@PreAuthorize` alone
// satisfies. This save therefore passes `masterType: _type` (the
// [Master.type] the form was filled with) on the [MasterUpdate] it builds, so
// [HttpMasterRepository.updateMyProfile] PATCHes whichever endpoint the
// caller's actual role admits — see that method's doc for the branch (a
// bare unbranched call was a HIGH bug: every SALON_MASTER save 403'd).
// The post-save `context.go` and the onBack no-pop fallback separately
// resolve their destination from the SAME `_type` rather than
// hardcoding the INDEPENDENT_MASTER route — see the promoted
// `masterHomeRouteFor`/`masterMenuRouteFor` in `master_role_routes.dart`
// (shared with `contacts_edit_screen.dart`, which has the identical need).
// Mirrors the established `roleHomePath`-on-a-shared-screen pattern
// (`settings_screen.dart`'s own fallback).
//
// Server field errors: [ValidationFailure.fieldErrors] keyed by field name.
// Each validator checks the server error first, then the local rule.
//
// Avatar (Phase 073): tapping the camera badge opens the shared «Фото» source
// sheet (071) and hands the choice to [AvatarUploadController], which runs
// pick → crop → upload (070) and patches the cached own profile. The
// editor renders the controller's state through the 072 progress / failure
// states. `POST /media/avatar` writes the avatar directly — no profile PATCH.
//
// Security: ScreenProtector active in release builds (PII-bearing screen).
//
// Design source: `docs/signup-designs/ProfileSettingsHub/lib/screens/
// personal_info_edit_screen.dart` — ported with the real notifier + repository.
//
// Phase 664 — the setup-hub task «Про себе» REUSES this screen through three
// additive params ([intro], [section], [fromSetup]); the defaults render and
// behave exactly as before. `about`: the title, Instagram and bio fields. (Phase 666
// removed the `photo` section: «Фото» is now its own page, `PhotosTaskScreen`.)
// A save with `fromSetup` pops `true` back to the hub (663 D4); a save with
// nothing changed pops `true` without a PATCH (the avatar commits on pick,
// MED-01..03).

import 'package:beautica_mobile/core/state/unconfirmed_fields.dart';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/state/settled_value.dart';
import 'package:beautica_mobile/core/state/write_then_refresh.dart';
import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/velvet_field.dart';
import 'package:beautica_mobile/core/media/upload/avatar_editor_binding.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/master/data/master_repository.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/domain/master_update.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/role_home.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/utils/scroll_first_error_into_view.dart';
import 'package:beautica_mobile/shared/validators/master_instagram_validator.dart';
import 'package:beautica_mobile/shared/validators/name_validator.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/about_me_fields.dart';

import 'master_profile_notifier.dart';
import 'master_role_routes.dart';
import 'widgets/master_instagram_field.dart';
import 'widgets/master_own_avatar.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_task_intro.dart';
import 'widgets/section_load_scaffold.dart';
import 'widgets/section_scaffold.dart';

/// Which part of the personal info a [PersonalInfoEditScreen] shows (664).
enum PersonalInfoSection {
  /// Today's full form: avatar, both names, title and bio.
  all,

  /// Setup-hub «Про себе»: professional title, Instagram, bio.
  about,
}

/// Personal-info edit page (firstName + lastName + professionalTitle + bio).
///
/// Reused by the owner settings hub (phase 399) via the additive
/// [doneRoute] / [backFallbackRoute] params; both `null` keeps the
/// independent-master and salon-master behaviour byte-identical.
class PersonalInfoEditScreen extends ConsumerStatefulWidget {
  const PersonalInfoEditScreen({
    super.key,
    this.doneRoute,
    this.backFallbackRoute,
    this.intro,
    this.section = PersonalInfoSection.all,
    this.fromSetup = false,
    this.showInstagram = false,
  });

  /// M679 (R-b) — section [PersonalInfoSection.all] also shows the master's
  /// Instagram field, directly under the professional title. Off by default so
  /// every existing caller renders as before; on for the INDEPENDENT_MASTER /
  /// SALON_OWNER master-profile «Особисті дані» routes, off for SALON_MASTER.
  /// The setup-hub [PersonalInfoSection.about] always shows it (unaffected).
  final bool showInstagram;

  /// Phase 664 — headline + lead under the top bar (setup-hub tasks). `null`
  /// renders nothing.
  final SetupTaskIntro? intro;

  /// Which fields to show; [PersonalInfoSection.all] is today's screen.
  final PersonalInfoSection section;

  /// Opened by the setup hub (`?from=setup`): a save (or a save with nothing
  /// to save, for a non-`all` [section]) pops `true` back to the hub.
  final bool fromSetup;

  /// Route to `go` to after a successful save. `null` →
  /// `masterHomeRouteFor(type)`.
  final String? doneRoute;

  /// Route to `go` to on back when the stack cannot pop. `null` →
  /// `masterMenuRouteFor(type)`.
  final String? backFallbackRoute;

  @override
  ConsumerState<PersonalInfoEditScreen> createState() =>
      _PersonalInfoEditScreenState();
}

class _PersonalInfoEditScreenState extends ConsumerState<PersonalInfoEditScreen>
    with
        SingleTickerProviderStateMixin,
        AvatarEditorBinding<PersonalInfoEditScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _firstName;
  late final TextEditingController _lastName;
  late final TextEditingController _professionalTitle;
  late final TextEditingController _bio;
  late final TextEditingController _instagram;

  bool _initialized = false;

  /// The [Master.type] the form was filled with: picks the save endpoint and
  /// where the page leaves to.
  late final MasterType _type;

  /// Fields of a save with an unknown outcome — see [UnconfirmedFields].
  final UnconfirmedFields _unconfirmed = UnconfirmedFields();

  String _origFirstName = '';
  String _origLastName = '';
  String _origProfessionalTitle = '';
  String _origBio = '';
  String _origInstagram = '';

  Map<String, String> _fieldErrors = const <String, String>{};
  bool _saving = false;

  String? _errFirstName;
  String? _errLastName;
  String? _errProfessionalTitle;
  String? _errBio;
  String? _errInstagram;

  // PERF (P2): drives the Save button's enabled state in isolation. Typing a
  // keystroke updates this notifier instead of calling setState(() {}) on the
  // whole form — so the per-field reveal animation wrappers (FadeTransition /
  // SlideTransition) are NOT rebuilt on every character. Only the footer
  // (wrapped in a ValueListenableBuilder) reacts to dirty-state flips.
  final ValueNotifier<bool> _dirty = ValueNotifier<bool>(false);

  static const int _bioMax = 2000;

  // Animation — pre-built in initState; zero allocations in build().
  late final AnimationController _controller;
  late final CurvedAnimation _anim0; // avatar
  late final CurvedAnimation _anim1; // firstName
  late final CurvedAnimation _anim2; // lastName
  late final CurvedAnimation _anim3; // professionalTitle
  late final CurvedAnimation _anim4; // instagram (when shown) / bio
  late final CurvedAnimation _anim5; // bio (when instagram is shown)
  late final CurvedAnimation _animFooter; // pinned Save

  static final Tween<Offset> _slideTween = Tween<Offset>(
    begin: const Offset(0, 0.035),
    end: Offset.zero,
  );

  static final TextStyle _changePhotoStyle = VelvetText.label().copyWith(
    color: BrandColors.accent,
    letterSpacing: 0.4,
  );

  // Captured in initState so dispose() never touches `ref` — under Riverpod 3.x
  // using `ref` in dispose() throws ("widget is about to or has been
  // unmounted"). Hold the keepAlive manager reference instead.
  late final ScreenProtectionManager _screenProtection;

  @override
  void initState() {
    super.initState();
    // SEC MEDIUM-1/-2: ref-counted screenshot + iOS app-switcher-snapshot guard.
    _screenProtection = ref.read(screenProtectionProvider)..acquire();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _anim0 = _curve(0.00, 0.40);
    _anim1 = _curve(0.06, 0.48);
    _anim2 = _curve(0.14, 0.56);
    _anim3 = _curve(0.22, 0.64);
    _anim4 = _curve(0.30, 0.72);
    _anim5 = _curve(0.38, 0.80);
    _animFooter = _curve(0.60, 1.0);
    // Keep the (autoDispose) controller alive for the screen's whole life: the
    // recovery below can start an upload before the avatar Consumer has been
    // built (the profile may still be loading), and an unwatched controller
    // would be disposed — cancelling that upload.
    // Android process death mid-pick: resume it (needs the l10n for the crop
    // screen, hence post-frame). Phase 367 — promoted to [AvatarEditorBinding].
    initAvatarEditorBinding();
  }

  CurvedAnimation _curve(double start, double end) => CurvedAnimation(
    parent: _controller,
    curve: Interval(start, end, curve: Curves.easeOutCubic),
  );

  void _maybeInit(Master master) {
    if (_initialized) return;
    _initialized = true;

    _type = master.type;
    // Trimmed, as the fields are compared and sent.
    _origFirstName = master.firstName.trim();
    _origLastName = master.lastName.trim();
    _origProfessionalTitle = (master.professionalTitle ?? '').trim();
    _origBio = (master.bio ?? '').trim();
    _origInstagram = normalizeMasterInstagram(master.instagram);

    _firstName = TextEditingController(text: _origFirstName);
    _lastName = TextEditingController(text: _origLastName);
    _professionalTitle = TextEditingController(text: _origProfessionalTitle);
    _bio = TextEditingController(text: _origBio);
    _instagram = TextEditingController(text: _origInstagram);

    for (final c in _editableControllers) {
      c.addListener(_onFormChanged);
    }

    _controller.forward();
  }

  @override
  void dispose() {
    _screenProtection.release();
    if (_initialized) {
      for (final c in _editableControllers) {
        c.removeListener(_onFormChanged);
        c.dispose();
      }
    }
    _anim0.dispose();
    _anim1.dispose();
    _anim2.dispose();
    _anim3.dispose();
    _anim4.dispose();
    _anim5.dispose();
    _animFooter.dispose();
    _controller.dispose();
    _dirty.dispose();
    super.dispose();
  }

  List<TextEditingController> get _editableControllers =>
      <TextEditingController>[
        _firstName,
        _lastName,
        _professionalTitle,
        _bio,
        _instagram,
      ];

  // PERF (P2): recompute the dirty flag only — no setState, so the form subtree
  // and its animation wrappers are not rebuilt on every keystroke. The footer's
  // ValueListenableBuilder rebuilds just the Save button when the flag flips.
  void _onFormChanged() {
    _dirty.value = _isDirty;
  }

  /// The four fields `/users/me` returns (so the cached identity is stale iff
  /// one changed). Instagram is NOT part of it.
  bool get _identityDirty =>
      _initialized &&
      (_changed('firstName', _firstName, _origFirstName) != null ||
          _changed('lastName', _lastName, _origLastName) != null ||
          _changed(
                'professionalTitle',
                _professionalTitle,
                _origProfessionalTitle,
              ) !=
              null ||
          _changed('bio', _bio, _origBio) != null);

  String? _changed(String field, TextEditingController c, String orig) =>
      _unconfirmed.changed(field, c.text.trim(), orig);

  /// Whether the Instagram field renders: always on the setup-hub «Про себе»
  /// page, on «Особисті дані» (`all`) only for [PersonalInfoEditScreen.showInstagram].
  bool get _instagramShown =>
      widget.section == PersonalInfoSection.about || widget.showInstagram;

  bool get _instagramDirty =>
      _initialized && _instagramShown && _instagramChanged != null;

  String? get _instagramChanged => _unconfirmed.changed(
    'instagram',
    normalizeMasterInstagram(_instagram.text),
    _origInstagram,
  );

  /// Save-enable / no-op-skip flag: the identity fields, plus Instagram when
  /// the field is shown.
  bool get _isDirty => _identityDirty || _instagramDirty;

  Widget _reveal(CurvedAnimation anim, Widget child) {
    final Animation<Offset> slide = _slideTween.animate(anim);
    // dim-decorative: screen entrance fade (`_reveal`); 1 at rest
    return FadeTransition(
      opacity: anim,
      child: SlideTransition(position: slide, child: child),
    );
  }

  void _clearServerError(String fieldName) {
    if (_fieldErrors.containsKey(fieldName)) {
      setState(() {
        _fieldErrors = Map<String, String>.unmodifiable(
          Map<String, String>.from(_fieldErrors)..remove(fieldName),
        );
      });
    }
  }

  String? _validateFirstName(String? v) {
    final serverErr = _fieldErrors['firstName'];
    if (serverErr != null) return serverErr;
    final l10n = AppLocalizations.of(context);
    if (v == null || v.trim().isEmpty) {
      return l10n.errNameRequired;
    }
    if (v.trim().length > 100) {
      return l10n.errNameTooLong;
    }
    if (nameContainsDigit(v)) {
      return l10n.errFirstNameHasDigit;
    }
    return null;
  }

  String? _validateLastName(String? v) {
    final serverErr = _fieldErrors['lastName'];
    if (serverErr != null) return serverErr;
    final l10n = AppLocalizations.of(context);
    if (v == null || v.trim().isEmpty) {
      return l10n.errNameRequired;
    }
    if (v.trim().length > 100) {
      return l10n.errNameTooLong;
    }
    if (nameContainsDigit(v)) {
      return l10n.errLastNameHasDigit;
    }
    return null;
  }

  String? _validateProfessionalTitle(String? v) {
    final serverErr = _fieldErrors['professionalTitle'];
    if (serverErr != null) return serverErr;
    if (v != null && v.trim().length > 100) {
      return AppLocalizations.of(context).professionalTitleMaxLength;
    }
    return null;
  }

  String? _validateBio(String? v) {
    final serverErr = _fieldErrors['bio'];
    if (serverErr != null) return serverErr;
    if (v != null && v.length > _bioMax) {
      return AppLocalizations.of(context).errBioTooLong;
    }
    return null;
  }

  String? _validateInstagram(String? v) {
    final serverErr = _fieldErrors['instagram'];
    if (serverErr != null) return serverErr;
    return validateMasterInstagram(v, AppLocalizations.of(context));
  }

  bool _validateAndUpdateErrors() {
    final ok = _formKey.currentState!.validate();
    if (!ok) scrollFirstFormErrorIntoView(_formKey.currentContext);
    setState(() {
      _errFirstName = _validateFirstName(_firstName.text);
      _errLastName = _validateLastName(_lastName.text);
      _errProfessionalTitle = _validateProfessionalTitle(
        _professionalTitle.text,
      );
      _errBio = _validateBio(_bio.text);
      _errInstagram = _instagramShown
          ? _validateInstagram(_instagram.text)
          : null;
    });
    return ok;
  }

  Future<void> _save() async {
    if (!_initialized) return;
    setState(() {
      _fieldErrors = const <String, String>{};
      _errFirstName = null;
      _errLastName = null;
      _errProfessionalTitle = null;
      _errBio = null;
      _errInstagram = null;
    });

    if (!_validateAndUpdateErrors()) {
      if (mounted) {
        showErrorSnack(
          context,
          AppLocalizations.of(context).editValidationSummary,
        );
      }
      return;
    }

    // A setup-hub task with nothing changed (the avatar already committed on
    // pick, MED-01..03): no PATCH, just back to the hub.
    if (widget.section != PersonalInfoSection.all && !_isDirty) {
      _leaveAfterSave();
      return;
    }

    setState(() => _saving = true);

    // /users/me returns firstName, lastName, bio AND professionalTitle — every
    // field this form edits — so the cached identity is stale iff any changed.
    // Captured before the await (the controllers can't change mid-save, but
    // the intent is "what this save changed").
    final bool identityChanged = _identityDirty;

    final ProviderContainer container = rootContainerOf(context);
    final MasterRepository repository = ref.read(masterRepositoryProvider);

    try {
      // Phase 694 (D7) — only the fields that differ from what the form was
      // filled with are sent; a `null` one is OMITTED (the backend leaves an
      // absent key untouched), `''` clears it. So an untouched field can never
      // overwrite newer data. The phone is not sent: this page does not edit
      // it. Instagram (M679 R-b): with the field hidden (SALON_MASTER, admins)
      // no key is sent at all.
      final MasterUpdate update = MasterUpdate(
        firstName: _changed('firstName', _firstName, _origFirstName),
        lastName: _changed('lastName', _lastName, _origLastName),
        professionalTitle: _changed(
          'professionalTitle',
          _professionalTitle,
          _origProfessionalTitle,
        ),
        bio: _changed('bio', _bio, _origBio),
        instagram: _instagramShown ? _instagramChanged : null,
        masterType: _type,
      );
      final List<String> sent = <String>[
        if (update.firstName != null) 'firstName',
        if (update.lastName != null) 'lastName',
        if (update.professionalTitle != null) 'professionalTitle',
        if (update.bio != null) 'bio',
        if (update.instagram != null) 'instagram',
      ];
      await writeThenRefresh(
        () =>
            _unconfirmed.track(sent, () => repository.updateMyProfile(update)),
        refresh: () {
          container.invalidate(masterProfileProvider);
          if (identityChanged) invalidateOwnIdentity(container);
        },
      );

      if (!mounted) return;
      showSuccessSnack(context, AppLocalizations.of(context).savedSnackbar);
      _leaveAfterSave();
    } on ValidationFailure catch (f) {
      if (!mounted) return;
      setState(() {
        _fieldErrors = Map<String, String>.unmodifiable(f.fieldErrors);
        _saving = false;
      });
      _validateAndUpdateErrors();
      // A key for a field this section does not render (e.g. `firstName` on
      // «Про себе») has no inline error to show — fall back to the snack.
      final Set<String> rendered = switch (widget.section) {
        PersonalInfoSection.all => <String>{
          'firstName',
          'lastName',
          'professionalTitle',
          'bio',
          if (widget.showInstagram) 'instagram',
        },
        PersonalInfoSection.about => const <String>{
          'professionalTitle',
          'bio',
          'instagram',
        },
      };
      if (f.fieldErrors.isEmpty ||
          f.fieldErrors.keys.any((String k) => !rendered.contains(k))) {
        // Localized only — the raw backend serverMessage can be
        // untranslated/technical and must not reach this VelvetSnack
        // (mobile-security, 2026-08). f.userMessage() already returns the
        // localized errValidation copy for ValidationFailure.
        showErrorSnack(context, f.userMessage(context));
      }
    } on Failure catch (f) {
      if (!mounted) return;
      showErrorSnack(context, f.userMessage(context));
      setState(() => _saving = false);
    } catch (e) {
      if (kDebugMode) {
        log(
          'personal-info save unexpected error',
          name: 'feature.master.edit.personal',
          level: 1000,
          // runtimeType only — a raw exception may echo a response body (PII).
          error: e.runtimeType.toString(),
        );
      }
      if (!mounted) return;
      showErrorSnack(context, AppLocalizations.of(context).errUnknown);
      setState(() => _saving = false);
    } finally {
      if (mounted && _saving) setState(() => _saving = false);
    }
  }

  /// Post-save destination: back to the setup hub (`pop(true)`, 663 D4) or the
  /// screen's usual `go`.
  void _leaveAfterSave() {
    if (widget.fromSetup && context.canPop()) {
      context.pop(true);
      return;
    }
    context.go(widget.doneRoute ?? masterHomeRouteFor(_type));
  }

  String _buildInitials() {
    final first = _firstName.text.trim();
    final last = _lastName.text.trim();
    if (first.isEmpty && last.isEmpty) return '?';
    final a = first.isNotEmpty ? first[0].toUpperCase() : '';
    final b = last.isNotEmpty ? last[0].toUpperCase() : '';
    final initials = '$a$b'.trim();
    return initials.isEmpty ? '?' : initials;
  }

  /// Back from the error state: no [Master.type] is known, so the no-pop
  /// fallback is [PersonalInfoEditScreen.backFallbackRoute] or, failing that,
  /// the session role's home (the `settings_screen.dart` pattern).
  void _onBackWithoutProfile() {
    final AuthSession? session = ref.read(authProvider).value;
    context.popOrGo(
      widget.backFallbackRoute ??
          (session is Authenticated
              ? roleHomePath(session.user.role)
              : RouteNames.login),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // NARROWED (Phase 367 audit, perf LOW): the form never renders the
    // avatar, so an upload's avatar patch must not rebuild it — the editor
    // watches the photo itself (`watchImageUrl` below). `cached`'s own
    // `avatarUrl` may be stale and is never read.
    final masterAsync = ref
        .watch(masterProfileProvider.select(MasterProfileIgnoringAvatar.new))
        .profile;
    // Phase 694 (D1) — the form fills from a settled value only.
    final Master? settled = settledValueOrNull(masterAsync);
    if (settled != null) _maybeInit(settled);

    final PersonalInfoSection section = widget.section;
    final String title = switch (section) {
      PersonalInfoSection.all => l10n.personalInfoTitle,
      PersonalInfoSection.about => l10n.setupHubTaskAboutTitle,
    };

    // Phase 489 fix (b) / 694 (D2): a settled failure (e.g. `GET /masters/me`
    // 404 for an owner with no salons) shows retry and back, a load still being
    // retried (M12) the spinner.
    if (!_initialized) {
      return SectionLoadScaffold(
        title: title,
        backKey: const Key('btn-back-personal'),
        backSemanticLabel: l10n.masterCancelButton,
        onBack: _onBackWithoutProfile,
        state: masterAsync,
        onRetry: () => ref.invalidate(masterProfileProvider),
      );
    }

    // `all`: Save needs a change (today). A setup-hub task is always savable —
    // an unchanged save just returns to the hub (D2).
    final bool alwaysSavable = section != PersonalInfoSection.all;

    return SectionScaffold(
      title: title,
      backKey: const Key('btn-back-personal'),
      backSemanticLabel: l10n.masterCancelButton,
      intro: widget.intro,
      onBack: () {
        context.popOrGo(widget.backFallbackRoute ?? masterMenuRouteFor(_type));
      },
      footer: _reveal(
        _animFooter,
        ValueListenableBuilder<bool>(
          valueListenable: _dirty,
          builder: (context, dirty, _) => NeumorphicButton(
            key: const Key('btn-save-personal'),
            label: l10n.masterSaveButton,
            icon: Icons.check_rounded,
            loading: _saving,
            onPressed: null,
            onPressedAsync: (!_saving && (dirty || alwaysSavable))
                ? _save
                : null,
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: switch (section) {
            PersonalInfoSection.all => <Widget>[
              _reveal(
                _anim0,
                Column(
                  children: <Widget>[
                    Center(child: _avatarEditor()),
                    const SizedBox(height: VelvetSpacing.sm),
                    Text(
                      l10n.changePhotoCaption,
                      style: _changePhotoStyle,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: VelvetSpacing.sm),
                    Divider(
                      thickness: 0.6,
                      color: BrandColors.accent.withValues(alpha: 0.25),
                    ),
                    const SizedBox(height: VelvetSpacing.md),
                  ],
                ),
              ),
              _reveal(_anim1, _firstNameField(l10n)),
              const SizedBox(height: VelvetSpacing.lg),
              _reveal(_anim2, _lastNameField(l10n)),
              const SizedBox(height: VelvetSpacing.lg),
              _reveal(_anim3, _titleField(l10n)),
              const SizedBox(height: VelvetSpacing.lg),
              if (widget.showInstagram) ...<Widget>[
                _reveal(_anim4, _instagramField()),
                const SizedBox(height: VelvetSpacing.lg),
              ],
              _reveal(widget.showInstagram ? _anim5 : _anim4, _bioField(l10n)),
            ],
            PersonalInfoSection.about => <Widget>[
              _reveal(_anim3, _titleField(l10n, optional: true)),
              const SizedBox(height: VelvetSpacing.lg),
              _reveal(_anim4, _instagramField()),
              const SizedBox(height: VelvetSpacing.lg),
              _reveal(_anim5, _bioField(l10n, optional: true)),
            ],
          },
        ),
      ),
    );
  }

  /// PERF (P2): only the avatar initials need to follow the name keystrokes,
  /// so listen to just the two name controllers here instead of rebuilding
  /// the whole form.
  Widget _avatarEditor() => ListenableBuilder(
    listenable: Listenable.merge(<Listenable>[_firstName, _lastName]),
    builder: (context, _) => buildAvatarEditor(
      initials: _buildInitials,
      watchImageUrl: watchMasterAvatarUrl,
    ),
  );

  Widget _firstNameField(AppLocalizations l10n) {
    return FormField<String>(
      key: const Key('field-firstName'),
      initialValue: _firstName.text,
      validator: (_) => _validateFirstName(_firstName.text),
      builder: (FormFieldState<String> field) {
        return VelvetField(
          label: l10n.firstNameLabel,
          controller: _firstName,
          enabled: !_saving,
          hint: l10n.registerFirstNamePlaceholder,
          errorText: _errFirstName,
          onChanged: (v) {
            _clearServerError('firstName');
            field.didChange(v);
            final next = _validateFirstName(_firstName.text);
            if (next != _errFirstName) {
              setState(() => _errFirstName = next);
            }
          },
        );
      },
    );
  }

  Widget _lastNameField(AppLocalizations l10n) {
    return FormField<String>(
      key: const Key('field-lastName'),
      initialValue: _lastName.text,
      validator: (_) => _validateLastName(_lastName.text),
      builder: (FormFieldState<String> field) {
        return VelvetField(
          label: l10n.lastNameLabel,
          controller: _lastName,
          enabled: !_saving,
          hint: l10n.registerLastNamePlaceholder,
          errorText: _errLastName,
          onChanged: (v) {
            _clearServerError('lastName');
            field.didChange(v);
            final next = _validateLastName(_lastName.text);
            if (next != _errLastName) {
              setState(() => _errLastName = next);
            }
          },
        );
      },
    );
  }

  Widget _titleField(AppLocalizations l10n, {bool optional = false}) {
    return AboutMeTitleField(
      key: const Key('field-professionalTitle'),
      controller: _professionalTitle,
      enabled: !_saving,
      errorText: _errProfessionalTitle,
      optional: optional,
      validator: _validateProfessionalTitle,
      onChanged: (v) {
        _clearServerError('professionalTitle');
        final next = _validateProfessionalTitle(_professionalTitle.text);
        if (next != _errProfessionalTitle) {
          setState(() => _errProfessionalTitle = next);
        }
      },
    );
  }

  Widget _instagramField() => MasterInstagramField(
    key: const Key('field-instagram'),
    controller: _instagram,
    enabled: !_saving,
    errorText: _errInstagram,
    validator: (_) => _validateInstagram(_instagram.text),
    onChanged: (v) {
      _clearServerError('instagram');
      final next = _validateInstagram(_instagram.text);
      if (next != _errInstagram) {
        setState(() => _errInstagram = next);
      }
    },
  );

  Widget _bioField(AppLocalizations l10n, {bool optional = false}) {
    return AboutMeBioField(
      key: const Key('field-bio'),
      controller: _bio,
      enabled: !_saving,
      errorText: _errBio,
      optional: optional,
      validator: _validateBio,
      onChanged: (v) {
        _clearServerError('bio');
        final next = _validateBio(_bio.text);
        if (next != _errBio) {
          setState(() => _errBio = next);
        }
      },
    );
  }
}
