#!/usr/bin/env bash
# The lid, the dock and sleep — the shell's display decisions, end to end in
# the nested harness (needs a Wayland session to nest in; skips otherwise).
#
# Nested outputs cannot really be disabled, so the displays are FAKED
# (driver.sh HS_FAKE_MONITORS: the shell's `hyprctl monitors -j` reads a JSON
# file this test rewrites, its `hyprctl eval` statements are logged, never run)
# and so is logind (HS_FAKE_LOGIND: sleep/resume events come from this test).
# What is checked is what the shell ASKS Hyprland for:
#   1. lid closed on the dock      → the panel is blanked (disabled = true)
#   2. lid opened, saved layout    → the saved spec WITH `disabled = false`
#      (Hyprland 0.57 merges hl.monitor() into the old rule: without the key
#      the panel stayed disabled — the black screen after opening, 2026-12)
#   3. still disabled 1.2 s later  → forced on at preferred/auto + an error
#   4. a FALLBACK output beside the dark panel does not hide the saved layout
#   5. the last external goes while the panel is dark → the panel is lit
#   6. sleep with the panel dark   → lit first, sleepReady only after it
#   7. resume with the lid open and the panel dark → lit (Lid.reopenIfDark)
#   8. a shell that starts under logind's LockedHint takes the lock back
# Safety: HS_NO_SYSTEMCTL=1 (a lid close may ask to sleep — the shim logs it),
# its own HS_WORK, nothing on the live session.
set -u
cd "$(dirname "$0")/.."
[ -n "${WAYLAND_DISPLAY:-}" ] || { echo "skip  no Wayland session to nest in"; exit 0; }
D=.claude/skills/run-ewe/driver.sh
export HS_WORK="${HS_WORK:-$(mktemp -d /tmp/ewe-lid-test.XXXXXX)}"; mkdir -p "$HS_WORK"
FM="$HS_WORK/monitors.json"
# the lid sensor is faked too (HyprMon reads EWE_LID_STATE instead of ACPI):
# every re-check would otherwise read this laptop's real, open lid
export EWE_LID_STATE="$HS_WORK/lid"
lid() { echo "state:      $1" > "$EWE_LID_STATE"; $D ipc display lid "$1" >/dev/null 2>&1; }
lid_is() { echo "state:      $1" > "$EWE_LID_STATE"; }
fail=0
ok() { echo "ok    $*"; }
no() { echo "FAIL  $*"; fail=1; }
cleanup() { $D down >/dev/null 2>&1; }
trap cleanup EXIT

PANEL="Samsung Display Corp. 0x419D"
EXT="Samsung Electric Company LS27D60xU HNBXC00938"
# mon <panel on|off> <ext on|off|gone> [fallback]
mon() {
  python3 - "$FM" "$1" "$2" "${3:-}" "$PANEL" "$EXT" <<'PY'
import json, sys
out, panel, ext, fb, pdesc, edesc = sys.argv[1:7]
def m(i, name, desc, w, h, hz, x, y, scale, on):
    return {"id": i, "name": name, "description": desc, "width": w if on else 0,
            "height": h if on else 0, "refreshRate": hz if on else 0, "x": x, "y": y,
            "scale": scale, "transform": 0, "vrr": False, "currentFormat": "XRGB8888",
            "mirrorOf": "none", "dpmsStatus": True, "disabled": not on,
            "availableModes": ["%dx%d@%.2fHz" % (w, h, hz)]}
ms = [m(0, "eDP-1", pdesc, 2880, 1800, 120.0, 2560, 236, 1.8, panel == "on")]
if ext != "gone":
    ms.append(m(1, "DP-1", edesc, 2560, 1440, 59.95, 0, 0, 1.0, ext == "on"))
if fb:
    ms.append(m(2, "FALLBACK", "", 1920, 1080, 60.0, 0, 0, 1.0, True))
import os
json.dump(ms, open(out + ".tmp", "w")); os.replace(out + ".tmp", out)   # the shell may be reading it
PY
}
# the saved layouts (the owner's real shape): laptop alone, and on the dock
mk_profiles() {
  python3 - "$1" "$PANEL" "$EXT" <<'PY'
import json, sys
path, p, e = sys.argv[1:4]
edp = {"bitdepth": 8, "desc": p, "disabled": False, "mirror": "", "mode": "2880x1800@120.00",
       "name": "eDP-1", "primary": True, "scale": 1.8, "transform": 0, "vrr": False, "x": 2560, "y": 236}
dp = {"bitdepth": 8, "desc": e, "disabled": False, "mirror": "", "mode": "2560x1440@59.95",
      "name": "DP-1", "primary": False, "scale": 1.0, "transform": 0, "vrr": False, "x": 0, "y": 0}
json.dump({"version": 1, "lastKey": p + " || " + e,
           "profiles": {p: [edp], " || ".join(sorted([p, e])): [edp, dp]}}, open(path, "w"))
PY
}
mark() { wc -l < "$HS_WORK/hyprctl.log" 2>/dev/null || echo 0; }
since() { tail -n +"$(( $1 + 1 ))" "$HS_WORK/hyprctl.log" | grep -F " eval "; }
hotplug() {   # a real hotplug in the nest makes the shell re-read the (fake) monitors
  $D hc output create headless HSLID >/dev/null 2>&1; sleep 1.2
  $D hc output remove HSLID >/dev/null 2>&1; sleep 1.5
}
ctl() { timeout 3 sh -c 'printf "%s\n" "$1" > "$2"' _ "$1" "$HS_WORK/logind.ctl" || no "the fake logind is not reading its FIFO"; }

