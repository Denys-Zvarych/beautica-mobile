import 'dart:developer';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DeviceGestureSettings;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show kPortfolioMaxPhotos;
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

/// Phase 591 — the `Hero` tag of one photo (shared by the rail tile and the
/// viewer page that show it).
typedef PortfolioPhotoHeroTag = Object Function(PortfolioPhoto photo);

/// Phase 407 (9.12, D2) — opens [PortfolioPhotoViewer] over everything (root
/// navigator, so it also covers a shell's bottom nav) on [initialIndex] of
/// [photos].
///
/// A plain `Navigator.push` of a fullscreen-dialog route, NOT a go_router
/// route: the viewer has no deep link, and a pageless route keeps the route
/// ledgers untouched. The system back gesture / button pops it like any
/// route.
///
/// D5 — [photos] is the list the tapped rail is SHOWING (the viewer never
/// fetches). It is capped to the newest [kPortfolioMaxPhotos], exactly as
/// the rail caps its tiles, so a tile index always maps to the same photo.
///
/// [onReport] (ADDITIVE, phase 424 D3) is forwarded to the viewer; `null`
/// (the default — owner management screens) shows no report button.
///
/// [heroTagOf] (ADDITIVE, phase 591) — non-null → each page's photo is a
/// `Hero` with this tag, so the photo flies from the tapped rail tile (which
/// carries the same tag). `null` (the default) → no Hero, as before.
///
/// [semanticPrefix] (ADDITIVE, M623) is forwarded to the viewer; `null` keeps
/// the portfolio's «Фото n» page label.
Future<void> showPortfolioPhotoViewer(
  BuildContext context,
  List<PortfolioPhoto> photos,
  int initialIndex, {
  PortfolioPhotoReportCallback? onReport,
  PortfolioPhotoReportedCheck? isReported,
  PortfolioPhotoHeroTag? heroTagOf,
  String? semanticPrefix,
  int? totalCount,
  Future<List<PortfolioPhoto>>? rest,
}) {
  // The viewer listens from its first frame; a failure before that (or a
  // viewer the single-flight guard never opens) must not surface as an
  // unhandled error.
  rest?.ignore();
  final List<PortfolioPhoto> shown = List<PortfolioPhoto>.unmodifiable(
    photos.take(kPortfolioMaxPhotos),
  );
  final MaterialPageRoute<void> route = MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (BuildContext _) => PortfolioPhotoViewer(
      photos: shown,
      initialIndex: initialIndex,
      onReport: onReport,
      isReported: isReported,
      heroTagOf: heroTagOf,
      semanticPrefix: semanticPrefix,
      totalCount: totalCount,
      rest: rest,
    ),
  );
  // Single-flight: a double-tapped tile opens ONE viewer. The probe lets a
  // viewer removed without its future completing (stack replaced under it)
  // release the lock.
  return runOnce<void>(
    context,
    () => Navigator.of(context, rootNavigator: true).push<void>(route),
    // null until pushed (no navigator yet); then up / gone.
    present: () =>
        route.isActive ? true : (route.navigator == null ? null : false),
  );
}

