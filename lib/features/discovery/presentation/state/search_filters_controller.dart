// Phase 13.3 — Пошук (Search) filters controller.
//
// Drives the existing pure-Dart [SearchFilters] model the discovery repository
// already understands. The Пошук screen reads this controller, mutates it as
// the user picks a city / service type / price ceiling, and the CTA forwards
// the assembled [SearchFilters] to the results screen via `context.push`
// `extra:`.
//
// keepAlive: selections must survive the `context.push` to the results screen
// and back (a fresh autoDispose provider would reset the moment the screen
// unmounts during the push). The controller `ref.watch(authProvider)`s so a
// fresh session (login after logout) rebuilds it back to `const SearchFilters()`
// — mirroring how every other keepAlive provider sheds stale per-user state on
// logout (auth_notifier.dart § "do NOT invalidate" note: watchers self-clear
// when the session flips). No manual logout eviction is needed here.
//
// Display labels (selected city name, selected category name) are NOT stored on
// [SearchFilters] — that model is the wire-facing filter set and carries only
// ids/slugs. The human-readable labels live in the sibling
// [SearchFilterLabels] provider so the row chrome can render «Львів» / «Манікюр»
// without polluting the request model.

import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../auth/domain/auth_session.dart';
import '../../../auth/domain/user.dart';
import '../../../auth/presentation/auth_notifier.dart';
import '../../../booking/application/pending_service_preselection_provider.dart';
import '../../../home/application/client_edit_profile_notifier.dart';
import '../../../location/domain/city_district.dart';
import '../../../location/domain/settlement.dart';
import '../../../location/state/location_providers.dart';
import '../../../../shared/formatters/api_date.dart' show dateOnly;
import '../../domain/search_filters.dart';
import '../../domain/search_suggestion.dart';

part 'search_filters_controller.g.dart';

/// Price ceiling at/above which the «до N ₴» readout collapses to "будь-яка"
/// (any) and [SearchFilters.maxPrice] is cleared (no upper bound sent).
const double kSearchPriceCeiling = 20000;

/// The price slider's discrete step count (0 → 20000 in 500-₴ increments).
const int kSearchPriceDivisions = 40;

/// What a pair of price limits means: a pair in the wrong order is swapped
/// (phase 778 D11: 1000 and 150 are «150 to 1000»), then `min <= 0` and
/// `max >= kSearchPriceCeiling` mean no limit.
({double? min, double? max}) normalizedPriceRange(double? min, double? max) {
  final bool inverted = min != null && max != null && min > max;
  final double? low = inverted ? max : min;
  final double? high = inverted ? min : max;
  return (
    min: low == null || low <= 0 ? null : low.clamp(0.0, kSearchPriceCeiling),
    max: high == null || high >= kSearchPriceCeiling
        ? null
        : high.clamp(0.0, kSearchPriceCeiling),
  );
}

/// Human-readable display labels for the current [SearchFilters] selection.
///
/// Kept OUT of [SearchFilters] (the wire model holds ids/slugs only). Both
/// fields are null when nothing is selected, so the row chrome falls back to its
/// placeholder.
@immutable
class SearchFilterLabels {
  const SearchFilterLabels({
    this.cityName,
    this.citySettlement,
    this.cityHasDistricts = false,
    this.districtName,
    this.categoryName,
  });

  /// Display name of the selected settlement, as the picker composed it
  /// («Львів, Львівська»), or null.
  ///
  /// Phase 346 — `oblastName` that used to sit above this is GONE with the
  /// region step. The oblast has not disappeared from the UI: it is INSIDE this
  /// label, which is exactly how a user tells two «Іванівка» apart.
  final String? cityName;

  /// The profile's SAVED settlement, set ONLY by the profile prefill
  /// ([SearchFiltersController.prefillFromProfileIfNeeded]), which runs in a
  /// notifier with no `AppLocalizations` to compose a label with. The filters
  /// screen composes it with `savedSettlementLabel` — the same function every
  /// settlement seed uses — and falls back to [cityName] (the bare name) when
  /// that yields nothing.
  ///
  /// `null` whenever [cityName] came from anywhere else (a pick in Search, a
  /// profile-location save): those labels are already composed. Every writer
  /// of [cityName] rewrites this too, so the two can never disagree.
  final Settlement? citySettlement;

  /// Whether the selected settlement subdivides into districts. Drives the
  /// District row's enabled/disabled state on the filters screen: when false
  /// (or nothing is chosen) the row is disabled and the app never issues a
  /// districts request. UI-only — never sent on the wire.
  ///
  /// Phase 346 — no longer mirrors `City.hasDistricts` (the settlement search
  /// response carries no such flag); the filters screen sets it from the same
  /// `districtsOf` read the address screens use.
  final bool cityHasDistricts;

  /// Display name of the selected district (e.g. «Франківський»), or null when
  /// the city has no districts or the (optional) district step was skipped.
  final String? districtName;

  /// Display name of the selected service category (e.g. «Манікюр»), or null.
  final String? categoryName;

