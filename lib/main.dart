import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';

import 'core/app_version/app_version_info.dart';
import 'core/app_version/update_required_screen.dart';
import 'core/config/app_config.dart';
import 'core/config/env_guard.dart';
import 'core/config/google_sign_in_config.dart';
import 'core/diagnostics/crash_reporting.dart';
import 'core/errors/failure_retry_policy.dart';
import 'core/icons/beautica_asset_icons.dart';
import 'core/media/media_cache_files.dart';
import 'core/network/dio_provider.dart';
import 'core/perf/startup_trace.dart';
import 'core/push/push_available_provider.dart';
import 'core/storage/ios_reinstall_guard.dart';
import 'core/storage/secure_storage.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/data/google_sign_in_adapter.dart';
import 'features/auth/data/social_sign_in_service.dart';
import 'features/auth/presentation/social_providers_provider.dart';
import 'features/notifications/presentation/push_message_listener.dart';
import 'features/notifications/presentation/push_tap_dispatcher.dart';
import 'features/notifications/presentation/push_registration_notifier.dart';
import 'features/notifications/presentation/unread_notifications_notifier.dart';
import 'features/services/presentation/category_icon_urls_provider.dart';
import 'l10n/app_localizations.dart';
import 'routing/app_router.dart';
import 'shared/feedback/photo_upload_pill.dart';
import 'shared/widgets/release_error_box.dart';
import 'shared/time/time_zones.dart';

/// Beautica mobile entry point.
///
/// Phase 1.1 — wires [ProviderScope] (Riverpod root) and the VelvetTouch
/// Material 3 theme factory ([velvetTheme]) seeded from [BrandColors.seed].
/// Light-only: the neumorphic design language requires a single warm-taupe
/// base and is incompatible with a dark-mode surface.
/// Phase 1.4 — replaced [MaterialApp] with [MaterialApp.router] wired to
/// [appRouterProvider] via [ConsumerWidget]; the app boots to
/// [RouteNames.splash].
/// Phase 2.15 — [FlutterNativeSplash.preserve] keeps the branded warm-taupe
/// native splash on screen while the engine starts up. Two [FlutterNativeSplash.remove]
/// call sites exist (both idempotent, whichever fires first wins):
///   1. [main] (here, after [runApp]) — safety net for the returning-user
///      bypass path where go_router skips `/splash` entirely and
///      [SplashScreen.initState] never runs. Without this call the native
///      overlay would never be released.
///   2. [SplashScreen.initState] — primary call site for cold-start new-user
///      path where `/splash` is mounted. Moved from addPostFrameCallback to
///      initState in the release-AOT fix (Phase 2.15+): in release mode the
///      auth provider resolves before the first Flutter frame, go_router
///      redirects while [SplashScreen] is still initializing, and a
///      postFrameCallback fires too late (mounted == false → forward() skipped).
///
/// MP-STARTUP-THEME: [velvetTheme()] is computed once and stored here. The
/// [MaterialApp.router] widget re-builds on every [authProvider] state change
/// (via [AuthRefreshNotifier] → [GoRouter.refreshListenable]). Without memoization,
/// [GoogleFonts.nunitoTextTheme()] allocates a new [TextTheme] on every rebuild.
/// This is a P1 frame-budget issue on auth transitions, not a cold-start issue.
final ThemeData _appTheme = velvetTheme();

