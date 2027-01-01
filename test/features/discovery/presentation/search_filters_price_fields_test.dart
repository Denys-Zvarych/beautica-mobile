// Phase 13.4 — Widget tests for the MIN/MAX price-field ↔ controller-state sync
// on [ClientSearchScreen]'s `_PriceSection`.
//
// The sibling search_filters_screen_test.dart already covers: entering a MAX
// value, entering MIN+MAX (range readout), the default «будь-яка» readout, and
// the CTA handoff. THIS file owns the gaps the redesign opened that those four
// do NOT exercise:
//
//   3. empty = unbounded — clearing a populated MIN / MAX field text drops the
//      corresponding bound back to null, and the readout reflects it.
//   4. field → state sync — entering a MIN value drives the controller's
//      minPrice (the field is the deterministic way to set the lower bound;
//      a raw RangeSlider drag is ambiguous between its two thumbs).
//   5. four-state readout — the «від X ₴» (MIN-only) branch, which neither of
//      the dev's two price tests covers (they cover MAX-only and MIN+MAX).
//
// House patterns followed from the sibling screen test: plain `MaterialApp
// home:` (NOT .router) for a clean first-frame settle; a tall surface so the
// price section near the bottom of the scrollable column is on-screen and
// hit-testable; all finders key-based; UA strings asserted via l10n, never
// hardcoded.

import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_filters_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/field_focus.dart';
import '../../../helpers/overflow_guard.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const _testUser = User(
  id: 'u-client-1',
  email: 'client@beautica.ua',
  role: UserRole.client,
  firstName: 'Дмитро',
  lastName: 'Клієнт',
);

const _authenticated = AsyncData<AuthSession>(
  AuthSession.authenticated(user: _testUser, accessToken: 'tok'),
);

const _categories = <ServiceCategoryOption>[
  ServiceCategoryOption(name: 'NAILS', displayName: 'Манікюр'),
];

class _FixedAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async {
    state = _authenticated;
    return const AuthSession.authenticated(user: _testUser, accessToken: 'tok');
  }
}

Future<AppLocalizations> _uk() =>
    AppLocalizations.delegate.load(const Locale('uk'));

/// Pumps [ClientSearchScreen] with the category provider resolved (so the body
/// settles) on a tall surface so the price section is on-screen. Plain
/// MaterialApp `home:` — the price-field sync tests need no router.
Future<void> _pumpScreen(WidgetTester tester) async {
  installOverflowGuard();

  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      retry: beauticaProviderRetry,
      overrides: [
        authProvider.overrideWith(_FixedAuthNotifier.new),
        authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
        secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
        approvedCategoriesProvider.overrideWith((ref) async => _categories),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('uk'),
        home: ClientSearchScreen(),
      ),
    ),
  );
}

SearchFilters _filters(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(ClientSearchScreen)),
).read(searchFiltersControllerProvider);

Text _readout(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('search_price_readout')));

