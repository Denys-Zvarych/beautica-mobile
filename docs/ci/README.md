# CI: `pr-validate.yml`

One workflow, no reusable workflows, no test selection (phase 692). Each YAML comment points here with
`# why: docs/ci/<topic>.md#<anchor>`. Other topics: [tz-sweeps.md](tz-sweeps.md),
[emulator-integration.md](emulator-integration.md), [patrol.md](patrol.md), [static-guards.md](static-guards.md).

## Profiles

`plan` (`tool/ci/ci_profile.sh`) picks one: `pr` = pull request into `dev` without the label `full-ci`;
`full` = everything else (push, dispatch, nightly, promotion, unreadable input, empty diff).

| Check | `pr` | `full` |
|---|---|---|
| `static`, `analyze`, `unit` (all files), `goldens` + DST files, host flows, release APK | yes | yes (+ coverage, debug APK) |
| Emulator flows | smoke list + host-excluded list + up to 10 changed flows | all |
| Patrol API 34 / 36 | 34 on native paths; both with `run-patrol` | both, except push to `main` |
| Tokyo and Honolulu sweeps | no | yes |
| Profile drive | `run-patrol` | push to `dev`, dispatch and nightly |

A docs-only `pr` diff (`docs/**`, `**/*.md`) runs `static` and `analyze` only. Changed flows over the
10 limit run after the merge (listed in the job summary).

## Jobs

Required checks: `ci-gate`, `Scan for secrets`, `Promotion source (dev|main)`. Judged by `ci-gate`:
`plan`, `static`, `analyze`, `unit`, `tz-sweeps`, `goldens`, `apk`, `coverage` (never blocks),
`integration-host`, `integration-shard`, `integration-profile`, `patrol`, `prove`. Reporters on a
`dev` push: `dev-red-report`, `ci-health`.

<a id="trust"></a>

## Trust

- `plan`, `prove` and `ci-gate` run `ci_profile.sh`, `ci_shards.sh`, `prove_tests_ran.sh` and
  `pr_gate.sh` from the merge commit's first parent (current base tip). Base has all four: base's
  `tool/ci`. None: the PR's, with a warning. Some: red. They run no PR code and use no local action or cache.
- This protects against mistakes, not intent: a PR can edit the workflow file. Review is the lock.
- Secrets only off `pull_request` (`ci-trusted-secrets` Environment). Fork PRs: `ubuntu-latest`, read-only.
- Runners come from `vars.CI_RUNNER_LINUX` / `CI_RUNNER_KVM` (fork-guarded), fallback `ubuntu-latest`.
- A comment in the workflow is at most 3 lines and links here. Renaming an anchor means updating its pointers.
- A guard or script test that exists in base but not in the PR is red until listed in `scripts/retired_checks.txt`.

<a id="run-name"></a>

## Run titles

`label-noop PR <n>` (irrelevant label; `tool/ci/mirror.sh` skips it), `dispatch:<reason>:<token>`
(nightly.yml finds its run), else default.

<a id="triggers-no-schedule"></a>

## Triggers

No `schedule:`: it runs the workflow file of the default branch against other code. `nightly.yml`
dispatches this workflow. Guard: `scripts/forbid_schedule_in_pr_validate.sh`. Pull request types:
`opened, synchronize, reopened, labeled`. Draft PRs run like any other.

Nightly skip rule (`nightly.yml`, scheduled start only): a ref is skipped when its HEAD has a run of
this workflow that came from a push to the ref or is a nightly (`dispatch:nightly:*`), and is not
finished yet, or is green and started less than 7 days ago. Else it runs: a red, cancelled or missing
run is tried again, and a quiet branch runs every 7 days (date-dependent tests). Pull request runs and
manual dispatches do not count. An API error is a red job. A manual start of `nightly.yml` never skips.

<a id="concurrency"></a>

## Concurrency

Only pull request runs cancel. A label other than `full-ci` / `run-patrol` gets its own `-noop` group.
Every `dev` push and every dispatch gets its own group, so no merge is left untested.

<a id="job-plan"></a>

## plan

Profile, `patrol_matrix`, shard counts and lists (`ci_shards.sh`, from the tree, longest file first by
size): unit = files/260 (max 6), host = flows/100 (max 3), emulator `pr` = flows/8 (max 6), `full` =
flows/20 (max 12). `build/`, `.dart_tool/`, `trusted/` in a diff is red.

<a id="job-gates-fast"></a>

## static

Guards and script tests are discovered: `scripts/verify_guards.sh` (normal, then `--self-test`), every
`scripts/test/*.sh` and `scripts/perf/tests/*.test.sh`. Plus shellcheck, the Patrol retry gate
self-test and the error-code contract.

<a id="job-gates"></a>

## analyze

Codegen, OpenAPI drift, format, `flutter analyze`, iOS usage strings, `dart test` in
`tool/ci/affected_tests` (CI script and workflow tests).

