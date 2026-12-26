
# CI: emulator integration (`integration-shard`, `integration-profile`)

The 2026-07-07 root-cause notes below are the ONLY copy. The original comments cited
`docs/ci_investigation_notes.md`, which never existed in either repo.

<a id="enable-kvm"></a>

`Enable KVM` (KVM is required for hardware-accelerated emulator boot on the runner) is one
composite, `.github/actions/enable-kvm`, used by `integration-shard`, `integration-profile` and `patrol`.

Moved verbatim from `pr-validate.yml` comments, in file order.

Older notes below may name the removed `integration` entry job (selected flows, phases 401 to 603);
the incident facts still apply to the shards.

<a id="where-the-emulator-suite-runs"></a>

### What runs on the emulator

`pr`: `device_smoke_flows.txt` + `host_exclude_flows.txt` + up to 10 flow files changed in the PR.
`full`: every flow. `integration_test/` runs the real widget tree with only the Dio socket faked.
Run locally: `flutter test integration_test/edit_profile_flow_test.dart` (see `scripts/connect_adb.sh`).

<a id="integration-timeout"></a>

### integration: job timeout

Backstop for the backstop. Every attempt is individually `timeout`-bounded
inside run_it_attempt.sh, so the job timeouts only cover the emulator action
wedging outside the `script:` block (else GitHub's 6-HOUR default).
Each `integration-shard` leg: 120 min (setup ~8 min + pre-build <= 15 min + 3 attempts x (boot <= 5 min
+ <= 1500 s bound)). Worst case ~8 + 15 + 3 x 30 = 113 min. `emulator-boot-timeout: 300` on every attempt
keeps three boots inside the ceiling. All legs together must finish under the ci-gate mirror wait
(205 min). `fail-fast: false`.

<a id="gradle-cache"></a>

### integration: Gradle cache (phase 401 P2, D6)

P2: Gradle's downloads/transforms for the app build. RESTORE ONLY on
pull_request: a PR can never write the cache other runs read (the save
step runs on push/dispatch/nightly only, from shard leg 1 only so 11 legs
never race for one key). It saves on a red shard too (`!cancelled()` and
attempt 1 not skipped, i.e. the pre-build succeeded; a cancelled run
never saves): a failing test does
not make the warm cache any less valid, and gating on green left the cache
cold for as long as the suite was red. This feeds the APK build,
which is PR-controlled code anyway, never the selector (400 D8, see the
phase 401 doc D6). The key hashes the files that decide Gradle inputs.

The key also carries the resolved Flutter SDK version
(`gradle-it-<os>-flutter<3.41.x>-<hash>`, from the `flutter-setup` output
`flutter-version`). Why: the workflow pins the floating `3.41.x`, so a new
patch changes the SDK's own `flutter_tools` Gradle plugin loader and its
Kotlin classpath (`kotlin-stdlib` / `kotlin-gradle-plugin`) with no change to
any hashed file. The old key stayed an exact hit on a cache saved under the
previous patch, and because the save runs only when `cache-hit != 'true'`, it
was never refreshed: every shard then re-downloaded those artifacts from
Maven Central (run 46939896238: HTTP 429 in `assembleStagingDebug`). A new SDK
patch is now a new key; the `gradle-it-<os>-` restore-key still seeds it from
the previous cache, and the next push/dispatch run saves the refreshed one.

A Gradle dependency download that still fails (429/5xx, resolve, reset,
timeout) is classified by `run_it_attempt.sh` as `CRASHED ... retryable`, never
`FAILED`, and never counts toward `deterministic=true`: the hidden
`loading <file>` error it causes is judged real only when the flutter log has
no such Gradle network line (a Dart compile error stays FAILED).

<a id="prebuild-apk"></a>

### integration: pre-built debug APK (mobile-perf cycle 2, P2)

`flutter test` has no `--use-application-binary`, so every attempt asks
Gradle for the APK. tool/ci/prebuild_it_apk.sh builds it ONCE before
attempt 1, outside the attempt `timeout`, with the inputs `flutter test
<entry>` uses on the x86_64 emulator: debug, the default flavor, the
ABSOLUTE entry path as `-t` (flutter test passes `path.absolute`),
`--target-platform android-x64` and the define flutter test adds for
integration runs (`INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE=false`).
Each attempt is then a warm incremental build (Dart recompile + repack,
~1 min) — counted inside the attempt bound — not a cold build. It is NOT
up to date, and exact flag parity is impossible (PR #137 decision): the
tool's `getBuildInfo` (runner/flutter_command.dart) appends
`FLUTTER_APP_FLAVOR`, the `FLUTTER_VERSION` family and the feature-flag
define after every user define and refuses user-set copies, while `flutter
test` appends its define last, so `-Pdart-defines` always differs and
`compileFlutterBuildDebug` (the kernel compile) re-runs every attempt.
Parity would not buy time anyway: on PR #137, attempts 2 and 3 (inputs
identical to attempt 1's) still spent 52-54 s in `assembleStagingDebug`,
the same as attempt 1 after the 128 s cold pre-build. So the pre-build
stays: it keeps the cold part (dependency download, plugin/Kotlin compile,
resource merge) out of the bound. Two tries
(a dependency download can fail mid-build; the attempts used to retry the
build implicitly); a failed pre-build skips every attempt and the verify
step fails.

<a id="root-cause-2026-07-07"></a>

### Root cause + fix (2026-07-07): emulator teardown crash

ROOT CAUSE + FIX (2026-07-07 — see docs/ci_investigation_notes.md for
the full overnight investigation trail). This step used to run once.
A 2026-07-01 incident found it crashing the emulator at final
teardown ("adb: device offline" right after the LAST flow's own
assertions all logged ✅) and bisected it to commit 7307721. The
2026-07-06/07 follow-up investigation falsified that bisection and
several other theories (Home-Hub-specific rendering, cumulative
relaunch count, API 34/35 instability, Flutter SDK drift) via
systematic isolation, then confirmed the real mechanism: GitHub's
headless emulator (goldfish-opengl / swiftshader_indirect) releases
an app relaunch's GL ColorBuffer handles ASYNCHRONOUSLY host-side; a
NEW relaunch starting before that cleanup finishes crashes the WHOLE
emulator (`Failed to find ColorBuffer` -> `adb: device offline`,
unrecoverable — `adb emu kill` itself can't connect) instead of just
logging a warning. This is a documented, UNRESOLVED upstream bug —
see ReactiveCircus/android-emulator-runner#358 and
flutter/flutter#153445/#140001/#146890 (Google's own LUCI CI hits the
identical crash class with no confirmed permanent fix).

Mitigations, layered (see docs/ci_investigation_notes.md for the full
trail, including two rounds that turned out NOT to fully explain it):
  1. A 2s settle delay in `AppHarness.tearDownHarness()` /
     `PatrolHarness.tearDownHarness()` (integration_test/support/,
     integration_test/patrol/support/) — the ONE shared choke point
     every flow file already calls via
     `tearDown(AppHarness.tearDownHarness)`. Reduces (but does not
     eliminate) the incidence of the stall.
  2. `sleep 15` between the two `flutter test` invocations below —
     harmless, but confirmed NOT to be the deciding factor: the crash
     still fires WITHIN `all_tests_part1.dart` itself (the 1st→2nd
     relaunch transition inside that one process), never actually
     reaching this sleep.
  (2026-10-17 update: the Patrol job now runs `-gpu guest`, which avoids this
  host-side crash class: 10/10 passes. See docs/ci/patrol.md#patrol-gpu-guest.
  This job's part and selected attempts use `-gpu guest` too, since
  2026-11-06.)
  3. THE ACTUAL FIX — success detection by log content, not shell
     exit code. Confirmed on repeated samples: the 1st→2nd relaunch
     transition inside `all_tests_part1.dart` always logs `Failed to
     find ColorBuffer`, stalls ~35-40s, then EVERY ONE of the file's
     39 relaunches completes and logs ✅ — but the adb/emulator link
     is left wedged, so the file's OWN final teardown/uninstall then
     fails hard (`adb: device offline`, unrecoverable — `adb emu
     kill` itself can't connect), well AFTER every real assertion in
     the file already passed. This can ALSO kill `flutter test`
     itself before it prints its own `🎉 N tests passed.` summary
     (confirmed: a run with all 39 ✅ present had NO 🎉 in the log,
     so gating on that marker alone is too fragile — it depends on
     the process surviving long enough to flush it). A real
     assertion failure, by contrast, ALWAYS prints `EXCEPTION CAUGHT
     BY FLUTTER TEST FRAMEWORK` synchronously, at the moment of
     failure — unaffected by anything that happens later (confirmed
     via the unrelated logout_flow_test.dart bug found during this
     investigation, backlogged separately). So: capture each
     invocation's own output, and gate on the ABSENCE of that
     exception banner (plus a sanity check that at least one ✅ was
     logged at all, in case of a crash before any test could run) —
     not the process exit code, which is polluted by this separate,
     well-documented, UNRESOLVED upstream emulator bug
     (ReactiveCircus/android-emulator-runner#358,
     flutter/flutter#153445/#140001/#146890 — Google's own LUCI CI
     hits the identical crash class with no confirmed permanent fix)
     that fires strictly AFTER the tests it's supposedly reporting on.
(2026-11-06: superseded by the JSON verdict and `-gpu guest`, see
[the attempt verdict](#selected-attempts) and [integration-shards](#integration-shards).
The stdout gate passed runs whose tests were cancelled.)
Retry the WHOLE step (fresh emulator boot each attempt) up to 3 times
regardless, as defense-in-depth for the rarer case where the crash
happens mid-run rather than at final teardown (no ✅ ever logged, or
a real exception banner) — genuinely not masked by mitigation 3
and still fails the attempt).
DECOUPLED PART BOOTS (2026-07-07, round 6): part1 and part2 EACH get
their own independent emulator boot + 3x retry, instead of sharing
one boot with a sleep in between. Confirmed necessary: part1's crash
doesn't just wedge the adb link, it kills the WHOLE emulator process
(part2 then fails with flutter's own "No supported devices
connected" — no `sleep` duration fixes that, since there's no
device left to wait for). Splitting into separate boots means
part1's crash has zero effect on part2's own fresh attempts.

<a id="ram-size"></a>

### integration: ram-size / heap-size (2026-07-01)

ram-size/heap-size (2026-07-01): harmless baseline bump, kept even
though investigation showed memory pressure was never the actual
cause of the 2026-07 crash (the 2026-11 shard device loss reopens the
question: [emulator-device-loss](#emulator-device-loss)). cores is left at the action default (2) since GitHub-hosted
ubuntu-latest runners have 2 vCPUs.

<a id="external-timeout"></a>

### integration: aggregating files + EXTERNAL timeout (2026-08-17)

NOTE: directory-mode batching (`flutter test integration_test/`) does
NOT work — it launches the app once and cannot relaunch between files
("Unable to start the app on the device" after the first flow). Each
AGGREGATING FILE below works the same way the original single file
did: one isolate per invocation, harness re-launches per testWidgets.

The PROFILE-MODE drive leg that used to run here was split into the
separate `integration-profile` job below (2026-06-18, finding 6) so
its slow AOT compile no longer blocks every PR's critical path. This
fast debug pass stays per-PR.

EXTERNAL `timeout` (2026-08-17) — on every one of the six invocations
below, not just this one. An `integration_test/` flow CAN hang with
no bound whatsoever: `IntegrationTestWidgetsFlutterBinding` sets
`defaultTestTimeout = Timeout.none`, and every bound the harness owns
(`AppHarness.settle`'s `Future.timeout`, `pumpAndSettle`'s internal
deadline, the `pumpUntil*` poll deadlines, an explicit per-test
`Timeout`) is a TIMER — none of which tick once a synchronous
allocating build loop has starved the isolate's event loop. That is
not theoretical: `master_archive_flow_test.dart` scenario 2 ran
unbounded on 2026-08-17 and nothing in-isolate could stop it. A
bound OUTSIDE the process is the only kind that works, which is why
this is `timeout(1)` and not another Dart-side constant.

The bound is per INVOCATION (one aggregated entry in one isolate). It
composes with the per-attempt retry design: a hung attempt 1 aborts at
the bound and attempt 2 still gets its own fresh emulator, which a
job-level bound alone could not give. Set it to 1.2-1.5x the measured
healthy test time of that entry (the APK is pre-built; shards: 1500 s, see
[integration-shards](#integration-shards); selected: P3 clamp). A
timeout means slowness OR a hang: the TIMED OUT line prints the elapsed
time and the last fully finished group. Two timeouts in a row set
`deterministic=true` (a third attempt would only burn the bound again).

<a id="selected-attempts"></a>

### Attempt verdict

`tool/ci/run_it_attempt.sh` judges from the `--file-reporter json:` stream, never stdout (a test's
`print()` can forge it). A dead emulator makes the remaining tests end `error` with no `error` event and
a green tick in the log: they are counted as cancelled (`CRASHED after ...`, retryable), not failed.
`pr`: a real failure is not retried (`IT_RETRY_FAILED=0`); a lost device, hang or network failure is.
`full`: up to 3 attempts; an attempt counts only if the whole shard passes, and a flow that failed first
prints a `ci-flaky` warning. Emulator GPU: [patrol.md](patrol.md#patrol-gpu-guest).

<a id="integration-shards"></a>

### integration-shard: the shards

Flows = the imports of `integration_test/all_tests.dart`. `tool/ci/ci_shards.sh` picks the count
(`pr`: flows/8, max 6; `full`: flows/20, max 12, at most 6 at once after a merge);
`gen_integration_entry.dart --shard K/N` deals them by `testWidgets` count, most first, into the gitignored
`integration_test/ci_shard_tests.dart`. `pr` passes `--include emu-flows.txt`. No timings file. Bad
usage, a missing flow or an empty shard: `entry=error`, the leg fails.

Each leg: one pre-build ([prebuild-apk](#prebuild-apk)), fresh emulator per attempt, `-gpu guest`,
1500 s bound. `fail-fast: false`.

<a id="emulator-device-loss"></a>

### integration-shard: mid-run device loss + memory hypothesis (PR #137)

What the data shows (PR #137 full run, all 8 shards x 3 attempts, and the
same on dev before the JSON verdict made it visible): the emulator dies 1-3
min into EVERY attempt — `adb: device offline`, then `CRASHED after <test>;
N tests cancelled` — often before the first test passes, with `-gpu guest`
on, and NOT at an app relaunch. So it is not the 2026-07 host-GPU ColorBuffer
crash on relaunch ([root-cause-2026-07-07](#root-cause-2026-07-07)); that
explanation no longer fits.

Leading hypothesis (unconfirmed): host memory pressure. The pre-build leaves
the Gradle daemon (`-Xmx3g` + metaspace, android/gradle.properties) and the
Kotlin daemon (`-Xmx1536m`) alive next to the 4 GB emulator (+ its own host
overhead) on the runner, and each attempt's `flutter test` build used to
reuse/re-grow them while the emulator runs. Mitigation, all in the shard job:

- `Gradle without lingering daemons` writes `org.gradle.daemon=false` and
  `kotlin.compiler.execution.strategy=in-process` to `~/.gradle/gradle.properties`
  (user home wins over the project file), so the pre-build and every
  attempt's `flutter test` build run in a single-use JVM that exits with the
  build (a few seconds of JVM start inside the bound);
- `tool/ci/it_diag.sh stop-build-daemons` after the pre-build and again at
  the start of each attempt (`gradlew --stop` + `pkill -f KotlinCompileDaemon`).

Diagnostics, so the next run confirms or refutes it: each attempt runs
under `it_diag.sh run "$RUNNER_TEMP/it-diag/attempt-$IT_ATTEMPT" -- ...`,
which streams `adb logcat` (logcat.txt), samples `free -m` + top RSS every
15 s (host-mem.txt), dumps `adb logcat -d -t 2000` (logcat-tail.txt) and
records `free -m`, the kernel OOM-killer lines (`sudo dmesg -T`) and top RSS
(host.txt) at the end. It always exits with the attempt's own code. The
directory is uploaded as artifact `it-diag-shard-K`. Read it as: OOM lines
naming `qemu-system-x86_64` / `java` or `available` near 0 in host-mem.txt
=> memory; neither => look at logcat.txt's last lines for a guest-side
crash (kernel panic, system_server death) instead.

Run 42230622003 (2026-11-06, commit 94418332) — what it settled:

- **The post-verdict hang.** All 8 shards printed `SHARD K: CRASHED ...
  retryable` at ~14:15, then hung 52 min until cancelled; none printed
  host.txt's `=== free -m`, so the hang sat between the attempt's exit and
  `host`: `adb logcat -d -t 2000`. adb's shell commands (logcat included)
  loop on "- waiting for device -" while the device is offline, forever.
  Fixed: every post-run adb call is `timeout`-bounded (`IT_DIAG_ADB_TIMEOUT`,
  20 s), the background jobs are SIGKILLed, `host` is bounded (60 s), and each
  shard attempt step has `timeout-minutes: 35` (boot 5 + 1500 s bound + 60 s
  kill-after + diagnostics; 15 + 3 x 35 <= 120). Self-test: ci_scripts_test
  `it_diag.sh run returns ... when adb blocks forever` (hangs against the old
  script).
- **The daemon memory hypothesis is refuted as the trigger.** The daemons were
  stopped and Gradle ran daemon-less, and every shard still lost its device.
- **`-gpu guest` is not in effect.** The api-34 `default` image has no guest
  renderer: `Falling back to 'lavapipe' mode ... vulkan lavapipe gles
  swangle`, i.e. host-CPU rendering (Patrol's 10/10 experiment ran the same
  fallback, so its result still stands as "lavapipe+swangle is stable for
  Patrol").
- **Timing.** Each attempt rebuilds `assembleStagingDebug` (73-100 s) with the
  emulator up; `qemu ... I/O thread spun for 1000 iterations` appears 4-11 s
  after the APK install (= app launch) in 7 of 8 shards; 5 shards then pass 0
  tests, 3 pass 1-11. The device stays `offline` (not gone) for the ~80 s the
  tool keeps running.
- **Not settled:** emulator alive-but-stalled vs dead, swap, OOM, guest
  logcat — the hang ate host.txt and the cancel skipped the artifact upload.
  `it_diag.sh run` now also prints three lines to the step log: `adb devices`
  state, the emulator process (alive / `<gone>`), and min MemAvailable / max
  swap used. Read them as: emulator `<gone>` + OOM lines or available near 0
  => lower `ram-size` (3072M); alive + swap used => same; alive, no swap,
  available healthy => a guest/render stall, try `-gpu swangle_indirect`
  (Patrol runner-up, 10/10) and check logcat.txt; `<gone>` without OOM => a
  host renderer crash, same lever.

Run 42243856309 (2026-11-06, commit f12c49b0) — the emulator process dies:

- **Dead, not stalled.** In all 8 shards and all 21 attempts `it_diag` printed
  `emulator process after the run: <gone>` and `adb devices: <no emulator
  listed>`.
- **Not OOM.** MemAvailable stayed >= 8.2 GB in every attempt.
- **Deterministic per shard**, identical across 3 attempts: shard 5 always dies
  after `auth_login_flow INDEPENDENT_MASTER login navigates to /master/profile`,
  shard 2 after `admin_own_profile_flow`, the other shards on their first test.
- **The guest sees Vulkan.** The emulator logs `system image does not support
  guest rendering. Falling back to 'lavapipe' ... vulkan_mode_selected:lavapipe
  gles_mode_selected:swangle`, so the guest exposes Vulkan backed by host-CPU
  lavapipe through gfxstream.
- **Hypothesis (unconfirmed):** Flutter's Impeller picks its Vulkan backend on
  API 34 when the device exposes Vulkan, and specific screens hit a
  gfxstream/lavapipe path that kills the emulator process (`<gone>` without
  OOM = host renderer crash, as predicted above).
- **Lever:** the three shard attempt steps now pass `-feature -Vulkan`, which
  hides Vulkan from the guest so Impeller falls back to OpenGLES (swangle).
  Only the `integration-shard` job carries it; the other emulator jobs are
  unchanged. Read the next run as: shards pass => Vulkan
  path confirmed; still `<gone>` at the same tests => not Vulkan, try
  `-gpu swangle_indirect`.

Run 42248335898 (2026-11-06) — `-feature -Vulkan` was a no-op:

- All 8 shards CRASHED again (emulator gone, `Failed to find ColorBuffer`).
  `-feature -Vulkan` changed nothing because the app already forces Impeller
  GLES (manifest `ImpellerBackend=opengles`), so Vulkan was never the path.
- **Fix:** `--no-enable-impeller` on the shard runner
  (`tool/ci/run_it_attempt.sh`): Skia avoids the gfxstream death on the
  in-process app-tree teardown/rebuild between tests
  (`integration_test/support/app_harness.dart:758-786`). The flag is
  hidden-but-honoured in Flutter 3.41.x (deprecated, stop-gap). Patrol is
  unaffected (fresh process per test).
- `it_diag.sh run` now also copies `/tmp/android-runner/emu-crash-*.db` into
  the diag directory (artifact `it-diag-shard-K`).
- **Fallback if still failing:** `-gpu swiftshader_indirect` on the shard
  `emulator-options`.
- Related: the hang AFTER a green verdict is a different failure, see
  [Emulator teardown hang](#emulator-teardown-hang).

<a id="emulator-teardown-hang"></a>

### Emulator teardown hang (phase 660, 2026-12-12)

- **Symptom:** an emulator-runner step passes its tests, then hangs in the
  action's own teardown until the step cap. The cap makes the outcome
  `failure`, so the next attempt runs and the shard goes red with every test
  green.
- **Evidence:** run 48990564495, shard 6/9: 3 attempts, each 92/92 tests
  passed, each hung after `emu kill` until `timeout-minutes: 35`. The same
  hang in the selected-flow, profile and patrol steps had no step cap and
  ate the job ceiling (120 / 60 / 45 min).
- **Mechanism:** the action's `post` runs `adb emu kill`, then waits on the
  emulator's stdio. `netsimd` (or qemu) can outlive the kill and keep it open.
  The action only logs a failed `emu kill` (`killEmulator` catches and logs at
  the pinned SHA), so the hang is the wait, not the kill.
- **Fix:** the script stops the emulator itself, after the verdict and while
  the step is still running: `bash tool/ci/it_diag.sh stop-emulator`
  (`adb emu kill` bounded by `IT_DIAG_ADB_TIMEOUT`, poll
  `pgrep -x qemu-system-x86` up to `IT_DIAG_EMU_EXIT_WAIT` = 30 s, then
  `pkill -KILL -x` qemu + netsimd; always exit 0). Never `pgrep -f` (matches
  its own command line).
- **The wrapper:** the runner runs each script line in its own `sh -c`, so the
  last line captures the code and exits with it:
  `...; rc=$?; bash tool/ci/it_diag.sh stop-emulator; exit $rc`. Profile and
  patrol lines keep `RC`. Patrol's two early exits (build failure, gallery
  seed failure) are wrapped too. For shards it runs after `it_diag.sh run`
  returns, so the run diagnostics still see the live emulator. A wiring test
  requires all 9 emulator-runner steps to end with it.
- **Step caps (D5):** patrol 32 (job ceiling 45 minus ~8 min setup); shards
  stay 35; profile has none (last step, job ceiling 60).
- See also [device loss](#emulator-device-loss).

<a id="job-integration-profile"></a>

### integration-profile (2026-06-18, finding 6)

Profile-mode integration drive (2026-06-18 debug↔release divergence
safeguard; finding 6).

`flutter test` ALWAYS runs JIT/debug with asserts ON; it has no
`--profile`/`--release` flag (verified: "Could not find an option named
--profile"). So the debug flow jobs only catches "debug-fails /
release-works" (our logout CircularDependencyError). To ALSO catch the
INVERSE — "release-fails / debug-works", where a STRIPPED assert changes
behaviour on a critical flow — we re-run the logout/auth-cascade flow in
PROFILE mode via `flutter drive` (asserts stripped, AOT, release-like). It is
scoped to logout_flow_test (the critical auth-cascade flow) to keep the AOT
compile bounded.

WHAT THIS JOB ACTUALLY RE-GUARDS (corrected 2026-07-22 — the earlier
wording above overstated it). It does NOT re-guard the
CircularDependencyError that `logout_flow_test.dart` was written for:
Riverpod's `_debugAssertCanDependOn` is `kDebugMode`-only, so with asserts
stripped that specific regression CANNOT fire here — in profile this test
can never fail for its own stated reason. What the job legitimately is:
a "does the critical auth flow still work end-to-end with asserts OFF"
smoke test. Its value is the assert-stripping-changes-behaviour class in
general, and it has already paid for itself once — it is how the silent
`enterText` drop was found (`tester.enterText` no-ops in profile unless the
harness registers the text-input mock; see
`scripts/forbid_missing_test_text_input.sh`). Do not describe this job as
the profile-mode counterpart of the cyclic-invalidation guard; it isn't.

DO NOT ADD SCREENSHOT CAPTURE HERE — it will only ever produce black
frames. `LoginScreen.initState` acquires `screenProtectionProvider`, whose
`_enable()` starts with `if (kDebugMode) return;` (see
`lib/core/security/screen_protection.dart`). So FLAG_SECURE is set in
PROFILE but not in debug, and `adb shell screencap` on this job returns an
all-black image (confirmed on a physical device, 2026-07-22). Debug this
job from `adb logcat` / the driver's stdout, not from screenshots.

WHY THIS JOB IS GATED (not per-PR), matching the `patrol` job idiom exactly:
  The profile AOT compile adds ~1.5–3 min to the critical path on every PR.
  The inverse-divergence class it guards is rare and the auth flow changes
  seldom, so per-PR cost is not justified. It therefore runs only on:
    • every push to `dev` (683 D2),
    • the nightly (nightly.yml -> workflow_dispatch on dev),
    • manual `workflow_dispatch`,
    • PRs explicitly labelled `run-patrol` (the same opt-in label the patrol
      native-E2E job uses — both are the heavy emulator-AOT tier).
  It is a SEPARATE job, so it never blocks the fast `gates` /
  flow jobs, and the per-PR debug flow runs are untouched.

<a id="profile-one-line"></a>

### integration-profile: one physical line

AOT, asserts stripped, release-like — the inverse of the debug
`flutter test` pass. Uses the standard host driver in
test_driver/integration_test.dart.

ONE PHYSICAL LINE, deliberately — do NOT reformat with backslash
continuations for readability. android-emulator-runner executes each
physical line of `script:` as its own `sh -c` invocation, so a
trailing `\` is passed as a literal argument rather than continuing
the command: `flutter drive \` alone yields `Target file "\" not
found.` and the job dies before the driver starts. The `integration-shard`
job follows the same rule (long single lines joined with `;`).
This bit us for real: the job is label-gated, so the break sat
undetected from 2026-07-07 until a `run-patrol` label first ran it.

<a id="adb-missing"></a>

### Integration shards: platform-tools left without adb (2026-11-27)

Run 45997515517 (PR #203), shard 4/8: the emulator booted in 20 s, but the
android-emulator-runner action logged `Unable to locate executable file: adb`
every 2 s until `emulator-boot-timeout` (300 s), could not run `adb emu kill`,
and the step idled to its 35-min cap. All 3 attempts repeated it on the same
runner (the broken `platform-tools` persists; the action's `sdkmanager --install
platform-tools` treats it as installed), so the shard lost ≈ 1 h 45 min with no
test run. The other 7 shards on the same image were fine — a runner/SDK-download
flake, not a test hang.
`tool/ci/ensure_adb.sh` runs as EVERY shard attempt's `pre-emulator-launch-script`
(after the action's SDK install, before launch): a no-op when
`$ANDROID_HOME/platform-tools/adb` is executable; otherwise it removes
`platform-tools`, reinstalls it (3 tries, 10 s / 20 s backoff, `sdkmanager` log
tail on each failure) and fails the attempt fast with `::error::adb missing`
(≈ 30 s + install time) instead of idling to the cap, so the existing retry
loop gets a fresh attempt. The repair runs only when
`RUNNER_ENVIRONMENT=github-hosted`: a self-hosted runner's SDK may be shared by
concurrent jobs, so there (or when unset) the script deletes nothing and fails
fast with `::error::adb missing` — fix the runner's platform-tools by hand.
A failing guard fails the attempt (no `|| true`).
Tests: `scripts/test/ensure_adb_test.sh` (fake SDK: present → no-op, missing +
repaired → 0, repair fails → 1 within the 2-min budget, self-hosted/unset →
1 with platform-tools untouched).
