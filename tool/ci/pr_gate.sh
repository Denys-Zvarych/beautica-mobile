#!/usr/bin/env bash
# ci-gate verdict (phase 692 D10), fail closed. Run from the BASE copy; cwd = the checkout under test.
#
# env: NEEDS_JSON (toJSON(needs); needs.plan.outputs must carry the ci_profile.sh outputs), plus the
#      ci_profile.sh inputs. The profile is recomputed here: what `plan` said is only compared.
# Every job of the profile must be `success`; any other needed job may be `skipped`, never failed or
# cancelled. `coverage` only warns.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
die() { echo "pr_gate RED: $*"; exit 1; }
[ -n "${NEEDS_JSON:-}" ] || die "NEEDS_JSON is empty"
jq -e 'type == "object" and length > 0 and all(.[]; type == "object" and (.result | type) == "string")' \
  <<<"$NEEDS_JSON" >/dev/null 2>&1 || die "NEEDS_JSON is not the needs object"
[ -n "${EVENT_NAME:-}" ] || die "EVENT_NAME is empty"

mine="$(GITHUB_OUTPUT='' GITHUB_STEP_SUMMARY='' bash "$here/ci_profile.sh")" || { echo "$mine"; die "cannot compute the profile"; }
val() { sed -n "s/^$1=//p" <<<"$mine"; }
profile="$(val profile)" docs="$(val docs_only)" patrol="$(val patrol_matrix)" drive="$(val profile_drive)"
case "$profile/$docs/$drive" in pr/true/* | pr/false/* | full/false/*) ;; *) die "unexpected profile" ;; esac
[ -n "$patrol" ] || die "unexpected profile"

fail=0
red() { echo "pr_gate RED: $*"; fail=1; }
said="$(jq -r '(.plan.outputs // {}) as $o | ("profile docs_only patrol_matrix profile_drive extra_flows" | split(" ")[]) as $k
  | "\($k)=\($o[$k] // "")"' <<<"$NEEDS_JSON")"
for k in profile docs_only patrol_matrix profile_drive extra_flows; do
  [ "$(grep "^$k=" <<<"$said")" = "$k=$(val "$k")" ] || red "plan's $k differs from the recomputed one"
done

required="plan static analyze"
if [ "$docs" = false ]; then required="$required unit goldens integration-host integration-shard apk prove"; fi
if [ "$profile" = full ]; then required="$required tz-sweeps"; fi
if [ "$patrol" != '[]' ]; then required="$required patrol"; fi
if [ "$drive" = true ]; then required="$required integration-profile"; fi
results="$(jq -r 'to_entries[] | "\(.key) \(.value.result)"' <<<"$NEEDS_JSON")"
nl=$'\n'
for j in $required; do
  [[ "$nl$results$nl" == *"$nl$j success$nl"* ]] || red "$j is missing or not successful"
done
bad="$(awk '$1 != "coverage" && $2 != "success" && $2 != "skipped" { print $1 "=" $2 }' <<<"$results")"
[ -z "$bad" ] || red "not successful: $(printf '%s' "$bad" | tr '\n' ' ')"
cov="$(jq -r '.coverage.result // "skipped"' <<<"$NEEDS_JSON")"
case "$cov" in success | skipped) ;; *) echo "::warning::coverage job $cov (not blocking)" ;; esac
if [ "$(val ci_files)" = true ]; then
  echo "::warning::this PR changes CI files (phase 692 D13): merge only if it fixes a ci-dev-red or ci-health issue, or was asked for"
fi
[ "$fail" -eq 0 ] || exit 1
echo "pr_gate green: profile=$profile docs_only=$docs required: $required"