/// 2026-11-21 — opens the SAME full-screen viewer on ONE profile photo (a
/// person's avatar or a salon's logo): no counter, spoken as «Фото профілю».
/// [url] is the full-size photo when the model has one. Same root-navigator,
/// single-flight push as [showPortfolioPhotoViewer].
///
/// [report] (ADDITIVE, MOD-39): non-null → the viewer's SAME report button
/// (the portfolio flag), wired to the profile's report target. `null` (the
/// default — own-profile previews) shows no report button.
///
/// [onChangePhoto] (ADDITIVE, 2026-11-21): non-null → the viewer's action
/// slot shows «Змінити фото» (own photo). A tap closes the viewer, THEN calls
/// it, so the caller opens its change flow over the profile, not the viewer.
/// Never combined with [report] (own photo → no report).
Future<void> showProfilePhotoViewer(
  BuildContext context,
  String url, {
  PhotoViewerReport? report,
  VoidCallback? onChangePhoto,
}) {
  assert(
    report == null || onChangePhoto == null,
    'own photo (onChangePhoto) never carries a report',
  );
  final String label = AppLocalizations.of(context).profilePhotoViewerSemantics;
  bool changeRequested = false;
  final MaterialPageRoute<void> route = MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (BuildContext _) => PortfolioPhotoViewer(
      photos: <PortfolioPhoto>[PortfolioPhoto(id: 'profile', url: url)],
      showIndicator: false,
      pageSemanticsLabel: label,
      // Own photo never carries a report — enforced here too, not only by
      // the assert (a release build must not show both).
      onReport: onChangePhoto == null ? report?.onReport : null,
      isReported: onChangePhoto == null ? report?.isReported : null,
      onChangePhoto: onChangePhoto == null
          ? null
          : () => changeRequested = true,
    ),
  );
  final Future<void> shown = runOnce<void>(
    context,
    () => Navigator.of(context, rootNavigator: true).push<void>(route),
    present: () =>
        route.isActive ? true : (route.navigator == null ? null : false),
  );
  if (onChangePhoto == null) return shown;
  // Hand over only once the viewer route has COMPLETED (its close animation
  // dismissed, not merely popped), so the change flow opens over the profile,
  // never sliding up under the still-closing viewer (nested navigators).
  // `changeRequested` implies the route was pushed, so `completed` resolves.
  return shown.then((_) async {
    if (!changeRequested) return;
    await route.completed;
    onChangePhoto();
  });
}

/// Phase 424 D3 — reports the photo currently shown. [context] is the
/// VIEWER's context (the viewer sits on the root navigator, so a sheet must be
/// shown from it to appear above the photo).
typedef PortfolioPhotoReportCallback =
    void Function(BuildContext context, PortfolioPhoto photo);

/// Phase 428 add-on — whether [photo] was already reported by the viewer
/// (report once, ever). Called from a [Consumer]'s build, so it may
/// `ref.watch`: the flag hides the moment the answer flips.
typedef PortfolioPhotoReportedCheck =
    bool Function(WidgetRef ref, PortfolioPhoto photo);

/// MOD-39 — the viewer's report wiring as ONE value, so an avatar can carry
/// it to [showProfilePhotoViewer] without knowing the moderation feature.
/// Built by `profilePhotoReport` (moderation `report_sheet.dart`).
@immutable
class PhotoViewerReport {
  const PhotoViewerReport({required this.onReport, this.isReported});

  /// [PortfolioPhotoViewer.onReport].
  final PortfolioPhotoReportCallback onReport;

  /// [PortfolioPhotoViewer.isReported] — `true` hides the button.
  final PortfolioPhotoReportedCheck? isReported;
}

/// Phase 407 (9.12, D1) — the full-screen, READ-ONLY portfolio photo viewer:
/// a horizontal [PageView] of pinch-zoomable photos ([InteractiveViewer],
/// scale 1–4) on a black backdrop, a «n / N» indicator and a close button.
///
/// Rendering goes only through the allow-listed [RemoteImage]; each page is
/// decoded to fit the viewer's box (the screen) — never at the camera
/// original's resolution. A broken / off-allowlist URL shows a broken-image
/// glyph; no page ever exposes its URL to semantics.
///
/// Zoom vs paging: at scale 1 a ONE-finger drag always pages — the page's
/// [InteractiveViewer] gets an unreachable pan slop there (see
/// [_ZoomablePhoto]), so its scale recognizer can claim the gesture arena
/// only with a real pinch (a span change), never by one pointer's travel,
/// however large the first move sample is. Once a page is zoomed in, its pan
/// slop is back to the device default and the pager's physics become
/// [NeverScrollableScrollPhysics] — the pager then has no drag recognizer at
/// all — so a horizontal drag pans the image instead of paging. Pinching back
/// to 1 snaps the page to identity and re-enables paging.
///
/// M1 — while TWO or more pointers are down on the pager it is
/// [NeverScrollableScrollPhysics] too: a pinch is never a page turn. Without
/// this an ANCHORED pinch (one finger still, the other spreading) was lost to
/// the pager — its drag recognizer accepts at 18 px of one finger's travel,
/// while the scale recognizer needs 18 px of SPAN change, which an anchored
/// pinch reaches only after twice that travel. Dropping the drag physics
/// rebuilds the pager's gesture recognizers without a drag recognizer, which
/// disposes the pending one and so rejects it from the arena (and cancels a
/// drag already in progress), leaving the arena to the scale recognizer.
///
/// Memory: the shown page's neighbours are precached at the SAME decode key
/// the pages use (no blank page after a swipe), and every decode the viewer
/// caused is evicted from the [ImageCache] when it closes — paging 30
/// full-screen photos must not push the rails' and avatars' small decodes
/// out of the cache.
class PortfolioPhotoViewer extends StatefulWidget {
  const PortfolioPhotoViewer({
    super.key,
    required this.photos,
    this.initialIndex = 0,
    this.onReport,
    this.isReported,
    this.showIndicator = true,
    this.pageSemanticsLabel,
    this.heroTagOf,
    this.onChangePhoto,
    this.semanticPrefix,
    this.totalCount,
    this.rest,
  }) : assert(
         onChangePhoto == null || onReport == null,
         'own photo (onChangePhoto) never carries a report',
       );

