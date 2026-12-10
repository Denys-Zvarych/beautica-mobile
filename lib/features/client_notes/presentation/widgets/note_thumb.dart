// M623 — a note photo thumb: a raised rounded square, the portfolio thumb
// language at note scale. Rendered only through the allow-listed
// `RemoteImage` (a URL off the note-media host shows the fallback and opens
// no socket) and cached by photo id, never by the signed URL (D6, MED-67).

import 'package:beautica_mobile/core/icons/category_icon_glyph.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_photo_refresh.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

class NoteThumb extends StatelessWidget {
  const NoteThumb({
    super.key,
    required this.photo,
    required this.index,
    required this.onTap,
    this.size = 40,
    required this.fallbackIcon,
  });

  final ClientNotePhoto photo;
  final int index;
  final VoidCallback onTap;
  final double size;

  /// Shown when the photo cannot be shown (off-list URL, load error).
  final String fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final BorderRadius radius = BorderRadius.circular(size / 4);
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      image: true,
      label: l10n.clientNotePhotoSemantics(index + 1),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: VelvetShadows.extrudedSmall,
          ),
          child: NoteThumbImage(
            photo: photo,
            size: size,
            radius: radius,
            fallbackIcon: fallbackIcon,
          ),
        ),
      ),
    );
  }
}

/// The photo itself: allow-listed, keyed by photo id, with a load-error hook
/// into the surrounding [NotePhotoRefreshScope] (D6).
class NoteThumbImage extends StatelessWidget {
  const NoteThumbImage({
    super.key,
    required this.photo,
    required this.size,
    required this.radius,
    required this.fallbackIcon,
  });

  final ClientNotePhoto photo;
  final double size;
  final BorderRadius radius;
  final String fallbackIcon;

  @override
  Widget build(BuildContext context) {
    return RemoteImage(
      // A refetched signed URL for the SAME photo id must mount a fresh Image
      // and a fresh load-error probe, else a first failed load never recovers.
      key: ValueKey<String>(photo.url),
      url: photo.url,
      cacheKey: photo.cacheKey,
      width: size,
      height: size,
      borderRadius: radius,
      decodeToCover: true,
      excludeFromSemantics: true,
      fallback: _LoadErrorProbe(icon: fallbackIcon, size: size, radius: radius),
    );
  }
}

/// The fallback: a muted glyph tile that reports a LOAD failure once.
class _LoadErrorProbe extends StatefulWidget {
  const _LoadErrorProbe({
    required this.icon,
    required this.size,
    required this.radius,
  });

  final String icon;
  final double size;
  final BorderRadius radius;

  @override
  State<_LoadErrorProbe> createState() => _LoadErrorProbeState();
}

class _LoadErrorProbeState extends State<_LoadErrorProbe> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (mounted) NotePhotoRefreshScope.maybeOf(context)?.reportLoadError();
    });
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: BrandColors.base,
        borderRadius: widget.radius,
      ),
      child: Center(
        child: CategoryIconGlyph(
          widget.icon,
          size: widget.size * 0.45,
          color: BrandColors.faint,
        ),
      ),
    );
  }
}
