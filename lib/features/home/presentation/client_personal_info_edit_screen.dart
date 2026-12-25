// CLIENT Особисті дані — the personal-info slice of the client profile: avatar
// editor (Phase 367: LIVE — the shared own-avatar flow, [AvatarEditorBinding],
// for CLIENT, SALON_ADMIN and SALON_OWNER alike) + "Змінити фото" caption, then Ім'я (required) and Прізвище (required).
// A pinned "Зберегти" CTA sits at the bottom.
//
// 1:1 transcription of the master [PersonalInfoEditScreen] with ONE approved
// modification: the bio field is REMOVED (clients have no bio). Save merges
// firstName + lastName onto the cached profile via
// [ClientProfileRepository.updateMyProfile] (`PATCH /users/me`); the partial-
// update contract means the location + phone slices are never sent here, so they
// are preserved server-side.
//
// Save flow: validate → updateMyProfile(name slice) → invalidateOwnIdentity
// (clientEditProfileProvider + clientProfileProvider + the salon roster —
// see that helper's own doc) → saved SnackBar → [doneRoute] or home.
//
// Security: ScreenProtector active in release builds (PII-bearing screen).

import 'package:beautica_mobile/core/state/unconfirmed_fields.dart';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/state/settled_value.dart';
import 'package:beautica_mobile/core/state/write_then_refresh.dart';
import 'package:beautica_mobile/core/media/upload/avatar_editor_binding.dart';
import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/velvet_field.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/home/data/client_profile_repository.dart';
import 'package:beautica_mobile/features/home/domain/client_profile_update.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/validators/name_validator.dart';

import 'package:beautica_mobile/features/master/presentation/widgets/section_load_scaffold.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/section_scaffold.dart';

/// CLIENT personal-info edit page (firstName + lastName only — no bio).
//
// Phase 356 — REUSED VERBATIM by the SALON_ADMIN own-profile settings hub
// (`RouteNames.adminEditPersonal`, `/profile/admin/settings/personal`) via
// the additive [doneRoute] param below — an admin is a `User`, not a
// `Master`, and this screen already PATCHes exactly the fields (firstName +
// lastName) `/users/me` accepts for every role.
class ClientPersonalInfoEditScreen extends ConsumerStatefulWidget {
  const ClientPersonalInfoEditScreen({
    super.key,
    this.doneRoute,
    this.backFallbackRoute,
  });

  /// Where a successful save navigates. `null` (every pre-existing CLIENT
  /// call site) keeps the original hard-coded `context.go(RouteNames.
  /// clientHome)`. The admin route passes `RouteNames.adminOwnProfile` so
  /// saving lands on the admin's own profile.
  final String? doneRoute;

  /// Route to `go` to on back when the stack cannot pop. `null` →
  /// `doneRoute ?? clientMenu` (mirrors
  /// `PersonalInfoEditScreen.backFallbackRoute`).
  final String? backFallbackRoute;

  @override
  ConsumerState<ClientPersonalInfoEditScreen> createState() =>
      _ClientPersonalInfoEditScreenState();
}