  /// The photos to page through, in rail order.
  final List<PortfolioPhoto> photos;

  /// The page shown first (clamped into range).
  final int initialIndex;

  /// ADDITIVE (phase 424 D3): non-null → a flag button left of close reports
  /// the shown photo. `null` (the default) → no button, chrome unchanged.
  final PortfolioPhotoReportCallback? onReport;

  /// ADDITIVE (phase 428 add-on): with [onReport], hides the flag button for
  /// a photo the viewer already reported. `null` (the default) → the flag
  /// shows for every photo, chrome unchanged.
  final PortfolioPhotoReportedCheck? isReported;

  /// ADDITIVE (2026-11-21, profile-photo preview): `false` hides the «n / N»
  /// counter (a single profile photo has nothing to count). `true` (the
  /// default) keeps the chrome unchanged.
  final bool showIndicator;

  /// Phase 591 — non-null → each page's photo is a `Hero` tagged
  /// `heroTagOf(photo)`. `null` (default) → no Hero.
  final PortfolioPhotoHeroTag? heroTagOf;

  /// ADDITIVE (2026-11-21): the spoken label of every page. `null` (the
  /// default) keeps the portfolio's «Фото n» label.
  final String? pageSemanticsLabel;

  /// ADDITIVE (M623): non-null → each page is spoken «`<prefix>` n» (the note
  /// photos: «Фото з нотатки n»). `null` (the default) keeps «Фото n». A
  /// [pageSemanticsLabel] wins over it.
  final String? semanticPrefix;

  /// ADDITIVE (2026-11-21, own profile photo): non-null → «Змінити фото» in
  /// the action slot; a tap calls this, then closes the viewer
  /// ([showProfilePhotoViewer] defers the hand-over until it is closed).
  /// `null` (the default) → chrome unchanged.
  final VoidCallback? onChangePhoto;

  /// ADDITIVE (phase 759): the size of the whole portfolio, shown in the
  /// counter while [rest] is still loading (capped at [kPortfolioMaxPhotos],
  /// never below the number of pages). `null` (default) → the number of pages.
  final int? totalCount;

  /// ADDITIVE (phase 759): the whole portfolio, still loading. The viewer opens
  /// at once with [photos] and appends the ones it lacks (by id, up to the
  /// product cap) when this resolves; shown pages never move or disappear. A
  /// failure is silent and the counter falls back to the loaded number.
  /// Read once, when the viewer is first built. `null` (default) → nothing.
  final Future<List<PortfolioPhoto>>? rest;

  static const Key pagerKey = Key('portfolio-viewer-pager');
  static const Key closeKey = Key('portfolio-viewer-close');
  static const Key indicatorKey = Key('portfolio-viewer-indicator');
  static const Key reportKey = Key('portfolio-viewer-report');
  static const Key changePhotoKey = Key('portfolio-viewer-change-photo');

  /// The page of [photo] (keyed by photo id).
  static Key pageKey(String photoId) => Key('portfolio-viewer-page-$photoId');

  /// Pinch-zoom bounds (D1).
  static const double minScale = 1;
  static const double maxScale = 4;

  @override
  State<PortfolioPhotoViewer> createState() => _PortfolioPhotoViewerState();
}

