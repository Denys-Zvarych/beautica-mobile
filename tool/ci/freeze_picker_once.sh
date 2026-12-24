#!/usr/bin/env bash
# TEMPORARY (phase 692 § Delivery, CI proof run only; revert before merge).
# Freezes the system Photo Picker ONCE while a Patrol test is picking and sends one key: `am monitor`
# (pr-validate.yml) must kill the process before any «isn't responding» window. This script kills
# nothing: it waits <= KILL_MAX s for the process to go (else CONT), then watches for such a window
# until the Patrol run ends or WATCH_MAX s. Lines also go to logcat (PickerFreeze). Exit 0.
set -uo pipefail
STOP_FILE="${STOP_FILE:-/tmp/patrol_approve_done}"
KILL_MAX="${KILL_MAX:-60}"
POLL="${POLL:-1}"
POLLS="${POLLS:-1500}"
WATCH_MAX="${WATCH_MAX:-300}"

say() {
  echo "PickerFreeze: $*"
  adb shell "log -t PickerFreeze '$*'" >/dev/null 2>&1 || true
}

case "$(adb shell su 0 id 2>&1)" in
  *uid=0*) ;;
  *) say "su 0 refused: nothing changed"; exit 0 ;;
esac

# API 34: a separate process of the media module (never freeze the module itself: MediaProvider).
# API 36: its own package, already running before the picker opens.
pid=""
i=0
while [ "$i" -lt "$POLLS" ] && [ ! -f "$STOP_FILE" ]; do
  case "$(adb shell dumpsys window 2>/dev/null | grep mCurrentFocus)" in
    *"Application Not Responding"*) proc="" ;;
    *com.google.android.photopicker/*) proc="com.google.android.photopicker" ;;
    *com.android.providers.media*.photopicker.*) proc="com.android.providers.media.module:PhotoPicker" ;;
    *) proc="" ;;
  esac
  if [ -n "$proc" ]; then
    pid="$(adb shell pidof "$proc" 2>/dev/null | tr -d '\r')"
    [[ "$pid" =~ ^[0-9]+$ ]] && break
    pid=""
  fi
  i=$((i + 1))
  sleep "$POLL"
done
[ -n "$pid" ] || { say "the picker was never in front: nothing changed"; exit 0; }

seen=""
look() {
  local now
  now="$(adb shell dumpsys window windows 2>/dev/null | grep -o 'Application Not Responding: [^}]*' | sort -u | tr '\n' ';')"
  [ -n "$now" ] && [ "$now" != "$seen" ] || return 0
  seen="$now"
  say "a window appeared: $now"
}

resume() { adb shell su 0 kill -CONT "$pid" >/dev/null 2>&1; }
trap resume EXIT
adb shell su 0 kill -STOP "$pid" >/dev/null 2>&1 || { say "kill -STOP refused: nothing changed"; exit 0; }
say "STOP $proc pid $pid at $(date +%H:%M:%S)"
# Android acts only on unanswered input. SHIFT does nothing if the process resumes.
# Background: `input` waits for the event to be consumed.
adb shell input keyevent 59 >/dev/null 2>&1 &

start=$SECONDS
gone=0
while [ $((SECONDS - start)) -lt "$KILL_MAX" ] && [ ! -f "$STOP_FILE" ]; do
  look
  # Only an explicit «gone» counts: an adb error must not look like a kill.
  if [ "$(adb shell "su 0 test -d /proc/$pid && echo alive || echo gone" 2>/dev/null | tr -d '\r')" = gone ]; then
    gone=1
    break
  fi
  sleep "$POLL"
done
trap - EXIT
if [ "$gone" -eq 1 ]; then
  say "picker pid $pid gone after $((SECONDS - start))s at $(date +%H:%M:%S)"
else
  resume
  say "NOT killed within $((SECONDS - start))s: CONT at $(date +%H:%M:%S)"
fi

start=$SECONDS
while [ $((SECONDS - start)) -lt "$WATCH_MAX" ] && [ ! -f "$STOP_FILE" ]; do
  look
  sleep "$POLL"
done
[ -n "$seen" ] || say "no «Application Not Responding» window in the $((SECONDS - start))s watched after that"
exit 0
