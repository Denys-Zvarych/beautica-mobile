// Phase 759 — goldens of the NEW parameters only. The defaults are guarded by
// the older, untouched goldens (discovery_result_card, sort_options_sheet,
// portfolio_rail, …).

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/locality_tap_row.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/service_chip_drawer.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/sort_options_sheet.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/shared/widgets/search_query_field.dart';
import 'package:flutter/material.dart';

import 'helpers/photo_state_golden.dart';

void main() {
  registerPhotoGoldenMedia();

  final TextEditingController query = TextEditingController(text: 'манікюр');

  photoGolden(
    'results_rail_peek_more',
    () => SizedBox(
      width: double.infinity,
      child: PortfolioRail(
        photos: <PortfolioPhoto>[
          for (int i = 0; i < 4; i++)
            PortfolioPhoto(id: 'p$i', url: kGoldenAllowedUrl),
        ],
        gutter: 12,
        peek: 24,
        maxPhotos: 3,
        showLabel: false,
      ),
    ),
    size: const Size(360, 120),
  );

  photoGolden(
    'results_header_controls',
    () => Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SearchQueryField(
            controller: query,
            hintText: 'Пошук',
            minLengthError: '',
            onChanged: (_) {},
            onClear: () {},
            slimHeight: 42,
          ),
          Row(
            children: <Widget>[
              Expanded(
                child: LocalityTapRow(
                  fieldKey: const Key('where'),
                  icon: Icons.place_outlined,
                  value: 'Київ',
                  placeholder: 'Де?',
                  enabled: true,
                  onTap: () {},
                  onClear: () {},
                  pillHeight: 36,
                ),
              ),
              Expanded(
                child: LocalityTapRow(
                  fieldKey: const Key('when'),
                  icon: Icons.calendar_today_outlined,
                  value: null,
                  placeholder: 'Коли?',
                  enabled: true,
                  onTap: () {},
                  pillHeight: 36,
                ),
              ),
            ],
          ),
          Row(
            children: <Widget>[
              SortPillButton(
                activeSort: SearchSort.priceAsc,
                onSelected: (_) {},
                label: 'Дешевші',
                faceSize: 32,
              ),
              const SizedBox(width: 8),
              ServiceChip(
                label: 'до 1500 ₴',
                selected: true,
                onTap: () {},
                slimHeight: 32,
              ),
              const Spacer(),
              NeumorphicIconButton(
                icon: Icons.tune_rounded,
                semanticLabel: 'x',
                onTap: () {},
                flat: true,
              ),
            ],
          ),
        ],
      ),
    ),
    size: const Size(360, 190),
  );
}
