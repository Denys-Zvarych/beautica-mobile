# CI evidence, December 2026 (phase 595)

- Rebuilt 2026-12-04. The earlier scratchpad evidence (`minutes.md`, `modes.md`, `failures.md`, `research.md`) no longer exists, so only `failures.md` is rebuilt here. The other three are not reproduced.
- Source: `gh run list --workflow "PR Validation" --limit 100`, `gh run view --log-failed`, and per-job logs via `gh api repos/Denys-Zvarych/beautica-mobile/actions/jobs/<id>/logs`.
- `gh run view --log-failed` returned an empty body for 7 of the 8 failed PR runs and an HTTP 502 for the 8th, so the per-job log endpoint was used for the integration shard jobs instead.
- The window is the 30 newest PR runs that finished `success` or `failure` (2026-11-25 to 2026-12-04). Every `Integration shard N/8` job in them was fetched: 221 job logs.
