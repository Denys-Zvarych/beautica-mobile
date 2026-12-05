# Failing integration attempts, last 30 PR Validation runs

Scan: 221 shard job logs, grepped for `Expected:`, `Found 0 widgets`, `timed out after`, `[E]`.

## A. Failed PR runs (8 of the 30 runs): failing job and cause

| Run | Branch | Failing job | Cause |
|---|---|---|---|
| 47324759537 | fix/portfolio-tile-rounded-corners | Integration shard 8/8 | `portfolio_photo_viewer_flow_test.dart:223` (`clientTwelvePhotoSalonBody`), `Expected: non-empty`, deterministic (same failing set on attempts 1 and 2) |
| 47324759537 | same | Integration shard 1/8 (attempt that later passed) | `client_my_bookings_partition_flow_test.dart:155`, finder key `service-future1` not found |
| 47315865223 | fix/portfolio-tile-rounded-corners | Integration shard 8/8 | `portfolio_photo_viewer_flow_test.dart:214`, `Expected: non-empty`, deterministic |
| 46939896238 | feat/schedule-reset-range-error-codes | Integration shard 6/8 | Gradle build retry then identical failing set twice (deterministic) |
| 46905768635 | feat/schedule-reset-range-error-codes | Selector tests (fast) | not an integration failure |
| 46168364574 | feat/ci-pr-speedup | many jobs (TZ sweeps, unit shard 1, shard 3/8, Patrol) | CI-infra change under test, not a flow flake |
| 46058349634 | fix/ci-adb-hook-all-emulators | ci-gate only | no failing job in the job list |
| 45888498663 | feat/remove-client-from-list | Static guards (no Flutter) | not an integration failure |
| 45706171249 | fix/walk-in-client-card-and-picker-cta | Unit tests (shard 3) | not an integration failure |

## B. Retried attempts inside passing runs

- 12 shard logs show a second attempt, 2 show a third.
- Retry reasons seen: `CRASHED during the APK build: a Gradle dependency download failed` (3), identical failing set twice, i.e. deterministic (3).

## C. The three archive flows named in phase 595

- Matches for `master-booking-card` or `MasterBookingCard` in any of the 221 shard logs: 0.
- Failures naming `master_archive_review_flow`, `master_archive_per_service_complete_flow`, `salon_master_client_review_flow` or `master_archive_flow`: 0.
- Conclusion: the 30 newest runs do not contain the archive first-page flake. The roadmap-594 numbers (about 20 of 43 flaky attempts) come from an older window whose logs were not recoverable.
- The 595 root cause therefore stands on the source reading, not on this evidence:
  - `master_archive_review_flow_test.dart:265-270` documents the 2026-11-15 shard 3 flake at scenario 8, `:1321`, in its own comment.
  - Three of the four `openArchive` copies had no row wait.
- The phase-doc table (sites `:252`, `:162`, `:113`, `:271-274`) was confirmed against the source before editing, not against these logs.
- Acceptance 4 (the next 10 FULL runs show zero `master-booking-card-…` failures) stays open.

## D. Found locally while verifying 595 (not caused by it)

- `master_archive_review_flow_test.dart:355`, the decline scenario: `fb.declineBookingCalls` Expected 1, Actual 0 right after `settle` on the `decline-booking-confirm` tap.
- Flaked 1 of 3 isolated runs and 1 of 2 full-file runs, headless.
- It is the same `settle`-lull shape as `pumpUntilGone`'s doc (PATCH not yet landed when `pumpAndSettle` returns). FIXED by 595: `master_archive_review_flow_test.dart` now uses `pumpUntilCondition` on `declineBookingCalls`.