Future<void> main() async {
  // Phase 758 (D21) — FIRST line: photo files older than this are swept once.
  // instant-ok: compared with file modification times, never a calendar day
  final DateTime processStart = DateTime.now();

  // Required before accessing any binding instance from main() — without it
  // SchedulerBinding.instance below hangs on Mali-G52 / this Flutter combo.
  // Phase 2.15: capture the binding so it can be passed to FlutterNativeSplash.
  final binding = WidgetsFlutterBinding.ensureInitialized();

  // Phase 408 (D3): flavor vs baked BEAUTICA_ENV / BASE_URL consistency. FIRST,
  // before any other startup work — a prod build pointed at staging (or the
  // reverse) must die here, not after it has touched the network.
  EnvGuard.assertConsistent();

  // Phase 641 (D4) — iOS only: Keychain outlives an uninstall, so the first
  // launch after a reinstall wipes the stale session AND the old install's
  // diagnostics.install_id / enabled flag BEFORE anything reads secure storage
  // (crash reporting below, the auth bootstrap later). Container-free: the
  // factory builds the same default FlutterSecureStorageImpl that
  // secureStorageProvider builds. Android returns on the first line (no
  // factory call, no path_provider); iOS pays one support-dir lookup + one
  // file stat. Never throws. Wrapped in a `boot:reinstall_wipe` slice for
  // measurement only (phase 641 M3): it must stay here, awaited, before any
  // secure-storage read — never lazy, never moved.
  await StartupTrace.async<void>(
    StartupSlice.reinstallWipe,
    () => clearStaleKeychainOnFreshInstall(
      marker: FileInstallMarker(
        () async => (await getApplicationSupportDirectory()).path,
      ),
      storage: FlutterSecureStorageImpl.new,
      // M678 (S-Q2, AUTH-112): the Google account state outlives a reinstall on
      // iPhone; clear it container-free and best effort.
      // Skipped while `GOOGLE_IOS_CLIENT_ID` is empty: the adapter is never
      // initialised without the iOS client (ruling S-Q2).
      signOutProvider: googleIosClientId == null
          ? null
          : () => GoogleSocialSignInService(
              adapter: const PluginGoogleSignInAdapter(),
              serverClientId: googleServerClientId,
              clientId: googleIosClientId,
              requireClientId: true,
            ).signOut(),
    ),
  );

  // Phase 410 (R.3 D3) — crash reporting right after the (synchronous,
  // await-free) EnvGuard that phase 408 pins FIRST, and before
  // assertSecureUrl, so a startup failure below (assertSecureUrl, fonts, cert
  // pinning) is reported. A no-op in debug / local / no-DSN builds
  // (`shouldEnableCrashReporting`). No `appRunner`, no `runZonedGuarded`: the
  // SDK chains `FlutterError.onError` and `PlatformDispatcher.onError`.
  await StartupTrace.async(StartupSlice.crashReporting, initCrashReporting);

  // MS-SECURE-URL: throws StateError in release/profile mode if
  // BEAUTICA_BASE_URL is not HTTPS (or a loopback/private-LAN address).
  // Called here — before runApp — so a misconfigured prod deploy fails fast
  // at process startup rather than on the first lazy provider read.
  // The dioProvider also calls this guard, but that fires lazily; this call
  // ensures the guard runs unconditionally on every startup path.
  AppConfig.assertSecureUrl();

  // Release only: a failed subtree paints a compact themed box instead of
  // Flutter's grey fill-the-parent ErrorWidget. Debug keeps the red screen.
  installReleaseErrorWidget();

  // Load the IANA timezone database and pin the Beautica market zone
  // (Europe/Kyiv) BEFORE any booking/slot formatter runs. Booking instants are
  // canonical UTC; every wall-clock the user sees is converted to Kyiv
  // (DST-aware) via shared/time/time_zones.dart. Synchronous + cheap; must
  // complete before the first frame so the slot picker never reads the zone
  // uninitialised.
  StartupTrace.sync(StartupSlice.timezones, initBeauticaTimeZones);

  // Splash timing is recorded in SplashScreen.initState — see
  // lib/features/auth/presentation/splash_screen.dart. The gate must measure
  // from the moment Flutter's surface becomes visible, not from Dart VM entry,
  // because native splash + Dart VM init can take >1s on Android 12 cold starts.

  // Phase 2.15 — preserve the native splash through Flutter engine startup.
  // The native splash (warm taupe #E6DDD0 bg + Beautica B mark) remains visible
  // until FlutterNativeSplash.remove() is called below (after runApp). This
  // eliminates the blank white frame / "F" flutter logo that would otherwise
  // appear between the OS launch window and the first Flutter frame.
  // Phase 2.15 fix: remove() is called synchronously after runApp() (not in
  // SplashScreen.initState) because the F4 auth-redirect design bypasses /splash
  // on cold start, so SplashScreen.initState never fires.
  FlutterNativeSplash.preserve(widgetsBinding: binding);

  // Fonts are bundled as assets under assets/fonts/ (Comfortaa + Nunito variants).
  // Runtime fetching disabled in ALL modes so release APKs render the wordmark
  // without a network round-trip and debug builds stay consistent.
  // google_fonts automatically prefers the bundled asset when the file is declared
  // in pubspec.yaml and the TTF exists in assets/fonts/.
  GoogleFonts.config.allowRuntimeFetching = false;

  // Pre-warm every (family, weight) tuple VelvetText actually consumes so the
  // first frame of any screen paints with the bundled glyphs and never the
  // system fallback. Without this, screens that are the first to render a
  // given (family, weight) — login + role-selection — show a one-frame
  // system-font → Nunito swap (visible as a "text flicker"). The native
  // splash is preserved above, so users see solid warm-taupe while these
  // six FontLoader.load() futures (one per bundled TTF) complete (~ms on a modern device).
  //
  // If you add a new (family, weight) tuple to VelvetText, add it here too,
  // or the first screen to use it will flicker on cold entry.
  await StartupTrace.async(StartupSlice.fonts, () async {
    GoogleFonts.comfortaa(fontWeight: FontWeight.w600); // VelvetText.subheading
    GoogleFonts.comfortaa(
      fontWeight: FontWeight.w700,
    ); // wordmark / heading / cta
    GoogleFonts.nunito(fontWeight: FontWeight.w400); // Material text roles
    GoogleFonts.nunito(fontWeight: FontWeight.w600); // body / input
    GoogleFonts.nunito(
      fontWeight: FontWeight.w700,
    ); // bodyStrong / label / link / feedback
    GoogleFonts.nunito(
      fontWeight: FontWeight.w800,
    ); // pill / field accent / form caption
    await GoogleFonts.pendingFonts();
  });

  // L3 (mobile-perf, MP11 pattern): warm the flutter_svg cache for the
  // shared notification bell so its first paint (Головна AND the Beauty
  // Passport top bar) does NOT decode + rasterise the SVG on the UI thread.
  // SvgPicture keys its PictureCache on the asset path, so a pre-seeded entry
  // is a guaranteed hit on the first real render. Fire-and-forget: a miss
  // simply falls back to a one-time on-render decode, so this never blocks
  // startup — hence no `await`.
  unawaited(_warmSharedSvgs());

  // MEDIUM-3 (mobile-security 2026-05-27): pre-load the ISRG root certs for
  // Dio IOHttpClientAdapter cert-pinning. Must complete before runApp so
  // the SecurityContext is cached before any provider reads dioProvider.
  await StartupTrace.async(StartupSlice.certPinning, initCertPinning);

  // `retry:` installs the app-wide retry predicate on the ROOT container, so
  // it governs every provider at once. Riverpod's own default retries ANY
  // error that is not an `Error`/`ProviderException` ten times over ~38 s —
  // and a `Failure` is neither, so a 404 or a decode breakdown used to hold
  // the screen in `AsyncLoading` for the whole 38 s instead of rendering its
  // error state. See `core/errors/failure_retry_policy.dart`.
  final ProviderContainer container = StartupTrace.sync(
    StartupSlice.container,
    () => ProviderContainer(
      retry: beauticaProviderRetry,
      overrides: [
        // Phase 361 audit — de-sync the 60 s unread poll across clients. The
        // provider defaults to zero so tests stay exact; the app draws 0..5 s.
        pollJitterProvider.overrideWithValue(
          Duration(
            milliseconds: math.Random().nextInt(
              kUnreadPollJitterMax.inMilliseconds + 1,
            ),
          ),
        ),
      ],
    ),
  );
  // Phase 438 D6 — start the one PackageInfo platform read now, WITHOUT
  // awaiting it (no startup cost). `AppVersionInterceptor` only peeks at the
  // resolved value, so the first request(s) may go out without
  // `X-App-Version`; the header is informational and never rejected.
  container.read(appPackageInfoProvider);
  runApp(
    UncontrolledProviderScope(container: container, child: const BeauticaApp()),
  );

  // Phase 066 — initialise Firebase (Android only) AFTER the first frame is
  // scheduled, off the cold-start critical path. Bounded by `kFirebaseInitTimeout`;
  // degrades to `false` (push-less) when google-services.json was absent at
  // build time. 067/068 await `pushAvailableProvider.future`.
  unawaited(container.read(pushAvailableProvider.future));

  // Phase 2.15 fix — release the native splash so the first Flutter frame
  // can render. Must be called after runApp() and synchronously (not in a
  // postFrameCallback) because deferFirstFrame() prevents any frame from
  // scheduling until allowFirstFrame() is called.
  // SplashScreen.initState also calls remove() as a safety net (idempotent).
  FlutterNativeSplash.remove();

  // Phase 758 (D21) — one-time cleanup of old photo files, a few seconds after
  // the first frame; not awaited (and never fired under a widget test).
  unawaited(
    binding.waitUntilFirstFrameRasterized.then(
      (_) => Future<void>.delayed(
        kMediaSweepDelay,
        () => sweepOldMediaCacheFiles(processStart),
      ),
    ),
  );

  // Phase 410 step 7 — staging-only smoke canary (BEAUTICA_CRASH_SMOKE=true).
  scheduleCrashSmokeIfRequested();

  // P1-STARTUP-1 (perf MEDIUM, Phase 2.20 audit): moved from before runApp().
  // The Android manifest and iOS Info.plist lock orientation at OS level
  // (defence-in-depth). This Dart call additionally pins the preferred
  // orientation for runtime requests (e.g. from third-party plugins).
  // Fire-and-forget: the lock takes effect within one frame, not at launch,
  // so awaiting here would add a blocking platform-channel round-trip
  // (5–20 ms) to the cold-start critical path for no user-visible benefit.
  unawaited(
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]),
  );

  // Phase 422 D1 — targetSdk 36 makes edge-to-edge mandatory on Android 16, so
  // it is the single behaviour on every API level: the app draws under
  // transparent system bars and the shared layout widgets (bottom navs, sticky
  // footers, sheets, scaffold SafeAreas) pad their content by the insets.
  // Fire-and-forget for the same cold-start reason as the orientation lock.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  SystemChrome.setSystemUIOverlayStyle(velvetSystemUiOverlayStyle);
}

