// Phase 671 — the salon setup hub's «Про салон» task (`/owner/setup/about`,
// SAL-60): description (≤ 2000) + Instagram, saved with ONE
// `PATCH /salons/{id}`. Done (hub) = a non-empty description; Instagram alone
// does not count. No phone field (the phone is given at registration, design
// feedback #5).
//
// Design source: `docs/signup-designs/SalonOnboarding/lib/screens/
// salon_about_screen.dart` (`?s=10`), ported literally. REUSE-FIRST: the two
// fields are the production [VelvetField]s of `salon_profile_edit_screen.dart`
// (description, `Key('salon_description')`) and `salon_contacts_edit_screen.dart`
// (Instagram, `Key('salon_instagram')`, `validateSalonInstagram`); the save is
// the existing `salonManagementProfileProvider(salonId).notifier.save(...)`
// (name / phone threaded back unchanged, so its dirty-diff omits them).
//
// Save stays disabled until a field differs from what the salon has (the
// design has no unsaved-changes prompt). A stored «@name» reopens as «name»
// (the field renders its own «@» prefix) via [normalizeMasterInstagram], the
// same helper the master «Про себе» uses; an emptied Instagram sends an empty
// string = clear.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/velvet_field.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/validators/master_instagram_validator.dart'
    show normalizeMasterInstagram;
import 'package:beautica_mobile/shared/validators/salon_instagram_validator.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_task_intro.dart';

import '../../../master/presentation/widgets/section_scaffold.dart';
import '../../application/salon_management_profile_notifier.dart';
import '../../domain/salon.dart';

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

  /// What the salon had when the page opened — the dirty baseline.
  String _initialDesc = '';
  String _initialInstagram = '';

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

  @override
  void dispose() {
    if (_initialized) {
      _descCtrl.dispose();
      _instagramCtrl.dispose();
    }
    super.dispose();
  }

  void _refreshDirty() {
    final bool next =
        _descCtrl.text.trim() != _initialDesc ||
        normalizeMasterInstagram(_instagramCtrl.text) != _initialInstagram;
    if (next != _dirty) setState(() => _dirty = next);
  }

  /// The salon validator decides; the message is the hub's own (it names the
  /// `https://` the validator requires).
  String? _instagramError(String value, AppLocalizations l10n) =>
      validateSalonInstagram(value, l10n) == null
      ? null
      : l10n.salonSetupAboutInstagramError;

  void _onInstagramChanged(String v) {
    final String? next = _instagramError(v, AppLocalizations.of(context));
    if (next != _errInstagram) {
      setState(() => _errInstagram = next);
      if (next != null) _revealInstagramError();
    }
    _refreshDirty();
  }

  /// R8 — after the error line is laid out, scroll the field (error included)
  /// to the visible end of the viewport so it clears the pinned footer.
  void _revealInstagramError() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? target = _instagramKey.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(
        target,
        duration: Duration.zero,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  Future<void> _save(Salon current) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? err = _instagramError(_instagramCtrl.text, l10n);
    if (err != null) {
      setState(() => _errInstagram = err);
      _revealInstagramError();
      return;
    }
    // An unchanged handle (compared NORMALISED: a stored «@name» reopens as
    // «name») threads the STORED value back, so save()'s dirty-diff omits it.
    final String typedInstagram = normalizeMasterInstagram(_instagramCtrl.text);
    final String instagramUrl = typedInstagram == _initialInstagram
        ? (current.instagramUrl ?? '')
        : typedInstagram;
    setState(() => _saving = true);
    final Failure? failure = await ref
        .read(salonManagementProfileProvider(widget.salonId).notifier)
        .save(
          // Unchanged — thread the CURRENT values back so save()'s own
          // dirty-diff omits them from the PATCH body.
          name: current.name,
          description: _descCtrl.text,
          phone: current.phone ?? '',
          instagramUrl: instagramUrl,
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (failure != null) {
      showErrorSnack(context, failure.userMessage(context));
      return;
    }
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go(RouteNames.ownerSetup);
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RouteNames.ownerSetup);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<SalonManagementProfileData> async = ref.watch(
      salonManagementProfileProvider(widget.salonId),
    );
    final Salon? salon = async.value?.$1;
    if (salon != null) _initControllers(salon);

    final Widget body;
    if (salon != null) {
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
          KeyedSubtree(
            key: _instagramKey,
            child: VelvetField(
              fieldKey: const Key('salon_instagram'),
              label: l10n.instagramLabel,
              controller: _instagramCtrl,
              enabled: !_saving,
              optional: true,
              prefixText: '@',
              hint: l10n.masterEditInstagramHint,
              maxLength: kSalonInstagramMaxLength,
              errorText: _errInstagram,
              onChanged: _onInstagramChanged,
            ),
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
        onPressedAsync: salon == null || !_dirty ? null : () => _save(salon),
      ),
      body: body,
    );
  }
}