mon on on; lid_is open
HS_LOG=info HS_HEADLESS=1 HS_PRIVATE_BUS=1 HS_NO_SYSTEMCTL=1 HS_FAKE_LOGIND=1 HS_FAKE_MONITORS="$FM" \
  $D up >/dev/null 2>&1 || { no "the nest did not come up: $($D log 15)"; exit 1; }
mk_profiles "$HS_WORK/home/.config/quickshell/display-profiles.json"
$D ipc settings reload >/dev/null 2>&1; sleep 1.5

# 1 — lid closed on the dock: on AC keep working and blank the panel; on
# battery sleep (the bag rule) — this machine's real power decides which
n=$(mark); lid closed; sleep 1.5
if grep -qs 1 /sys/class/power_supply/*/online; then
  since "$n" | grep -qF "output = \"desc:$PANEL\", disabled = true" \
    && ok "lid closed on the dock (AC): the panel is blanked" || no "no blank on close: $(since "$n")"
else
  grep -q "going to sleep: lid closed, docked (1 external, on battery)" "$HS_WORK/qs.log" \
    && ok "lid closed on the dock (battery): sleep, not blank" || no "no sleep on battery: $(grep -a 'lid:' "$HS_WORK/qs.log" | tail -2)"
fi

# 2 + 3 — lid opened: the saved spec says disabled = false; a panel that stays dark is forced on
mon off on
n=$(mark); lid open; sleep 0.8
since "$n" | grep -qF "output = \"desc:$PANEL\", disabled = false, mode = \"2880x1800@120.00\", position = \"2560x236\", scale = 1.8, transform = 0" \
  && ok "lid opened: the saved layout, with disabled = false" || no "saved spec without disabled = false: $(since "$n")"
sleep 1.5
since "$n" | grep -qF "output = \"desc:$PANEL\", disabled = false, mode = \"preferred\"" \
  && ok "still dark 1.2 s later: forced on at preferred/auto" || no "no forced enable: $(since "$n")"
grep -q "is still disabled" "$HS_WORK/qs.log" && ok "... and an error in the log" || no "no error logged"

# 4 — FALLBACK beside the dark panel: the laptop-alone layout is still found
mon off gone fallback; hotplug
lid closed; sleep 0.5
grep -q "closed — laptop alone" "$HS_WORK/qs.log" && ok "FALLBACK is not an external display" \
  || no "FALLBACK counted as docked: $(grep 'lid' "$HS_WORK/qs.log" | tail -3)"
n=$(mark); lid open; sleep 0.8
since "$n" | grep -qF "output = \"desc:$PANEL\", disabled = false, mode = \"2880x1800@120.00\"" \
  && ok "FALLBACK present: the panel comes back with its saved layout" || no "FALLBACK hid the saved layout: $(since "$n")"

# 5 — the last external goes while the panel is dark
mon off on; hotplug
mon off gone fallback
n=$(mark); hotplug; sleep 1
since "$n" | grep -qF "output = \"desc:$PANEL\", disabled = false" \
  && ok "the last external went: the dark panel is lit" || no "panel left dark with no external: $(since "$n")"

# 6 — sleep with the panel dark: lit first, sleepReady after it
mon off on; hotplug
: > "$HS_WORK/logind.log"; n=$(mark)
ctl '{"event":"sleep","starting":true}'; sleep 2
t_eval=$(since "$n" | grep -F "output = \"desc:$PANEL\", disabled = false" | head -1 | cut -d' ' -f1)
t_ready=$(grep -F '"sleepReady"' "$HS_WORK/logind.log" | head -1 | cut -d' ' -f1)
[ -n "$t_eval" ] && ok "going to sleep: the dark panel is lit first" || no "not lit before sleep: $(since "$n")"
[ -n "$t_ready" ] && ok "sleepReady was sent" || no "no sleepReady: $(cat "$HS_WORK/logind.log")"
[ -n "$t_eval" ] && [ -n "$t_ready" ] && python3 -c "import sys; sys.exit(0 if float('$t_ready') > float('$t_eval') else 1)" \
  && ok "... and only after the panel was lit" || no "sleepReady before the panel was lit ($t_ready vs $t_eval)"

# 7 — resume with the lid open and the panel dark (no lid-open event came)
lid_is open; n=$(mark); ctl '{"event":"sleep","starting":false}'; sleep 2.5
since "$n" | grep -qF "output = \"desc:$PANEL\", disabled = false" \
  && ok "resume with the lid open: the dark panel is lit" || no "dark after resume: $(since "$n")"
$D ipc lock unlock >/dev/null 2>&1
$D down >/dev/null 2>&1

cp "$HS_WORK/qs.log" "$HS_WORK/qs-1.log"; cp "$HS_WORK/hyprctl.log" "$HS_WORK/hyprctl-1.log"
# 8 — a shell that starts under logind's LockedHint locks again
mon on on
HS_LOG=info HS_HEADLESS=1 HS_PRIVATE_BUS=1 HS_NO_SYSTEMCTL=1 HS_FAKE_LOGIND=1 HS_FAKE_LOCKED_HINT=1 HS_FAKE_MONITORS="$FM" \
  $D up >/dev/null 2>&1; sleep 2
grep -q "taking the lock back" "$HS_WORK/qs.log" && ok "LockedHint at start: the lock is taken back" || no "no relock: $($D log 10)"
grep -F '"setLockedHint"' "$HS_WORK/logind.log" | grep -q true && ok "... and the hint stays true" || no "hint not re-sent"
$D ipc lock unlock >/dev/null 2>&1
exit $fail
