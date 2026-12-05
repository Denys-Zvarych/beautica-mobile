// Phase 608 (A4) — renders a widget to a PNG OFF SCREEN, so the picture that
// is shared is built fresh at an exact size instead of screenshotting the
// editing preview (which carries «×» badges and is laid out for the phone).
//
// The widget lives in its own `RenderView` / `PipelineOwner` / `BuildOwner`
// — no hidden subtree in the app's tree, so there is no `Opacity` / `Offstage`
// paint skip to fight. It INHERITS the caller's `Theme`, `MediaQuery` (size
// pinned to [logicalSize], text scale forced to 1 — the picture must not
// change with the master's accessibility font size) and `Localizations`.
//
// Before the first frame it awaits every [precache] image and
// `GoogleFonts.pendingFonts()`, so the export never paints a fallback font or
// an empty background.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';

/// Renders [widget] at [logicalSize] × [pixelRatio] and returns PNG bytes
/// (`logicalSize * pixelRatio` pixels, e.g. 360×450 at 3.0 = 1080×1350).
///
/// [context] supplies the inherited `Theme` / `MediaQuery` / `Localizations`.
/// [precache] images are resolved first (the export card's background).
Future<Uint8List> renderWidgetToPng(
  Widget widget, {
  required Size logicalSize,
  required double pixelRatio,
  required BuildContext context,
  List<ImageProvider> precache = const <ImageProvider>[],
}) async {
  for (final ImageProvider image in precache) {
    await precacheImage(image, context);
    if (!context.mounted) {
      throw StateError('renderWidgetToPng: context unmounted while loading');
    }
  }
  await GoogleFonts.pendingFonts();
  if (!context.mounted) {
    throw StateError('renderWidgetToPng: context unmounted while loading');
  }

  final ui.FlutterView view = View.of(context);
  final MediaQueryData media = MediaQuery.of(context).copyWith(
    size: logicalSize,
    devicePixelRatio: pixelRatio,
    textScaler: TextScaler.noScaling,
    padding: EdgeInsets.zero,
    viewPadding: EdgeInsets.zero,
    viewInsets: EdgeInsets.zero,
  );

  final RenderRepaintBoundary boundary = RenderRepaintBoundary();
  final RenderView renderView = RenderView(
    view: view,
    child: RenderPositionedBox(alignment: Alignment.center, child: boundary),
    configuration: ViewConfiguration(
      logicalConstraints: BoxConstraints.tight(logicalSize),
      physicalConstraints: BoxConstraints.tight(logicalSize * pixelRatio),
      devicePixelRatio: pixelRatio,
    ),
  );
  final PipelineOwner pipelineOwner = PipelineOwner()..rootNode = renderView;
  renderView.prepareInitialFrame();
  final FocusManager focusManager = FocusManager();
  final BuildOwner buildOwner = BuildOwner(focusManager: focusManager);

  final Widget root = Directionality(
    textDirection: Directionality.of(context),
    child: MediaQuery(
      data: media,
      child: InheritedTheme.captureAll(
        context,
        Localizations.override(
          context: context,
          child: Material(
            type: MaterialType.transparency,
            child: SizedBox.fromSize(size: logicalSize, child: widget),
          ),
        ),
      ),
    ),
  );

  final RenderObjectToWidgetElement<RenderBox> element =
      RenderObjectToWidgetAdapter<RenderBox>(
        container: boundary,
        child: root,
      ).attachToRenderTree(buildOwner);
  try {
    void flush() {
      buildOwner.buildScope(element);
      buildOwner.finalizeTree();
      pipelineOwner
        ..flushLayout()
        ..flushCompositingBits()
        ..flushPaint();
    }

    flush();
    // One more turn so a cached image / state set during the first build has
    // landed before the frame is captured.
    await Future<void>.delayed(Duration.zero);
    flush();

    final ui.Image image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (data == null) throw StateError('renderWidgetToPng: no PNG data');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    buildOwner.buildScope(
      element,
      () => element.update(
        RenderObjectToWidgetAdapter<RenderBox>(container: boundary),
      ),
    );
    buildOwner.finalizeTree();
    pipelineOwner.rootNode = null;
    renderView.dispose();
    focusManager.dispose();
  }
}