class _ClientPersonalInfoEditScreenState
    extends ConsumerState<ClientPersonalInfoEditScreen>
    with
        SingleTickerProviderStateMixin,
        AvatarEditorBinding<ClientPersonalInfoEditScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _firstName;
  late final TextEditingController _lastName;

  bool _initialized = false;

  /// Fields of a save with an unknown outcome — see [UnconfirmedFields].
  final UnconfirmedFields _unconfirmed = UnconfirmedFields();

  String _origFirstName = '';
  String _origLastName = '';

  Map<String, String> _fieldErrors = const <String, String>{};
  bool _saving = false;

  String? _errFirstName;
  String? _errLastName;

  // PERF (P2): drives the Save button's enabled state in isolation so typing
  // does not setState the whole form (and its reveal animation wrappers). Only
  // the footer (ValueListenableBuilder) and the avatar initials follow input.
  final ValueNotifier<bool> _dirty = ValueNotifier<bool>(false);

  // Animation — pre-built in initState; zero allocations in build().
  late final AnimationController _controller;
  late final CurvedAnimation _anim0; // avatar
  late final CurvedAnimation _anim1; // firstName
  late final CurvedAnimation _anim2; // lastName
  late final CurvedAnimation _animFooter; // pinned Save

  static final Tween<Offset> _slideTween = Tween<Offset>(
    begin: const Offset(0, 0.035),
    end: Offset.zero,
  );

  static final TextStyle _changePhotoStyle = VelvetText.label().copyWith(
    color: BrandColors.accent,
    letterSpacing: 0.4,
  );

  // Captured in initState so dispose() never touches `ref` (Riverpod 3.x rule).
  late final ScreenProtectionManager _screenProtection;

  @override
  void initState() {
    super.initState();
    _screenProtection = ref.read(screenProtectionProvider)..acquire();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _anim0 = _curve(0.00, 0.42);
    _anim1 = _curve(0.06, 0.50);
    _anim2 = _curve(0.14, 0.58);
    _animFooter = _curve(0.60, 1.0);
    // Phase 367 — the own-avatar flow (pick, crop 1:1, progress, retry,
    // remove), the SAME binding the master «Особисті дані» uses.
    initAvatarEditorBinding();
  }

  CurvedAnimation _curve(double start, double end) => CurvedAnimation(
    parent: _controller,
    curve: Interval(start, end, curve: Curves.easeOutCubic),
  );

  void _maybeInit(User user) {
    if (_initialized) return;
    _initialized = true;

    // Trimmed, as the fields are compared and sent.
    _origFirstName = (user.firstName ?? '').trim();
    _origLastName = (user.lastName ?? '').trim();

    _firstName = TextEditingController(text: _origFirstName);
    _lastName = TextEditingController(text: _origLastName);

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
    _animFooter.dispose();
    _controller.dispose();
    _dirty.dispose();
    super.dispose();
  }

  List<TextEditingController> get _editableControllers =>
      <TextEditingController>[_firstName, _lastName];

  // PERF (P2): recompute the dirty flag only — no setState, so the form subtree
  // and its animation wrappers are not rebuilt on every keystroke.
  void _onFormChanged() {
    _dirty.value = _isDirty;
  }

  bool get _isDirty =>
      _initialized && (_changedFirst != null || _changedLast != null);

  String? get _changedFirst =>
      _unconfirmed.changed('firstName', _firstName.text.trim(), _origFirstName);

  String? get _changedLast =>
      _unconfirmed.changed('lastName', _lastName.text.trim(), _origLastName);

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

  bool _validateAndUpdateErrors() {
    final ok = _formKey.currentState!.validate();
    setState(() {
      _errFirstName = _validateFirstName(_firstName.text);
      _errLastName = _validateLastName(_lastName.text);
    });
    return ok;
  }

  Future<void> _save() async {
    if (!_initialized) return;
    setState(() {
      _fieldErrors = const <String, String>{};
      _errFirstName = null;
      _errLastName = null;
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

    setState(() => _saving = true);

    final ProviderContainer container = rootContainerOf(context);
    final ClientProfileRepository repository = ref.read(
      clientProfileRepositoryProvider,
    );
    final AuthNotifier auth = ref.read(authProvider.notifier);
    try {
      // Only the changed names (694 D7) — phone + location are untouched and
      // preserved server-side (partial-update contract).
      final ClientProfileUpdate update = ClientProfileUpdate(
        firstName: _changedFirst,
        lastName: _changedLast,
      );
      await writeThenRefresh(
        () => _unconfirmed.track(<String>[
          if (update.firstName != null) 'firstName',
          if (update.lastName != null) 'lastName',
        ], () => repository.updateMyProfile(update)),
        // Re-read the edit seed + profile, then the session User.
        refresh: () {
          invalidateOwnIdentity(container);
          return auth.refreshUser();
        },
      );
      if (!mounted) return;
      // The CLIENT (no [doneRoute]) lands on Home, under its bottom nav; the
      // admin / owner reuses land elsewhere.
      showSuccessSnack(
        context,
        AppLocalizations.of(context).savedSnackbar,
        bottomInset: widget.doneRoute == null
            ? VelvetSizes.bottomNavClearanceClient
            : 0,
      );
      context.go(widget.doneRoute ?? RouteNames.clientHome);
    } on ValidationFailure catch (f) {
      if (!mounted) return;
      setState(() {
        _fieldErrors = Map<String, String>.unmodifiable(f.fieldErrors);
        _saving = false;
      });
      _validateAndUpdateErrors();
      if (f.fieldErrors.isEmpty) {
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
          'client personal-info save unexpected error',
          name: 'feature.client.edit.personal',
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

  void _onBack() => context.popOrGo(
    widget.backFallbackRoute ?? widget.doneRoute ?? RouteNames.clientMenu,
  );

  String _buildInitials() {
    final first = _firstName.text.trim();
    final last = _lastName.text.trim();
    if (first.isEmpty && last.isEmpty) return '?';
    final a = first.isNotEmpty ? first[0].toUpperCase() : '';
    final b = last.isNotEmpty ? last[0].toUpperCase() : '';
    final initials = '$a$b'.trim();
    return initials.isEmpty ? '?' : initials;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    final profileAsync = ref.watch(clientEditProfileProvider);
    // Phase 694 (D1) — the form fills from a settled value only.
    final User? settled = settledValueOrNull(profileAsync);
    if (settled != null) _maybeInit(settled);

    if (!_initialized) {
      return SectionLoadScaffold(
        title: l10n.personalInfoTitle,
        backKey: const Key('btn-back-personal'),
        backSemanticLabel: l10n.masterCancelButton,
        onBack: _onBack,
        state: profileAsync,
        onRetry: () => ref.invalidate(clientEditProfileProvider),
      );
    }

    return SectionScaffold(
      title: l10n.personalInfoTitle,
      backKey: const Key('btn-back-personal'),
      backSemanticLabel: l10n.masterCancelButton,
      onBack: _onBack,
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
            onPressedAsync: (!_saving && dirty) ? _save : null,
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _reveal(
              _anim0,
              Column(
                children: <Widget>[
                  Center(
                    // PERF (P2): only the avatar initials follow the name
                    // keystrokes — listen to just the two name controllers
                    // rather than rebuilding the whole form.
                    child: ListenableBuilder(
                      listenable: Listenable.merge(<Listenable>[
                        _firstName,
                        _lastName,
                      ]),
                      // The OWN photo, from the session user — patched in
                      // place by the upload flow. Watched INSIDE the editor
                      // (Phase 367 audit, perf LOW): an upload rebuilds the
                      // avatar only, not this whole form.
                      builder: (context, _) => buildAvatarEditor(
                        initials: _buildInitials,
                        watchImageUrl: watchSessionAvatarUrl,
                      ),
                    ),
                  ),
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
            _reveal(
              _anim1,
              FormField<String>(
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
              ),
            ),
            const SizedBox(height: VelvetSpacing.lg),
            _reveal(
              _anim2,
              FormField<String>(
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
              ),
            ),
          ],
        ),
      ),
    );
  }
}
