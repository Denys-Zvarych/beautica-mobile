
# CI: emulator integration (`integration`, `integration-shard`, `integration-verify`, `integration-profile`)

The 2026-07-07 root-cause notes below are the ONLY copy. The original comments cited
`docs/ci_investigation_notes.md`, which never existed in either repo.

<a id="enable-kvm"></a>

`Enable KVM` (KVM is required for hardware-accelerated emulator boot on the runner) is one
composite, `.github/actions/enable-kvm`, used by `integration`, `integration-shard`, `integration-profile` and `patrol`
(phase 402 D14). `workflow_wiring_hygiene_test.dart` pins that and that no `udevadm` is left in the
workflow.

Moved verbatim from `pr-validate.yml` comments, in file order.

<a id="job-integration"></a>

### integration (Fix 4, 2026-06-02; phase 401)

End-to-end integration tests (Fix 4, 2026-06-02).

integration_test/ drives the REAL app widget tree (real screens + real
notifiers + real repository + real generated client + real serialization)
with ONLY the Dio transport socket faked by http_mock_adapter — no live
backend. IntegrationTestWidgetsFlutterBinding requires a device, so this job
boots a headless Android emulator (KVM-accelerated on the runner).

Three jobs (2026-11-06, see [integration-shards](#integration-shards)):

| Job | Name | Does |
|---|---|---|
| `integration` | Integration entry + selected flows (emulator) | chooses the entry; on `selected` runs the selected flows; publishes `entry` (FULL mode: `parts`, nothing built; `parts` + `it_fanout=false` = `deferred`, phase 566 L3, [README](README.md#it-fanout)) |
| `integration-shard` | Integration shard K/8 (emulator) | `entry=parts` only: 8 matrix legs, each one generated shard of the FULL suite |
| `integration-verify` | Integration tests (emulator) | fan-in verdict: `selected` needs `integration`; `parts` needs EVERY shard |

Phase 401: on a `selective` PR only the flows whose own code path changed
run, through a generated, gitignored integration_test/ci_selected_tests.dart
(tool/ci/affected_tests/bin/gen_integration_entry.dart, run from the BASE
commit). D3: when the selection covers >= 70% of a part (all_tests_part1/2.dart,
kept as the D3 reference only), or any hub changed, the entry is `parts` = the
full sharded suite. FULL mode (push, dispatch, nightly, any fail-safe) runs the
shards. D4: skipped when the selector found no flow (ci-gate treats a skip as ok).

Run locally against a connected emulator (see scripts/connect_adb.sh) with:
  flutter test integration_test/edit_profile_flow_test.dart

<a id="integration-timeout"></a>

### integration: job timeout

Backstop for the backstop. Every attempt is individually `timeout`-bounded
inside run_it_attempt.sh, so the job timeouts only cover the emulator action
wedging outside the `script:` block (else GitHub's 6-HOUR default).
`integration` 120 min (setup ~8 min + pre-build <= 15 min + 3 selected
attempts x (boot <= 5 min + <= 1500 s bound)); each `integration-shard` leg
120 min (same sum with the fixed 1500 s bound). Worst case ~8 + 15 + 3 x 30
= 113 min, so three attempts that EACH burn the full bound still fit.
`emulator-boot-timeout: 300` on every attempt (the action's default is
600 s) keeps three boots inside the ceiling. The shard matrix runs
`max-parallel: 11`, so all 11 legs start in ONE wave and the critical path is
the entry job + one 120-min shard, under the ci-gate mirror wait (205 min);
with 6, two waves (2 x 120 min) could exceed it. When the account-wide
limit of 20 concurrent jobs is reached, some legs may briefly queue;
queueing does not fail a job or count toward its timeout.
`fail-fast: false`.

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

<a id="choose-entry"></a>

### integration: choose entry (phase 401)

entry=selected only when the trusted generator ran cleanly and wrote
integration_test/ci_selected_tests.dart, and the trusted attempt script
and pre-build scripts exist. EVERYTHING else (generator or a script missing
on the base, crash, no/odd entry= / count= / tests= line, `none`, D3/cap
fallback) is `parts`: the full sharded suite. Fail-safe to FULL (400 D7).
S1: the target is removed first (a PR-committed dangling symlink would
redirect the write). S3: `--packages=<empty config>` makes the generator
ignore the PR's .dart_tool/package_config.json (it has no imports;
`/dev/null` itself is rejected by dart as an empty packages file).
P4 cap (mobile-perf cycle 2, P1): at most ONE shard's size, 19 flows AND
97 testWidgets (`maxSelectedFlows` / `maxSelectedTests` in the generator,
the same numbers in the YAML, pinned by workflow_wiring_401_integration_test.dart). Above
it the 8 parallel shards finish sooner than one serial selected run, so
the generator answers `parts`.
P3: bound = clamp(480 + 20 * tests, 600, 1500) seconds, `tests` = the
generator's `tests=` line (the testWidgets of the selected flows). The APK
is pre-built ([prebuild-apk](#prebuild-apk)), so the bound covers the tests:
~13 s/test healthy, 20 s/test ≈ 1.5x, plus 480 s for install, the warm
incremental build (~1–2 min) and app boots. The upper clamp is the shard
bound (1500 s): the selection cap is one shard (74 tests), so the largest
selection is the largest shard's workload (~17 min healthy, 1500 s ≈ 1.5x);
the 480 s offset only pads small selections. It also keeps 3 attempts
inside the 120-min job ([integration-timeout](#integration-timeout)). The old clamp(420 + 45 * flows,
600, 1500) timed out healthy selections of 10+ flows (~3.95 tests/flow:
40 flows needed ~2450 s).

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
step fails. The selected family runs the base-owned copy from trusted/
(absent on the base => `parts`); the shards run the PR-tree copy.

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
[part-attempts](#part-attempts) and [integration-shards](#integration-shards).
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

### integration: selected-flow attempts (audit cycles 1, 4)

Selected-flow attempts (audit cycle 1). The pass/fail decision, the
scaled timeout (P3) and the deterministic-failure detection (P5) live in
ONE base-owned script, tool/ci/run_it_attempt.sh, run from trusted/ (P7).
Attempt 3 is skipped when attempts 1 and 2 failed with the SAME failing
tests (`deterministic=true` output of attempt 2); crash/hang/offline
flakes keep all three attempts. Pass/fail is judged from the host-side JSON
test protocol (`--file-reporter json:$RUNNER_TEMP/it-sel/events.json`, needs
jq) -- never from stdout, which a test's print() can forge (audit cycle 4).

Cancelled tests (2026-11-06). When the emulator dies mid-run (device loss,
see [emulator-device-loss](#emulator-device-loss)), package:test emits `testDone
result=error` with NO `error` event for every remaining test, and the
GitHub reporter still prints those tests with a ✅, so a ✅ in the log can
mean the test was cancelled. run_it_attempt.sh counts them as cancelled,
not failed: if there are no real failures it prints `SELECTED FLOWS:
CRASHED after <last passing test>; N tests cancelled ... — retryable` and
clears the failset, so a crash point that repeats never triggers the
deterministic skip. The failset holds real failures only. The selected
attempts run with `-gpu guest`, same as Patrol (see
[patrol.md#patrol-gpu-guest](patrol.md#patrol-gpu-guest)).

<a id="part-attempts"></a>

### integration: part attempts (2026-11-06, replaced the same day)

The six full-mode part attempts (`all_tests_part1/2.dart`) used to gate on
stdout: no `EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK` banner and at least
one ✅. That gate passed runs the emulator had killed partway, because the
GitHub reporter prints ✅ for cancelled tests (PR #135 full run: part 1 ran 1
test, part 2 ran 82 of about 300; PR #134 was similar). They also ran
without `-gpu guest`, so the host-GPU ColorBuffer crash was what killed them.
With the JSON verdict and `-gpu guest` every test really runs, and ~300
tests per part at ~12-14 s each (PR #134) need 60-70 min: the 1500 s bound
and the 180-min job could not hold them. Replaced by the shards below.

<a id="integration-shards"></a>

### integration-shard: the FULL suite as 11 shards (2026-11-06; 9 -> 11 on 2026-12-18)

Source of flows: `integration_test/all_tests.dart` (the meta test proves it
imports every flow on disk). Each matrix leg runs
`gen_integration_entry.dart --shard K/11` (PR tree, `--packages=<empty>`),
which writes the gitignored `integration_test/ci_shard_tests.dart`:

- partition: deterministic greedy LPT by per-flow weight (heaviest first,
  ties by name; into the least-loaded shard). Every flow is in exactly one
  shard. 2026-11-06: 149 flows, 588 testWidgets, shards of 73-74 testWidgets
  (18-19 flows);
- weight (phase 576): the flow's measured seconds from the committed
  `tool/ci/affected_tests/it_timings.json`
  (`{"version": 1, "source_runs": [<run ids>], "flows": {"<path>": <seconds>}}`).
  A flow without a timing (new or renamed) weighs `testWidgets count x
  median(seconds per testWidgets of the timed flows)`; with no file, or no key
  naming a current flow, the weight is the `testWidgets(` count (the behaviour
  before 576). A key naming no flow is ignored with a stderr warning. The
  shard header and the step log say which weighting ran and print the
  seconds per shard;
- fail closed: bad K/N, unreadable `all_tests.dart`, a missing or symlinked
  flow, an empty shard, or a malformed timings file (bad JSON, another
  `version`, an unknown key, a non-flow key, a value that is not a positive
  int, a non-file at the path) prints `entry=error` and exits 1, so the leg
  fails;
- why 11 (2026-12-18, architect ruling): runs 50368522245 / 50274195881 had shard 7 overrun the 1500 s bound at 9 shards; real wall is about 1.45x the planned seconds, so the planned max is kept <= 900 s (bound stays 1500 s; step and job caps unchanged).
- `integrationShards` (= 11) in the generator and the YAML matrix `[1..11]` /
  `IT_SHARDS` are pinned equal by `workflow_wiring_401_integration_test.dart`.

<a id="integration-shards-timings-refresh"></a>

Filtered events in `it-diag` (phase 576 D5): each shard attempt step sets
`IT_EVENTS_KEEP: ${{ runner.temp }}/it-diag/attempt-<n>/events.json` (n =
its `IT_ATTEMPT`). `run_it_attempt.sh`'s EXIT trap then writes a copy of the
attempt's `--file-reporter json:` stream there, keeping only the `group`,
`testStart` and `testDone` lines, projected to the fields the refresh tool
reads (`print`/`error` payloads and every `url`/`root_url` -- absolute runner
paths in a public artifact -- dropped, well under 1 MB per shard). It writes a
temp file and renames it, so a failed `jq` leaves no empty or partial
`events.json`. It runs on pass, failure and timeout, keeps the script's exit
code and can never fail the attempt. The existing `it-diag-shard-K` upload
(`!cancelled()`, retention 7 days) carries it; no new artifact. Unset (the
selected attempts, base-owned `trusted/` copy) nothing is written.

Refreshing `it_timings.json` (manual, no CI auto-commit; within the 7-day
artifact retention): for each of the 2-3 newest green full runs, from
`beautica-mobile/`. Take timings only from `push` runs on `dev`/`main` or from
same-repo PR runs -- never from a fork PR's run, whose artifacts the fork
controls and could skew the committed weights. Download into a temp dir outside
the repo, so nothing lands in the tree:

```bash
# this gh has no `-p`: one `-n <artifact>` per shard artifact
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
for r in <run id> <run id> <run id>; do
  for k in 1 2 3 4 5 6 7 8 9 10 11; do
    gh run download "$r" -n "it-diag-shard-$k" -D "$T/$r/it-diag-shard-$k"
  done
done
dart tool/ci/affected_tests/bin/refresh_it_timings.dart --out tool/ci/affected_tests/it_timings.json "$T/<run id>" "$T/<run id>" "$T/<run id>"
```

Only runs whose shard artifacts hold `attempt-N/events.json` count (older runs
predate `IT_EVENTS_KEEP`; the tool reports `0 stream(s)` for them).

It reads every `*.json` under each run dir (so
`it-diag-shard-K/attempt-N/events.json`; the other diagnostics are ignored)
and writes the file with sorted keys: per flow the last testDone minus the
first testStart of its top-level group, only for complete flows (all tests
`success`, all of the group's `testCount` seen, so a failed or timed-out
attempt never under-reports), median over the streams of a run, then median
over the runs. Commit it; `tool/ci/*` forces FULL, so the PR re-runs every
shard with the new weights. The offline replay in
`test/gen_integration_entry_test.dart` (phase 576b acceptance) partitions the
real flows by the committed file and fails if the predicted max-min shard
spread is above 240 s. 2026-12-07 (PR #243): the file was refreshed from run 47862696792 alone (9 shards, 186/186 flows; the dev push run 47869864795 held no shard artifacts), replacing the portfolio estimates; add a 2nd/3rd run at the next refresh. 2026-12-04 (phase 592): the file is committed (runs
46986706303 + 46279705374, 181/181 flows timed, 8136 s in total): predicted
8 shards of 1015-1019 s, max 1019 s, spread 4 s (since 2026-12-07 phase 613 the suite runs as 9 shards, see the fallback below) (count weighting was 804-1279 s,
spread 475 s). Run 46151314179 was tried as a 3rd source but its artifacts predate
`events.json` (0 streams), so the file stays on 2 runs. Refresh it (same commands, the 2-3 newest green full runs,
because artifacts live 7 days) when any of these happens: the generator prints
`IT timings stale` (untimed flows > 5 % of the weight); any shard attempt
exceeds 1430 s or times out (rc=124) (see the 9-shard fallback below); a full run's shard attempt walls spread by
more than 300 s; or 4 weeks after the refresh date recorded here (2026-12-04). Ship it
as its own `fix/ci-it-timings-*` PR (periodic refreshes always go in their own PR; a PR that ADDS integration flows instead refreshes the file in its own commit on that branch, so the new flows are timed before merge -- phase 676 P-2b).

2026-12-21 (phase 676 P-2b, branch `feat/google-sign-in`): refreshed from runs 50778430212 (PR #331 head fe0ee451, 11 shards, 11 streams, includes the 5 `social_google_*` flows) + 50274195881 (9 streams) + 50368522245 (10 streams); 199/199 flows timed; predicted 11 shards of 839-840 s, max 840 s. Shards 10-11 of the two older runs did not exist (they ran 9-10 shards).

2026-12-21 (phase 677, branch `feat/sign-in-methods`): refreshed from runs 50810004354 (PR #332 head a3212685, 11 streams, includes the 5 M677 flows) + 50778430212 (11 streams) + 50368522245 (10 streams); 204/204 flows timed; predicted 11 shards of 863-868 s, max 868 s.

2026-12-21 M679: added 2 keys from PR #335 run 50884814762 (not a full refresh; that run was not fully green).

9-shard fallback (phase 592 R1, separate from the refresh triggers; TAKEN 2026-12-07 on PR #243, architect decision B: the portfolio multi-pick flows pushed the 8-shard split over the capacity target, so `integrationShards = 9` with the 1500 s bound unchanged): if any
shard attempt on the phase-592 PR run or the next 3 full `dev` runs exceeds
1430 s, or ends rc=124, set `integrationShards = 9` (plus the shard matrix in
`pr-validate.yml` and its wiring pins). Do NOT raise the 1500 s bound. The same
follow-up is owed as soon as the D6 pin fails (predicted max shard > 1049 s).

Each leg: fresh emulator per attempt, `-gpu guest`, `bash tool/ci/run_it_attempt.sh
integration_test/ci_shard_tests.dart shard.log 1500 "$RUNNER_TEMP/it-shard"
"SHARD $IT_SHARD"`, 3 attempts with the deterministic skip (same real failing
set twice, or two timeouts in a row), after the one pre-build
([prebuild-apk](#prebuild-apk)). Bound: tests only, ~74 tests x ~13 s ≈
16 min + install ≈ 17 min healthy; 1500 s ≈ 1.5x. Bound rule (phase 576
D6, pinned by `workflow_wiring_401_integration_test.dart`, partition rebuilt with the
generator's own weights): without `it_timings.json`, bound >= 1.2 x the
largest shard's testWidgets x 12 s; with it, bound >= ceil(1.2 x the largest
shard's seconds) + 240 s (attempt overhead: install, launch, group start-up;
measured mean 168 s, worst about 410 s, phase 592), and
the count rule is not applied (a fast shard may hold more than 104
testWidgets). Both keep 8 + 15 + 3 x (5 + bound/60) <= 120 min. Margin policy: every
bound (shard and selected) sits at 1.2-1.5x the healthy time, the selected
one capped at the shard bound 1500 s; these are estimates
until the first green full run, when the bounds are re-measured from the
real per-shard / per-test times and reset into that band.
`fail-fast: false`: one failing leg never cancels the others.

The script and the generator come from the PR tree, not `trusted/`: FULL mode
has no trusted checkout, and an edit under `tool/ci/**` forces FULL mode
(rules.yaml), so in a selective fallback the PR copy equals the base.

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
  unchanged. Self-test: workflow_wiring_401_integration_test.dart `shard attempts: ...` pins the
  full `emulator-options` string. Read the next run as: shards pass => Vulkan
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
- **Selected flows (D3):** they use the base-owned copy
  (`trusted/tool/ci/it_diag.sh`) behind a `test ! -f` guard, like their attempt
  script. On the phase's own PR the base has no `stop-emulator`: one
  `::error::unknown subcommand` annotation, exit ignored (`rc` is kept).
- **Step caps (D5):** selected flows 35 (5 + (1500 + 60) / 60 < 35;
  15 + 3 x 35 = 120); patrol 32 (job ceiling 45 minus ~8 min setup); shards
  stay 35; profile has none (last step, job ceiling 60).
- See also [device loss](#emulator-device-loss).

<a id="integration-verdict"></a>

### integration-verify: the verdict (fan-in)

Named `Integration tests (emulator)` (the old single job's check name). It
runs unless the run is cancelled or `integration` was skipped (no flow), and
fails closed: `integration` must be `success`; `entry=selected` needs nothing
more; `entry=parts` needs `integration-shard` = `success` (a matrix result is
`success` only if EVERY leg passed; skipped is RED); `entry=deferred` (phase
566 L3, draft PR / push) is green only when `plan.it_fanout` is `false`, and
prints the deferral to the job summary; any other entry is RED.
`ci-gate` (required, with `Scan for secrets` and `Promotion source (dev|main)`)
needs `integration`, `integration-shard` and `integration-verify`.

<a id="job-integration-profile"></a>

### integration-profile (2026-06-18, finding 6)

Profile-mode integration drive (2026-06-18 debug↔release divergence
safeguard; finding 6).

`flutter test` ALWAYS runs JIT/debug with asserts ON; it has no
`--profile`/`--release` flag (verified: "Could not find an option named
--profile"). So the fast `integration` job above only catches "debug-fails /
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
    • the nightly (nightly.yml -> workflow_dispatch on dev),
    • manual `workflow_dispatch`,
    • PRs explicitly labelled `run-patrol` (the same opt-in label the patrol
      native-E2E job uses — both are the heavy emulator-AOT tier).
  It is a SEPARATE job, so it never blocks the fast `gates` /
  `integration` jobs, and the per-PR debug `flutter test integration_test/
  all_tests.dart` pass in `integration` is untouched.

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
found.` and the job dies before the driver starts. The `integration`
job above follows the same rule (long single lines joined with `;`).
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
The `integration` entry job's 3 selected-flow attempts run the BASE-owned copy
(`trusted/tool/ci/ensure_adb.sh`, like their attempt script), so a PR cannot
replace the guard; on a base that predates the script the hook is skipped
(`test ! -f || bash`), and a failing guard still fails the attempt (no `|| true`).
Tests: `scripts/test/ensure_adb_test.sh` (fake SDK: present → no-op, missing +
repaired → 0, repair fails → 1 within the 2-min budget, self-hosted/unset →
1 with platform-tools untouched) and the 566 group in `workflow_wiring_566_test.dart`
(hook on every shard and entry attempt, every `# why:` link resolves).

<a id="where-the-emulator-suite-runs"></a>

### Where the emulator suite runs (phase 598 / 603 WP10)

`plan.sh` output `emu_scope` decides what `integration-shard` (11 shards) runs; details and the exact
conditions are in `docs/ci/README.md#emulator-scope`.

| Trigger | Emulator suite |
|---|---|
| push to `dev` | FULL |
| promotion PR (`dev` -> `main`) | FULL |
| nightly (dispatched on `dev` and on `main`) and manual dispatch | FULL |
| PR into `dev`, `CI_HOST_TIER` unset or `required` (default), no `.github/**` / `tool/ci/**` change | NARROW: `device_smoke_flows.txt` ∪ `host_exclude_flows.txt` (no emulator shards at all when the exclude list is empty and `device=false`) |
| any PR with `CI_HOST_TIER=shadow` or an unknown value | FULL |
| any other case (other base, unknown diff, unreadable labels or flow lists) | FULL |

The flows a narrowed PR leaves off the emulator run on the host tier (fake-clock binding), which is
blocking only in `required` mode. Kill switch: `docs/ci/README.md#host-tier-kill-switch`.
