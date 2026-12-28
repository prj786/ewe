#!/usr/bin/env bash
# Insomnia against the real idle clock, end to end in the nested harness (needs
# a Wayland session to nest in, hypridle and jq; skips otherwise).
#
# A real hypridle with a 3 s stage runs in the nest: Insomnia works when that
# stage does NOT fire. The bug this guards (2026-12-28): the inhibitor sat on
# one layer surface on one output; Hyprland closes a layer surface for good
# when its output goes, so after the lid shut on a dock Insomnia said "on",
# held nothing, and off + on did not help.
#   1. off → idle fires; on → it does not; off → it fires again
#   2. the output goes (the lid shut on a dock), another stays → still held
#   3. the output comes back → still held, off + on still works; the other
#      one goes → the surface made anew holds by itself
#   4. every output gone, then one back (the lid of a laptop on its own) →
#      still held. Hyprland counts an inhibitor only when its surface is
#      already mapped as it is made, so one made with its window held nothing
#   5. locked and unlocked → still held; off → idle fires
#   6. the shell's own hold (media, a call, fullscreen) has its surface on
#      every output through all of it, and a fullscreen window still holds
# EWE_INSOMNIA_PAYLOAD=<dir> tests another payload (a plugin checkout under
# <dir>/ewe.insomnia with a bundle.json) instead of this checkout's plugins/.
set -u
cd "$(dirname "$0")/.."
[ -n "${WAYLAND_DISPLAY:-}" ] || { echo "skip  no Wayland session to nest in"; exit 0; }
for b in hypridle jq dbus-run-session; do command -v "$b" >/dev/null || { echo "skip  no $b"; exit 0; }; done
D=.claude/skills/run-ewe/driver.sh
export HS_WORK="${HS_WORK:-$(mktemp -d /tmp/ewe-insomnia-test.XXXXXX)}"; mkdir -p "$HS_WORK"
fail=0; IDP=""
ok() { echo "ok    $*"; }
no() { echo "FAIL  $*"; fail=1; }
stop_idle() { [ -n "$IDP" ] && { pkill -P "$IDP" -x hypridle 2>/dev/null; kill "$IDP" 2>/dev/null; wait "$IDP" 2>/dev/null; }; IDP=""; }
cleanup() { stop_idle; $D down >/dev/null 2>&1; }
trap cleanup EXIT

PAY="${EWE_INSOMNIA_PAYLOAD:-}"
if [ -z "$PAY" ]; then   # only this one add-on: the nest starts faster
  PAY="$HS_WORK/payload"; mkdir -p "$PAY"; cp -r plugins/ewe.insomnia "$PAY/"
  jq '{plugins: {"ewe.insomnia": .plugins["ewe.insomnia"]}}' plugins/bundle.json > "$PAY/bundle.json"
fi
HS_HEADLESS=1 HS_PRIVATE_BUS=1 HS_NO_SYSTEMCTL=1 HS_FAKE_LOGIND=1 HS_PLUGINS=1 HS_PAYLOAD="$PAY" \
  $D up >"$HS_WORK/up.log" 2>&1 || { no "the nest did not come up: $(tail -5 "$HS_WORK/up.log")"; exit 1; }
. "$HS_WORK/state"; sleep 2
cat > "$HS_WORK/idle.conf" <<EOF
general { }
listener {
  timeout = 3
  on-timeout = echo IDLE >> $HS_WORK/idle.log
}
EOF

ins() { $D ipc ewe.insomnia "$1" >/dev/null 2>&1; sleep 0.4; }
# does idle fire? hypridle is started afresh, so its 3 s count from now
fires() {
  stop_idle; : > "$HS_WORK/idle.log"
  WAYLAND_DISPLAY=$NEST_WD HYPRLAND_INSTANCE_SIGNATURE=$NEST_SIG \
    dbus-run-session -- hypridle -c "$HS_WORK/idle.conf" > "$HS_WORK/hypridle.log" 2>&1 &
  IDP=$!; sleep 5.5
  grep -q IDLE "$HS_WORK/idle.log"
}
held() { if fires; then no "$1: idle fired, it should be held (insomnia $($D ipc ewe.insomnia status))"; else ok "$1: idle held off"; fi; }
free() { if fires; then ok "$1: idle fires"; else no "$1: idle held off, nothing should hold it"; fi; }
# outputs without one of the two hold surfaces
missing() { $D hc layers -j | jq -r --arg ns "$1" 'to_entries[] | select([.value.levels[][] | .namespace] | index($ns) | not) | .key'; }
surfaces() {
  local ns m
  for ns in quickshell:caffeine quickshell:saver-inhibit; do
    m="$(missing "$ns")"; [ -z "$m" ] && ok "$1: $ns on every output" || no "$1: no $ns on $m"
  done
}

free "off"
ins on;  held "on"
ins off; free "off again"

ins on
$D hc output create headless EXT >/dev/null; sleep 1.5
$D hc eval 'hl.monitor({ output = "SHOT", disabled = true })' >/dev/null; sleep 1.5
held "its display off, another on"; surfaces "one display off"
$D hc eval 'hl.monitor({ output = "SHOT", disabled = false, mode = "1920x1200@60", position = "1920x0", scale = 1 })' >/dev/null; sleep 1.5
held "the display back on"; surfaces "display back"
ins off; free "off after the display came back"
ins on;  held "on again after it"
$D hc output remove EXT >/dev/null; sleep 1.5
held "only the display that came back"

$D hc output remove SHOT >/dev/null; sleep 2
$D hc output create headless SHOT >/dev/null; sleep 2
held "no display at all, then one"; surfaces "no display, then one"

$D ipc lock lock >/dev/null 2>&1; sleep 1
$D ipc lock unlock >/dev/null 2>&1; sleep 1.5
held "locked and unlocked"
ins off; free "off at the end"

if command -v kitty >/dev/null; then   # the shell's own hold, on the surface made anew
  $D spawn kitty --title hold >/dev/null 2>&1; sleep 2
  free "a window, not fullscreen"
  $D hc dispatch 'hl.dsp.window.fullscreen({ mode = "fullscreen" })' >/dev/null; sleep 1
  held "a fullscreen window"
fi
exit $fail
