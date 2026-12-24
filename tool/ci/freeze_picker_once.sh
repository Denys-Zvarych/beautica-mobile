#!/usr/bin/env bash
# TEMPORARY (phase 692 § Delivery step 1, CI run 1 only; revert before merge).
# Freezes the system Photo Picker ONCE while a Patrol test is picking, so the test has to tap
# «Wait». Held until the «isn't responding» dialog is gone again (>= HOLD_MIN, <= HOLD_MAX seconds):
# a flat 8 s would CONT before the test looks for the dialog, and Android then closes it itself.
# Every line also goes to logcat (tag PickerFreeze). Always exits 0.
set -uo pipefail
STOP_FILE="${STOP_FILE:-/tmp/patrol_approve_done}"
HOLD_MIN="${HOLD_MIN:-8}"
HOLD_MAX="${HOLD_MAX:-60}"
POLL="${POLL:-1}"
POLLS="${POLLS:-1500}"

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

resume() { adb shell su 0 kill -CONT "$pid" >/dev/null 2>&1; }
trap resume EXIT
adb shell su 0 kill -STOP "$pid" >/dev/null 2>&1 || { say "kill -STOP refused: nothing changed"; exit 0; }
say "STOP $proc pid $pid"
# Android raises the dialog only for unanswered input. SHIFT does nothing once resumed.
# Background: `input` waits for the event to be consumed.
adb shell input keyevent 59 >/dev/null 2>&1 &

seen=0
up=0
n=0
while [ "$n" -lt "$HOLD_MAX" ] && [ ! -f "$STOP_FILE" ]; do
  case "$(adb shell dumpsys window windows 2>/dev/null)" in
    *"Application Not Responding: $proc}"*) up=1; [ "$seen" -eq 1 ] || say "dialog is up (${n}s)"; seen=1 ;;
    *) up=0 ;;
  esac
  [ "$up" -eq 0 ] && [ "$n" -ge "$HOLD_MIN" ] && break
  n=$((n + 1))
  sleep "$POLL"
done
resume
trap - EXIT
if [ "$seen" -eq 0 ]; then
  say "CONT after ${n}s: NO dialog, the freeze proved nothing"
elif [ "$up" -eq 0 ]; then
  say "CONT after ${n}s: dialog was closed while frozen"
else
  say "CONT after ${n}s: dialog still up, nobody tapped Wait"
fi
exit 0