<a id="gates-selector-pub-cache"></a>

Its lock file is part of the pub-cache key (`extra-pub-key-files`).

<a id="macos-no-flutter-cache"></a>

## flutter-setup cache

macOS never saves the SDK / pub cache (about 2 GB per entry). On a PR, flutter-action's cache is the one
accepted cache save: a PR cache is readable only by that PR, and without it every job downloads the SDK.
Input `cache: 'false'` (the signed `apk` leg) turns both caches off; `release-aab` `build` passes it too, on top of `cache-mode: none`.

<a id="job-unit"></a>

## unit

All test files outside `test/golden/`, file-level shards, run by `tool/ci/run_list.sh` (fails on a
missing file, a failure or 0 passes). No automatic rerun.

<a id="goldens-step"></a>

## goldens

All alchemist goldens, then the three files with DST tests under `TZ=Europe/Kyiv`. Failure diffs are uploaded.

<a id="job-apk"></a>

## apk

The release build on every non-docs PR; the debug build in `full` only.

<a id="apk-needs-gates-fast"></a>

`apk` needs `plan` only (name kept for the YAML pointer).

<a id="apk-environment"></a>

Only the release leg off `pull_request` names `ci-trusted-secrets` (branch policy dev/main).

<a id="apk-keystore"></a>

The keystore is never decoded on `pull_request`; it goes to `$RUNNER_TEMP` (mode 600) and is removed `always()`.

<a id="apk-build-debug"></a><a id="apk-base-url"></a>

URLs come only from `config/env/{staging,prod}.json`, without `/api/v1`.

<a id="apk-release-compile-check"></a>

PRs build the release APK with the debug key (`BEAUTICA_ALLOW_DEBUG_SIGNED_RELEASE=1`), never distributed.

<a id="apk-uploads-disabled"></a>

APK uploads are disabled (storage quota).

<a id="apk-gradle-cache"></a>

`apk` restores the Gradle cache only; emulator shard 1 saves it off `pull_request`.
The signed release leg (off `pull_request`) restores no cache: other `main` jobs can write it.

<a id="gradle-mirror-release"></a>

`release-aab.yml` also resolves through Google's Maven Central mirror (accepted, phase 680 D3).

<a id="job-coverage"></a><a id="coverage-environment"></a><a id="coverage-upload"></a>

## coverage

`full` only, non-blocking: merges shard lcov (lcov pinned to `ubuntu-24.04`) into the job summary. No
codecov token; the PR upload is tokenless and best-effort.

<a id="host-tier"></a>

## Host flows

`integration-host` runs every flow except `tool/ci/host_exclude_flows.txt` on the fake-clock binding with
plain `flutter test`, under `HOST_SHARD_TIMEOUT` (`tool/ci/run_host_flow.sh`). Blocking.

Local hunt for missing waits (not run by CI): `--dart-define=E2E_SLOW_GET_MS=1500` delays every
`FakeBackend` GET and turns animations off; without it nothing changes.

## prove

`prove_tests_ran.sh` reads the raw event streams (artifacts `ev-*`, newest attempt). Red on: missing
stream or `done`, load error, any failed test, a skip in the Kyiv stream, a test file without a real pass
(except `tool/ci/no_pass_ok.txt`), over 1% of a tier skipped, a flow without its host or emulator pass,
and on a pull request any failed emulator test, also when a later attempt passed.

<a id="job-ci-gate"></a>

## ci-gate

`if: always()`. `tool/ci/pr_gate.sh` recomputes the profile and needs `success` from every job that profile
owes. On an irrelevant label it mirrors the newest real run of the same PR and commit.

<a id="ci-gate-timeout"></a>

205 min: a mirror may wait for the real run (poll 3 min + watch 200 min).

<a id="dev-red-report"></a>

## Red `dev`

Pushes to `dev` and both nightlies run `full`. `dev-red-report` / `nightly.yml` run
`scripts/ci/report_dev_red.sh`: one issue per branch labelled `ci-dev-red` (`ci-main-red`), comment on the
PR, closed by the next green. While a `ci-dev-red` issue is open, `ci-gate` fails a `dev` -> `main` PR (on
every event, labels included). Fix forward or revert the same day; the fix PR carries `full-ci`.
`ci-health` (`scripts/ci/ci_health.sh`) keeps one issue about slow, re-run and flaky runs, and about a red macOS script check on `dev` (`scripts-macos.yml` runs after a merge and on demand, not on PRs; 692 R20).

<a id="patrol-tiering"></a>

## Patrol matrix

| Event | API levels |
|---|---|
| PR on native paths, no label | 34 |
| PR with `run-patrol` (or unreadable labels), promotion, push to `dev`, dispatch | 34 + 36 |
| Other PR, push to `main` | none (job skipped) |
