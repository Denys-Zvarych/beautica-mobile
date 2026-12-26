// Phase 671 — the salon setup hub's «Про салон» task (`/owner/setup/about`,
// SAL-60): description (≤ 2000) + Instagram, saved with ONE
// `PATCH /salons/{id}`. Done (hub) = a non-empty description; Instagram alone
// does not count. No phone field (the phone is given at registration, design
// feedback #5).
//
// Design source: `docs/signup-designs/SalonOnboarding/lib/screens/
// salon_about_screen.dart` (`?s=10`), ported literally. REUSE-FIRST: the
// description is the production [VelvetField] of
// `salon_profile_edit_screen.dart` (`Key('salon_description')`), Instagram is
// the shared [SalonInstagramField] both pages use; the save is
// the existing `salonManagementProfileProvider(salonId).notifier.save(...)`,
// given only the changed fields.
//
// Phase 674 (SAL-60 / SAL-65, D2) — a second section «Про вас як майстра»
// below Instagram: the owner's OWN professional title + bio, the master
// «Про себе» fields promoted to `shared/widgets/setup_hub/about_me_fields.dart`,
// pre-filled from `masterProfileProvider`. ONE «Зберегти»: the salon fields are
// saved first (when changed), then the owner's via
// `masterRepositoryProvider.updateMyProfile(MasterUpdate(professionalTitle,
// bio))` (when changed) — name / phone / Instagram are `null` there, so they
// are omitted from that PATCH. A failed second save keeps the page open and a
// retry sends only what is still unsaved (the baselines move on each success).
// The owner's fields never count toward «Про салон» done.
//
// Save stays disabled until a field differs from what the salon has (the
// design has no unsaved-changes prompt). A stored «@name» reopens as «name»
// (the field renders its own «@» prefix) via [normalizeMasterInstagram], the
// same helper the master «Про себе» uses; an emptied Instagram sends an empty
// string = clear.

import 'package:beautica_mobile/core/state/unconfirmed_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/state/settled_value.dart';
import 'package:beautica_mobile/core/state/write_then_refresh.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart'
    show clientEditProfileProvider;
import 'package:beautica_mobile/features/master/data/master_repository.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/domain/master_update.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/velvet_field.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/validators/master_instagram_validator.dart'
    show normalizeMasterInstagram;
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/about_me_fields.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_section.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_task_intro.dart';

import '../../../master/presentation/widgets/section_scaffold.dart';
import '../../application/salon_management_profile_notifier.dart';
import '../../domain/salon.dart';
import '../widgets/salon_instagram_field.dart';

/// Max length of the salon description (backend `@Size(max = 2000)`).
const int kSalonAboutDescriptionMax = 2000;

class SalonAboutTaskScreen extends ConsumerStatefulWidget {
  const SalonAboutTaskScreen({super.key, required this.salonId});

  /// The owner's primary salon (resolved by the route's own-row gate).
  final String salonId;

  @override
  ConsumerState<SalonAboutTaskScreen> createState() =>
      _SalonAboutTaskScreenState();
}

class _SalonAboutTaskScreenState extends ConsumerState<SalonAboutTaskScreen> {
  bool _initialized = false;
  late final TextEditingController _descCtrl;
  late final TextEditingController _instagramCtrl;

  /// Fields of a save with an unknown outcome — see [UnconfirmedFields].
  final UnconfirmedFields _unsureSalon = UnconfirmedFields();
  final UnconfirmedFields _unsureOwner = UnconfirmedFields();

  /// What the salon had when the page opened — the dirty baseline.
  String _initialDesc = '';
  String _initialInstagram = '';

  // Owner section (674): created once the owner's master row has loaded.
  bool _ownerInitialized = false;
  late final TextEditingController _ownerTitleCtrl;
  late final TextEditingController _ownerBioCtrl;
  String _initialOwnerTitle = '';
  String _initialOwnerBio = '';
  MasterType _ownerType = MasterType.salonOwner;

  bool _dirty = false;
  bool _saving = false;
  String? _errInstagram;

  /// The Instagram field + its error line, so the error can be scrolled clear
  /// of the pinned footer / keyboard (R8).
  final GlobalKey _instagramKey = GlobalKey(
    debugLabel: 'salon-about-instagram',
  );

  void _initControllers(Salon salon) {
    if (_initialized) return;
    _initialized = true;
    _initialDesc = (salon.description ?? '').trim();
    _initialInstagram = normalizeMasterInstagram(salon.instagramUrl);
    _descCtrl = TextEditingController(text: salon.description ?? '');
    _instagramCtrl = TextEditingController(text: _initialInstagram);
  }

