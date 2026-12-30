// Phase 767 — the DEFAULT [ServiceChip] (the service drawer), selected and not.
// The baseline was generated from the widget as it was before its face was
// extracted for `exclusive`; keep this file free of the newer parameters.

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/service_chip_drawer.dart';
import 'package:flutter/material.dart';

import 'helpers/golden_pump.dart';

const double _width = 360;
const double _height = 100;

void main() {
  goldenTest(
    'default service chip, selected and unselected',
    fileName: 'service_chip_default_360',
    constraints: BoxConstraints.tight(const Size(_width, _height)),
    pumpWidget: goldenPumpWidget(width: _width),
    builder: () => SizedBox(
      width: _width,
      height: _height,
      child: Material(
        color: BrandColors.base,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ServiceChip(label: 'Манікюр', selected: true, onTap: () {}),
              const SizedBox(width: 16),
              ServiceChip(label: 'Педикюр', selected: false, onTap: () {}),
            ],
          ),
        ),
      ),
    ),
  );
}