void main() {
  // Phase 784 D6 — the button floats over the end of the list: a focused field
  // must be scrolled above it, not only above the keyboard.
  group('a price field being typed in stays above the button', () {
    for (final double scale in <double>[1, 1.3]) {
      for (final String key in <String>[
        'search_price_min_field',
        'search_price_max_field',
      ]) {
        testWidgets('$key, text size $scale', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await _pumpScreen(tester);
          await tester.pumpAndSettle();
          tester.view.physicalSize = const Size(360, 640);
          await tester.pumpAndSettle();
          final ScrollPosition page = tester
              .widget<ListView>(find.byType(ListView).first)
              .controller!
              .position;
          // The field sits just above the button, where the keyboard will be.
          await tester.scrollUntilVisible(
            find.byKey(Key(key)),
            60,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(Key(key)), warnIfMissed: false);
          await tester.pump();
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpAndSettle();

          final Rect field = tester.getRect(find.byKey(Key(key)));
          final Rect button = tester.getRect(
            find.byKey(const Key('search_show_masters_cta')),
          );
          expect(button.bottom, lessThanOrEqualTo(640 - 260));
          expect(field.bottom, lessThanOrEqualTo(button.top));
          expect(field.top, greaterThanOrEqualTo(0));
          expect(page.pixels, greaterThan(0));
        });
      }
    }
  });

  // Phase 785 D11 — «Від» / «До» and «₴» are inside the well, which takes the
  // tap as a whole.
  group('the whole price well takes the tap', () {
    const Key field = Key('search_price_min_field');
    const Key well = Key('search_price_min_field_well');

    for (final String where in <String>['«Від»', 'the edge']) {
      testWidgets('a tap on $where focuses the field; a second one with the '
          'keyboard hidden asks for it again', (tester) async {
        await _pumpScreen(tester);
        await tester.pumpAndSettle();
        final AppLocalizations l10n = await _uk();
        final Offset point = where == '«Від»'
            ? tester.getCenter(find.text(l10n.searchPriceMinFieldLabel))
            : tester.getTopLeft(find.byKey(well)) + const Offset(3, 20);

        await tester.tapAt(point);
        await tester.pumpAndSettle();
        expect(fieldHasFocus(tester, find.byKey(field)), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        tester.testTextInput.hide();
        await tester.tapAt(point);
        await tester.pumpAndSettle();

        expect(fieldHasFocus(tester, find.byKey(field)), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
      });
    }
  });

  group('a 5-digit price is fully visible in its field', () {
    for (final (double width, double scale) in <(double, double)>[
      (360, 1),
      (360, 1.3),
      (320, 1),
      (320, 1.3),
    ]) {
      testWidgets('$width dp, text size $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _pumpScreen(tester);
        tester.view.physicalSize = Size(width, 2400);
        await tester.pumpAndSettle();
        const Key key = Key('search_price_max_field');
        await tester.enterText(find.byKey(key), '20000');
        await tester.pumpAndSettle();

        final EditableText editable = tester.widget<EditableText>(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(EditableText),
          ),
        );
        final TextPainter painter = TextPainter(
          text: TextSpan(text: '20000', style: editable.style),
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.linear(scale),
        )..layout();
        addTearDown(painter.dispose);
        expect(
          tester.getSize(find.byKey(key)).width,
          greaterThanOrEqualTo(painter.width),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  // Phase 784 — the tightest phone: «Скинути фільтри» is shown as well.
  testWidgets('320 x 568, text size 1.3, keyboard and «Скинути фільтри»: no '
      'overflow, the link is below the typed field', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pumpScreen(tester);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    final Finder field = find.byKey(const Key('search_price_max_field'));
    await tester.scrollUntilVisible(
      field,
      60,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(field, warnIfMissed: false);
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.enterText(field, '900');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final Rect link = tester.getRect(
      find.byKey(const Key('search_clear_filters'), skipOffstage: false),
    );
    final Rect button = tester.getRect(
      find.byKey(const Key('search_show_masters_cta')),
    );
    expect(button.bottom, lessThanOrEqualTo(568 - 220));
    expect(link.top, greaterThanOrEqualTo(tester.getRect(field).bottom));
    expect(tester.getRect(field).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(field).bottom, lessThanOrEqualTo(button.top));
  });

  // Phase 778 D11. `enterText` with the whole number hides the fault, so every
  // value is entered digit by digit.
  group('typing a price never changes the other field (778 D11)', () {
    const Key minKey = Key('search_price_min_field');
    const Key maxKey = Key('search_price_max_field');

    String text(WidgetTester tester, Key key) =>
        tester.widget<TextField>(find.byKey(key)).controller!.text;

    /// The field's text after each keystroke of [value].
    List<String> keystrokes(String value) => <String>[
      for (int i = 1; i <= value.length; i++) value.substring(0, i),
    ];

    Future<void> digits(WidgetTester tester, Key key, String value) async {
      await tester.tap(find.byKey(key));
      for (final String so in keystrokes(value)) {
        await tester.enterText(find.byKey(key), so);
        await tester.pump();
      }
    }

    Future<void> leave(WidgetTester tester) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
    }

    for (final (Key fixed, Key typed, String kept, String value)
        in <(Key, Key, String, String)>[
          (minKey, maxKey, '1000', '1500'),
          (maxKey, minKey, '150', '1000'),
        ]) {
      testWidgets('after $kept, typing $value keeps $kept at every digit', (
        tester,
      ) async {
        await _pumpScreen(tester);
        await tester.pumpAndSettle();
        await digits(tester, fixed, kept);
        await tester.tap(find.byKey(typed));

        for (final String so in keystrokes(value)) {
          await tester.enterText(find.byKey(typed), so);
          await tester.pump();
          expect(text(tester, fixed), kept, reason: 'after «$so»');
          expect(text(tester, typed), so);
          final SearchFilters f = _filters(tester);
          expect(f.minPrice!, lessThanOrEqualTo(f.maxPrice!));
        }
      });
    }

    testWidgets('1000 then 150: swapped at once in the state, in the fields '
        'only after leaving both', (tester) async {
      await _pumpScreen(tester);
      await tester.pumpAndSettle();
      await digits(tester, minKey, '1000');
      await digits(tester, maxKey, '150');

      // Moving between the fields rewrites nothing.
      await tester.tap(find.byKey(minKey));
      await tester.pumpAndSettle();
      expect(text(tester, minKey), '1000');
      expect(text(tester, maxKey), '150');
      // The button searches from these at once.
      expect(_filters(tester).minPrice, 150);
      expect(_filters(tester).maxPrice, 1000);

      await leave(tester);

      expect(text(tester, minKey), '150');
      expect(text(tester, maxKey), '1000');
    });

    testWidgets('emptying «До» removes the upper limit only', (tester) async {
      await _pumpScreen(tester);
      await tester.pumpAndSettle();
      await digits(tester, minKey, '1000');
      await digits(tester, maxKey, '1500');

      await tester.enterText(find.byKey(maxKey), '');
      await tester.pump();

      expect(text(tester, minKey), '1000');
      expect(_filters(tester).minPrice, 1000);
      expect(_filters(tester).maxPrice, isNull);
    });

    testWidgets('the slider and the reset reach a focused field at once', (
      tester,
    ) async {
      await _pumpScreen(tester);
      await tester.pumpAndSettle();
      await digits(tester, minKey, '1000');

      tester
          .widget<RangeSlider>(find.byKey(const Key('search_price_slider')))
          .onChanged!(const RangeValues(500, 2000));
      await tester.pump();
      expect(text(tester, minKey), '500');
      expect(text(tester, maxKey), '2000');

      await tester.tap(find.byKey(const Key('search_clear_filters')));
      await tester.pumpAndSettle();
      expect(text(tester, minKey), '');
      expect(text(tester, maxKey), '');
    });
  });

  group('ClientSearchScreen — price field → state sync', () {
    testWidgets(
      'entering a MIN value drives the controller minPrice (field → state)',
      (tester) async {
        await _pumpScreen(tester);
        await tester.pumpAndSettle();

        // Precondition: no lower bound yet.
        expect(_filters(tester).minPrice, isNull);

        await tester.enterText(
          find.byKey(const Key('search_price_min_field')),
          '300',
        );
        await tester.pumpAndSettle();

        expect(_filters(tester).minPrice, 300);
        expect(
          _filters(tester).maxPrice,
          isNull,
          reason: 'a MIN-only entry must not invent an upper bound',
        );
      },
    );

    testWidgets(
      'MIN-only entry renders the «від X ₴» four-state readout branch',
      (tester) async {
        await _pumpScreen(tester);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('search_price_min_field')),
          '450',
        );
        await tester.pumpAndSettle();

        final AppLocalizations l10n = await _uk();
        expect(
          _readout(tester).data,
          l10n.searchPriceFrom(450),
          reason: 'min set + max null → «від X ₴» (the MIN-only branch)',
        );
      },
    );
  });

  group('ClientSearchScreen — empty field = unbounded', () {
    testWidgets(
      'clearing the MAX field text drops maxPrice back to null (readout → '
      '«будь-яка»)',
      (tester) async {
        await _pumpScreen(tester);
        await tester.pumpAndSettle();

        // Establish an upper bound first.
        await tester.enterText(
          find.byKey(const Key('search_price_max_field')),
          '800',
        );
        await tester.pumpAndSettle();
        expect(_filters(tester).maxPrice, 800);

        // Now clear it — empty field means "no upper bound".
        await tester.enterText(
          find.byKey(const Key('search_price_max_field')),
          '',
        );
        await tester.pumpAndSettle();

        expect(
          _filters(tester).maxPrice,
          isNull,
          reason: 'an empty MAX field is unbounded — maxPrice must clear',
        );
        final AppLocalizations l10n = await _uk();
        expect(_readout(tester).data, l10n.searchPriceAny);
      },
    );

    testWidgets('clearing the MIN field text drops minPrice back to null', (
      tester,
    ) async {
      await _pumpScreen(tester);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('search_price_min_field')),
        '350',
      );
      await tester.pumpAndSettle();
      expect(_filters(tester).minPrice, 350);

      await tester.enterText(
        find.byKey(const Key('search_price_min_field')),
        '',
      );
      await tester.pumpAndSettle();

      expect(
        _filters(tester).minPrice,
        isNull,
        reason: 'an empty MIN field is unbounded — minPrice must clear',
      );
    });
  });

  group('ClientSearchScreen — 5-digit price entry (cap raised 4 → 5)', () {
    testWidgets(
      'entering a 5-digit MAX value (12000) is accepted in FULL and drives '
      'maxPrice=12000 — under the old 4-char cap this truncated to «1200»',
      (tester) async {
        await _pumpScreen(tester);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('search_price_max_field')),
          '12000',
        );
        await tester.pumpAndSettle();

        // The field itself must retain all five digits (the raised
        // LengthLimitingTextInputFormatter(5) cap — a regression here would
        // truncate the visible text to "1200").
        final TextField maxField = tester.widget<TextField>(
          find.byKey(const Key('search_price_max_field')),
        );
        expect(
          maxField.controller!.text,
          '12000',
          reason: 'the 5-char length cap must keep all five digits on screen',
        );

        // And the parsed value flows into the controller as a finite 12000 max
        // (12000 < 20000 ceiling → not collapsed to null).
        expect(
          _filters(tester).maxPrice,
          12000,
          reason:
              'a full 5-digit entry drives the raised-ceiling finite max; the '
              'old 4-digit cap would have parsed only 1200',
        );
      },
    );
  });

  group('ClientSearchScreen — slider ↔ field reflection', () {
    testWidgets(
      'a MAX-field entry reflects back into the slider thumb position '
      '(state → slider) without disturbing the field text',
      (tester) async {
        await _pumpScreen(tester);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('search_price_max_field')),
          '1200',
        );
        await tester.pumpAndSettle();

        // The controller is the single source of truth that flows into the
        // slider thumbs: maxPrice 1200 (min null → left thumb pinned to 0).
        final RangeSlider slider = tester.widget<RangeSlider>(
          find.byKey(const Key('search_price_slider')),
        );
        expect(slider.values.start, 0, reason: 'no lower bound → left thumb 0');
        expect(
          slider.values.end,
          1200,
          reason: 'maxPrice flows into the right thumb position',
        );

        // The MAX field text is preserved (no caret-stomping rewrite loop).
        final TextField maxField = tester.widget<TextField>(
          find.byKey(const Key('search_price_max_field')),
        );
        expect(maxField.controller!.text, '1200');
      },
    );
  });

  group('ClientSearchScreen — price slider tick-mark regression', () {
    // Regression guard for the "................" bug: the price RangeSlider
    // painted a visible dot at every division. The fix hides the ticks via the
    // local SliderThemeData (radius 0 + transparent colours) while KEEPING
    // `divisions` so the 500-₴ snapping UX survives. This test asserts BOTH
    // halves so neither can silently regress: the dots can never return, and
    // the snapping can never be silently dropped by "just deleting divisions".
    testWidgets(
      'price slider hides the per-division tick dots yet keeps 500-₴ snapping',
      (tester) async {
        await _pumpScreen(tester);
        await tester.pumpAndSettle();

        final Finder sliderFinder = find.byKey(
          const Key('search_price_slider'),
        );

        // Half 1 — ticks hidden. Resolve the SliderThemeData actually applied
        // to the slider via its enclosing SliderTheme ancestor.
        final SliderTheme sliderTheme = tester.widget<SliderTheme>(
          find.ancestor(of: sliderFinder, matching: find.byType(SliderTheme)),
        );
        final SliderThemeData themeData = sliderTheme.data;

        expect(
          themeData.rangeTickMarkShape,
          isA<RoundRangeSliderTickMarkShape>(),
          reason: 'the tick-mark shape must be the round shape we zero out',
        );
        expect(
          (themeData.rangeTickMarkShape as RoundRangeSliderTickMarkShape)
              .tickMarkRadius,
          0,
          reason: 'a non-zero radius repaints the "................" dot row',
        );
        expect(
          themeData.activeTickMarkColor,
          Colors.transparent,
          reason: 'active tick colour must be transparent so no dot shows',
        );
        expect(
          themeData.inactiveTickMarkColor,
          Colors.transparent,
          reason: 'inactive tick colour must be transparent so no dot shows',
        );

        // Half 2 — snapping preserved. `divisions` must stay non-null and equal
        // the 40-step (500-₴) constant; dropping it would lose the snap UX.
        final RangeSlider slider = tester.widget<RangeSlider>(sliderFinder);
        expect(
          slider.divisions,
          isNotNull,
          reason:
              'divisions must remain set — the fix hides dots, not snapping',
        );
        expect(
          slider.divisions,
          kSearchPriceDivisions,
          reason: 'snapping stays at the 40-division (500-₴) step',
        );
      },
    );
  });
}