  void _initOwnerControllers(Master master) {
    if (_ownerInitialized) return;
    _ownerInitialized = true;
    _ownerType = master.type;
    _initialOwnerTitle = (master.professionalTitle ?? '').trim();
    _initialOwnerBio = (master.bio ?? '').trim();
    _ownerTitleCtrl = TextEditingController(text: master.professionalTitle);
    _ownerBioCtrl = TextEditingController(text: master.bio);
  }

  @override
  void dispose() {
    if (_initialized) {
      _descCtrl.dispose();
      _instagramCtrl.dispose();
    }
    if (_ownerInitialized) {
      _ownerTitleCtrl.dispose();
      _ownerBioCtrl.dispose();
    }
    super.dispose();
  }

  String? get _changedDescription =>
      _unsureSalon.changed('description', _descCtrl.text.trim(), _initialDesc);

  String? get _changedInstagram => _unsureSalon.changed(
    'instagram',
    normalizeMasterInstagram(_instagramCtrl.text),
    _initialInstagram,
  );

  String? get _changedTitle => _unsureOwner.changed(
    'title',
    _ownerTitleCtrl.text.trim(),
    _initialOwnerTitle,
  );

  String? get _changedBio =>
      _unsureOwner.changed('bio', _ownerBioCtrl.text.trim(), _initialOwnerBio);

  bool get _salonDirty =>
      _changedDescription != null || _changedInstagram != null;

  bool get _ownerDirty =>
      _ownerInitialized && (_changedTitle != null || _changedBio != null);

  void _refreshDirty() {
    final bool next = _salonDirty || _ownerDirty;
    if (next != _dirty) setState(() => _dirty = next);
  }

  void _onInstagramChanged(String v) {
    final String? next = SalonInstagramField.errorFor(
      v,
      AppLocalizations.of(context),
    );
    if (next != _errInstagram) {
      setState(() => _errInstagram = next);
      if (next != null) SalonInstagramField.reveal(_instagramKey);
    }
    _refreshDirty();
  }