class _PortfolioPhotoViewerState extends State<PortfolioPhotoViewer> {
  /// The shown page. A notifier (not `setState`) so a page turn rebuilds
  /// only the counter — never the pager or the rest of the chrome.
  late final ValueNotifier<int> _index = ValueNotifier<int>(_clampedInitial());
  late final PageController _controller = PageController(
    initialPage: _index.value,
  );
  bool _zoomed = false;

  /// Pointers currently down on the pager (M1).
  final Set<int> _pointers = <int>{};

  /// 2+ pointers are down — a pinch in progress; the pager must not drag.
  bool _multiTouch = false;

  /// The logical page box (the pager's viewport) — what every page and every
  /// neighbour precache decodes at. Null until the first layout.
  Size? _box;

  /// The device pixel ratio [_box] was last laid out at (M2: a DPR change
  /// alone changes every decode key).
  double? _dpr;

  /// Every decode key `(url, physical w, physical h)` this viewer requested —
  /// a built page or a precached neighbour — that is still in the cache.
  /// Trimmed to the shown page ±1 on every page turn / box change, emptied on
  /// dispose.
  final Set<(String, int, int, String?)> _decodes =
      <(String, int, int, String?)>{};

  /// A post-frame neighbour refresh is already queued (R2: never queue two).
  bool _refreshQueued = false;

  /// The pages: [PortfolioPhotoViewer.photos], then what `rest` added.
  late List<PortfolioPhoto> _photos = widget.photos;

  /// `rest` has not resolved yet.
  bool _restPending = false;

  @override
  void initState() {
    super.initState();
    final Future<List<PortfolioPhoto>>? rest = widget.rest;
    if (rest == null) return;
    _restPending = true;
    rest.then(_appendRest, onError: _onRestFailed);
  }

  void _appendRest(List<PortfolioPhoto> more) {
    if (!mounted) return;
    final Set<String> ids = <String>{for (final p in _photos) p.id};
    final List<PortfolioPhoto> merged = List<PortfolioPhoto>.of(_photos);
    for (final PortfolioPhoto photo in more) {
      if (merged.length >= kPortfolioMaxPhotos) break;
      if (ids.add(photo.id)) merged.add(photo);
    }
    setState(() {
      _photos = List<PortfolioPhoto>.unmodifiable(merged);
      _restPending = false;
    });
    // The last page may just have gained a neighbour.
    _precacheNeighbours(_index.value);
  }

  void _onRestFailed(Object error, StackTrace stack) {
    // Never log [error]: it may carry a photo URL.
    log('portfolio rest load failed', name: 'shared.photoViewer', level: 900);
    if (!mounted) return;
    setState(() => _restPending = false);
  }

  int _clampedInitial() {
    final int last = math.max(0, widget.photos.length - 1);
    return widget.initialIndex.clamp(0, last);
  }

