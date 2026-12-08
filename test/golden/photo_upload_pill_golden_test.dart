// Phase 617 (D8) — the visual review of the background photo-upload pill
// (`lib/shared/feedback/photo_upload_pill.dart`): there is no design preview
// (MED-D05), these four states ARE the review. Pure `PhotoUploadPill` frames
// laid out statically — progress, success, partial failure, limit warning.

import 'package:beautica_mobile/core/media/portfolio/photo_upload_progress.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_batch_summary.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/shared/feedback/photo_upload_pill.dart';
import 'package:flutter/material.dart';

import 'helpers/golden_pump.dart';

PhotoUploadProgress _result(PortfolioBatchResult r) =>
    PhotoUploadProgress(done: r.total, total: r.total, result: summarize(r));

Widget _host(double width) => ColoredBox(
  color: BrandColors.base,
  child: SizedBox(
    width: width,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          const PhotoUploadPill(
            progress: PhotoUploadProgress(done: 5, total: 18),
          ),
          const SizedBox(height: 16),
          PhotoUploadPill(
            progress: _result(const PortfolioBatchResult(added: 18, total: 18)),
          ),
          const SizedBox(height: 16),
          PhotoUploadPill(
            progress: _result(
              const PortfolioBatchResult(added: 17, failed: 1, total: 18),
            ),
          ),
          const SizedBox(height: 16),
          PhotoUploadPill(
            progress: _result(
              const PortfolioBatchResult(added: 4, total: 4, truncated: true),
            ),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  const double width = 360;

  for (final double scale in kGoldenTextScales) {
    goldenTest(
      'photo upload pill — progress / success / partial failure / limit '
      '${width.toInt()}dp x$scale',
      fileName: 'photo_upload_pill_${widthScaleSuffix(width, scale)}',
      constraints: BoxConstraints.tight(const Size(width, 260)),
      textScaleFactor: scale,
      pumpWidget: goldenPumpWidget(width: width),
      builder: () => _host(width),
    );
  }
}