  Future<void> _save() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? err = SalonInstagramField.errorFor(_instagramCtrl.text, l10n);
    if (err != null) {
      setState(() => _errInstagram = err);
      SalonInstagramField.reveal(_instagramKey);
      return;
    }
    // Phase 694 (D7): only the fields that differ from what the form was filled
    // with are sent. The handle is compared NORMALISED (a stored «@name»
    // reopens as «name»).
    final String description = _descCtrl.text.trim();
    final String typedInstagram = normalizeMasterInstagram(_instagramCtrl.text);
    setState(() => _saving = true);
    // 1) Salon first, only when one of its fields changed (a retry after a
    // failed owner save finds it already saved: the baselines moved on).
    if (_salonDirty) {
      final String? changedDescription = _changedDescription;
      final String? changedInstagram = _changedInstagram;
      final Failure? failure = await ref
          .read(salonManagementProfileProvider(widget.salonId).notifier)
          .save(
            description: changedDescription,
            instagramUrl: changedInstagram,
          );
      _unsureSalon.settle(failure, <String>[
        if (changedDescription != null) 'description',
        if (changedInstagram != null) 'instagram',
      ]);
      if (!mounted) return;
      if (failure != null) {
        setState(() => _saving = false);
        showErrorSnack(context, failure.userMessage(context));
        return;
      }
      _initialDesc = description;
      _initialInstagram = typedInstagram;
    }
    // 2) The owner's own title + bio, only when changed. Name / phone /
    // Instagram stay null → omitted from the PATCH.
    if (_ownerDirty) {
      final Failure? failure = await _saveOwner();
      if (!mounted) return;
      if (failure != null) {
        // Stay open: the salon part is saved, the retry sends the owner part.
        setState(() {
          _saving = false;
          _dirty = _salonDirty || _ownerDirty;
        });
        showErrorSnack(context, failure.userMessage(context));
        return;
      }
    }
    setState(() => _saving = false);
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go(RouteNames.ownerSetup);
    }
  }

  Future<Failure?> _saveOwner() async {
    final String title = _ownerTitleCtrl.text.trim();
    final String bio = _ownerBioCtrl.text.trim();
    // Handles captured BEFORE the await: the reload must still run if the page
    // was closed while the PATCH was in flight, or its outcome is unknown.
    final ProviderContainer container = rootContainerOf(context);
    final MasterRepository repo = ref.read(masterRepositoryProvider);
    final MasterUpdate update = MasterUpdate(
      professionalTitle: _changedTitle,
      bio: _changedBio,
      // Mirrors the owner's «Особисті дані» save (the cached type).
      masterType: _ownerType,
    );
    try {
      await writeThenRefresh(
        () => _unsureOwner.track(<String>[
          if (update.professionalTitle != null) 'title',
          if (update.bio != null) 'bio',
        ], () => repo.updateMyProfile(update)),
        // Exactly what `/profile/owner`, «Особисті дані» and the salon hub
        // read the title from: the master row (the hub rebuilds through it)
        // and the `/users/me` identity.
        refresh: () {
          container.invalidate(masterProfileProvider);
          container.invalidate(clientEditProfileProvider);
        },
      );
    } on Failure catch (f) {
      return f;
    }
    if (!mounted) return null;
    _initialOwnerTitle = title;
    _initialOwnerBio = bio;
    return null;
  }

  void _back() {
    context.popOrGo(RouteNames.ownerSetup);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<SalonManagementProfileData> async = ref.watch(
      salonManagementProfileProvider(widget.salonId),
    );
    // Phase 694 (D1) — the form fills from a settled value only.
    final Salon? salon = settledValueOrNull(async)?.$1;
    if (salon != null) _initControllers(salon);

    final Widget body;
    if (_initialized) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          VelvetField(
            fieldKey: const Key('salon_description'),
            label: l10n.salonManageDescriptionLabel,
            controller: _descCtrl,
            enabled: !_saving,
            hint: l10n.salonSetupAboutDescriptionHint,
            maxLines: 4,
            maxLength: kSalonAboutDescriptionMax,
            showCounter: true,
            optional: true,
            onChanged: (_) => _refreshDirty(),
          ),
          const SizedBox(height: VelvetSpacing.lg),
          SalonInstagramField(
            revealKey: _instagramKey,
            controller: _instagramCtrl,
            enabled: !_saving,
            errorText: _errInstagram,
            onChanged: _onInstagramChanged,
          ),
          const SizedBox(height: VelvetSpacing.lg),
          Consumer(
            builder: (BuildContext context, WidgetRef ref, _) {
              // Scoped: only this section follows the owner's master row; the
              // controllers initialise once, from the first loaded value.
              final AsyncValue<Master> owner = ref.watch(masterProfileProvider);
              final Master? master = settledValueOrNull(owner);
              if (master != null) _initOwnerControllers(master);
              return SetupHubSection(
                key: const Key('about-owner-section'),
                icon: Icons.person_outline_rounded,
                title: l10n.salonSetupAboutOwnerSection,
                children: <Widget>[
                  if (_ownerInitialized) ...<Widget>[
                    AboutMeTitleField(
                      key: const Key('salon_owner_title'),
                      controller: _ownerTitleCtrl,
                      enabled: !_saving,
                      errorText: null,
                      optional: true,
                      validator: (_) => null,
                      onChanged: (_) => _refreshDirty(),
                    ),
                    const SizedBox(height: VelvetSpacing.lg),
                    AboutMeBioField(
                      key: const Key('salon_owner_bio'),
                      controller: _ownerBioCtrl,
                      enabled: !_saving,
                      errorText: null,
                      optional: true,
                      validator: (_) => null,
                      onChanged: (_) => _refreshDirty(),
                    ),
                  ] else if (owner.hasError && !owner.isLoading)
                    ErrorState(
                      key: const Key('about-owner-error'),
                      failure: switch (owner.error) {
                        final Failure f => f,
                        final Object? e => UnknownFailure(cause: e),
                      },
                      onRetry: () => ref.invalidate(masterProfileProvider),
                    )
                  else
                    const Center(
                      key: Key('about-owner-loading'),
                      child: Padding(
                        padding: EdgeInsets.all(VelvetSpacing.md),
                        child: CircularProgressIndicator(
                          color: BrandColors.accent,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      );
    } else if (async.hasError && !async.isLoading) {
      final Object error = async.error ?? const UnknownFailure();
      body = ErrorState(
        key: const Key('salon-about-error'),
        failure: error is Failure ? error : UnknownFailure(cause: error),
        onRetry: () =>
            ref.invalidate(salonManagementProfileProvider(widget.salonId)),
      );
    } else {
      body = const Center(
        key: Key('salon-about-loading'),
        child: CircularProgressIndicator(color: BrandColors.accent),
      );
    }

    return SectionScaffold(
      title: l10n.salonSetupHubTaskAboutTitle,
      backKey: const Key('btn-back-salon-about-task'),
      backIcon: Icons.close_rounded,
      backSemanticLabel: l10n.masterCancelButton,
      onBack: _back,
      intro: SetupTaskIntro(
        title: l10n.salonSetupAboutIntroTitle,
        lead: l10n.salonSetupAboutIntroLead,
      ),
      footer: NeumorphicButton(
        key: const Key('about-save'),
        label: l10n.masterSaveButton,
        onPressed: null,
        // Single-flight: the button holds its own busy state while saving.
        onPressedAsync: !_initialized || !_dirty ? null : _save,
      ),
      body: body,
    );
  }
}