/// Pre-seeds the flutter_svg [PictureCache] for the SVGs shared across the
/// first screens a CLIENT lands on, so their first paint is a cache hit rather
/// than an on-the-UI-thread decode. Currently just the notification bell
/// ([BeauticaAssetIcons.notificationPlain]) reused by Головна and the Beauty
/// Passport top bar (L3). Add further high-traffic SVGs here as needed.
Future<void> _warmSharedSvgs() async {
  const List<String> assets = <String>[
    BeauticaAssetIcons.notificationPlain,
    // Phase 361 — the unread bell (baked-in red dot) is the same shared glyph.
    BeauticaAssetIcons.notificationUnread,
    // 2026-11-14 — the one rating star, now drawn by every rating readout
    // (strips, cards, review rows), so the first list frame never waits on it.
    BeauticaAssetIcons.star,
  ];
  for (final String asset in assets) {
    final SvgAssetLoader loader = SvgAssetLoader(asset);
    await svg.cache.putIfAbsent(
      loader.cacheKey(null),
      () => loader.loadBytes(null),
    );
  }
}

/// `BeauticaApp` needs no explicit mount point for `VelvetSnack`
/// (`lib/shared/feedback/`): `showVelvetSnack` resolves
/// `Overlay.of(context, rootOverlay: true)`, which is the `Overlay` the root
/// `Navigator` below creates on the very first frame and never rebuilds —
/// every route, shell tab, dialog and bottom sheet mounted under
/// `MaterialApp.router` already has it as an ancestor. See
/// `velvet_snack_host.dart`'s file-level doc for the full rationale
/// (including why a snack fired immediately before a route pop survives it).
class BeauticaApp extends ConsumerWidget {
  const BeauticaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // M676 (ruling P-2a) — keep the social-provider flags alive from frame 1 so
    // their `GET /app/config` starts before (and merges with) the update gate's
    // (no UI). First on purpose: the router below builds the gate.
    ref.listen(socialProvidersProvider, (_, _) {});
    final router = ref.watch(appRouterProvider);
    // Phase 067 — build the FCM registration notifier at app start (no UI).
    ref.listen(pushRegistrationProvider, (_, _) {});
    // Phase 068 — foreground push -> bell / feed refresh (no UI).
    ref.listen(pushMessageListenerProvider, (_, _) {});
    // Phase 069 — push tap (background / cold start) -> mark read -> open.
    ref.listen(pushTapDispatcherProvider, (_, _) {});
    // M542 — signed-in only: prefetch the backend's category icons (no UI).
    ref.listen(categoryIconUrlsProvider, (_, _) {});
    return MaterialApp.router(
      // `MaterialApp.title` is evaluated at app-construction time, BEFORE the
      // `Localizations` widget is in scope, so `AppLocalizations.of(context)`
      // cannot be read there. `onGenerateTitle` is the canonical Flutter hook
      // for localized titles — it runs with a context that has the delegates
      // already attached.
      onGenerateTitle: (ctx) => AppLocalizations.of(ctx).appTitle,
      debugShowCheckedModeBanner: false,
      theme: _appTheme,
      themeMode: ThemeMode.light,
      // Localization wiring (Phase 1.3). Carried unchanged from MaterialApp.
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // Forced UA until LocaleNotifier ships (post-MVP).
      locale: const Locale('uk', 'UA'),
      // Overflow-hardening: clamp the OS accessibility font scale app-wide.
      // Unbounded system font scaling (up to 2.0+ on some devices) overflows
      // the fixed-height home rails and other dense layouts. Bounding it at
      // 1.3 keeps accessibility headroom while staying within the design's
      // tolerance. Applied at the MaterialApp.router builder so it wraps every
      // route. No existing builder was present, so this introduces one.
      builder: (BuildContext context, Widget? child) {
        final MediaQueryData mq = MediaQuery.of(context);
        // Phase 422 D1 — root system-bar style. A route that sets its own
        // (the photo viewer's light icons) wins while it is on top and hands
        // the bars back to this one when it pops.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: velvetSystemUiOverlayStyle,
          child: MediaQuery(
            data: mq.copyWith(
              textScaler: mq.textScaler.clamp(maxScaleFactor: 1.3),
            ),
            // Phase 438 D4 — the forced-update gate replaces the router's
            // output (never a route: router tree, authRedirect and the
            // routing ledger stay untouched). Inert until the verdict says
            // the build is below the backend minimum.
            //
            // Phase 617 (MED-49) — the background photo-upload pill rides
            // above the router (and above sheets / dialogs), non-modal, and
            // hides itself while the gate is up.
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                UpdateGateOverlay(child: child ?? const SizedBox.shrink()),
                const PhotoUploadPillHost(),
              ],
            ),
          ),
        );
      },
      // Phase 1.4 — go_router, managed by Riverpod, replaces the home: param.
      routerConfig: router,
    );
  }
}
