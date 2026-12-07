// Decode guard (phase 616, MED-44). One wrapper applied at every provider
// factory in `lib/core/media/`: for JPEG/PNG/WebP/GIF the engine reads the
// image HEADER (`ImageDescriptor.encoded`) and calls `getTargetSize` with the intrinsic size
// BEFORE it allocates any pixels, so throwing from there refuses an oversize
// image without ever decoding it. `ResizeImage` alone only sets the target
// size; a 30000x30000 PNG would still decode at full size first.
//
// Caveat: on Android 9+ the engine fully decodes HEIF/HEIC/AVIF inside
// `ImageDescriptor.encoded` BEFORE reporting a size, so this guard cannot
// protect those formats; the pick path (`image_pick_gateway.dart`) sniffs and
// bounds them from the `ispe` box instead.
//
// Non-image bytes (HTML, SVG, 0-byte, truncated) already fail inside
// `ImageDescriptor.encoded`; they reach the same `errorBuilder` placeholder.

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Longest side the app will decode. Mirrors the backend's MED-41 cap
/// (4096 px per side), so every photo the backend accepts displays.
const int kMaxDecodeSidePx = 4096;

/// Largest pixel count the app will decode (16 777 216 = 4096 x 4096).
/// Mirrors the backend's MED-41 cap.
const int kMaxDecodePixels = 16777216;

/// Thrown from `getTargetSize` when an image header declares a size beyond
/// [kMaxDecodeSidePx] / [kMaxDecodePixels] (or a degenerate 0-sized one).
final class ImageTooLargeException implements Exception {
  const ImageTooLargeException(this.width, this.height);

  final int width;
  final int height;

  @override
  String toString() => 'ImageTooLargeException(${width}x$height)';
}

/// Wraps [decode] so the intrinsic size is checked before any pixel decode.
/// Forwards the caller's own `getTargetSize` (e.g. `ResizeImage`'s) afterwards.
ImageDecoderCallback guardDecode(ImageDecoderCallback decode) {
  return (
    ui.ImmutableBuffer buffer, {
    ui.TargetImageSizeCallback? getTargetSize,
  }) {
    return decode(
      buffer,
      getTargetSize: (int w, int h) {
        if (w <= 0 ||
            h <= 0 ||
            w > kMaxDecodeSidePx ||
            h > kMaxDecodeSidePx ||
            w * h > kMaxDecodePixels) {
          throw ImageTooLargeException(w, h);
        }
        return getTargetSize?.call(w, h) ?? const ui.TargetImageSize();
      },
    );
  };
}

/// An [ImageProvider] that runs [inner]'s decode through [guardDecode].
class GuardedImageProvider<T extends Object> extends ImageProvider<T> {
  const GuardedImageProvider(this.inner);

  final ImageProvider<T> inner;

  @override
  Future<T> obtainKey(ImageConfiguration configuration) =>
      inner.obtainKey(configuration);

  @override
  ImageStreamCompleter loadImage(T key, ImageDecoderCallback decode) =>
      inner.loadImage(key, guardDecode(decode));

  @override
  bool operator ==(Object other) =>
      other is GuardedImageProvider<T> && other.inner == inner;

  @override
  int get hashCode => Object.hash(GuardedImageProvider, inner);

  @override
  String toString() => 'GuardedImageProvider($inner)';
}

/// A [ResizeImage] whose decode is guarded. A subclass (not a wrapper) so the
/// rendered provider stays a `ResizeImage` over the same inner provider and
/// cache key — every existing caller and test sees the same shape.
class GuardedResizeImage extends ResizeImage {
  const GuardedResizeImage(
    super.imageProvider, {
    super.width,
    super.height,
    super.policy,
    super.allowUpscaling,
  });

  @override
  ImageStreamCompleter loadImage(
    ResizeImageKey key,
    ImageDecoderCallback decode,
  ) => super.loadImage(key, guardDecode(decode));
}

/// A [FileImage] whose decode is guarded (same subclass rationale as
/// [GuardedResizeImage]).
class GuardedFileImage extends FileImage {
  const GuardedFileImage(super.file, {super.scale});

  @override
  ImageStreamCompleter loadImage(FileImage key, ImageDecoderCallback decode) =>
      super.loadImage(key, guardDecode(decode));
}