  SearchFilterLabels copyWith({
    String? Function()? cityName,
    Settlement? Function()? citySettlement,
    bool? cityHasDistricts,
    String? Function()? districtName,
    String? Function()? categoryName,
  }) {
    return SearchFilterLabels(
      cityName: cityName != null ? cityName() : this.cityName,
      citySettlement: citySettlement != null
          ? citySettlement()
          : this.citySettlement,
      cityHasDistricts: cityHasDistricts ?? this.cityHasDistricts,
      districtName: districtName != null ? districtName() : this.districtName,
      categoryName: categoryName != null ? categoryName() : this.categoryName,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchFilterLabels &&
          other.cityName == cityName &&
          other.citySettlement == citySettlement &&
          other.cityHasDistricts == cityHasDistricts &&
          other.districtName == districtName &&
          other.categoryName == categoryName;

  @override
  int get hashCode => Object.hash(
    cityName,
    citySettlement,
    cityHasDistricts,
    districtName,
    categoryName,
  );
}

/// Holds the display labels for the active [SearchFilters] selection.
///
/// keepAlive + auth-watched for the same reasons as [SearchFiltersController]:
/// labels survive the push to results and reset on a fresh session.
@Riverpod(keepAlive: true)
class SearchFilterLabelsController extends _$SearchFilterLabelsController {
  @override
  SearchFilterLabels build() {
    // Reset to empty labels whenever the session IDENTITY changes (logout →
    // login, or a different user). Narrowed with `.select` to the settled user
    // id so a same-user session emission — e.g. `refreshUser()` after a
    // name/phone edit rebuilds the `Authenticated` value — does NOT re-run
    // `build()` and wipe the prefilled locality labels. A genuine account swap
    // (id → null → new id) still re-runs this and clears the labels, so no
    // label leaks between accounts.
    ref.watch(
      authProvider.select((AsyncValue<AuthSession> s) {
        final AuthSession? v = s.value;
        return v is Authenticated ? v.user.id : null;
      }),
    );
    return const SearchFilterLabels();
  }

  /// Sets (or clears, when [name] is null) the selected-city display label.
  ///
  /// Clearing the city name also resets [SearchFilterLabels.cityHasDistricts] to
  /// false (no city → no districts), so the District row falls back to disabled.
  void setCityName(String? name) => state = state.copyWith(
    cityName: () => name,
    citySettlement: () => null,
    cityHasDistricts: name == null ? false : state.cityHasDistricts,
  );

  /// Records whether the selected city subdivides into districts (drives the
  /// District row's enabled state on the filters screen).
  void setCityHasDistricts(bool hasDistricts) =>
      state = state.copyWith(cityHasDistricts: hasDistricts);

  /// Sets (or clears, when [name] is null) the selected-district display label.
  void setDistrictName(String? name) =>
      state = state.copyWith(districtName: () => name);

  /// Sets (or clears, when [name] is null) the selected-category display label.
  void setCategoryName(String? name) =>
      state = state.copyWith(categoryName: () => name);

  /// Sets the whole locality slice (settlement, `cityHasDistricts`, district)
  /// in a SINGLE `copyWith` — one state emission instead of the up-to-four
  /// separate emissions from calling [setCityName]/[setCityHasDistricts]/
  /// [setDistrictName] back to back.
  ///
  /// For call sites that always replace the entire locality atomically —
  /// [SearchFiltersController.prefillFromProfileIfNeeded]'s two branches and
  /// [SearchFiltersController.applyProfileLocationSave] — this cuts a
  /// 4-rebuild cascade on `_LocationSection` (`search_filters_screen.dart`,
  /// which `ref.watch`es this controller unqualified, no `.select`) down to
  /// one. `categoryName` is deliberately not a parameter here: none of the
  /// three locality-writing call sites touch it, so it is left untouched.
  ///
  /// The individual setters remain for call sites that mutate a single field
  /// in isolation — e.g. the cascade picker taps in `search_filters_screen
  /// .dart`, which set one level of the locality at a time as the user
  /// interacts with a single dropdown.
  ///
  /// [citySettlement] is passed ONLY by the profile prefill — see
  /// [SearchFilterLabels.citySettlement].
  void setLocality({
    String? cityName,
    Settlement? citySettlement,
    bool cityHasDistricts = false,
    String? districtName,
  }) {
    state = state.copyWith(
      cityName: () => cityName,
      citySettlement: () => citySettlement,
      cityHasDistricts: cityHasDistricts,
      districtName: () => districtName,
    );
  }

  /// Clears all labels (paired with [SearchFiltersController.reset]).
  void reset() => state = const SearchFilterLabels();
}

/// The RAW free-text term the user has typed, normalised but NOT gated on
/// [kSearchMinQueryLength] — `''` when the box is empty.
///
/// Exists because [SearchFilters.query] deliberately cannot hold a below-minimum
/// term: that field is the wire model, and its "null, or something the backend
/// will honour" invariant is load-bearing for `SearchRepository`. A 1–2
/// character term therefore has nowhere to live on the filter set, yet the
/// filters screen needs to observe it in three places:
///
///   1. the «Показати майстрів» CTA, which must be BLOCKED while the box holds a
///      sub-minimum term (a user must not be able to reach results with one —
///      this gate is also what guarantees the results screen never receives a
///      below-minimum term, so it needs no blocked state of its own);
///   2. the «Скинути фільтри» link, which must stay offered while the box holds
///      text the user may want gone, even though the applied query is null;
///   3. the text box itself on a pop back from the results screen — the chip
///      there clears the query through this same funnel, so the box must come
///      back empty to match.
///
/// Written by exactly one place — [SearchFiltersController.setQuery] — so the
/// draft and the applied query can never disagree about the same keystroke.
///
/// keepAlive + auth-watched for the same reasons as [SearchFiltersController]:
/// the draft must survive the `context.push` to the results screen and back, and
/// must not leak across a session change.
@Riverpod(keepAlive: true)
class SearchQueryDraftController extends _$SearchQueryDraftController {
  @override
  String build() {
    // Same per-user self-clear as the sibling controllers: narrowed with
    // `.select` to the settled user id so a same-user session emission (e.g.
    // `refreshUser()` after a profile edit) does NOT re-run `build()` and wipe
    // the term the user is mid-way through typing.
    ref.watch(
      authProvider.select((AsyncValue<AuthSession> s) {
        final AuthSession? v = s.value;
        return v is Authenticated ? v.user.id : null;
      }),
    );
    return '';
  }

  /// Records the normalised raw term (`''` clears it).
  ///
  /// Not named `set` — that is a Dart setter keyword and cannot be a method
  /// name. Idempotent writes are dropped so a keystroke that normalises to the
  /// same term (a trailing space, a stripped control character) does not emit
  /// and rebuild every watcher.
  void setDraft(String raw) {
    if (raw == state) return;
    state = raw;
  }
}

/// The Пошук screen's filter state — IS a [SearchFilters]. The screen watches
/// this and the CTA forwards `state` to the results screen.
@Riverpod(keepAlive: true)
class SearchFiltersController extends _$SearchFiltersController {
  /// Set ONLY by the user-driven locality mutators ([selectSettlement] /
  /// [selectDistrict]) — never by [prefillFromProfileIfNeeded]
  /// itself. Once true, the PASSIVE profile-derived seed
  /// ([prefillFromProfileIfNeeded]) is abandoned for the rest of the session:
  /// a genuine manual pick (including a manual *clear*) made through Search's
  /// own picker must never be silently reverted by a later passive reseed.
  ///
  /// This flag guards [prefillFromProfileIfNeeded] ONLY. It is deliberately
  /// NOT consulted by [applyProfileLocationSave] — see that method's doc for
  /// why an explicit profile-location save is a different, higher-priority
  /// intent than idly browsing a different city in Search, and must never be
  /// silently dropped because this flag happens to be set. (This conflation
  /// — one flag guarding two semantically different callers — was the exact
  /// root cause of a bug patched four times before the two methods were
  /// split: see [applyProfileLocationSave]'s doc for the incident history.)
  ///
  /// Re-armed (cleared) in [build] on a session flip, same as every other
  /// per-session guard on this notifier.
  bool _userTouchedLocality = false;

  /// Identity of the locality [prefillFromProfileIfNeeded] last auto-seeded
  /// from [clientEditProfileProvider] (all `null` when nothing has been seeded
  /// yet, or the profile currently has no saved locality).
  ///
  /// Replaces the old one-shot latch: instead of seeding at most once per
  /// session, [prefillFromProfileIfNeeded] now re-reads the profile on EVERY
  /// call (cheap — [clientEditProfileProvider] is a cached keepAlive future
  /// and only actually refetches after an edit-screen `ref.invalidate`) and
  /// compares the profile's current locality against these fields. A mismatch
  /// means the saved profile locality changed since the last seed (e.g. the
  /// user edited it on `ClientLocationEditScreen`), so the filter is
  /// re-seeded to match; an identical value is a no-op, avoiding redundant
  /// taxonomy lookups + state churn on every screen re-entry.
  String? _lastSeededCityId;
  String? _lastSeededDistrictId;

  @override
  SearchFilters build() {
    // Reset to an empty filter set whenever the session IDENTITY changes
    // (logout → login, or a different user) — the same self-clearing pattern
    // every keepAlive per-user provider uses. Without this, one user's last
    // search would leak to the next login.
    //
    // Narrowed with `.select` to the settled user id so a same-user session
    // emission does NOT re-run `build()`. `refreshUser()` (after a name/phone
    // edit) emits a NEW `Authenticated` value for the SAME user; watching the
    // whole provider would re-run this, reset `state` to `const SearchFilters()`
    // and re-arm the seed guards below — wiping the locality prefilled by
    // `prefillFromProfileIfNeeded` (which only re-seeds from the Пошук screen's
    // one-shot `initState`, and the shell keeps that screen mounted, so it
    // never re-seeds). Keying the reset off the user id alone keeps the seeded
    // locality + guards alive across a name edit, while a genuine account swap
    // (id → null → new id) still re-runs this and clears the filters.
    ref.watch(
      authProvider.select((AsyncValue<AuthSession> s) {
        final AuthSession? v = s.value;
        return v is Authenticated ? v.user.id : null;
      }),
    );
    // Re-arm the profile-seed tracking for the (possibly new) session.
    _userTouchedLocality = false;
    _lastSeededCityId = null;
    _lastSeededDistrictId = null;
    return const SearchFilters();
  }

  /// PASSIVE / TRANSIENT-scoped intent: "let me see the locality my profile
  /// already has on file, unless I've already told Search something else this
  /// session." Pre-fills the locality filter (settlement + district) from
  /// the signed-in CLIENT's saved profile location — kept in sync with the
  /// profile across the WHOLE session, and NEVER over a manual change.
  ///
  /// Called ONLY from `_ClientSearchScreenState.initState()` (the Search
  /// screen's own one-shot re-entry path) — see
  /// `lib/features/discovery/presentation/search_filters_screen.dart` (and its
  /// picker taps/clears at lines 134, 167, 196, 206, 216, 226, which drive
  /// [selectSettlement]/[selectDistrict] and therefore
  /// [_userTouchedLocality]).
  ///
  /// This is the "let me browse a different city right now" half of the
  /// locality-seeding story. For the DURABLE, profile-scoped "I am saving a
  /// new home address" half — which must always win, even after a manual
  /// Search pick — see [applyProfileLocationSave] instead. Do NOT relax the
  /// [_userTouchedLocality] guard below to make this method double as the
  /// authoritative path; that reuse (commit `5a0327a0`) is the documented root
  /// cause this split exists to prevent from recurring.
  ///
  /// Designed around the keepAlive seamless-reload footgun: this controller
  /// never `ref.watch`es [clientEditProfileProvider] (a watch would re-run
  /// `build()` on every profile emission and clobber the user's edits).
  /// Instead the profile is read (off the widget lifecycle) on every call,
  /// behind two guards:
  ///   1. [_userTouchedLocality] — once the user has manually picked (or
  ///      cleared) a locality via [selectSettlement]/[selectDistrict],
  ///      the seed is abandoned for the rest of the session (re-checked again
  ///      AFTER each async resolve, in case the user picks while the taxonomy
  ///      is loading);
  ///   2. [_lastSeededCityId]/[_lastSeededDistrictId] — if
  ///      the profile's current locality is identical to what was last seeded,
  ///      the call is a no-op (nothing changed).
  ///
  /// When the profile has no saved location, any previously-seeded locality is
  /// cleared to match (the user removed their saved address); when any taxonomy
  /// lookup fails, the filter is left as-is.
  ///
  /// Labels (incl. `cityHasDistricts`, resolved from the taxonomy — never
  /// hardcoded) are seeded on the sibling [searchFilterLabelsControllerProvider]
  /// so the locality chips show the saved names and the District row gates
  /// correctly. Mirrors `ClientLocationEditScreen._prePopulateLocality`.
  Future<void> prefillFromProfileIfNeeded() async {
    // A genuine user pick (or clear) always wins — never re-read the profile
    // once the user has manually driven the locality this session.
    if (_userTouchedLocality) return;

    try {
      final User user = await ref.read(clientEditProfileProvider.future);
      // The user may have picked a locality WHILE the (cached, but still
      // async) profile future was resolving — their choice wins.
      if (_userTouchedLocality) return;

      final String? cityId = user.cityId;
      final String? districtId = user.districtId;

      // No-op: the profile's locality is identical to what we last seeded
      // (including "both empty" on the very first call).
      if (cityId == _lastSeededCityId && districtId == _lastSeededDistrictId) {
        return;
      }

      // No saved location (any more) -> clear whatever was previously seeded,
      // matching the profile.
      if (cityId == null) {
        _lastSeededCityId = null;
        _lastSeededDistrictId = null;
        state = state.copyWith(cityId: null, districtId: null);
        ref
            .read(searchFilterLabelsControllerProvider.notifier)
            .setLocality(cityName: null, districtName: null);
        return;
      }

      // Phase 346 — the settlement LABEL needs no taxonomy resolution at all:
      // `/users/me` already carries it denormalised as `cityName`. That deletes
      // the eager oblast + cities-for-oblast pair this prefill used to issue on
      // first open (mobile-backlog LOW, `search_filters_controller.dart:222,231,
      // 241` — "eagerly fetches up to 4 endpoints"). What is left is the ONE
      // districts read, and only when the profile actually has a district to
      // label; a client with no district (the overwhelming majority, since 17
      // settlements of 25 698 subdivide) now issues NOTHING beyond the profile
      // read it already needed.
      CityDistrict? matchedDistrict;
      List<CityDistrict> districts = const <CityDistrict>[];
      if (districtId != null) {
        districts = await ref.read(districtListProvider(cityId).future);
        if (_userTouchedLocality) return;
        for (final CityDistrict d in districts) {
          if (d.id == districtId) {
            matchedDistrict = d;
            break;
          }
        }
      }

      // Final re-check of the anti-clobber guard: if the user picked (or
      // cleared) a locality while the districts were loading, their choice wins
      // — abandon the seed.
      if (_userTouchedLocality) return;

      // Record what we are about to seed ...
      _lastSeededCityId = cityId;
      _lastSeededDistrictId = matchedDistrict?.id;
      // ... and commit the filter ids ...
      state = state.copyWith(cityId: cityId, districtId: matchedDistrict?.id);
      // ... and the display labels. `cityHasDistricts` is true whenever the
      // districts read returned anything; when it was skipped (no saved
      // district) the row stays gated until the user picks a settlement, which
      // is the same state a client with no district has always seen.
      ref
          .read(searchFilterLabelsControllerProvider.notifier)
          .setLocality(
            cityName: user.cityName,
            // Composed on the filters screen («м. Львів, Львівська обл.») —
            // this notifier has no localisations.
            citySettlement: user.savedSettlement,
            cityHasDistricts: districts.isNotEmpty,
            districtName: matchedDistrict?.name,
          );
    } catch (e, st) {
      // Graceful: a failed resolve leaves the locality filter as-is (nothing
      // was recorded as seeded), so the NEXT call — e.g. the next time the
      // Пошук screen opens — retries automatically instead of getting stuck.
      if (kDebugMode) {
        // Log only the error's runtime type — never the raw error object, whose
        // toString() can embed PII (e.g. a DioException carrying the /users/me
        // request/response: email, phone, saved locality). MS5/MS14 hygiene.
        log(
          'search locality prefill failed (${e.runtimeType}) — filter left empty',
          name: 'feature.discovery.search',
          level: 800,
          stackTrace: st,
        );
      }
    }
  }

  /// AUTHORITATIVE / DURABLE-scoped intent: "I just saved a new home address —
  /// make Search reflect it, full stop." Unconditionally commits a
  /// just-saved profile locality onto the Search filter, clearing whatever
  /// locality state (manual or seeded) was there before.
  ///
  /// Called ONLY from `ClientLocationEditScreen._save()` (see
  /// `lib/features/home/presentation/client_location_edit_screen.dart`, right
  /// after its `PATCH /users/me` at lines 285-293 succeeds and the call site
  /// at lines 318-320). Do NOT call this from anywhere else, and do NOT
  /// collapse it back into [prefillFromProfileIfNeeded] behind a boolean
  /// parameter (e.g. `force`/`bypassUserTouched`) — that is precisely the
  /// pattern that caused this bug:
  ///
  ///   - [_userTouchedLocality] originally conflated two different intents: a
  ///     TRANSIENT "let me browse a different city right now" (set by
  ///     [selectSettlement]/[selectDistrict], driven only from
  ///     Search's own picker) and a DURABLE "I am saving a new home address"
  ///     (an explicit profile edit).
  ///   - Commit `5a0327a0` wired `ClientLocationEditScreen._save` to call
  ///     [prefillFromProfileIfNeeded] — the guarded, passive method — with no
  ///     bypass. Once a user had EVER tapped the Search locality picker in a
  ///     session, [_userTouchedLocality] stayed permanently true, so every
  ///     subsequent profile-location save silently no-op'd on Search:
  ///     deterministic, but only under that precondition, which is why it
  ///     read as an intermittent bug and was patched (incompletely) four
  ///     times before this split.
  ///
  /// Two separately-named entry points — rather than one method plus a
  /// boolean — make the wrong call impossible to write by accident: a future
  /// caller has to explicitly reach for the "apply a profile save" method by
  /// name, not flip a flag on the "passive prefill" one.
  ///
  /// No async taxonomy re-resolution is needed here (unlike
  /// [prefillFromProfileIfNeeded]): the caller already holds everything it just
  /// saved — the settlement id, the label its own picker composed, and the
  /// resolved [CityDistrict] — so this method writes them straight through,
  /// both to [state] and to the sibling
  /// [searchFilterLabelsControllerProvider] display labels.
  ///
  /// Phase 346 — the parameters were `Oblast`/`City`/`CityDistrict` objects the
  /// caller got from the cascade. The cascade is gone and the settlement picker
  /// emits an id only (D3), so the id and its display label arrive separately.
  void applyProfileLocationSave({
    required String? cityId,
    required String? cityName,
    required CityDistrict? district,
    bool cityHasDistricts = false,
  }) {
    // Guard reset ALWAYS runs first, unconditionally — even when the
    // short-circuit below skips the state/label writes. This clear is the
    // entire point of this method (see the incident history above); it must
    // never be reachable-but-skipped by an early return.
    _userTouchedLocality = false;
    final bool unchanged =
        state.cityId == cityId && state.districtId == district?.id;
    _lastSeededCityId = cityId;
    _lastSeededDistrictId = district?.id;

    // Short-circuit: the just-saved locality is identical to what's already
    // applied (the user opened the location editor and saved without
    // changing anything) — skip the redundant `state` write and label
    // emissions. Safe because ids and labels are ALWAYS written together on
    // every commit path through this notifier (this method and
    // [prefillFromProfileIfNeeded]), so matching ids imply matching labels
    // already on screen; nothing above this comment is skipped.
    if (unchanged) return;

    state = state.copyWith(cityId: cityId, districtId: district?.id);
    ref
        .read(searchFilterLabelsControllerProvider.notifier)
        .setLocality(
          cityName: cityName,
          cityHasDistricts: cityHasDistricts,
          districtName: district?.name,
        );
  }

  /// Every character the backend's `^[^\p{Cntrl}]*$` guard rejects — Java's
  /// `\p{Cntrl}` verbatim (ASCII C0 plus DEL). Identical to the pattern
  /// `SearchQueryField`'s input formatter denies at the keyboard; repeated here
  /// because the funnel cannot assume its caller is that widget.
  static final RegExp _controlCharacters = RegExp(r'[\x00-\x1F\x7F]');

  /// Normalises a raw term into a value the backend will accept verbatim.
  ///
  /// Three passes, in order:
  ///   1. control characters removed (backend `^[^\p{Cntrl}]*$`);
  ///   2. trimmed — AFTER the strip, so a leading control character that was
  ///      shielding whitespace from `trim()` cannot leave a stray space behind;
  ///   3. capped at [kSearchMaxQueryLength] **UTF-16 code units** (backend
  ///      `@Size(max = 100)`), then trimmed once more in case the cut exposed a
  ///      trailing space.
  ///
  /// The unit in pass 3 is the whole point. `SearchQueryField`'s `maxLength`
  /// truncates by GRAPHEME CLUSTER, so 51 astral-plane emoji — or 51 base +
  /// combining-mark pairs — measure 51 graphemes but 102 code units: they clear
  /// the widget's cap and then fail the backend's, producing exactly the hard
  /// 400 whose Retry button can only re-issue the identical doomed request.
  /// Dart's `String.length` counts UTF-16 code units, precisely as Java's
  /// `String.length()` does, so the comparison below is made in the same unit
  /// the server validates.
  ///
  /// Truncation walks whole RUNES (code points) instead of calling `substring`,
  /// so the cut can never bisect a surrogate pair into a lone invalid surrogate.
  static String _normalizeQuery(String raw) {
    final String cleaned = raw.replaceAll(_controlCharacters, '').trim();
    if (cleaned.length <= kSearchMaxQueryLength) return cleaned;

    final StringBuffer capped = StringBuffer();
    int units = 0;
    for (final int rune in cleaned.runes) {
      final String character = String.fromCharCode(rune);
      if (units + character.length > kSearchMaxQueryLength) break;
      capped.write(character);
      units += character.length;
    }
    return capped.toString().trim();
  }

  /// Sets the APPLIED free-text name / service query, and reports what happened.
  ///
  /// The raw term is first put through [_normalizeQuery] — control characters
  /// stripped, trimmed, capped at [kSearchMaxQueryLength] UTF-16 code units — so
  /// BOTH backend bounds are enforced here, at the single funnel, rather than at
  /// one leaf widget's `TextField` configuration. `SearchQueryField`'s
  /// `maxLength` and input formatters stay in place as the first line of defence
  /// (they give the user immediate feedback while typing); this is the
  /// correctness backstop that every other caller — a recent-searches chip,
  /// voice input, a seeded `extra`, a test — inherits for free.
  ///
  /// The normalised term is ALWAYS mirrored onto the sibling
  /// [searchQueryDraftControllerProvider], whatever the outcome. That draft — not
  /// [SearchFilters.query] — is the observable "what the user typed", and it is
  /// what survives the filters ↔ results round trip. Keeping it here means every
  /// caller of this one funnel gets the cross-screen sync for free.
  ///
  /// Then three cases, in order, decided on the NORMALISED term:
  ///   • null / blank → [SearchQueryOutcome.cleared]. `query` becomes null and
  ///     the `q` param is omitted. NOT an error: a filters-only search is
  ///     legitimate, so the UI must show no error line and no block.
  ///   • 1 … [kSearchMinQueryLength] - 1 characters →
  ///     [SearchQueryOutcome.belowMinimum]. `query` is **cleared**, NOT held.
  ///     This is the whole point of the contract: the backend does not honour a
  ///     below-minimum `q` (it answers with an empty page plus a "type at least
  ///     3 characters" message), so the term cannot be promoted — but leaving
  ///     the PREVIOUS term applied is worse than useless. It leaves a result set
  ///     and an applied-query chip on screen for a term the user has already
  ///     shortened, with no signal that anything was rejected (the original
  ///     defect: a bare `return`). Clearing plus a distinguishable outcome lets
  ///     every host surface a real, blocking error state.
  ///   • [kSearchMinQueryLength] or more characters → [SearchQueryOutcome
  ///     .applied].
  ///
  /// [SearchFilters.query] is consequently ALWAYS wire-ready: null, or a term
  /// the backend will actually act on — long enough to be honoured, short enough
  /// to satisfy `@Size(max = 100)`, and free of the control characters
  /// `^[^\p{Cntrl}]*$` rejects. The below-minimum term is observable, but only
  /// through the draft — it never touches the wire model.
  SearchQueryOutcome setQuery(String? query) {
    final String normalized = _normalizeQuery(query ?? '');
    // Mirror the draft first, so a host reacting to the outcome (or to the
    // filter-state emission below) already sees the matching raw term.
    ref.read(searchQueryDraftControllerProvider.notifier).setDraft(normalized);

    if (normalized.isEmpty) {
      state = state.copyWith(query: null);
      return SearchQueryOutcome.cleared;
    }
    if (normalized.length < kSearchMinQueryLength) {
      // Below the backend minimum: drop the applied query rather than holding
      // it. Holding is what silently swallowed the keystroke and left stale
      // results + a stale chip behind the user's shortened term.
      state = state.copyWith(query: null);
      return SearchQueryOutcome.belowMinimum;
    }
    state = state.copyWith(query: normalized);
    return SearchQueryOutcome.applied;
  }

  // ---------------------------------------------------------------------------
  // Phase 761 — changes made from the results header.
  // ---------------------------------------------------------------------------

  /// Text typed on the results page but not searched yet: only the draft moves
  /// (it drives the suggestions and the filters screen's box); [state] keeps the
  /// applied query until a submit (D4).
  void editQueryDraft(String raw) => ref
      .read(searchQueryDraftControllerProvider.notifier)
      .setDraft(_normalizeQuery(raw));

  /// Puts [searched] back into the draft when the results page is left with a
  /// text too short to search (phase 778 D10). Only while the draft is still
  /// [typed]: a sign-out in the same step has emptied it, and nothing of the
  /// old account may come back.
  void revertQueryDraft({required String typed, required String searched}) {
    if (!ref.mounted) return;
    if (ref.read(searchQueryDraftControllerProvider) != typed) return;
    editQueryDraft(searched);
  }

  /// Applies an unsubmitted draft when the results page is left, so the filters
  /// screen never shows one term and searches another.
  void commitQueryDraft() {
    if (!ref.mounted) return;
    setQuery(ref.read(searchQueryDraftControllerProvider));
  }

  /// Removing the category takes its services along, as the filters screen does.
  void removeCategory() => _clearCategorySelection();

  /// Writes a whole place (ids and labels) picked on the results page; all null
  /// searches everywhere. Same funnel as the filters screen's pickers.
  void applyPlace({
    String? cityId,
    String? cityName,
    Settlement? citySettlement,
    bool cityHasDistricts = false,
    String? districtId,
    String? districtName,
  }) {
    selectSettlement(cityId: cityId);
    if (districtId != null) selectDistrict(districtId: districtId);
    ref
        .read(searchFilterLabelsControllerProvider.notifier)
        .setLocality(
          cityName: cityName,
          citySettlement: citySettlement,
          cityHasDistricts: cityHasDistricts,
          districtName: districtName,
        );
  }

  // ── Phase 762 «Коли?» ────────────────────────────────────────────────────

  /// Chooses the days [from]…[to] (Kyiv date tokens; one day when equal).
  void setDates(DateTime from, DateTime to) {
    state = state.copyWith(dateFrom: dateOnly(from), dateTo: dateOnly(to));
  }

  void clearDates() {
    state = state.copyWith(dateFrom: null, dateTo: null);
  }

  /// D7 — removes a past period and moves a begun one to [today].
  void normalizeDates(DateTime today) {
    final SearchFilters next = state.withDatesFrom(today);
    if (next != state) state = next;
  }

  /// D7 — the server refused [from]…[to]. Drops them and announces it on
  /// [searchDateExpiredProvider]; `false` when other days are chosen by now.
  /// No "only once" guard (D13): the search left behind has no date.
  bool dropRejectedDates(DateTime from, DateTime to) {
    if (state.dateFrom != from || state.dateTo != to) return false;
    clearDates();
    ref.read(searchDateExpiredProvider.notifier).raise();
    return true;
  }

  /// Sets the result ordering. Re-keys the results provider on the results
  /// screen so a fresh page-0 fetch runs with the new `sort`.
  void setSort(SearchSort sort) {
    state = state.copyWith(sort: sort);
  }

  /// Selects (or clears) the settlement — the ONE locality step since Phase
  /// 346. Pass `cityId: null` for a nationwide search.
  ///
  /// The district is ALWAYS cleared, on a set as well as on a clear: a
  /// `CityDistrict` belongs to exactly one settlement, so carrying one across a
  /// settlement change would scope the search by a district that is not inside
  /// the settlement being searched. (The retired [selectCity] cleared it only
  /// on the null branch, which was safe ONLY because the cascade physically
  /// could not offer a city outside the chosen oblast; with a flat autocomplete
  /// the next pick can be anywhere in Ukraine.)
  ///
  /// A user-driven mutator: marks [_userTouchedLocality] so
  /// [prefillFromProfileIfNeeded] never overwrites this choice again this
  /// session, even a deliberate clear.
  void selectSettlement({required String? cityId}) {
    _userTouchedLocality = true;
    state = state.copyWith(cityId: cityId, districtId: null);
  }

  /// Selects (or clears) the district — the optional third cascade level. Pass
  /// `districtId: null` to clear / skip it.
  ///
  /// A district is only meaningful alongside a settlement: setting a non-null
  /// district while none is selected is dropped (the locality integrity
  /// invariant). The screen always picks a settlement first, so this guard only
  /// ever matters for a stray/out-of-order call.
  ///
  /// A user-driven mutator: marks [_userTouchedLocality] so
  /// [prefillFromProfileIfNeeded] never overwrites this choice again this
  /// session, even a deliberate clear. Marked even on the dropped/no-op path
  /// above — a stray call is still a signal the caller is UI-driven, not the
  /// seed path.
  void selectDistrict({required String? districtId}) {
    _userTouchedLocality = true;
    if (districtId != null && state.cityId == null) return;
    state = state.copyWith(districtId: districtId);
  }

  /// Single-select toggle for the category rail (Variant A) / legacy grid.
  /// Selecting a new tile replaces the prior category; tapping the
  /// already-selected tile clears it.
  void toggleServiceType(String categoryKey) {
    state = state.copyWith(
      categoryKey: state.categoryKey == categoryKey ? null : categoryKey,
    );
  }

  /// Sets the upper price bound (the MAX field / right slider thumb).
  ///
  /// A value at/above [kSearchPriceCeiling] (or null) means "будь-яка" (no upper
  /// bound) — [SearchFilters.maxPrice] is cleared. Otherwise the value is clamped
  /// to `[0, kSearchPriceCeiling]`.
  ///
  /// `min <= max` is enforced at this boundary: lowering the ceiling below the
  /// current lower bound pulls the lower bound down with it, so the UI can never
  /// emit an inverted pair the backend would reject with a 400.
  void setMaxPrice(double? maxPrice) {
    final double? nextMax =
        (maxPrice == null || maxPrice >= kSearchPriceCeiling)
        ? null
        : maxPrice.clamp(0.0, kSearchPriceCeiling);

    // Pull the lower bound down if the new ceiling drops below it (only possible
    // when a finite ceiling is set; a cleared ceiling is "no upper bound").
    double? nextMin = state.minPrice;
    if (nextMax != null && nextMin != null && nextMin > nextMax) {
      nextMin = nextMax;
    }

    state = state.copyWith(minPrice: nextMin, maxPrice: nextMax);
  }

  /// Sets the lower price bound (the MIN field / left slider thumb).
  ///
  /// A value `<= 0` (or null) means "no lower bound" — [SearchFilters.minPrice]
  /// is cleared. Otherwise the value is clamped to `[0, kSearchPriceCeiling]`.
  ///
  /// `min <= max` is enforced at this boundary: raising the floor above the
  /// current ceiling pushes the ceiling up with it, so the pair stays valid.
  void setMinPrice(double? minPrice) {
    final double? nextMin = (minPrice == null || minPrice <= 0)
        ? null
        : minPrice.clamp(0.0, kSearchPriceCeiling);

    // Push the ceiling up if the new floor rises above it. A null ceiling means
    // "no upper bound" (already >= any floor), so it needs no adjustment.
    double? nextMax = state.maxPrice;
    if (nextMin != null && nextMax != null && nextMin > nextMax) {
      nextMax = nextMin >= kSearchPriceCeiling ? null : nextMin;
    }

    state = state.copyWith(minPrice: nextMin, maxPrice: nextMax);
  }

  /// Sets both price bounds atomically (a slider drag, or the two price
  /// fields), by the rules of [normalizedPriceRange].
  void setPriceRange({double? min, double? max}) {
    final ({double? min, double? max}) range = normalizedPriceRange(min, max);
    state = state.copyWith(minPrice: range.min, maxPrice: range.max);
  }

  /// Sets the rating floor (one of [kSearchRatingFloors]); null = any rating.
  void setMinRating(double? floor) {
    state = state.copyWith(minRating: floor);
  }

  /// Clears every filter back to an empty [SearchFilters].
  void reset() {
    state = const SearchFilters();
    // The typed term goes with it — otherwise a below-minimum draft would keep
    // the search field's error state (and the blocked CTA) alive over a filter
    // set that no longer carries a query at all.
    ref.read(searchQueryDraftControllerProvider.notifier).setDraft('');
    // Drop any pending booking pre-selection carried from a prior search — a
    // cleared filter must never leak a stale service pre-check into a booking.
    ref.read(pendingServicePreselectionControllerProvider.notifier).clear();
  }

  /// Clears every NON-location filter — the free-text query, the category, the
  /// second-level per-service selection, the price band and rating floor, and
  /// the sort — back to its default, while PRESERVING the currently-resolved
  /// locality (settlement + district).
  ///
  /// "Clear" here means "reset to the prefilled baseline", NOT "empty
  /// everything": the locality is pre-filled from the signed-in client's saved
  /// profile every time the Пошук screen opens (see
  /// [prefillFromProfileIfNeeded]), and that prefill must survive a clear — a
  /// client who opened search with their home city pre-selected keeps that city
  /// after tapping «Скинути фільтри».
  ///
  /// Location is preserved by MUTATING the current state in place: the
  /// already-resolved `cityId` / `districtId` are simply omitted from the
  /// [SearchFilters.copyWith] below, so they carry straight through untouched.
  /// Nothing here re-reads the profile or re-resolves the taxonomy, so neither
  /// location endpoint (`/users/me`, districts) is re-fetched, and the
  /// keepAlive seamless-invalidate footgun is
  /// side-stepped entirely (the notifier state is written directly — never via
  /// `ref.invalidate`).
  ///
  /// The profile-seed bookkeeping ([_userTouchedLocality] and the
  /// [_lastSeededCityId]/[_lastSeededDistrictId] latch) is
  /// intentionally left untouched: a clear does not change the locality, so that
  /// state stays valid and a later [prefillFromProfileIfNeeded] still behaves
  /// correctly.
  ///
  /// The sibling controllers are cleared to match: the category display label on
  /// [searchFilterLabelsControllerProvider] (the locality labels stay intact)
  /// and the multi-select service set on
  /// [searchServiceSelectionControllerProvider].
  void clearFilters() {
    // categoryKey / serviceTypeSlugs + their label/second-level-selection
    // fallout are cleared through the ONE shared path — see
    // [_clearCategorySelection] (also used by [applySuggestion], Phase 352
    // D5/Q2).
    _clearCategorySelection();
    state = state.copyWith(
      query: null,
      minRating: null,
      minPrice: null,
      maxPrice: null,
      sort: SearchSort.ratingDesc,
      dateFrom: null,
      dateTo: null,
      // cityId / districtId intentionally omitted → preserved.
    );
    // The typed term goes with the applied one: «Скинути фільтри» must leave the
    // search box genuinely empty, not sitting on a below-minimum draft that
    // would keep the field's error state and the disabled CTA alive.
    ref.read(searchQueryDraftControllerProvider.notifier).setDraft('');
    // Drop any pending booking pre-selection carried from a prior search — a
    // cleared filter must never leak a stale service pre-check into a booking.
    ref.read(pendingServicePreselectionControllerProvider.notifier).clear();
  }

  /// Clears the rail category + its service-type chips: `categoryKey` → null,
  /// `serviceTypeSlugs` → empty, the category display label cleared, and the
  /// second-level per-service selection dropped.
  ///
  /// The ONE clearing path shared by [clearFilters] (the pre-352 baseline)
  /// and [applySuggestion] (Phase 352 D5 — Q2's "clear the chip, keep the
  /// rest" applied to a suggestion tap), so the two can never drift apart on
  /// what "clear the category" means.
  void _clearCategorySelection() {
    state = state.copyWith(
      categoryKey: null,
      serviceTypeSlugs: const <String>{},
    );
    ref
        .read(searchFilterLabelsControllerProvider.notifier)
        .setCategoryName(null);
    ref.read(searchServiceSelectionControllerProvider.notifier).clear();
  }

  /// Applies a tapped [SearchSuggestion] (Phase 352 D5).
  ///
  /// Always starts by clearing the rail category + its chips
  /// ([_clearCategorySelection]) — Q2's "clear the chip, keep the rest",
  /// applied to BOTH suggestion types — while settlement, district, price,
  /// rating and sort are left untouched. Then:
  ///   - CATEGORY → `query` becomes the suggestion's label (free text
  ///     resolves a category label to the whole category server-side, so the
  ///     page is the full category and the word stays visible in the field);
  ///     the rail stays cleared.
  ///   - SERVICE (Open Q1, locked) → the box is left EMPTY and the chip shows
  ///     the service: `query` is cleared, the rail category is selected via
  ///     the existing toggle setter ([toggleServiceType], called AFTER the
  ///     clear above since that setter TOGGLES), and the service-type slug is
  ///     recorded on the sibling per-service selection controller — the same
  ///     path the chip drawer uses. A type name sent as free text would not
  ///     reliably match server-side (backend Phase 331 D2), so the filter is
  ///     required.
  ///
  /// The caller (the search screen) unfocuses the field and invokes the
  /// existing `_onShowMasters()` afterwards — same route, same `extra:
  /// filters`, so the place the suggestion was scoped to is the place the
  /// results screen searches.
  void applySuggestion(SearchSuggestion suggestion) {
    _clearCategorySelection();
    switch (suggestion.type) {
      case SearchSuggestionType.category:
        setQuery(suggestion.label);
      case SearchSuggestionType.service:
        setQuery(null);
        toggleServiceType(suggestion.categoryKey);
        final String? slug = suggestion.serviceTypeSlug;
        if (slug != null) {
          ref
              .read(searchServiceSelectionControllerProvider.notifier)
              .toggle(slug);
        }
    }
  }
}

/// Phase 762 (D7) — counts the chosen dates the server refused as past; the
/// results screen says «Обраний день уже минув» on each step.
@Riverpod(keepAlive: true)
class SearchDateExpired extends _$SearchDateExpired {
  @override
  int build() => 0;

  void raise() => state++;
}

/// Second-level service selection for the Variant A category → service flow.
///
/// The redesign introduces a SERVICE selection (the chips inside a category's
/// drawer) alongside the existing single category key on [SearchFilters]. This
/// is a multi-select set of service-option keys scoped to the currently chosen
/// category.
///
/// WIRE (Phase 13.11): this selection is folded into [SearchFilters.serviceTypeSlugs]
/// at "Apply" time by `SearchFiltersScreen._onShowMasters` (the base controller
/// never stores the slugs itself), and the repository emits each slug as a
/// repeated `serviceTypeSlugs` query param to `/search/masters` + `/search/salons`
/// (OR / union semantics — the provider must offer ANY selected service). The set is
/// CLEARED on a category change (see the rail's `_toggle`) so a stale
/// cross-category slug never reaches the wire.
///
/// keepAlive + auth-watched for the same reasons as [SearchFiltersController]:
/// selections survive the push to results and reset on a fresh session.
@Riverpod(keepAlive: true)
class SearchServiceSelectionController
    extends _$SearchServiceSelectionController {
  @override
  Set<String> build() {
    // Reset to an empty set whenever the session IDENTITY changes (logout →
    // login, or a different user) — the same self-clearing pattern every
    // keepAlive per-user provider uses. Narrowed with `.select` to the settled
    // user id (identical to the two sibling controllers) so a same-user session
    // emission — e.g. `refreshUser()` after a name/phone edit — does NOT re-run
    // `build()` and drop the service selection. A genuine account swap still
    // resets it, so no selection leaks between accounts.
    //
    // The category-change reset is driven imperatively (the rail/sheet call
    // [clear] when the parent category changes) rather than by watching
    // [searchFiltersControllerProvider] here: watching the whole filter set
    // would wrongly drop the service selection on an unrelated mutation (a
    // price drag, a city pick), since this generated notifier's `build()`
    // ref.watch cannot `.select` a single slice.
    ref.watch(
      authProvider.select((AsyncValue<AuthSession> s) {
        final AuthSession? v = s.value;
        return v is Authenticated ? v.user.id : null;
      }),
    );
    return const <String>{};
  }

  /// Toggles a service-option key within the active category. Adds it when
  /// absent, removes it when present — multi-select, mirroring the preview's
  /// `_toggleService`.
  void toggle(String serviceKey) {
    final Set<String> next = <String>{...state};
    if (!next.add(serviceKey)) next.remove(serviceKey);
    state = next;
  }

  /// Clears the selected services (paired with a category change / reset).
  void clear() => state = const <String>{};
}

/// Phase 761 — the filter set a search runs with: the controller's filters plus
/// the second-level service selection. Derived, so several writes made in one
/// step reach a listener as ONE change.
@riverpod
SearchFilters composedSearchFilters(Ref ref) => ref
    .watch(searchFiltersControllerProvider)
    .copyWith(
      serviceTypeSlugs: ref.watch(searchServiceSelectionControllerProvider),
    );
