#!/usr/bin/env bash
# The wallpaper against the real awww daemon, started late, in the nested
# harness (needs a Wayland session to nest in, awww and unprivileged user
# namespaces; skips otherwise).
#
# The bug this guards (2026-12-28, the live session from a USB stick):
# wallpaper.sh started the daemon, waited 0.4 s and sent the picture once. A
# daemon that took longer came up black and stayed black.
#
# wallpaper.sh looks for processes by name (pgrep, pkill), so it runs in a PID
# namespace of its own: the desktop this is run from is never seen or
# signalled, and the daemon ends with the namespace.
# EWE_WALLPAPER_SH=<file> tests another copy of the script.
set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$PWD
[ -n "${WAYLAND_DISPLAY:-}" ] || { echo "skip  no Wayland session to nest in"; exit 0; }
DAEMON="$(command -v awww-daemon)" || { echo "skip  no awww"; exit 0; }
unshare -Ur --pid --fork --mount-proc true 2>/dev/null || { echo "skip  no user namespaces"; exit 0; }
D=.claude/skills/run-ewe/driver.sh
HS_WORK="${HS_WORK:-$(mktemp -d /tmp/ewe-wallpaper-test.XXXXXX)}"; export HS_WORK
mkdir -p "$HS_WORK/bin" "$HS_WORK/wp-home"
fail=0
ok() { echo "ok    $*"; }
no() { echo "FAIL  $*"; fail=1; }
trap '$D down >/dev/null 2>&1' EXIT

HS_HEADLESS=1 HS_PRIVATE_BUS=1 HS_NO_SYSTEMCTL=1 HS_FAKE_LOGIND=1 \
  $D up >"$HS_WORK/up.log" 2>&1 || { no "the nest did not come up: $(tail -5 "$HS_WORK/up.log")"; exit 1; }
# shellcheck disable=SC1091
. "$HS_WORK/state"
$D hc output create headless EXT >/dev/null; sleep 1

# the real daemon, SLOW seconds late
printf '#!/bin/sh\nsleep "${SLOW:-0}"\nexec %s --no-cache "$@"\n' "$DAEMON" > "$HS_WORK/bin/awww-daemon"
chmod +x "$HS_WORK/bin/awww-daemon"
SCRIPT="${EWE_WALLPAPER_SH:-$REPO/dotfiles/hypr/scripts/wallpaper.sh}"

for slow in 0 1 3 8; do
  # shellcheck disable=SC2016  # expanded inside the namespace
  got="$(env HOME="$HS_WORK/wp-home" XDG_CONFIG_HOME="$HS_WORK/wp-home/.config" PATH="$HS_WORK/bin:$PATH" \
      EWE_HOME="$REPO" SLOW=$slow WAYLAND_DISPLAY="$NEST_WD" HYPRLAND_INSTANCE_SIGNATURE="$NEST_SIG" \
      unshare -Ur --pid --fork --mount-proc bash -c 'bash "$1"; echo "exit $?"; sleep 1; awww query' _ "$SCRIPT" 2>&1)"
  if [ "$(grep -c 'currently displaying: image: .*/ewe-dark\.png' <<<"$got")" = 2 ] && grep -qx 'exit 0' <<<"$got"; then
    ok "the daemon $slow s late: both displays have the picture"
  else
    no "the daemon $slow s late: $got"
  fi
done
exit $fail
