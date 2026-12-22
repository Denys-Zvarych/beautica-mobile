
# CI: `pr-validate.yml`

Mobile CI is ONE workflow file, `.github/workflows/pr-validate.yml` (phase 402 D14: no reusable
workflows). This folder holds the narratives that used to live in its comments. Each YAML comment
points here with `# why: docs/ci/<topic>.md#<anchor>`.

| Topic | File |
|---|---|
| Job map, trust, comment policy, plan / apk / coverage / tests-ran / ci-gate notes | this file |
| Kyiv DST leg, Tokyo and Honolulu sweeps | [`tz-sweeps.md`](tz-sweeps.md) |
| `integration` + `integration-profile` (emulator, 2026-07-07 root cause, external timeout) | [`emulator-integration.md`](emulator-integration.md) |
| `patrol` native E2E | [`patrol.md`](patrol.md) |
| `forbid_*` static guards in `gates-fast` / `gates` | [`static-guards.md`](static-guards.md) |

## Job map

17 jobs. Required checks (rulesets "Protect dev" / "Protect main"): `ci-gate` (this workflow),
`Scan for secrets` (gitleaks) and `Promotion source (dev|main)` (promotion-source.yml). Every
`runs-on` is a repo variable with today's image as fallback ([runner-vars](#runner-vars)).