  @override
  void dispose() {
    _decodes.forEach(_evict);
    _index.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onZoomChanged(bool zoomed) {
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  void _onPointerDown(PointerDownEvent e) {
    _pointers.add(e.pointer);
    _syncMultiTouch();
  }

  void _onPointerGone(PointerEvent e) {
    _pointers.remove(e.pointer);
    _syncMultiTouch();
  }

  void _syncMultiTouch() {
    final bool multi = _pointers.length >= 2;
    if (multi != _multiTouch) setState(() => _multiTouch = multi);
  }

  void _onPageChanged(int i) {
    _index.value = i;
    if (_zoomed) setState(() => _zoomed = false);
    _trimTo(i);
    _precacheNeighbours(i);
  }

  /// The same provider (hence the same ImageCache key) RemoteImage and
  /// precacheRemoteImage resolve; evicting an absent key is a no-op.
  static void _evict((String, int, int, String?) key) {
    final (String url, int w, int h, String? cacheKey) = key;
    beauticaResizedProvider(url, w, h, cacheKey: cacheKey).evict();
  }

  /// R1 — keeps only the decodes page [i] ±1 can show at the CURRENT box and
  /// evicts the rest, so an open viewer holds ~3 full-screen bitmaps, not one
  /// per photo visited. Safe for visible pages: mid-swipe the outgoing page is
  /// ±1 of the new index, and after a box change every page has already
  /// re-laid-out at the new box (this runs post-frame there).
  void _trimTo(int i) {
    final Size? box = _box;
    if (box == null || !mounted) return;
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final int w = (box.width * dpr).round();
    final int h = (box.height * dpr).round();
    final Set<String> window = <String>{
      for (int n = i - 1; n <= i + 1; n++)
        if (n >= 0 && n < _photos.length) _photos[n].url,
    };
    final List<(String, int, int, String?)> stale =
        <(String, int, int, String?)>[
          for (final (String, int, int, String?) key in _decodes)
            if (!window.contains(key.$1) || key.$2 != w || key.$3 != h) key,
        ];
    for (final (String, int, int, String?) key in stale) {
      _evict(key);
      _decodes.remove(key);
    }
  }

  /// Records the decode key RemoteImage will request for [url] in [box]
  /// (mirrors its `(logical × DPR).round()`), for the dispose-time eviction.
  void _track(String url, Size box, double dpr, {String? cacheKey}) {
    if (!isAllowedMediaUrl(url)) return;
    _decodes.add((
      url,
      (box.width * dpr).round(),
      (box.height * dpr).round(),
      cacheKey,
    ));
  }

  /// Warms the two neighbours of page [i] at the pages' own decode key.
  void _precacheNeighbours(int i) {
    final Size? box = _box;
    if (box == null || !mounted) return;
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    for (final int n in <int>[i - 1, i + 1]) {
      if (n < 0 || n >= _photos.length) continue;
      final PortfolioPhoto photo = _photos[n];
      _track(photo.url, box, dpr, cacheKey: photo.cacheKey);
      precacheRemoteImage(
        context,
        photo.url,
        box.width,
        box.height,
        cacheKey: photo.cacheKey,
      );
    }
  }

  /// Layout-time: remember the page box and DPR. When first known — and again
  /// whenever either changes (R2: rotation, split screen; M2: DPR) — refresh the shown
  /// page's neighbours at the new decode key after the frame (never
  /// mid-layout), dropping the old box's decodes. One refresh queued at most.
  void _onBox(Size box, double dpr) {
    if (box == _box && dpr == _dpr) return;
    _box = box;
    _dpr = dpr;
    if (_refreshQueued) return;
    _refreshQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _refreshQueued = false;
      if (!mounted) return;
      final int i = _index.value;
      _trimTo(i);
      _precacheNeighbours(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final List<PortfolioPhoto> photos = _photos;
    final int total = photos.length;
    final int counted = _restPending
        ? math.max(
            math.min(widget.totalCount ?? total, kPortfolioMaxPhotos),
            total,
          )
        : total;
    final PortfolioPhotoReportCallback? report = widget.onReport;
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // The pager fills the (expanded) stack, so every page's box is
            // exactly this one.
            LayoutBuilder(
              builder: (BuildContext _, BoxConstraints constraints) {
                final Size box = constraints.biggest;
                _onBox(box, dpr);
                return Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: _onPointerDown,
                  onPointerUp: _onPointerGone,
                  onPointerCancel: _onPointerGone,
                  child: PageView.builder(
                    key: PortfolioPhotoViewer.pagerKey,
                    controller: _controller,
                    physics: _zoomed || _multiTouch
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    itemCount: total,
                    onPageChanged: _onPageChanged,
                    itemBuilder: (BuildContext _, int i) {
                      _track(
                        photos[i].url,
                        box,
                        dpr,
                        cacheKey: photos[i].cacheKey,
                      );
                      return _ZoomablePhoto(
                        key: PortfolioPhotoViewer.pageKey(photos[i].id),
                        url: photos[i].url,
                        box: box,
                        heroTag: widget.heroTagOf?.call(photos[i]),
                        cacheKey: photos[i].cacheKey,
                        semanticLabel:
                            widget.pageSemanticsLabel ??
                            (widget.semanticPrefix == null
                                ? l10n.portfolioPhotoSemantics(i + 1)
                                : '${widget.semanticPrefix} ${i + 1}'),
                        onZoomChanged: _onZoomChanged,
                      );
                    },
                  ),
                );
              },
            ),
            // The chrome rides along the TOP edge (below the status bar) —
            // never stretched by the expanding Stack.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.all(VelvetSpacing.sm),
                  child: Row(
                    children: <Widget>[
                      if (total > 0 && widget.showIndicator)
                        ValueListenableBuilder<int>(
                          valueListenable: _index,
                          builder: (BuildContext _, int index, Widget? _) =>
                              _PageIndicator(
                                key: PortfolioPhotoViewer.indicatorKey,
                                index: index + 1,
                                total: counted,
                              ),
                        ),
                      const Spacer(),
                      if (widget.onChangePhoto
                          case final VoidCallback change) ...<Widget>[
                        _changePhotoButton(context, l10n, change),
                        const SizedBox(width: VelvetSpacing.sm),
                      ],
                      if (report != null &&
                          total > 0 &&
                          widget.isReported == null) ...<Widget>[
                        _reportButton(context, l10n, report, photos),
                        const SizedBox(width: VelvetSpacing.sm),
                      ],
                      if (report != null && total > 0)
                        if (widget.isReported
                            case final PortfolioPhotoReportedCheck reported)
                          // Phase 428 add-on — per shown photo, reactive.
                          ValueListenableBuilder<int>(
                            valueListenable: _index,
                            builder: (BuildContext _, int index, Widget? _) =>
                                Consumer(
                                  builder:
                                      (
                                        BuildContext _,
                                        WidgetRef ref,
                                        Widget? _,
                                      ) => reported(ref, photos[index])
                                      ? const SizedBox.shrink()
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: <Widget>[
                                            _reportButton(
                                              context,
                                              l10n,
                                              report,
                                              photos,
                                            ),
                                            const SizedBox(
                                              width: VelvetSpacing.sm,
                                            ),
                                          ],
                                        ),
                                ),
                          ),
                      IconButton(
                        key: PortfolioPhotoViewer.closeKey,
                        tooltip: l10n.portfolioViewerClose,
                        onPressed: () => Navigator.of(context).maybePop(),
                        style: IconButton.styleFrom(
                          backgroundColor: _kChromeFill,
                          foregroundColor: BrandColors.white,
                        ),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The report (flag) chrome button — one builder for both the plain and the
/// already-reported-aware paths.
extension on _PortfolioPhotoViewerState {
  Widget _reportButton(
    BuildContext context,
    AppLocalizations l10n,
    PortfolioPhotoReportCallback report,
    List<PortfolioPhoto> photos,
  ) => IconButton(
    key: PortfolioPhotoViewer.reportKey,
    tooltip: l10n.portfolioViewerReport,
    onPressed: () => report(context, photos[_index.value]),
    style: IconButton.styleFrom(
      backgroundColor: _kChromeFill,
      foregroundColor: BrandColors.white,
    ),
    icon: const Icon(Icons.outlined_flag_rounded),
  );

  /// «Змінити фото» (own photo) — same chrome fill, labelled: records the
  /// request, then closes the viewer.
  Widget _changePhotoButton(
    BuildContext context,
    AppLocalizations l10n,
    VoidCallback change,
  ) => TextButton.icon(
    key: PortfolioPhotoViewer.changePhotoKey,
    onPressed: () {
      change();
      Navigator.of(context).maybePop();
    },
    style: TextButton.styleFrom(
      backgroundColor: _kChromeFill,
      foregroundColor: BrandColors.white,
      shape: const StadiumBorder(),
    ),
    icon: const Icon(Icons.photo_camera_outlined),
    label: Text(l10n.changePhotoCaption),
  );
}

/// The chrome's scrim fill — black at 45 % so cream glyphs stay legible over
/// a light photo without boxing the photo in.
final Color _kChromeFill = Colors.black.withValues(alpha: 0.45);

/// «n / N» — Comfortaa CTA type in cream on a black pill; tabular figures
/// so the pill does not jitter between «9 / 12» and «10 / 12». Screen readers
/// hear «Фото n з N» (live region: announced on every page change).
class _PageIndicator extends StatelessWidget {
  const _PageIndicator({super.key, required this.index, required this.total});

  final int index;
  final int total;

  static final TextStyle _style = VelvetText.cta().copyWith(
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      label: l10n.portfolioViewerPosition(index, total),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _kChromeFill,
          borderRadius: const BorderRadius.all(
            Radius.circular(VelvetRadii.pill),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: VelvetSpacing.md,
            vertical: VelvetSpacing.sm,
          ),
          child: Text(l10n.portfolioViewerCounter(index, total), style: _style),
        ),
      ),
    );
  }
}

/// One page: the photo in an [InteractiveViewer], decoded to fit [box] (the
/// page). Reports "zoomed in" changes so the pager can stop competing for
/// horizontal drags.
///
/// F1 (phase 407 audit) — the [InteractiveViewer]'s scale recognizer sits
/// deeper than the pager's drag recognizer, so it sees every pointer move
/// FIRST: with the default pan slop (2 × touch slop), a first move sample
/// that overshoots it would hand it the arena before the pager even checked
/// its own (smaller) slop, and the page would not turn. At scale 1 the page
/// therefore runs its gestures under an infinite pan slop: one pointer can
/// never claim the arena (the pager always wins a one-finger drag), while a
/// pinch still claims it through the span-change / scale-factor tests, so
/// pinch-to-zoom starts from scale 1 as before. Zoomed in, the device
/// settings are back and a drag pans the photo.
class _ZoomablePhoto extends StatefulWidget {
  const _ZoomablePhoto({
    super.key,
    required this.url,
    required this.box,
    required this.semanticLabel,
    required this.onZoomChanged,
    this.heroTag,
    this.cacheKey,
  });

  final String url;
  final String? cacheKey;
  final Size box;
  final Object? heroTag;
  final String semanticLabel;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomablePhoto> createState() => _ZoomablePhotoState();
}

class _ZoomablePhotoState extends State<_ZoomablePhoto> {
  final TransformationController _transform = TransformationController();
  bool _zoomed = false;

  /// Above this scale a page counts as zoomed in (absorbs float noise left
  /// after pinching back out).
  static const double _zoomEpsilon = 0.01;

  /// Scale-1 gesture settings: a pan slop no single pointer can reach (F1).
  static const DeviceGestureSettings _pagerFirst = DeviceGestureSettings(
    touchSlop: double.infinity,
  );

  static final Widget _fallback = Center(
    child: Icon(
      Icons.broken_image_outlined,
      color: BrandColors.white.withValues(alpha: 0.6),
      size: 40,
    ),
  );

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
  }

  @override
  void dispose() {
    _transform
      ..removeListener(_onTransform)
      ..dispose();
    super.dispose();
  }

  bool get _isZoomedIn =>
      _transform.value.getMaxScaleOnAxis() >
      PortfolioPhotoViewer.minScale + _zoomEpsilon;

  void _onTransform() {
    final bool zoomed = _isZoomedIn;
    if (zoomed == _zoomed) return;
    // Rebuild so the gesture settings follow the zoom state.
    setState(() => _zoomed = zoomed);
    widget.onZoomChanged(zoomed);
  }

  /// Pinched back to (about) 1 → snap to identity so the page sits exactly
  /// where paging expects it.
  void _onInteractionEnd(ScaleEndDetails _) {
    if (!_isZoomedIn) _transform.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    final Size box = widget.box;
    final MediaQueryData media = MediaQuery.of(context);
    final Object? heroTag = widget.heroTag;
    final Widget image = RemoteImage(
      url: widget.url,
      cacheKey: widget.cacheKey,
      // Decode cap = the page box (the screen) × device pixel ratio,
      // aspect preserved (RemoteImage's fit decode) — a 12 MP camera
      // original never decodes at full resolution.
      width: box.width,
      height: box.height,
      fit: BoxFit.contain,
      borderRadius: BorderRadius.zero,
      excludeFromSemantics: true,
      fallback: _fallback,
      // Phase 758 (D8): the tile's painted copy stands in until the original
      // is there. The viewer evicts its originals only; the copy is the
      // tile's.
      paintedCopyFirst: true,
    );
    final Widget viewer = InteractiveViewer(
      transformationController: _transform,
      minScale: PortfolioPhotoViewer.minScale,
      maxScale: PortfolioPhotoViewer.maxScale,
      onInteractionEnd: _onInteractionEnd,
      child: heroTag == null ? image : Hero(tag: heroTag, child: image),
    );
    return Semantics(
      image: true,
      label: widget.semanticLabel,
      excludeSemantics: true,
      // Always the same MediaQuery node (only its data flips), so crossing the
      // zoom threshold mid-pinch never remounts the InteractiveViewer.
      child: MediaQuery(
        data: _zoomed ? media : media.copyWith(gestureSettings: _pagerFirst),
        child: viewer,
      ),
    );
  }
}
