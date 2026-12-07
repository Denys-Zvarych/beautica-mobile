// Phase 071 — the ONLY file that talks to the three native plugins
// (image_picker, image_cropper, flutter_image_compress). Everything above it
// works on plain file paths, so tests override [imagePickGatewayProvider] with
// a fake and never touch a platform channel.

import 'dart:developer';

import 'package:beautica_mobile/core/media/pick/crop_labels.dart';
import 'package:beautica_mobile/core/media/pick/media_kind.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'image_pick_gateway.g.dart';

/// Thin seam over the native pick / crop / compress plugins. All paths are
/// absolute filesystem paths; `null` means the user cancelled (or, for
/// [compress], the plugin produced nothing).
abstract interface class ImagePickGateway {
  /// Opens the Photo Picker / camera; returns the picked file's path.
  Future<String?> pickImage(
    MediaPickSource source, {
    required int maxDimension,
  });

  /// Phase 613 — opens the multi-select gallery for at most [limit] photos;
  /// returns their paths in pick order. Cancel returns `[]`.
  Future<List<String>> pickMultiImage({
    required int maxDimension,
    required int limit,
  });

  /// Opens the native crop screen on [sourcePath]; returns the cropped path.
  Future<String?> cropImage(
    String sourcePath, {
    required MediaSpec spec,
    required int quality,
    CropLabels? labels,
  });

  /// Re-encodes [sourcePath] to a JPEG at [targetPath], bounded to
  /// [maxWidth]×[maxHeight], with EXIF (incl. GPS) removed — [keepExif] is a
  /// parameter only so tests can assert it is always `false`.
  Future<String?> compress(
    String sourcePath,
    String targetPath, {
    required int maxWidth,
    required int maxHeight,
    required int quality,
    required bool keepExif,
  });

  /// Android only: every path of a pick lost to activity death (a multi-pick
  /// can lose several); `[]` when there is none.
  Future<List<String>> retrieveLostData();
}

/// Plugin-backed implementation.
final class ImagePickGatewayImpl implements ImagePickGateway {
  ImagePickGatewayImpl({ImagePicker? picker, ImageCropper? cropper})
    : _picker = picker ?? ImagePicker(),
      _cropper = cropper ?? ImageCropper();

  final ImagePicker _picker;
  final ImageCropper _cropper;

  @override
  Future<String?> pickImage(
    MediaPickSource source, {
    required int maxDimension,
  }) async {
    final XFile? file = await _picker.pickImage(
      source: switch (source) {
        MediaPickSource.gallery => ImageSource.gallery,
        MediaPickSource.camera => ImageSource.camera,
      },
      maxWidth: maxDimension.toDouble(),
      maxHeight: maxDimension.toDouble(),
      // No imageQuality: that would add a lossy JPEG encode. maxWidth/maxHeight
      // stay as the memory guard; the final compress pass is the lossy step.
    );
    return file?.path;
  }

  @override
  Future<List<String>> pickMultiImage({
    required int maxDimension,
    required int limit,
  }) async {
    final List<XFile> files = await _picker.pickMultiImage(
      maxWidth: maxDimension.toDouble(),
      maxHeight: maxDimension.toDouble(),
      limit: limit,
      // No imageQuality — same reasoning as pickImage.
    );
    return <String>[for (final XFile f in files) f.path];
  }

  @override
  Future<String?> cropImage(
    String sourcePath, {
    required MediaSpec spec,
    required int quality,
    CropLabels? labels,
  }) async {
    final CroppedFile? cropped = await _cropper.cropImage(
      sourcePath: sourcePath,
      maxWidth: spec.maxWidth,
      maxHeight: spec.maxHeight,
      aspectRatio: CropAspectRatio(
        ratioX: spec.aspectX.toDouble(),
        ratioY: spec.aspectY.toDouble(),
      ),
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: quality,
      uiSettings: <PlatformUiSettings>[
        AndroidUiSettings(
          toolbarTitle: labels?.title,
          toolbarColor: BrandColors.base,
          statusBarLight: true,
          toolbarWidgetColor: BrandColors.accentDeep,
          backgroundColor: BrandColors.base,
          activeControlsWidgetColor: BrandColors.accent,
          cropFrameColor: BrandColors.accent,
          cropGridColor: BrandColors.accent,
          cropStyle: spec.circle ? CropStyle.circle : CropStyle.rectangle,
          lockAspectRatio: true,
          initAspectRatio: _initPreset(spec),
        ),
        IOSUiSettings(
          title: labels?.title,
          doneButtonTitle: labels?.doneButton,
          cancelButtonTitle: labels?.cancelButton,
          cropStyle: spec.circle ? CropStyle.circle : CropStyle.rectangle,
          aspectRatioLockEnabled: true,
          resetAspectRatioEnabled: false,
          aspectRatioPickerButtonHidden: true,
        ),
      ],
    );
    return cropped?.path;
  }

  @override
  Future<String?> compress(
    String sourcePath,
    String targetPath, {
    required int maxWidth,
    required int maxHeight,
    required int quality,
    required bool keepExif,
  }) async {
    // Runs natively on a background thread — never blocks the UI isolate.
    final XFile? out = await FlutterImageCompress.compressAndGetFile(
      sourcePath,
      targetPath,
      minWidth: maxWidth,
      minHeight: maxHeight,
      quality: quality,
      format: CompressFormat.jpeg,
      keepExif: keepExif,
    );
    return out?.path;
  }

  @override
  Future<List<String>> retrieveLostData() async {
    try {
      final LostDataResponse lost = await _picker.retrieveLostData();
      if (lost.isEmpty) return const <String>[];
      final List<String> paths = <String>[
        ?lost.file?.path,
        for (final XFile f in lost.files ?? const <XFile>[])
          if (f.path != lost.file?.path) f.path,
      ];
      if (lost.exception != null && paths.isEmpty) {
        log(
          'lost pick carried an exception (code: ${_codeOf(lost.exception)})',
          name: 'media.pick',
          level: 900,
        );
      }
      return paths;
    } on Object catch (e) {
      // Unsupported platforms (iOS/Windows) or a plugin hiccup: nothing to
      // recover, never fatal. Only the code is logged — plugin text can carry
      // file paths.
      log(
        'retrieveLostData failed (code: ${_codeOf(e)})',
        name: 'media.pick',
        level: 900,
      );
      return const <String>[];
    }
  }

  /// The uCrop preset matching [spec]'s locked aspect (1:1, 16:9 — Phase 369
  /// salon cover — or the 4:3 service photo).
  static CropAspectRatioPreset _initPreset(MediaSpec spec) {
    if (spec.aspectX == spec.aspectY) return CropAspectRatioPreset.square;
    if (spec.aspectX * 9 == spec.aspectY * 16) {
      return CropAspectRatioPreset.ratio16x9;
    }
    return CropAspectRatioPreset.ratio4x3;
  }
}

String _codeOf(Object? e) => e is PlatformException ? e.code : 'n/a';

/// Overridden with a fake in tests.
@Riverpod(keepAlive: true)
ImagePickGateway imagePickGateway(Ref ref) => ImagePickGatewayImpl();