| Job id | Check name | needs | Runs when | Notes |
|---|---|---|---|---|
| `plan` | Plan (mode + diff) | none | every non-noop event | [plan](#job-plan) |
| `gates-fast` | Static guards (no Flutter) | none | every non-noop event | [gates-fast](#job-gates-fast) |
| `gates` | Analyze & Gates | none | every non-noop event | [gates](#job-gates) |
| `selector-tests` | Selector tests (leg) | plan | non-noop event; `fast` always, `e2e` (both tag halves) unless `selector_needed == 'false'` | [selector-tests](#job-selector-tests), [selector-needed](#selector-needed) |
| `unit` | Unit tests (shard N) | plan | full, or selective with units | [unit](#job-unit) |
| `tz-sweeps` | TZ sweep (zone) | plan | full, or selective with tz files | [tz-sweeps.md](tz-sweeps.md#job-tz-sweeps) |
| `goldens` | Golden regression tests | plan | full, or selective with goldens | [goldens](#goldens-step) |
| `apk` | Build APKs (variant) | plan | full, or a native-surface PR; draft PR = release leg only | [apk](#job-apk), [apk-pr-release-only](#apk-pr-release-only) |
| `coverage` | Coverage (merge shards) | plan, unit | whole-suite runs; non-blocking | [coverage](#job-coverage) |
| `test` | Test & Build (aggregate) | unit, tz-sweeps, goldens, apk | always (bootstrap bridge) | [test](#job-test-aggregate) |
| `tests-ran` | Tests actually ran | plan, unit, tz-sweeps, goldens | plan ok, mode != none | [tests-ran](#job-tests-ran) |
| `integration` | Integration entry + selected flows (emulator) | plan | full (entry only), or selected flows | [emulator-integration.md](emulator-integration.md#job-integration) |
| `integration-shard` | Integration shard K/8 (emulator) | plan, integration | entry = parts (full suite); `deferred` skips; shards balanced by measured seconds when `it_timings.json` exists, else by `testWidgets` count; each attempt keeps its filtered events in `it-diag-shard-K` (`IT_EVENTS_KEEP`) for the [refresh](emulator-integration.md#integration-shards-timings-refresh); bound rule per [D6](emulator-integration.md#integration-shards) | [emulator-integration.md](emulator-integration.md#integration-shards), [it-fanout](#it-fanout) |
| `integration-host` | Integration tests (host, fake clock, shard K/2) | plan, integration | entry = parts; a `ci-gate` need: gate.sh demands `success` by default (`host_tier=required`, 603 WP10); only the opt-out `CI_HOST_TIER=shadow` ignores it and sets `continue-on-error` | [host-tier](#host-tier) |
| `parity-check` | Parity ledger (host vs emulator) | plan, integration, integration-shard, integration-host | both tiers ran; a report only: always `continue-on-error`, a mismatch is a `::warning::` + job summary (exit 0), never a `ci-gate` need and never listed by `dev-red-report` | [parity-check](#parity-check) |
| `integration-verify` | Integration tests (emulator) | plan, integration, integration-shard | integration ran | [emulator-integration.md](emulator-integration.md#integration-verdict) |
| `integration-profile` | Integration profile drive (emulator) | none | dispatch, or `run-patrol` | [emulator-integration.md](emulator-integration.md#job-integration-profile) |
| `patrol` | Patrol native E2E (emulator) (API N) | plan | dispatch, `run-patrol`, native PR | [patrol.md](patrol.md#job-patrol) |
| `ci-gate` | ci-gate | all of the above | always | [ci-gate](#job-ci-gate) |

<a id="trust"></a>

## Trust summary

- **Base-owned** (checked out from the PR base commit as `trusted/` or by a base-only sparse
  checkout): the planner, CI-paths guard, selector, resolver and shard script (`plan`; the guard
  falls back to the PR copy only while the base lacks it), the integration entry
  generator and `run_it_attempt.sh` (`integration`), the tests-ran checker and floor
  (`tests-ran`), and `gate.sh` / `mirror.sh` (`ci-gate`). A PR cannot edit the code that judges it.
- **PR head**: the workflow file itself (protect `.github/**` with CODEOWNERS / required review),
  every local `uses: ./…` composite (they load from the PR head), and all app and test code.
- **Rule (D14):** a local `uses: ./…` never appears in `plan`, `tests-ran` or `ci-gate`, and never
  holds selection or verdict logic.
- **Secrets:** only on non-PR events, through the `ci-trusted-secrets` Environment (branch policy
  dev/main). A pull_request run gets none.
- **Follow-up trigger (D14):** once phase 402 is on BOTH `dev` and `main`, move the `tests-ran` /
  integration verdict glue into base-owned `tool/ci/` scripts with a fail-safe-to-FULL bootstrap.

<a id="comment-policy"></a>

## Comment policy (phase 402 D14)

- A comment in `pr-validate.yml` is at most 3 lines: what / why, then
  `# why: docs/ci/<topic>.md#<anchor>`.
- `workflow_wiring_hygiene_test.dart` fails on any run of more than 4 consecutive comment lines.
- Longer narratives, incident notes and measurements go in this folder, verbatim, under a stable
  `<a id="…"></a>` anchor. Renaming an anchor means updating every pointer to it.
- Do not edit the `run:` bodies of the pre-400-pinned steps (unit `Test`, goldens, DST, Tokyo,
  Honolulu) to change comments: `pipeline_e2e_test.dart` compares them line by line.
- Test-pinned phrases stay in the YAML: `PR coverage is BEST-EFFORT`, `dev / main runs`, and the
  `# End-to-end integration tests` header.

## Narratives

Moved verbatim from `pr-validate.yml` comments, in file order.

<a id="run-name"></a>

### `run-name`: load-bearing run titles

Cosmetic + load-bearing: an irrelevant-label (noop) event is titled `label-noop ...`
so ci-gate's mirror mode (tool/ci/mirror.sh) can exclude noop runs when it looks
up the real run for the same head SHA. A workflow_dispatch run is titled
`dispatch:<reason>:<token>` so nightly.yml can find exactly the run it dispatched.
Every other event keeps GitHub's default title ('').

<a id="triggers-no-schedule"></a>

### Triggers: no `schedule:` (phase 396)

Phase 396 — NO `schedule:` here, deliberately. A `schedule` event always runs
the workflow file from the DEFAULT branch (main) while the nightly then
tested dev's code; the resulting workflow/code skew broke the patrol job for
four nights running. The nightly is now `.github/workflows/nightly.yml`,
which dispatches THIS workflow on `main` and, since 603 WP8, `dev` (main only from 2026-11-16)
so workflow and code come from the same branch, then waits for the dispatched
run (found by its `dispatch:nightly:<token>` run title) and fails when it
fails. Guarded by scripts/forbid_schedule_in_pr_validate.sh.

pull_request types (phase 566): `opened, synchronize, reopened, labeled,
ready_for_review`. `ready_for_review` is the event that fans a draft's head
out to the full integration suite ([it-fanout](#it-fanout)).

<a id="dev-red-report"></a>

### Red `dev` safety net (phase 603 WP8)

Pushes to `dev` and both nightlies run FULL; PRs may be lighter, so these are what catches a miss.

  * `nightly.yml` dispatches pr-validate on `dev` AND `main` (matrix over the ref), waits for each run,
    and fails when either is red. A `report` job (the only holder of `issues: write` there) then runs
    `scripts/ci/report_dev_red.sh` with each run's verdict.
  * Job `dev-red-report` (pr-validate, push to `dev` only, after `ci-gate`, never one of its needs) does
    the same for the push run. Red: ONE issue per branch, opened or updated in place, titled
    `dev red @ <sha7> — PR #N`, labelled `ci-dev-red` (`ci-main-red` for main; `ci-parity` when the
    `Parity ledger` job failed), with a comment on PR #N (the PR that merged the commit; none = no comment).
    Green: the next run on the branch comments on the open issue and closes it. A cancelled run changes nothing.
  * Promotion block: step `Block promotion while dev is red` in `ci-gate` fails a dev -> main PR while any
    `ci-dev-red` issue is open (an unreadable issue list is red). `ci-main-red` never blocks.
  * Runbook: fix forward or revert on `dev` the same day; the next green push to `dev` closes the issue, then
    re-run the promotion PR's `ci-gate`.
  * Proof: `bash scripts/test/report_dev_red_test.sh` (stubbed `gh`) and the 603 WP8 pins in
    `tool/ci/affected_tests/test/workflow_wiring_603_safety_net_test.dart`.

<a id="patrol-tiering"></a>

### Patrol tiering (phase 603 WP9 / 599)

`plan` emits `patrol_matrix` (JSON include list); the `patrol` job runs `matrix.include: fromJSON(...)`.

| Event | `patrol_matrix` |
|---|---|
| PR, `native=true`, no `run-patrol` label | API 34 only |
| PR with the `run-patrol` label | 34 + 36 |
| Promotion PR `dev` -> `main` | 34 + 36 |
| Push to `dev`, `workflow_dispatch` (nightly on `dev` and `main`) | 34 + 36 |
| PR not native and no label; push to any other branch | `[]` (job skipped) |

  * Fail closed: an unset label input (unreadable), an unrecognised event or an empty `patrol_matrix`
    output yields 34 + 36 (the job carries the same fallback literal).
  * `ci-gate`: a skipped `patrol` is green (only `failure` / `cancelled` are red), so an API 34-only PR
    and a no-leg PR pass. A red leg on `dev` fails `ci-gate`, which `dev-red-report` turns into the issue.
  * Proof: the 603 WP9 block in `scripts/test/plan_sh_test.sh` and the WP9 pins in `workflow_wiring_603_patrol_test.dart`.

<a id="concurrency"></a>

### Concurrency groups (phase 396 D4, audit 2026-10-10)

Phase 396 D4 — a superseded PR push stops burning 50-114 min of runner time.
Only pull_request runs are cancellable; dev/main pushes, manual and nightly
dispatches are never cancelled by a newer run.

Group suffixes (audit 2026-10-10):
  * `labeled` events for labels other than full-ci / run-patrol get their OWN
    fixed `-noop` group per PR, so adding e.g. `bug` never cancels the
    in-flight real run; a newer noop run cancels the older one (one mirror
    poller per PR, not one per label). The run itself is a no-op (every job
    below is gated on the same condition).
  * workflow_dispatch gets run_id, so a manual dispatch can never replace the
    pending nightly (a group holds one running + one pending run).
  * Phase 566: `ready_for_review` shares the PR's pull_request group, so
    marking a draft ready cancels its in-flight `synchronize` run.

<a id="job-plan"></a>

### plan (phase 397, 400, 401, 402)

Plan (phase 397) — the ONE place that owns the diff and the run mode.

  mode   full       push (dev/main), workflow_dispatch (manual + nightly),
                    PRs labelled `full-ci`, any failed diff computation,
                    any CI-machinery change (guard), a selector FULL
                    verdict, or ANY selector/selection failure (phase 400 D7)
         selective  the selector's explicit lists (unit / golden / tz /
                    integration), consumed by the unit / tz-sweeps / goldens jobs (phases 400, 402)
         none       nothing selectable changed (docs-only): gates only (D5)
  native true|false PR touches a native surface (patrol gate; the globs of
                    the retired `changes` job); always true on a promotion
                    PR (phase 577)
  *_count           list sizes, so consumers decide with `if:` (D1)

Only THIS job does a full-history checkout (fetch-depth: 0, pull_request
only); every other job keeps its shallow checkout. (Phase 401 audit P1: a
bounded window was measured and dropped, see the phase 401 doc D7.) All logic lives in tool/ci/plan.sh and is
table-tested by scripts/test/plan_sh_test.sh (run by verify_guards.sh).
Phase 400 added the selector steps (base-owned, from trusted/); 402 adds
the unit shard lists + matrix outputs (tool/ci/shard_units.sh, base-owned).

<a id="plan-unit-shards-output"></a>

### plan outputs: unit_shards / unit_shard_count (phase 402 D2/D3/D3a)

Phase 402 D2/D3/D3a: the `unit` matrix. JSON array fed to
fromJSON(): [1,2,3,4] (full), [1..N] (selective, N = ceil(count/80),
max 4), [1] (nothing to run: the job is skipped by its own `if`) or
["whole"] (sharding unavailable: ONE job runs the pre-sharding command).
unit_shard_count is N (1 for "whole", 0 when nothing runs). Both come
from the base-owned tool/ci/shard_units.sh; tests-ran re-proves them.

<a id="plan-trust-model"></a>

### plan trust model (security review 2026-10-10)

TRUST MODEL (security review 2026-10-10). On pull_request the PR can
edit any file in its own checkout, including this planner and (phase
400) the selector + rules.yaml; a PR that makes the selector say
"none" would pass ci-gate with zero tests. So the planner/selector run
from `trusted/` = the BASE commit, against the PR tree in `pr/`.
(The workflow file itself is the PR's own on pull_request; protect it
with CODEOWNERS / required review on .github/**.)
For push / workflow_dispatch both checkouts are the same trusted ref.

<a id="plan-diff-base"></a>

### plan diff base (phase 593)

On `pull_request` the tree under test is GitHub's merge commit `M`. The plan, the guard and the
selector diff `M^1..M` (`M^1` = the CURRENT base tip), emitted as `base` by the `tree` step. They do
NOT use `github.event.pull_request.base.sha`: it stays at the fork point after the base moves, so the
base's later commits (e.g. `tool/ci/**`) were charged to the PR and forced FULL (PR #224).
Fail closed: `base` is empty unless `M` has exactly 2 parents and parent 2 == `pull_request.head.sha`
(plus 40-hex validation). Empty => planner `full` + native, guard `full`; there is deliberately no
`|| base.sha` fallback. `trusted/` still checks out `base.sha` (open question Q1, phase 593).
The selector's `--base-ref` is the plan's `base` output, i.e. the same `M^1`. Push is unchanged
(`EVENT_BEFORE`).

<a id="plan-guard"></a>

### plan guard: `tool/ci/ci_paths_guard.sh` (phase 402 D14)

Independent of the planner/selector (which a PR could try to subvert):
plain workflow shell, base-owned diff. Any change to CI machinery forces
FULL regardless of what the planner decided. Diff base: see [plan diff base](#plan-diff-base).

Phase 402 D14 moved the step body into `tool/ci/ci_paths_guard.sh`. The step keeps its name and
`id: guard`. Like the planner and the selector in the same job, the guard is **base-owned**: the
step runs `$GITHUB_WORKSPACE/trusted/tool/ci/ci_paths_guard.sh` (the base-commit checkout). When
the base commit does not have the script yet (bootstrap: the PR that introduces it) the step never
runs the `pr/` copy; like the planner bootstrap it writes `mode=full` / `run_all=true` to
`GITHUB_OUTPUT` with `::warning::ci_paths_guard bootstrap: base lacks the script, forcing full`.
`trusted/` is the base SHA, so a PR cannot choose the branch. The PR tree is data only: `BASE_SHA` / `HEAD_SHA` arrive by
env and the working directory is `pr/`. Sourcing the script only defines `is_forced` /
`is_forbidden`; `scripts/test/plan_sh_test.sh` table-tests both and runs the step body against
both branches, and `guard_parity_test.dart` checks `is_forced` against `rules.yaml`. Changes to
the script (and to `.github/actions/**`) force FULL through the `tool/ci/*` and `.github/*` arms.

<a id="plan-guard-forbidden"></a>

### plan guard: is_forbidden

Paths that must never appear in a PR diff: build output / tool cache
(gitignored; a committed one is a planted file or symlink aimed at
CI output paths) and a top-level trusted/ (the integration job checks
the base commit out at that name; a PR-made one would shadow it). Fail the plan rather than force-full: there is no
legitimate case, so red is the right signal. Also table-tested.

<a id="plan-selector-setup"></a>

### plan selector setup (phase 400 D1/D8, phase 402 D10)

Phase 400 D1 — the affected-test selector (phase 398), run from the
BASE commit (trusted/) against the PR tree, only when plan + guard
still say `selective`. Plain `dart` (no Flutter): the selector is its
own package so analyzer never constrains the app's codegen toolchain.
D8: no cache feeds the selector (PR-scope cache poisoning); uncached dart pub get from trusted/.
Phase 402: unconditional (was selective-only). A FULL run now needs the
selector too: `--all` + `--shard-list` produce the 4 unit shard lists.

Phase 402 D10 (architect 2026-10-11): these two steps run on EVERY plan
because a FULL run needs `--all` + `--shards-for full`. In FULL mode a
failure here (a transient pub.dev / setup-dart outage) must not turn
`plan` red: the shard step then finds no usable selector and degrades to
`unit_shards=["whole"]` (a strict superset of the tests, so it cannot
under-select) with a ::warning::. In SELECTIVE (and none) mode the
expression is false: a failed Dart setup stays a hard failure, because a
selector that cannot run must never be papered over there. `guard` only
exists on pull_request; elsewhere its output is empty and the plan's own
mode decides. Both expressions are pinned in workflow_wiring_core_test.dart.

<a id="plan-selector-pubget"></a>

### plan selector pub get: bootstrap + D7 fail-safe

Bootstrap (base predates the selector): nothing to fetch; the next
step then finds no base selector and forces FULL.
D7 fail-safe: a failed fetch must not turn the job red; the
selector then exits non-zero and the next step forces FULL (and
the shard step falls back to one whole-suite unit job).

<a id="plan-select-verdict"></a>

### plan Select tests: the one final verdict (phase 400 D7)

The ONE final verdict (job outputs read only this step). D7 fail-safes:
selector exit != 0 (64 usage / 70 internal / anything), missing or
invalid selection.json, or a base without the selector/resolver =>
mode=full. --base-ref is the plan's MERGE-BASE, never the branch tip.

<a id="plan-shard"></a>

### plan Shard unit tests (phase 402 D2/D3/D3a)

Phase 402 D2/D3/D3a — the unit shard lists, from the BASE commit's
tool/ci/shard_units.sh + selector (the `unit` jobs run PR code, so they
only CONSUME these lists). Full: `--all` split 4 ways. Selective:
ceil(unit_count / UNIT_WARN_THRESHOLD) shards, max 4; the threshold is
the resolver's own output, never a second literal here. FAIL-SAFE: every
failure ends in a runnable shape (full -> one whole-suite job,
selective -> one shard with the whole list); this step never goes red.

<a id="job-gates-fast"></a>

### gates-fast (audit F1, phase 402)

gates-fast (audit F1, phase 402) — the grep/awk-only static guards, with NO
Flutter, Dart or Java: checkout and go. A forbid_* violation goes red here
in ~1 min instead of waiting behind the ~3 min Flutter setup + codegen +
OpenAPI check of `gates` (acceptance 3: gate violation red in <= 6 min).
Every guard here was verified to give the same verdict on a tree WITHOUT
generated files and on a PATH with no dart/flutter; the two that cannot
(forbid_raw_ui_strings runs `dart`, forbid_bare_keepalive_family_invalidation
reads *.g.dart) and verify_guards.sh --self-test stay in `gates`.
Starts at once like `gates` (D6: no `needs: plan`).

<a id="job-gates"></a>

### gates (phase 402 D1)

gates (phase 402 D1; was `validate`) — static checks only: codegen verify,
OpenAPI --check, format, analyze and every forbid_*.sh. No tests and no APK,
so it goes red in ~5 min instead of after the whole run. The grep-only forbid_* guards moved to `gates-fast` (audit F1) so they go red in ~1 min; what stays here needs the Flutter toolchain or the generated *.g.dart files. Starts at once
(needs nothing): the cheap checks never wait for `plan`.

<a id="gates-selector-pub-cache"></a>

### gates: selector packages in the pub cache (phase 402 D14 audit-fix, perf LOW)

`verify_guards.sh --self-test` runs `scripts/test/shard_scripts_test.sh`, which does a
`dart pub get --enforce-lockfile` in `tool/ci/affected_tests` (~17 selector-only packages). It
writes into the same `~/.pub-cache` that `flutter-setup` already caches, so `gates` passes
`extra-pub-key-files: tool/ci/affected_tests/pubspec.lock` and the composite appends that hash to
its pub-cache key. A selector-lock change is then a new key whose post-job save holds the selector
packages too. No second `actions/cache` on the same path (two caches over one directory race on
restore and save), and no combined `actions/cache@` step (it saves from PR runs). Other app jobs
pass nothing, so their key is unchanged. This cache is never in `plan` or `selector-tests`: phase
400 D8 forbids any cache feeding the selector (the verdict selector stays uncached).

<a id="macos-no-flutter-cache"></a>

### flutter-setup: macOS never saves the SDK / pub cache (phase 680 D1)

`flutter-setup` passes `cache: ${{ runner.os != 'macOS' }}` to `flutter-action`. The macOS SDK
and pub cache entries are about 2 GB, plus per-PR copies, against the 10 GB Actions cache quota.
The Mac legs download the SDK again from Google's CDN (about 1-2 min); iOS is not a required
check. Linux behaviour is unchanged.

<a id="job-selector-tests"></a>

### selector-tests (phase 400 L1, audit F6)

Selector tests (phase 400 audit L1): `dart test` for the affected-test
selector package, including the D8 wiring pins in workflow_wiring_core_test.dart
(no actions/cache in `plan`, exact selector-step conditions). Own job, off
the `plan` critical path (needs nothing), so a red here never delays the
selection. Runs on EVERY non-noop event like `gates` (no path gate:
a path filter is one more thing a PR could route around, and the run is
~1 min). Same uncached Dart as the plan's selector step (D8): SHA-pinned
setup-dart, the same pinned SDK, no actions/cache, no PUB_* overrides.
ci-gate needs this job; a failure is `result=failure` => RED (gate.sh).

Audit F6: the job sits on ci-gate's path (it is required), and one serial
`dart test` was its longest pole (~10 min on 4 cores). Now TWO parallel
legs of the SAME job id, split by test tag (dart_test.yaml): `fast` runs
everything not tagged `e2e` (-x e2e), `e2e` runs the four
pipeline_e2e_*_test.dart files (the CPU-bound scenarios that execute the real
workflow steps) as two halves one after the other (-t e2e-a, then -t e2e-b;
both always run, a failure in either fails the leg). Phase 575 D2 merged the
former `e2e-a` / `e2e-b` legs to save a job against the 20-job cap; the test
set is unchanged and the leg is off the critical path (the integration shards
take longer). A test file lands in exactly one half by construction (new files
are `fast` unless tagged), and every run uses `--concurrency=$(nproc)`.

<a id="selector-tests-pre400-fetch"></a>

### selector-tests: fetch the pre-400 parity commit

pipeline_e2e_test.dart (parity group) diffs the full branches against the last
pre-400 workflow; the depth-1 checkout lacks that commit, so fetch
exactly it (public repo, anonymous; on dev via PR #81). A failed fetch
is RED: the parity test fails on CI instead of skipping.

<a id="job-unit"></a>

### unit (phase 402 D1/D2/D3/D3a)

Test & build, split (phase 402 D1; was the single `test` job): `unit`,
`tz-sweeps`, `goldens` and `apk` run in parallel, each `needs: plan`
(run_all / the selection / `native`), each with the shared flutter-setup.
`apk` needs `plan` only (the audit cycle 2 N2 `gates-fast` ordering edge was dropped, see [apk-needs-gates-fast](#apk-needs-gates-fast)).
mode=none (docs-only) skips all but `apk`, which a native-surface PR still
needs (phase 400 D4/D5).

unit (D2/D3/D3a): FILE-level shards by our selector, never Flutter's
--total-shards (that splits test cases after every shard compiled every
suite). The lists are written by `plan` (base-owned) and run through
run_list.sh (phase 400), which fails on a missing/empty list, a listed file
that never loads, a failing test or 0 passes. Full = 4 shards of
`--all`; selective = ceil(count / 80), max 4. `tests-ran` re-proves from the
base side that the shards partition the universe (tool/ci/verify_shards.sh).

<a id="unit-test-step"></a>

### unit Test step: parity with pre-sharding

--file-reporter writes the JSON event stream alongside the unchanged
console reporter; `tests-ran` proves real (non-skipped) tests passed.
Per-shard command parity with the pre-sharding step: `--coverage
--exclude-tags golden` in full mode (selective: no --coverage, coverage
is only uploaded for whole-suite runs), over the shard's file list.
The "whole" branch is the pre-400 command byte for byte.

<a id="unit-events-handoff"></a>

### unit: event stream hand-off

The "tests actually ran" verdict is NOT computed here: this job runs PR
test code, which could delete/replace any checker on disk. The event
stream is handed to the `tests-ran` job (no PR code, base-owned script).
always() so a failed Test still hands over its stream.

<a id="goldens-step"></a>

### goldens (phase 17.4)

Phase 17.4 — Golden regression suite.
Runs the alchemist CI goldens (obscureText=true, renderShadows=false)
against the committed masters in test/golden/goldens/.
On failure, golden-diff PNGs are collected from the framework's default
failures/ subdirectory (alchemist writes isolatedDiff, maskedDiff,
masterImage, testImage to <test-file-dir>/failures/) and uploaded so
reviewers can inspect regressions without pulling the branch locally.

<a id="job-apk"></a>

### apk (phase 402 D1, phase 400 D4/D5, audit F5)

apk (D1): native packaging only (~9.5 min); Analyze already proves Dart
compiles. Always in full mode, in selective/none mode only when the PR
touches a native surface (plan.native covers android/**, pubspec.yaml,
lib/main.dart, routing, patrol, this workflow) — phase 400 D4/D5. The
job-level `if` carries that condition, so Java and every build step need none.

Audit F5: a 2-leg matrix (debug | release), one APK build per runner, so the
two ~9 min builds run side by side. The JOB id stays `apk` (ci-gate, gate.sh,
the `test` aggregator and jobRuns() all read needs.apk.result, which is red
if either leg fails). Signing secrets stay on the release leg of non-PR
events only: the debug leg never touches them.

<a id="apk-needs-gates-fast"></a>

### apk: no gates-fast edge (audit cycle 2 N2, dropped in PR #226 audit 2)

Audit cycle 2 N2 made `apk` wait for `gates-fast` (~1 min) so the off-critical-path APK legs would not take
the first runners from the unit shards. That edge delayed the release APK for no gain, so `apk` now has
`needs: [plan]` and starts with the other lanes. `apk` stays required by ci-gate (gate.sh). The anchor name is
kept because the YAML `# why:` pointer references it.

<a id="apk-environment"></a>

### apk: ci-trusted-secrets Environment (audit cycle 2 N-L2)

Audit cycle 2 N-L2: the signing secrets live in the `ci-trusted-secrets`
Environment (branch policy dev/main), so a workflow_dispatch from any
other branch cannot read them. ONLY the signed release leg off
pull_request names it: a pull_request run (and the debug leg) evaluates
to the empty string = no environment, so it neither waits for approval
nor fails the branch policy. One-time setup: phase doc 402, "Manual
setup required".

<a id="apk-keystore"></a>

### apk: decode keystore (security audit 2026-10-10)

Decode the release keystore from the base64 secret. NEVER on
pull_request: PR-controlled Gradle runs in the release build below and
must not see signing secrets (security audit 2026-10-10). Real signing
happens only on push (dev/main) and workflow_dispatch. The keystore is
decoded to `$RUNNER_TEMP/beautica-release.jks` (mode 600, never the
workspace) and removed by the `if: always()` "Remove release keystore" step,
so a persistent self-hosted runner never keeps it (mirrors `release-aab.yml`).
Test: `workflow_wiring_566_test.dart` — every base64 decode in pr-validate writes
under `$RUNNER_TEMP` and has a later `always()` `rm -f`.

<a id="apk-build-debug"></a>

### apk builds (phase 400 D4)

Phase 400 D4 — the APK builds (~9.5 min) prove native packaging, not
Dart logic (Analyze already proves Dart compiles): always in full mode,
in selective/none mode only when the PR touches a native surface
(plan.native covers android/**, pubspec.yaml, lib/main.dart, routing,
patrol, this workflow).

<a id="apk-base-url"></a>

### apk: BEAUTICA_BASE_URL has no /api/v1 suffix

Phase 408: the APK legs no longer repeat the URL. Debug builds the `staging` flavor
with `--dart-define-from-file=config/env/staging.json`; the release legs build the
`prod` flavor with `config/env/prod.json`. The JSON files are the single source and
are checked by test/core/config/env_files_test.dart.

NO /api/v1 suffix — the generated OpenAPI client and raw Dio calls
already prepend /api/v1/. A suffix here double-prefixes every URL
(.../api/v1/api/v1/...) → 404. Contract pinned by
test/core/config/app_config_path_test.dart.

<a id="apk-release-compile-check"></a>

### apk: PR release compile check

PRs: compile-only release build, NO secrets. android/app/build.gradle.kts
falls back to the debug key; BEAUTICA_ALLOW_DEBUG_SIGNED_RELEASE=1 tells
its CI distribution guard that this artifact is never distributed
(APK uploads are disabled), so release-only breakage (R8, proguard) is
still caught on PRs.

<a id="apk-uploads-disabled"></a>

### apk: artifact uploads disabled (2026-07-06)

APK artifact uploads are intentionally disabled (2026-07-06) to save
GitHub Actions artifact storage quota — the builds above already
confirm the debug/release APKs compile cleanly, which is all this job
needs pre-release. Re-enable both `actions/upload-artifact` steps
(see git history for this file) once we're close to a release and
need a downloadable build.

<a id="job-coverage"></a>

### coverage (phase 402 D4, audit F2)

coverage (D4): full mode only (a partial run would report false coverage
drops, phase 397 D5). Merges the per-shard lcov files the `unit` shards
uploaded and sends ONE report to codecov. The merged line totals are written
to the job summary: the acceptance check compares them with the pre-phase
single run (within +-0.5 %).

NON-BLOCKING (audit F2): this job only produces an informational codecov
report (fail_ci_if_error: false), so it must never be what ci-gate waits
for. It needs only `unit` (not tz-sweeps / goldens), so it runs side by side
with `tests-ran`; it has no checkout (nothing in the tree is read: the
inputs are the lcov artifacts), installs lcov at a PINNED version without
recommended packages (the job pins `runs-on: ubuntu-24.04` because that
version, `2.0-4ubuntu2`, is noble's: `ubuntu-latest` moved to ubuntu26 in
2026-11 and its archive no longer carries it), and `continue-on-error: true` makes its job result
`success` even when a step fails, so neither an old nor the new base
gate.sh can be turned red by it (the new gate.sh also demotes a
failed / cancelled / skipped coverage to a ::warning::).

<a id="coverage-environment"></a>

### coverage: ci-trusted-secrets Environment (audit cycle 2 N-L2)

Phase 408: the token-bearing codecov upload step was removed (no CODECOV_TOKEN
exists), so the environment below no longer guards any secret.

Audit cycle 2 N-L2 (historical): CODECOV_TOKEN lived in the `ci-trusted-secrets`
Environment (branch policy dev/main), so a workflow_dispatch from another
branch cannot read it. A pull_request run evaluates to '' = no
environment (never waits for approval, never trips the branch policy).
One-time setup: phase doc 402, "Manual setup required".

<a id="coverage-upload"></a>

### coverage upload (audit N-L1, S-L2; phase 397 D5)

Audit cycle 2 N-L1: PR coverage is BEST-EFFORT. codecov-action v4
needs a token for a tokenless upload to be accepted for most
repositories; on a pull_request we deliberately pass none (S-L2), so
that upload is likely rejected. `fail_ci_if_error: false` keeps it
harmless. The authoritative coverage numbers are the dev / main runs
(push + dispatch), which upload WITH the token. Do not bump to an
unpinned v5: a bump must SHA-pin a released tag verified with
`git ls-remote https://github.com/codecov/codecov-action <tag>`.

Phase 397 D5 — partial (selective) runs would report false coverage
drops, so only whole-suite runs upload (this job runs only for those).
Audit S-L2: the upload token is passed ONLY on trusted events (push to
dev/main, manual / nightly dispatch). A pull_request run uploads
tokenless: a PR's own workflow/tree can never be handed the secret (the
step does not run its `with: token`, and fork PRs get no secrets anyway).

<a id="job-test-aggregate"></a>

### test aggregate (phase 402 bootstrap bridge)

Bootstrap bridge, REMOVE once the base commit's tool/ci/gate.sh checks the
split jobs (phase 402 follow-up): an OLD base gate.sh still demands a `test`
job with result=success when tests are expected, and on the PR that
introduces the split the gate script comes from the OLD base. The real
verdicts are unit / tz-sweeps / goldens / apk / tests-ran (`coverage` is
non-blocking since audit F2 and deliberately NOT a need of this job).

<a id="job-tests-ran"></a>

### tests-ran (audit N2/N3, phase 402)

tests-ran (audit 2026-10-10, N2/N3; phase 402): proves the split test jobs
executed real (non-skipped) tests. Deliberately a SEPARATE job: the test
jobs run PR test code, which can rewrite anything in its workspace, so the
checker, its floor and the verdict must live where no PR code ever
executes. This job checks out ONLY the BASE commit (three scripts +
floor), downloads every event stream and the base-owned shard lists, and
judges them. No PR checkout, read-only token, no secrets.
Bootstrap (base lacks the script) is decided from the base checkout alone;
script present on base but stream missing/empty => RED (fail closed).

Phase 402: the unit streams arrive PER SHARD (events-unit-<i>), merged here
by artifact. Count invariant (full AND selective): tool/ci/verify_shards.sh
proves the shards ran a partition of the base-computed list; in full mode
the joined streams must also clear the min_tests.txt floor.

<a id="tests-ran-download"></a>

### tests-ran: per-artifact intake (audit S-L1)

Audit S-L1: NOT merge-multiple. Each `events-*` artifact lands in its
own sub-directory of events-dl/, and the base-owned collect_events.sh
(in the verify step) accepts from it only the ONE file name derived from
the artifact's own name. A shard that uploads another job's stream name
is rejected, never merged over it.

<a id="tests-ran-full-floor"></a>

### tests-ran: full-mode floor

Full: the SUM over all shards against the base-owned floor
(unchanged by phases 400/402; never relaxed for selective runs).
Joined only for that floor; verify_unit already judged each
stream on its own.

<a id="tests-ran-selective"></a>

### tests-ran: selective streams

Selective: the floor would always trip on a subset, so the
check is ">= 1 real test passed" PER selective stream (unit
shards, golden, Kyiv rail, Tokyo, Honolulu): an all-skipped list
is RED even when another stream passed (run_list.sh also checks
each list at run time, incl. every listed file loading as a suite).

<a id="job-ci-gate"></a>

### ci-gate (phase 397)

ci-gate (phase 397) — the workflow's required status check on dev and main
(the rulesets also require `Scan for secrets` and `Promotion source (dev|main)`).

`if: always()` so it reports even when upstream jobs are skipped. A skipped
job reports success, so a failed `plan` (which skips everything downstream)
would otherwise leave a green PR: the gate turns that red. `skipped` jobs
(patrol off, selective jobs with an empty list) are NOT failures, EXCEPT
when EXPECT_TESTS=true: then `tests-ran`, `gates-fast` and `gates` must be
success and, in a FULL run, so must unit / tz-sweeps / goldens / apk (phase
402). `coverage` is non-blocking (audit F2) and, since PR #226 audit 3, no longer a `ci-gate` need at all
(its tail time delayed the verdict; it is still a visible job, and gate.sh warns if a failed one is present). The
`test` aggregator exists only for an old base gate.sh and is not consulted
by the new one. Phase 566 L7: `selector-tests` is ALWAYS required (its fast
leg runs on every event; `selector_needed` only trims the e2e leg from its
matrix, see [selector-needed](#selector-needed)). Verdict logic lives in tool/ci/gate.sh
(table-tested). Every new job MUST be added to `needs:`.

NEVER SKIPPED, not even on an irrelevant-label (noop) event: a skipped
required check counts as passing and the newest same-named check wins, so a
skipped ci-gate could mask a red/pending real one. On noop events every other
job is skipped and ci-gate MIRRORS the real run for the same head SHA
(tool/ci/mirror.sh, base-owned), waiting for it and passing only on success.

<a id="ci-gate-timeout"></a>

### ci-gate: timeout

Normally seconds; a noop-label event waits for the real run it mirrors:
up to 3 min polling for it to appear + the watch below (200 min =
the slowest real path, `integration` entry + one 120-min `integration-shard`
leg (~140 min), plus runner QUEUE time, which
the job timeout does not cover) + verdict. Must stay
ABOVE both, or the gate dies before the thing it is mirroring.

<a id="it-shard-attempt-reading"></a>

### integration-shard: reading a green attempt step (phase 574)

Each shard attempt step (`it-shard-attempt-1..3` in `pr-validate.yml`) has
`continue-on-error: true`.
The UI shows the step's *conclusion*, which is always success, not its
*outcome*. So a green attempt step followed by another attempt step means the
earlier attempt FAILED: attempts 2/3 run only on the previous `outcome == 'failure'`.
Check that step's log for the cause, e.g. `Failed to download package!` from the
emulator action's sdkmanager (a 6 s attempt; run 46145907843) or a boot timeout.
This is fail-closed: "Verify the shard passed on some attempt" reads
`steps.*.outcome` only and exits 1 unless some attempt's outcome is `success`.

<a id="phase-566"></a>

### Gradle Maven Central mirror (429 hardening)

`Build APKs (release)` kept failing with `429 Too Many Requests` from
`repo.maven.apache.org` (e.g. `groovy:3.0.22` in `:add_2_calendar` lintVital). A 429 is
a hard error: Gradle never falls through to the next repository, and the 6-attempt
network retry does not help. The composite `.github/actions/gradle-network-retry`
(already the first Gradle-related step of apk / integration / integration-shard /
integration-profile / patrol) therefore also writes
`~/.gradle/init.d/maven-central-mirror.init.gradle`, which puts Google's Maven Central
mirror `https://maven-central.storage-download.googleapis.com/maven2/` ahead of Maven
Central in every repository list: settings `pluginManagement` (moved to index 0),
settings `dependencyResolutionManagement`, and every project's `buildscript` and
`repositories` (init scripts run first, so the mirror precedes `google()` /
`mavenCentral()`). `google()` is untouched. The mirror carries a content filter,
`excludeGroupByRegex('androidx(\\..*)?|com\\.android(\\..*)?|com\\.google\\.android(\\..*)?|com\\.google\\.firebase(\\..*)?|com\\.google\\.gms(\\..*)?|com\\.google\\.testing\\.platform(\\..*)?|io\\.flutter(\\..*)?')`
(bare and dotted groups), so only groups served by Google's repository (dl.google.com, derived
from the resolved graph's `--info` log) skip it and resolve from `google()` exactly as before.
It deliberately does NOT exclude all of `com.google`: guava, protobuf, `com.google.errorprone`
etc. exist only on Maven Central and must use the mirror (the first 429 seen was
`error_prone_annotations`). CI only: `android/` build files are unchanged,
local builds never see it. Traps handled in the script: Flutter's included
`flutter_tools/gradle` build is `FAIL_ON_PROJECT_REPOS` (mirror goes through the
settings repositories only), and a settings file with no plugin repositories keeps its
Plugin Portal fallback. Pinned by `workflow_wiring_gradle_retry_test.dart` (incl. the
exclude filter naming `androidx`, `com.android`, `com.google.android`, `com.google.firebase`, `com.google.gms`, `io.flutter`, and having no bare `com\.google(` catch-all).

<a id="gradle-mirror-release"></a>

### Gradle mirror: accepted for release builds (phase 680 D3)

`release-aab.yml` also resolves through the Google Maven Central mirror. It is Google's official
HTTPS copy of Maven Central, the same trust root as `dl.google.com` (AGP, androidx, Firebase).
Central-direct was not checksum-verified either, so integrity is not worse. Full sha256
verification is not turned on: the metadata would need regenerating on every Flutter, AGP or
plugin bump. Going back to Central-direct brings back the 429 hard failure.

## Phase 566: CI-minutes levers (on top of the planner)

Every lever below sits on the planner's verdict; none changes `plan.sh` modes
(`full | selective | none`), the selector, `ci_paths_guard.sh` globs or unit
sharding. New planner outputs that are EMPTY (a PR that runs the old base
`tool/ci`) mean today's behaviour: `it_fanout != 'false'` fans out,
`selector_needed != 'false'` runs selector-tests.

<a id="push-selective"></a>

### L1: push to dev / main is selective on the push diff

`plan.sh` treats `push` like a PR: `mode=selective` on the diff
`EVENT_BEFORE..HEAD_SHA` (`github.event.before` .. the pushed commit; the plan
checkout is full-history on push too). An empty, all-zero (new branch,
force-push) or unreachable `before`, or a failed merge-base, takes the existing
fail-safe full. The `ci_paths_guard.sh` step now also runs on push with the
planner's base, so a push that touches CI machinery is still FULL (and an
unusable base forces full: "diff unavailable"). Push runs never fan out the
integration suite ([it-fanout](#it-fanout)); `selected` flows (<= 19) still run.

<a id="it-fanout"></a>

### L3: `it_fanout` — integration fan-out only for a ready PR

New plan output `it_fanout`, computed after the mode is final (it never
changes the mode): `false` for a push and for a draft PR without the `full-ci`
label; `true` for a non-draft PR (incl. the dev -> main promotion PR),
`ready_for_review`, a `full-ci` draft, workflow_dispatch / nightly.

When `false`, the `integration` entry job still runs `selected` flows; when the
result would be `parts` (FULL mode, or a selection above the 19-flow cap) it
publishes `entry=deferred` (also `gen_integration_entry.dart --fanout=false`),
the shards skip, and a `::notice::` plus the job summary say
`integration fan-out deferred (draft/push) — runs on ready-for-review / promotion PR / nightly`.
`integration-verify` accepts `deferred` only when `it_fanout` is `false`
(fail closed). Unit / TZ / golden / APK keep following the mode.

`ci-gate` (`gate.sh`, Q3) is never green on a PR with a deferred fan-out
(`it_fanout=false` or `entry=deferred`, read from `NEEDS_JSON`): it re-reads the
live flag (`gh api repos/$GH_REPO/pulls/$PR_NUMBER --jq .draft`, the job holds
`pull-requests: read`) and fails `DEFERRED: draft` (still draft) or
`STALE DEFERRED: PR is ready, re-run` (ready, empty answer or API error). Only
`push` may defer. A noop-label mirror copies the real run's conclusion, so a
draft run (red) can never be mirrored green.

Safety model: every non-draft PR head fans out before merge (drafts cannot
merge; `gh pr ready` fires `ready_for_review` on the same head); push runs the
selector on the merge diff; the promotion PR fans out over the accumulated dev
diff; the nightly stays full on `main` and, since 603 WP8, on `dev` (supersedes OD-2).

<a id="selector-needed"></a>

### L7: `selector_needed` — the e2e selector-test leg only when CI machinery changed

The `fast` leg of `selector-tests` runs on EVERY event (it reads real `lib/`,
`test/`, `integration_test/` files, so it can be affected by almost any PR).
Plan output `selector_needed` gates ONLY the `e2e` leg (phase 575 D2: formerly
`e2e-a` + `e2e-b`): the job matrix is `["fast"]` on the literal `false` and
`["fast","e2e"]` otherwise (empty = both legs). It is `false` ONLY on
a selective pull_request whose diff touches no e2e-leg input (`plan.sh`
`is_e2e_leg_input`: `.github/*`, `tool/ci/*`). It is `true` on push / dispatch
/ nightly / any other event, on any FULL plan (`full-ci`, fail-safe, diff
unreadable), on a promotion PR, when `ci_paths_guard.sh` forces full (incl. its
bootstrap branch), and when the selector itself returns FULL (incl. a selector
failure, D7). `gate.sh` always requires `selector-tests` = success; the single
job result covers every leg the matrix scheduled. TC-9 in
`workflow_wiring_566_test.dart` fails if the fast leg becomes conditional or if an
e2e-leg file (or anything it imports) reads a repo path outside `.github/**` +
`tool/ci/**`.

<a id="apk-pr-release-only"></a>

### L5: a draft PR builds the release APK only

The `apk` matrix is `["release"]` only for a DRAFT pull_request that is not a
promotion PR (base `main`) and has no `full-ci` label; ready PRs, push and
dispatch build `["debug","release"]` as before (Q2; the mode is untouched). The
single `apk` job result still satisfies the full-mode gate. The debug compile is
proven by the integration pre-build whenever flows run, and by push / nightly.
Phase 575 kept the debug leg: it is the only pre-merge build of the staging flavor with `staging.json` (the shards' pre-build has no defines).

<a id="apk-gradle-cache"></a>

### L6a: Gradle cache restore in `apk`

Restore-only, same key as the integration jobs (`gradle-it-…`). The save stays
in integration shard 1 off pull_request, so a PR can never write the cache.

<a id="runner-vars"></a>

### L8: `runs-on` from repo variables (self-hosted-ready)

Emulator jobs (`integration`, `integration-shard`, `integration-profile`,
`patrol`) use `${{ vars.CI_RUNNER_KVM || 'ubuntu-latest' }}`; every other job
`${{ vars.CI_RUNNER_LINUX || 'ubuntu-latest' }}`, and `coverage` keeps its
pinned fallback `${{ vars.CI_RUNNER_LINUX || 'ubuntu-24.04' }}` (lcov pin).
Unset variables = the same runner images as before.

Every expression is fork-guarded (Q9, security HIGH):
`${{ (github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository) && vars.CI_RUNNER_LINUX || 'ubuntu-latest' }}`
(same with `CI_RUNNER_KVM`; `coverage` falls back to `ubuntu-24.04`), so a fork
PR always lands on GitHub-hosted runners. The guard keys on `pull_request`
only, so a `pull_request_target` workflow (`promotion-source.yml`) must use
literal GitHub-hosted labels, never a variable (pinned in
`workflow_wiring_566_test.dart`).

<a id="promotion-full"></a>

### L11: the promotion PR (dev -> main) is always full

`plan.sh`: `PR_BASE_REF=main` + `PR_HEAD_REF=dev` => `mode=full`,
`it_fanout=true`, `selector_needed=true`, `native=true`, whatever the draft flag
or labels, and only when `PR_HEAD_REPO` == `REPO` (phase 577). `apk` builds both
legs, all 3 TZ zones run.
`gate.sh` fails a promotion PR whose mode is not full or whose
`integration-shard`, `integration-verify` or `selector-tests` is not success.
A fork `dev` -> `main` PR is not a promotion in `plan.sh` (normal PR path), and is
blocked at ci-gate on purpose: `gate.sh` decides promotion by branch names alone,
so it requires `mode=full` + patrol, which the fork run does not produce (release
PRs come only from this repo).

<a id="phase-573"></a>

### Phase 573: guard allow-list edits do not force full

`ci_paths_guard.sh` `is_forced` exempts top-level guard allow-list data files
(`scripts/.<name>_allow`, e.g. `scripts/.raw_push_allow`): such a change no
longer forces `mode=full`. Arm order matters, because bash `case` `*` also
matches `/`: `scripts/perf/*` (exempt) first, then `scripts/*/*` (forced: every
nested path, incl. `scripts/.x/y_allow` and `scripts/ci/.y_allow`), then
`scripts/.*_allow` (exempt). Every other `scripts/*` file (`forbid_*.sh`,
`verify_guards.sh`, ...) stays forced, so an allow file changed together with
its guard script is still full. Safe because the guards run in every mode; the
mode only sets test fan-out. Never widen the exemption to `scripts/.*` or to a
`*_allow` match elsewhere. Base-owned: takes effect on PRs after merge to `dev`.

The selector mirrors this: `rules.yaml` `none_globs` has `'scripts/.*_allow'`
(checked before `full_globs` `'scripts/**'`; `package:glob` `*` never crosses
`/`, so it matches top-level files only). **An allow-only PR resolves
`mode=none`** (reason `none: scripts/.*_allow`): unit, golden and integration
are skipped, while `gates-fast` and `gates` still run every `forbid_*.sh` guard,
since those jobs have no mode condition. An allow file plus `lib/` changes
resolves `selective`, narrowed to the `lib/` seeds; plus its guard script it is
`full`. `guard_parity_test.dart` pins both sides: every guard exemption under
`scripts/` must also be non-FULL in `rules.yaml`.

`forbid_host_local_instant_anchor.sh` deliberately has NO allow-list (its
"NO LEGACY BASELINE" block): never create `scripts/.host_local_instant_allow`.

<a id="host-tier"></a>

### Host tier (phase 603 WP6, shadow)

Job `integration-host`: 2 matrix shards (defined once as `matrix.shards`; the parity-check `--host-shards` literal is pinned equal by `workflow_wiring_603_host_tier_test.dart`, because Actions cannot feed a matrix or a job name from `env`) of the FULL suite minus `tool/ci/host_exclude_flows.txt`, on the
fake-clock binding (`--dart-define=E2E_BINDING=fake`), plain `flutter test` (no `-d`, no emulator).
`gen_integration_entry.dart --shard K/N --binding fake --exclude <list>` writes
`test_host/host_shard_K_test.dart` (git-ignored; outside `integration_test/` because
`flutter test integration_test/...` force-inits the live binding). The aggregator fails closed when the
binding is an `IntegrationTestWidgetsFlutterBinding`.

`tool/ci/run_host_flow.sh` runs it under coreutils `timeout` (`HOST_SHARD_TIMEOUT`, 900 s) and writes
`verdict.json` through `tool/ci/host_verdict.sh`: one `{file, verdict, cases, detail}` per flow. A
fake-clock hang fails the hung test (watchdog, 60 s of wall time) and ends the process: that file is
`fail (hang)`, every later file `fail (not run)`. A hang is never a skip and never a stuck job.

Local repro of one flow: `bash tool/ci/run_host_flow.sh <flow_file_test.dart>`.

Shadow (the opt-out `CI_HOST_TIER=shadow`, or an unknown value) means: `continue-on-error: needs.plan.outputs.host_tier == 'shadow'` and `gate.sh` ignores the job,
so a red shard changes neither the gate nor the run conclusion (the job is in `ci-gate`'s `needs` since
WP10, but its verdict counts only when `host_tier=required`, the default). The emulator suite runs exactly as before.
A flow that fails or hangs under the fake clock (or needs a device) is listed in `host_exclude_flows.txt`
with a `# why:` line; it keeps running on the emulator.

<a id="emulator-scope"></a>

### Emulator scope (phase 603 WP10, the flip)

`plan.sh` output `emu_scope` (`full` | `narrow`; `skip` is never emitted since PR #226 audit 14, the shard job has no `skip` condition; gate.sh still rejects a stray `skip` outside a required-tier PR into `dev`) decides what the 8-shard `integration-shard` run
executes. It is **`narrow` only** for a `pull_request` into `dev` (not a promotion) with
`vars.CI_HOST_TIER` unset, empty or `required` (ON by default since 2026-12-05; `shadow` or any unknown value gives `full`), readable labels, a computed diff, and no `.github/**` /
`tool/ci/**` change, and no change under `integration_test/support/**`, `test/helpers/**` or
`scripts/forbid_direct_it_binding.sh` (the test harness: audit 8), and no changed non-`_test.dart` Dart file anywhere under `test/**` or `integration_test/**` (a helper a flow imports, e.g. `test/features/*/support/fake_*.dart`: audit 17). It is **never narrow** when the diff touches a path the trusted `ci_paths_guard.sh` `is_forced` lists (`pubspec.lock`, `dart_test.yaml`, `build.yaml`, `analysis_options.yaml`, `test/flutter_test_config.dart`, `test/ci/*`, `test_driver/*`, `android/gradle/wrapper/*`, `android/gradle.properties`, top-level `scripts/*`; a version-only `pubspec.yaml` bump is exempt), or when `native=true` or `device=true` (those always get the full emulator scope). Everything else is `full`: shadow (`CI_HOST_TIER=shadow` or an unknown value), promotion, push to `dev` / `main`,
dispatch / nightly, other bases, merge-base failure, unreadable label input, unreadable or empty flow lists.

| `emu_scope` | When | Emulator shards run |
|---|---|---|
| `narrow` | eligible PR (incl. `device=false` and `native=false`) | ONLY `device_smoke_flows.txt` + `host_exclude_flows.txt` + the PR's own changed flows (`gen_integration_entry.dart --shard K/8 --include <smoke> --include <exclude> [--include <emu_extra_flows>]`) |
| `full` | all other cases; an empty value (old base planner) counts as `full` | the whole suite, as before |

Decisions: the shard count stays 8 (the 603 estimate assumes it; the smoke list has >= 8 flows); the
`full-ci` label does not widen the emulator lane (the host tier already runs every non-excluded flow);
`parity-check` is skipped on `narrow` (no emulator rows to join).

`emu_extra_flows` (plan output, `narrow` only, empty otherwise): comma-joined basenames of the PR's added or changed `integration_test/<name>_test.dart` files (new name of a rename, never a deletion), read from the trusted merge-base diff and regex-validated twice (`plan.sh`, then the shard step). They join the narrow emulator run, so a flow edited to no-op under the fake binding still meets the real binding. `scripts/forbid_direct_it_binding.sh` additionally rejects `E2E_BINDING` / `fromEnvironment` / `hasEnvironment` / `Platform.is*` / `Platform.environment` / `runtimeType` / `is *Binding` in top-level flow files (comments and `integration_test/support/**` exempt; audit 17).

`integration_test/all_tests.dart`, `all_tests_part1.dart` and `all_tests_part2.dart` (the three flow index files; round 4, PR #227): each is not a harness input when its status is `M` and the trusted base..head `git diff -U0` of that file holds ONLY added / removed blank lines, `//` comment lines, `import '<name>_test.dart' as <id>;` lines (incl. the wrapped `import '...'` + `as <id>;` form) and `group('<name>', <id>.main);` lines, so adding or removing a flow no longer forces `full`. Any other changed line, an empty diff, a rename / add / delete, or a failed git diff keeps it a harness input (fails closed to `full`). The flows named by ADDED import lines join `emu_extra_flows`. A REMOVED flow import is exempt only when that flow file is deleted (status `D`) in the same PR; a removed import whose file still exists forces `full`, and so does any ADDED `//` line containing `_test.dart` or `.main` (a commented-out import / registration). Why: CI builds its shards from the `^import` lines of `all_tests.dart` (`gen_integration_entry.dart`), NOT from the `group()` lines, so a commented-out import silently drops the flow from every CI tier. `test/integration_aggregator_meta_test.dart` strips comments before its substring checks and asserts the on-disk flow set equals what the generator's `partFlows` parses from the three index files.

More than 15 distinct `emu_extra_flows` -> `plan.sh` sets `emu_scope=full` (15 stays `narrow`): past that a narrow run saves nothing.

`lib/routing/**` counts as native (so `device=true` and `emu_scope=full`) on purpose, kept broad as the safer choice (user decision 2026-12-05).

| `CI_HOST_TIER` | `host_tier` | `emu_scope` (PR to dev) | Host job |
|---|---|---|---|
| unset / empty / `required` | `required` | `narrow` | blocks (`ci-gate`) |
| `shadow` | `shadow` | `full` | non-blocking |
| anything else | `shadow` + `::warning::` naming the value | `full` | non-blocking |

`gate.sh` (base-owned): with `host_tier=required` and entry `parts`, `integration-host` must be `success`
(skipped / missing is RED); `emu_scope` `narrow` / `skip` is RED anywhere but a required-tier PR into `dev`;
a promotion PR must be `full`. Pins: `workflow_wiring_603_host_tier_test.dart` group `603 WP10`,
`scripts/test/plan_sh_test.sh`.

<a id="parity-check"></a>

### Parity check (phase 603 WP6)

Job `parity-check` joins, per flow file, the host verdict with the emulator verdict of the SAME run
(`tool/ci/parity_ledger.sh`: `match`, `excluded`, `emulator-infra`, `mismatch:<reason>`) and uploads
`parity-ledger`. It is a **report only** everywhere (also on `dev` pushes): a mismatch prints a `::warning::` and the job summary, exits 0, and `report_dev_red.sh` never lists the job as a failing job. On a **push to `dev` only**, job `parity-report` (not a `ci-gate` need) runs `report_dev_red.sh` with `REPORT_KIND=parity`: a `mismatch` opens or updates ONE `ci-parity` issue, a `clean` ledger closes it; a crashed ledger step (empty status, job `failure`) is reported as `unknown` (title `dev parity ledger crashed (unknown)`), and the Join step writes every verdict (`clean` / `mismatch` / `void`) to the job summary; parity mode never edits or closes an issue that also carries `ci-dev-red`; it never uses the `ci-dev-red` label, so it is non-blocking and can never feed the promotion gate. Real host / emulator test failures still go red. No 5-run window gates anything. `tool/ci/parity_report.sh --check <run-ids>` counts clean runs on the current parity
surface (window: 5 clean runs over >= 2 distinct UTC dates; see phase 603 § Parity surface) and writes `docs/ci/evidence/2026-12/parity-603.md`. Fixture tests:
`bash scripts/test/parity_report_test.sh`.

<a id="host-tier-kill-switch"></a>

### Host tier kill switch (phase 603 WP12, runbook)

The host tier and the narrowed emulator lane are **ON by default** (since 2026-12-05); turning them off is a
repo-variable change, no PR and no revert.

  * **Who:** the repo admin, in GitHub: Settings → Secrets and variables → Actions → Variables.
  * **When:** host-shard flakes, or a `ci-dev-red` issue caused by the host tier. Do it the same day.
  * **How:** set `CI_HOST_TIER` to the exact value `shadow`. Unset / empty / `required` = on. Any other value
    is treated as `shadow` and `plan.sh` prints a `::warning::` naming it.
  * **Effect (next plan run):** `host_tier=shadow`, so `emu_scope` is `full` (the 8 emulator shards run the whole
    suite again, see [emulator-scope](#emulator-scope)); `integration-host` gets `continue-on-error`, and
    `gate.sh` stops requiring it. Host shards stay in the run as a non-blocking signal. `parity-check` is a
    report in every mode.
  * **Already-running PRs:** the variable is read when `plan` runs, so re-run (or push to) an open PR to pick it up.
  * **After the switch:** fix the problem forward, then delete the variable (or set it to `required`).
  * Pins: `workflow_wiring_603_host_tier_test.dart` group `603 WP10`, `scripts/test/plan_sh_test.sh`.

<a id="device-flag"></a>

### `device` output of `plan.sh` (phase 598 / 603 WP10)

`plan.sh` emits `device` (`true` | `false`). It is `true` when ANY of these holds:

  * `native=true` (a native path changed; a promotion PR and a push to `dev` are always native);
  * a changed `lib/**` file mentions `Platform.is`, `MethodChannel`, `EventChannel`, `fromEnvironment`, `hasEnvironment` or `E2E_BINDING`, in the checked-out tree OR
    at the diff base (so removing such a call still counts);
  * the diff is unknown: merge-base or diff failed (`device_unknown`, fail closed);
  * the event is neither `pull_request` nor `push` (dispatch / nightly: no computed diff, fail closed).

What it does: it does NOT widen the emulator lane to `full` (phase 598's earlier design said it would;
WP10 changed that). It only decides what a narrowed lane does when the exclude list is empty. For an
eligible PR (`emu_scope` conditions in [emulator-scope](#emulator-scope)):

| `device` | `host_exclude_flows.txt` | `emu_scope` |
|---|---|---|
| `true` | any | `narrow`: smoke list + exclude list run |
| `false` | non-empty | `narrow`: only the exclude list's flows plus the smoke list |
| `false` | empty | `narrow`: the smoke list only (never `skip`, audit 14) |

The flow lists are read from the base-commit copy under `trusted/tool/ci` when present (audit 15).
(The smoke list `device_smoke_flows.txt` is part of every `narrow` run; `plan.sh` falls back to `full` if it
is empty or unreadable.) `device` has no other consumer in `pr-validate.yml`; it is only forwarded as a job
output. Pins: `scripts/test/plan_sh_test.sh`.
