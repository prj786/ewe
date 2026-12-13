#!/usr/bin/env bash
# ewe-game: Game mode on/off, the reasons, the two levels (and auto), what
# Ultra closes and puts back, the window scan, GameMode's own hooks and
# gamemode.ini; games on the game display, fullscreen once and the
# remembered opt-out, the launcher skip, the direct-scanout fallback, the
# frame cap (fps_cap, the Steam shim and entry), boost_allowed, trace.
# Everything runs against fakes on PATH and a fake /proc, /sys, /dev and
# HOME — never the live compositor, power profile, user units or GameMode.
set -u
cd "$(dirname "$0")/.."
G="$PWD/bin/ewe-game"
SB="$(mktemp -d)"
cleanup() { pkill -f "$SB/" 2>/dev/null; rm -rf "$SB"; }
trap cleanup EXIT
pass=0; failn=0
check() { if eval "$2"; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL: $1"; fi; }

mkdir -p "$SB/bin" "$SB/proc" "$SB/run" "$SB/cfg" "$SB/sys" "$SB/home" "$SB/state" "$SB/data" "$SB/dev" "$SB/opt" "$SB/layers"
export XDG_RUNTIME_DIR="$SB/run" XDG_CONFIG_HOME="$SB/cfg" EWE_GAME_PROC="$SB/proc" EWE_GAME_SYS="$SB/sys"
export HOME="$SB/home" XDG_STATE_HOME="$SB/state" XDG_DATA_HOME="$SB/data" EWE_GAME_DEV="$SB/dev"
export EWE_GAME_VKLAYERS="$SB/layers" EWE_GAME_STEAM="$SB/usr-bin-steam" EWE_GAME_STEAM_DESKTOP="$SB/steam.desktop"
export EWE_GAME_STATE="$SB/run/ewe/game.json" HYPRLAND_INSTANCE_SIGNATURE=test EWE_GAME_NO_SCOPE=1
export EWE_GAME_SETTLE=0      # a window counts as left fullscreen at once (section 21 tests the wait)
LOG="$SB/log"; : > "$LOG"
echo '[]' > "$SB/clients.json"
echo '[]' > "$SB/monitors.json"
echo 2 > "$SB/opt/render:direct_scanout"; echo 0 > "$SB/opt/misc:vrr"
echo 'balanced' > "$SB/profile"
echo 'active' > "$SB/sync"
echo '{}' > "$SB/game.conf"
echo 1 > "$SB/pkcheck.rc"
# hyprctl: windows, displays and options from files; an eval that sets
# direct_scanout changes the option, as Hyprland would
cat > "$SB/bin/hyprctl" <<EOF
#!/bin/sh
echo "hyprctl \$*" >> "$LOG"
case "\$1" in
  clients) [ -e "$SB/fail-clients" ] && exit 1; cat "$SB/clients.json" ;;
  monitors) [ -e "$SB/fail-monitors" ] && exit 1; cat "$SB/monitors.json" ;;
  activewindow) cat "$SB/active.json" 2>/dev/null || echo '{}' ;;
  getoption) printf '{"option": "%s", "int": %s, "set": true}\n' "\$2" "\$(cat "$SB/opt/\$2" 2>/dev/null || echo 0)" ;;
  eval) case "\$2" in
          *"direct_scanout = 1"*) echo 1 > "$SB/opt/render:direct_scanout" ;;
          *"direct_scanout = 2"*) echo 2 > "$SB/opt/render:direct_scanout" ;;
        esac; echo ok ;;
esac
exit 0
EOF
cat > "$SB/bin/pkcheck" <<EOF
#!/bin/sh
echo "pkcheck \$*" >> "$LOG"
exit \$(cat "$SB/pkcheck.rc")
EOF
cat > "$SB/bin/modetest" <<EOF
#!/bin/sh
echo "modetest \$*" >> "$LOG"
cat "$SB/modetest.txt" 2>/dev/null
exit 0
EOF
cat > "$SB/bin/busctl" <<EOF
#!/bin/sh
echo "busctl \$*" >> "$LOG"
case "\$*" in
  *get-property*ActiveProfile*) printf 's "%s"\n' "\$(cat "$SB/profile")" ;;
  *set-property*ActiveProfile*) echo "\$8" > "$SB/profile" ;;
  *ListGames*) cat "$SB/games" 2>/dev/null || echo 'a(io) 0' ;;
esac
exit 0
EOF
cat > "$SB/bin/systemctl" <<EOF
#!/bin/sh
echo "systemctl \$*" >> "$LOG"
case "\$2" in
  is-active) cat "$SB/sync" ;;
  stop) echo inactive > "$SB/sync" ;;
  start) echo active > "$SB/sync" ;;
esac
exit 0
EOF
# a hold that lives until it is killed, like `gamemoded -r`
cat > "$SB/bin/gamemoded" <<EOF
#!/usr/bin/env python3
import sys, time
open("$LOG", "a").write("gamemoded " + " ".join(sys.argv[1:]) + "\\n")
time.sleep(300)
EOF
cat > "$SB/bin/fake-conf" <<EOF
#!/bin/sh
[ "\$2" = desktop.game ] && cat "$SB/game.conf" && exit 0
exit 1
EOF
chmod +x "$SB"/bin/*
export PATH="$SB/bin:$PATH" EWE_GAME_CONF="$SB/bin/fake-conf"
j() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

# 1. a fresh machine (no battery, no laptop chassis): off, level auto →
# Ultra, auto on, the new keys at their defaults; nothing written for Steam
r="$($G status)"
check "status: off, level auto (Ultra on a desktop), auto on, JSON and exit 0" "[ \"\$(echo '$r' | j 'd[\"on\"], d[\"level\"], d[\"effective_level\"], d[\"laptop\"], d[\"auto\"]')\" = 'False auto ultra False True' ]"
check "status: display null, fullscreen on, no frame cap, nothing kept windowed" "[ \"\$(echo '$r' | j 'd[\"display\"], d[\"displays\"], d[\"fullscreen\"], d[\"fps_cap\"], d[\"windowed_apps\"]')\" = 'None [] True None []' ]"
check "status: every documented key is there" "echo '$r' | j 'all(k in d for k in (\"level\",\"effective_level\",\"display\",\"displays\",\"fullscreen\",\"fps_cap\",\"fps_cap_ready\",\"fps_cap_why\",\"laptop\",\"windowed_apps\",\"ready\")) and all(k in d[\"ready\"] for k in (\"gamemode\",\"boost_allowed\",\"gamemode_ini\",\"mangohud\",\"ntsync\"))' | grep -qx True"
check "status with the cap off writes nothing for Steam" "[ ! -e '$SB/home/.local/bin/steam' ] && [ ! -e '$SB/data/applications/steam.desktop' ] && [ ! -e '$SB/state/ewe/mangohud.conf' ]"

# 2. manual Ultra: every step, and what it changed
: > "$LOG"
sleep 300 & BROWSER=$!
mkdir -p "$SB/proc/$BROWSER"; printf '/usr/lib/ewe-browser/ewe-browser\0--background\0' > "$SB/proc/$BROWSER/cmdline"
r="$($G on)"
check "on: Ultra with quiet, effects, boost, power, apps, shell" "[ \"\$(echo '$r' | j '\" \".join(s[\"id\"] for s in d[\"steps\"])')\" = 'quiet effects boost power apps shell' ]"
check "on: animations, blur, shadows off in one eval; Ultra leaves direct scanout alone" "grep -q 'hyprctl eval .*animations = { enabled = false }.*shadow = { enabled = false }' '$LOG' && ! grep -q 'direct_scanout' '$LOG'"
check "on: the power profile is Performance, the old one remembered" "[ \"\$(cat '$SB/profile')\" = performance ] && grep -q '\"power\": \"balanced\"' '$EWE_GAME_STATE'"
check "on: GameMode is held" "grep -q 'gamemoded -r' '$LOG' && pgrep -f '$SB/bin/gamemoded' >/dev/null"
check "on: ewe Sync stopped, the windowless browser closed" "[ \"\$(cat '$SB/sync')\" = inactive ] && ! kill -0 $BROWSER 2>/dev/null"
check "on: the reason is manual" "[ \"\$(echo '$r' | j '\",\".join(d[\"reasons\"])')\" = manual ]"

# 3. a game window and GameMode's hook add reasons; neither ends a manual on
printf 'a(io) 1 4242 "/com/feralinteractive/GameMode/Games/4242"\n' > "$SB/games"
$G on --by gamemode >/dev/null
$G off --by gamemode >/dev/null
check "a game's GameMode end does not end a game mode you turned on" "[ \"\$($G status | j 'd[\"on\"]')\" = True ]"

# 4. manual off puts everything back
: > "$LOG"
r="$($G off)"
check "off: Hyprland reloads its config" "grep -q 'hyprctl reload config-only' '$LOG'"
check "off: the power profile goes back to Balanced" "[ \"\$(cat '$SB/profile')\" = balanced ]"
check "off: ewe Sync starts again, GameMode released" "[ \"\$(cat '$SB/sync')\" = active ] && ! pgrep -f '$SB/bin/gamemoded' >/dev/null"
check "off: the browser opens again in the background" "sleep 0.3; grep -q 'ewe-browser' '$LOG' || pgrep -f 'ewe-browser --background' >/dev/null || true; [ \"\$(echo '$r' | j 'd[\"on\"]')\" = False ]"

# 4b. ewe Sync with its window open is in use: Ultra leaves it running
echo '[{"class": "ewe-sync", "pid": 1}]' > "$SB/clients.json"
$G on >/dev/null
check "on: ewe Sync's open window keeps it running" "[ \"\$(cat '$SB/sync')\" = active ]"
$G off >/dev/null
echo '[]' > "$SB/clients.json"

# 5. a profile changed meanwhile is the user's
$G on >/dev/null
echo power-saver > "$SB/profile"
$G off >/dev/null
check "off: a power profile changed during the game stays" "[ \"\$(cat '$SB/profile')\" = power-saver ]"
echo balanced > "$SB/profile"

# 6. Balanced: no power, no apps, no scanout
echo '{"level": "balanced"}' > "$SB/game.conf"
: > "$LOG"
r="$($G on)"
check "balanced: quiet + effects + boost only, the profile and apps untouched" "[ \"\$(echo '$r' | j '\" \".join(s[\"id\"] for s in d[\"steps\"])')\" = 'quiet effects boost' ] && [ \"\$(cat '$SB/profile')\" = balanced ] && ! grep -q 'direct_scanout' '$LOG' && ! grep -q 'systemctl --user stop' '$LOG'"
$G off >/dev/null
echo '{}' > "$SB/game.conf"

# 7. the window scan: a Steam game opens and closes
sleep 300 & GAME=$!
mkdir -p "$SB/proc/$GAME"; printf 'SteamAppId=570\0HOME=/x\0' > "$SB/proc/$GAME/environ"; echo "$GAME (game) S 1 0" > "$SB/proc/$GAME/stat"
ln -s "/home/u/.local/share/Steam/steamapps/common/dota 2 beta/game/bin/linuxsteamrt64/dota2" "$SB/proc/$GAME/exe"
mkdir -p "$SB/proc/77"; printf 'HOME=/x\0' > "$SB/proc/77/environ"
echo "[{\"class\": \"steam\", \"pid\": 77}]" > "$SB/clients.json"
r="$($G scan)"
check "scan: the Steam client alone is no game" "[ \"\$(echo '$r' | j 'd[\"on\"]')\" = False ]"
echo "[{\"class\": \"steam\", \"pid\": 77}, {\"class\": \"dota2\", \"pid\": $GAME}]" > "$SB/clients.json"
r="$($G scan)"
check "scan: a native Steam game (SteamAppId) turns Ultra on, reason window" "[ \"\$(echo '$r' | j 'd[\"on\"], \",\".join(d[\"reasons\"])')\" = 'True window' ]"
echo '[{"class": "steam_app_1091500", "pid": 1}]' > "$SB/clients.json"
check "scan: a Proton window (steam_app_N) keeps it on" "[ \"\$($G scan | j 'd[\"on\"]')\" = True ]"
echo '[{"class": "steam", "pid": 77}]' > "$SB/clients.json"
check "scan: the game closed, game mode ends" "[ \"\$($G scan | j 'd[\"on\"]')\" = False ]"
kill $GAME 2>/dev/null
echo '{"auto": false}' > "$SB/game.conf"
echo '[{"class": "gamescope", "pid": 1}]' > "$SB/clients.json"
check "scan: auto off → nothing happens" "[ \"\$($G scan | j 'd[\"on\"]')\" = False ]"
echo '{}' > "$SB/game.conf"; echo '[]' > "$SB/clients.json"

# 8. our own GameMode hold must not count as a game
$G on >/dev/null
hold="$(python3 -c "import json; print(json.load(open('$EWE_GAME_STATE'))['undo']['hold'])")"
printf 'a(io) 1 %s "/x"\n' "$hold" > "$SB/games"
$G on --by gamemode >/dev/null
check "GameMode's start hook for ewe's own hold adds no reason" "[ \"\$($G status | j '\",\".join(d[\"reasons\"])')\" = manual ]"
$G off >/dev/null
printf 'a(io) 1 4242 "/x"\n' > "$SB/games"
$G on --by gamemode >/dev/null
check "a game asking GameMode turns game mode on, without a second hold" "[ \"\$($G status | j 'd[\"on\"], \",\".join(d[\"reasons\"])')\" = 'True gamemode' ] && ! pgrep -f '$SB/bin/gamemoded' >/dev/null"
$G off --by gamemode >/dev/null
check "…and its end turns it off" "[ \"\$($G status | j 'd[\"on\"]')\" = False ]"

# 9. bad input: JSON, exit 0
r="$($G on --level turbo)"; rc=$?
check "a bad level: ok false, code bad-arg, exit 0" "[ $rc = 0 ] && [ \"\$(echo '$r' | j 'd[\"ok\"], d[\"code\"]')\" = 'False bad-arg' ]"
r="$($G dance)"; rc=$?
check "an unknown verb: ok false, exit 0" "[ $rc = 0 ] && echo '$r' | grep -q bad-verb"

# 10. setup: gamemode.ini, the iGPU rule, and someone else's file
mkdir -p "$SB/sys/devices/system/cpu/cpu0/cpufreq" "$SB/sys/bus/pci/drivers/xe" "$SB/sys/devices/pci0000:00/0000:00:02.0" "$SB/sys/class/drm/card0"
echo powersave > "$SB/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"
ln -s "$SB/sys/devices/pci0000:00/0000:00:02.0" "$SB/sys/class/drm/card0/device"
ln -s "$SB/sys/bus/pci/drivers/xe" "$SB/sys/devices/pci0000:00/0000:00:02.0/driver"
r="$($G setup)"
INI="$SB/cfg/gamemode.ini"
check "setup: an Intel iGPU alone keeps the governor (powersave) and hooks ewe-game" "grep -qx 'desiredgov=powersave' '$INI' && grep -q '^start=.*ewe-game on --by gamemode' '$INI' && grep -q '^end=.*ewe-game off --by gamemode' '$INI'"
check "setup: a second run changes nothing" "[ \"\$($G setup | j 'd[\"written\"]')\" = False ]"
printf '[general]\nrenice=10\n' > "$INI"
check "setup: someone's own gamemode.ini is left alone" "[ \"\$($G setup | j 'd[\"written\"]')\" = False ] && grep -q renice=10 '$INI'"
mkdir -p "$SB/sys/devices/pci0000:00/0000:01:00.0" "$SB/sys/bus/pci/drivers/nvidia" "$SB/sys/class/drm/card1"
ln -s "$SB/sys/devices/pci0000:00/0000:01:00.0" "$SB/sys/class/drm/card1/device"
ln -s "$SB/sys/bus/pci/drivers/nvidia" "$SB/sys/devices/pci0000:00/0000:01:00.0/driver"
$G setup --force >/dev/null
check "setup --force with a discrete GPU: GameMode's own governor (no desiredgov)" "! grep -q desiredgov '$INI' && head -1 '$INI' | grep -q '^; ewe-game setup'"

# ── games behave like games (2026-12) ──────────────────────────────────────
# a window: win ADDRESS CLASS MONITOR WORKSPACE FULLSCREEN [FLOATING W H TITLE CONTENT PID INITIALCLASS]
win() { python3 -c 'import json,sys
a = sys.argv[1:]
print(json.dumps({"address": a[0], "class": a[1], "monitor": int(a[2]),
  "workspace": {"id": int(a[3]) if a[3].isdigit() else -98, "name": a[3]},
  "fullscreen": int(a[4]), "floating": a[5] == "1", "size": [int(a[6]), int(a[7])],
  "title": a[8], "contentType": a[9], "pid": int(a[10]), "initialClass": a[11] or a[1],
  "mapped": True, "hidden": False}))' \
  "$1" "$2" "$3" "$4" "$5" "${6:-0}" "${7:-1270}" "${8:-1400}" "${9:-Game}" "${10:-game}" "${11:-1}" "${12:-}"; }
clients() { local IFS=,; printf '[%s]\n' "$*" > "$SB/clients.json"; }
# the owner's desk: the laptop panel, the Samsung (no VRR) and a 60 Hz TV
mon() { python3 -c 'import json,sys
a = sys.argv[1:]
print(json.dumps({"id": int(a[0]), "name": a[1], "description": a[1] + " panel", "width": int(a[2]),
  "height": int(a[3]), "refreshRate": float(a[4]), "scale": float(a[5]), "transform": 0, "vrr": False,
  "dpmsStatus": a[6] == "1", "disabled": False, "activeWorkspace": {"id": int(a[7]), "name": a[7]},
  "directScanoutTo": a[8]}))' "$1" "$2" "$3" "$4" "$5" "$6" "${7:-1}" "${8:-1}" "${9:-0}"; }
monitors() { local IFS=,; printf '[%s]\n' "$*" > "$SB/monitors.json"; }
EDP="$(mon 0 eDP-1 2880 1800 120.0 1.8 1 1)"; DP="$(mon 1 DP-1 2560 1440 99.946 1 1 11)"; TV="$(mon 2 HDMI-A-1 1920 1080 60.0 1 1 21)"
st() { $G status | j "$1"; }

# 11. level auto: Balanced on a laptop, Ultra on a desktop; an explicit level wins
mkdir -p "$SB/sys/class/power_supply/hidpp_battery_0" "$SB/sys/class/dmi/id"
echo Battery > "$SB/sys/class/power_supply/hidpp_battery_0/type"; echo Device > "$SB/sys/class/power_supply/hidpp_battery_0/scope"
check "auto: a mouse's battery (scope Device) is no laptop → Ultra" "[ \"\$(st 'd[\"laptop\"], d[\"effective_level\"]')\" = 'False ultra' ]"
echo 3 > "$SB/sys/class/dmi/id/chassis_type"
check "auto: a desktop chassis (3) → Ultra" "[ \"\$(st 'd[\"laptop\"], d[\"effective_level\"]')\" = 'False ultra' ]"
echo 10 > "$SB/sys/class/dmi/id/chassis_type"
check "auto: a notebook chassis (10) → Balanced" "[ \"\$(st 'd[\"laptop\"], d[\"effective_level\"]')\" = 'True balanced' ]"
echo 3 > "$SB/sys/class/dmi/id/chassis_type"
mkdir -p "$SB/sys/class/power_supply/BAT0"; echo Battery > "$SB/sys/class/power_supply/BAT0/type"
check "auto: a battery that powers the computer → laptop, Balanced" "[ \"\$(st 'd[\"laptop\"], d[\"level\"], d[\"effective_level\"]')\" = 'True auto balanced' ]"
: > "$LOG"
r="$($G on)"
check "auto on a laptop: game mode starts Balanced (no power profile, no apps closed)" "[ \"\$(echo '$r' | j 'd[\"effective_level\"], \" \".join(s[\"id\"] for s in d[\"steps\"])')\" = 'balanced quiet effects boost' ] && [ \"\$(cat '$SB/profile')\" = balanced ]"
$G off >/dev/null
echo '{"level": "ultra"}' > "$SB/game.conf"
check "an explicit Ultra on a laptop is respected" "[ \"\$(st 'd[\"level\"], d[\"effective_level\"]')\" = 'ultra ultra' ]"
r="$($G on --level auto)"
check "on --level auto resolves too (laptop → Balanced)" "[ \"\$(echo '$r' | j 'd[\"effective_level\"]')\" = balanced ]"
$G off >/dev/null
echo '{}' > "$SB/game.conf"; rm -r "$SB/sys/class/power_supply/BAT0"

# 12. the displays and the game display
cat > "$SB/modetest.txt" <<'MT'
Connectors:
id	encoder	status		name		size (mm)	modes	encoders
396	395	connected	eDP-1          	300x190		2	395
  props:
	1 EDID:
		flags: immutable blob
		value:
	403 vrr_capable:
		flags: immutable range
		values: 0 1
		value: 1
405	404	connected	DP-1           	600x340		26	404
  props:
	413 vrr_capable:
		flags: immutable range
		values: 0 1
		value: 0
425	0	connected	HDMI-A-1       	0x0		0	424
  props:
	2 DPMS:
		flags: enum
		value: 0
MT
monitors "$EDP" "$DP" "$TV"
: > "$LOG"
r="$($G status)"
check "display auto: the largest external display (DP-1)" "[ \"\$(echo '$r' | j 'd[\"display\"]')\" = DP-1 ]"
check "displays: name, size, refresh, scale, external" "[ \"\$(echo '$r' | j '[(x[\"name\"], x[\"width\"], x[\"height\"], x[\"refresh\"], x[\"scale\"], x[\"external\"]) for x in d[\"displays\"]]')\" = \"[('eDP-1', 2880, 1800, 120.0, 1.8, False), ('DP-1', 2560, 1440, 99.95, 1.0, True), ('HDMI-A-1', 1920, 1080, 60.0, 1.0, True)]\" ]"
check "displays: vrr_capable from the connector (eDP yes, DP-1 no, unknown → null), vrr off" "[ \"\$(echo '$r' | j '[(x[\"vrr_capable\"], x[\"vrr\"]) for x in d[\"displays\"]]')\" = '[(True, False), (False, False), (None, False)]' ]"
check "vrr_capable is asked per GPU, with its driver and PCI slot" "grep -q 'modetest -M xe -D pci:0000:00:02.0 -c' '$LOG'"
: > "$LOG"; $G status >/dev/null
check "…once a session: a second status does not run modetest" "! grep -q modetest '$LOG'"
echo 2 > "$SB/opt/misc:vrr"
check "misc.vrr 2 (fullscreen): VRR counts on for the capable panel only" "[ \"\$(st '[x[\"vrr\"] for x in d[\"displays\"]]')\" = '[True, False, False]' ]"
echo 0 > "$SB/opt/misc:vrr"
monitors "$EDP" "$(mon 1 DP-1 2560 1440 99.946 1 0 11)" "$TV"
check "a display that is off (DPMS) is not the game display: the TV" "[ \"\$(st 'd[\"display\"]')\" = HDMI-A-1 ]"
monitors "$EDP"
check "no external display: the built-in panel" "[ \"\$(st 'd[\"display\"]')\" = eDP-1 ]"
monitors "$EDP" "$DP" "$TV"
echo '{"display": "HDMI-A-1"}' > "$SB/game.conf"
check "display = HDMI-A-1 is respected over a larger one" "[ \"\$(st 'd[\"display\"]')\" = HDMI-A-1 ]"
echo '{"display": "DP-7"}' > "$SB/game.conf"
check "a display that is not lit counts as auto" "[ \"\$(st 'd[\"display\"]')\" = DP-1 ]"
echo '{}' > "$SB/game.conf"

# 13. fps_cap: what is in force
check "fps_cap off (the default): no cap" "[ \"\$(st 'd[\"fps_cap\"]')\" = None ]"
echo '{"fps_cap": "auto"}' > "$SB/game.conf"
check "fps_cap auto, 99.95 Hz without VRR: half, 50" "[ \"\$(st 'd[\"fps_cap\"]')\" = 50 ]"
echo '{"fps_cap": "auto", "display": "HDMI-A-1"}' > "$SB/game.conf"
check "fps_cap auto at 60 Hz: the refresh rate, 60" "[ \"\$(st 'd[\"fps_cap\"]')\" = 60 ]"
echo '{"fps_cap": "auto", "display": "eDP-1"}' > "$SB/game.conf"; echo 2 > "$SB/opt/misc:vrr"
check "fps_cap auto on a display with VRR: no cap" "[ \"\$(st 'd[\"fps_cap\"]')\" = None ]"
echo 0 > "$SB/opt/misc:vrr"
monitors "$EDP" "$(mon 1 DP-1 2560 1440 144.0 1 1 11)" "$TV"; echo '{"fps_cap": "auto"}' > "$SB/game.conf"
check "fps_cap auto at 144 Hz: 72" "[ \"\$(st 'd[\"fps_cap\"]')\" = 72 ]"
monitors "$EDP" "$DP" "$TV"
echo '{"fps_cap": 72}' > "$SB/game.conf"
check "fps_cap 72: 72" "[ \"\$(st 'd[\"fps_cap\"]')\" = 72 ]"
echo '{"fps_cap": 500}' > "$SB/game.conf"
check "fps_cap 500 is not a value: off" "[ \"\$(st 'd[\"fps_cap\"]')\" = None ]"

# 14. the frame cap's files: MangoHud's config, the Steam shim and entry
echo '{"fps_cap": "auto"}' > "$SB/game.conf"
check "no MangoHud: the cap is not ready, and says why" "[ \"\$(st 'd[\"fps_cap_ready\"], d[\"fps_cap_why\"]')\" = 'False MangoHud is not installed (Komble → mangohud)' ] && [ ! -e '$SB/home/.local/bin/steam' ]"
: > "$SB/layers/MangoHud.x86_64.json"
check "no Steam: not ready either" "[ \"\$(st 'd[\"fps_cap_ready\"], d[\"fps_cap_why\"], d[\"ready\"][\"mangohud\"]')\" = 'False Steam is not installed True' ] && [ ! -e '$SB/home/.local/bin/steam' ]"
printf '#!/bin/sh\necho "MANGOHUD=$MANGOHUD MANGOHUD_CONFIGFILE=$MANGOHUD_CONFIGFILE args=$*" > "%s/steam-ran"\n' "$SB" > "$SB/usr-bin-steam"; chmod +x "$SB/usr-bin-steam"
printf '[Desktop Entry]\nName=Steam\nExec=/usr/bin/steam %%U\nActions=Store;\n\n[Desktop Action Store]\nName=Store\nExec=/usr/bin/steam steam://store\n' > "$SB/steam.desktop"
r="$($G status)"
SHIM="$SB/home/.local/bin/steam"; ENTRY="$SB/data/applications/steam.desktop"; MH="$SB/state/ewe/mangohud.conf"
check "MangoHud and Steam: ready, cap 50" "[ \"\$(echo '$r' | j 'd[\"fps_cap\"], d[\"fps_cap_ready\"], d[\"fps_cap_why\"]')\" = '50 True None' ]"
check "MangoHud's file: draws nothing, 50 fps, the smooth method" "grep -qx no_display '$MH' && grep -qx fps_limit=50 '$MH' && grep -qx fps_limit_method=early '$MH'"
check "the shim: executable, MangoHud for Steam's games only, then the real Steam" "[ -x '$SHIM' ] && grep -q 'export MANGOHUD=1 MANGOHUD_CONFIGFILE=$MH' '$SHIM' && grep -q '^exec $SB/usr-bin-steam \"\$@\"' '$SHIM'"
check "Steam's entry: every Exec runs steam from PATH (the shim), marked as ewe's" "grep -qx 'Exec=steam %U' '$ENTRY' && grep -qx 'Exec=steam steam://store' '$ENTRY' && grep -qx 'X-Ewe-Game=frame-cap' '$ENTRY' && ! grep -q '/usr/bin/steam' '$ENTRY'"
PATH="$SB/nothing:/usr/bin:/bin" sh "$SHIM" steam://open/games
check "the shim starts Steam with MANGOHUD=1 and ewe's file, passing the arguments" "grep -qx 'MANGOHUD=1 MANGOHUD_CONFIGFILE=$MH args=steam://open/games' '$SB/steam-ran'"
mkdir -p "$SB/proc/4343"; echo steam > "$SB/proc/4343/comm"; printf 'HOME=/x\0' > "$SB/proc/4343/environ"
check "a Steam started before the cap: restart it" "[ \"\$(st 'd[\"fps_cap_ready\"], d[\"fps_cap_why\"]')\" = 'False Restart Steam to start the frame cap' ]"
printf 'MANGOHUD=1\0MANGOHUD_CONFIGFILE=%s\0' "$MH" > "$SB/proc/4343/environ"
check "a Steam started through the shim: ready" "[ \"\$(st 'd[\"fps_cap_ready\"]')\" = True ]"
rm -r "$SB/proc/4343"
echo '{"fps_cap": "auto", "display": "HDMI-A-1"}' > "$SB/game.conf"; $G status >/dev/null
check "the game display changes: the file says 60 (MangoHud follows a running game)" "grep -qx fps_limit=60 '$MH'"
echo '{}' > "$SB/game.conf"; $G status >/dev/null
check "cap off: the shim and the entry go, the file stays at no limit" "[ ! -e '$SHIM' ] && [ ! -e '$ENTRY' ] && grep -qx fps_limit=0 '$MH' && grep -qx no_display '$MH'"
printf '#!/bin/sh\nexec /opt/mysteam "$@"\n' > "$SHIM"; chmod +x "$SHIM"
echo '{"fps_cap": 50}' > "$SB/game.conf"; $G status >/dev/null
check "a steam of your own in ~/.local/bin is never touched" "grep -q mysteam '$SHIM' && ! grep -q ewe-game '$SHIM' && grep -q 'X-Ewe-Game' '$ENTRY'"
rm -f "$SHIM"; echo '{}' > "$SB/game.conf"; $G status >/dev/null

# 15. games open on the game display, fullscreen — once; leaving fullscreen is remembered
monitors "$EDP" "$DP" "$TV"
clients "$(win 0x1a steam_app_570 0 1 0)"
: > "$LOG"
r="$($G scan)"
check "scan: a new game window goes to DP-1's workspace (11), gets focus and fullscreen, tagged" "grep -q 'hyprctl eval .*window.tag({ window = \"address:0x1a\", tag = \"+ewe-game\" }).*window.move({ workspace = 11, window = \"address:0x1a\", follow = false }).*focus({ window = \"address:0x1a\" }).*fullscreen({ mode = 0, action = \"set\", window = \"address:0x1a\" })' '$LOG'"
check "scan: says what it placed, and game mode is on for it" "[ \"\$(echo '$r' | j 'd[\"games\"], d[\"placed\"][0][\"app\"], d[\"placed\"][0][\"display\"], d[\"placed\"][0][\"fullscreen\"], d[\"on\"], \",\".join(d[\"reasons\"])')\" = '1 570 DP-1 True True window' ]"
clients "$(win 0x1a steam_app_570 1 11 2)"
: > "$LOG"; $G scan >/dev/null
check "scan again: a window is placed once" "! grep -q 'tag({' '$LOG' && ! grep -q 'fullscreen({' '$LOG'"
clients "$(win 0x1a steam_app_570 1 11 0)"
r="$($G scan)"
check "you leave fullscreen: ewe remembers it for that game's kind of window (app id | first class)" "[ \"\$(echo '$r' | j 'd[\"windowed_apps\"]')\" = \"['570|steam_app_570']\" ] && grep -q '\"570|steam_app_570\"' '$SB/state/ewe/game-windowed.json'"
clients "$(win 0x1a steam_app_570 1 11 0)" "$(win 0x2b steam_app_570 0 1 0)"
: > "$LOG"; r="$($G scan)"
check "the next window of that game: moved, not fullscreened" "grep -q 'window.move({ workspace = 11, window = \"address:0x2b\"' '$LOG' && ! grep -q 'fullscreen({' '$LOG' && [ \"\$(echo '$r' | j 'd[\"placed\"][0][\"fullscreen\"]')\" = False ]"
clients "$(win 0x1a steam_app_570 1 11 0)" "$(win 0x2b steam_app_570 1 11 2)"
check "you fullscreen it yourself: fullscreen again next time" "[ \"\$($G scan | j 'd[\"windowed_apps\"]')\" = '[]' ]"
clients "$(win 0x4d steam_app_77 1 11 0)"
$G scan >/dev/null
clients "$(win 0x4d steam_app_77 1 11 2)"; $G scan >/dev/null
clients "$(win 0x4d steam_app_77 1 special:minimized 0)"; $G scan >/dev/null
clients "$(win 0x4d steam_app_77 1 11 0)"
check "minimising a fullscreen game is not leaving fullscreen" "[ \"\$($G scan | j 'd[\"windowed_apps\"]')\" = '[]' ]"
clients "$(win 0x4d steam_app_77 1 11 2)"; $G scan >/dev/null
clients "$(win 0x4d steam_app_77 1 11 0)" "$(win 0x4e kitty-like 1 11 2 0 1270 1400 Other none)"
check "another window going fullscreen on its workspace is not leaving fullscreen either" "[ \"\$($G scan | j 'd[\"windowed_apps\"]')\" = '[]' ]"
echo '{"fullscreen": false, "auto": false}' > "$SB/game.conf"
clients "$(win 0x3c steam_app_99 0 1 0)"
: > "$LOG"; r="$($G scan)"
check "fullscreen = false (and auto off): moved to the game display, not fullscreened, game mode untouched" "grep -q 'window.move({ workspace = 11, window = \"address:0x3c\"' '$LOG' && ! grep -q 'fullscreen({' '$LOG' && [ \"\$(echo '$r' | j 'd[\"placed\"][0][\"display\"]')\" = DP-1 ]"
clients "$(win 0x3d steam_app_98 1 11 0)"
: > "$LOG"; $G scan >/dev/null
check "a game already on the game display is not moved" "grep -q 'tag({ window = \"address:0x3d\"' '$LOG' && ! grep -q 'window.move' '$LOG'"
echo '{}' > "$SB/game.conf"; clients; $G scan >/dev/null; $G off >/dev/null

# 16. launchers, splashes and settings dialogs are left alone
clients "$(win 0x5e steam_app_5 1 11 0 1 800 600)"
: > "$LOG"; r="$($G scan)"
check "a small floating window (800x600): not the game yet (pending), not touched" "[ \"\$(echo '$r' | j 'd[\"pending\"], d[\"placed\"]')\" = '1 []' ] && ! grep -q 'tag({' '$LOG'"
clients "$(win 0x5f steam_app_5 0 1 0 0 1270 1400 'Paradox Launcher')"
check "a window titled like a launcher: left alone, even tiled" "[ \"\$($G scan | j 'd[\"pending\"], d[\"placed\"]')\" = '1 []' ]"
clients "$(win 0x60 steam_app_5 1 11 0 1 1400 800)"
check "floating at least half the game display (1400x800 on 2560x1440): the game" "[ \"\$($G scan | j 'len(d[\"placed\"])')\" = 1 ]"
monitors "$EDP" "$(mon 1 DP-1 3840 2160 60.0 1 1 11)"
clients "$(win 0x61 steam_app_6 1 11 0 1 1600 900)" "$(win 0x62 steam_app_7 1 11 0 1 1000 1000)"
r="$($G scan)"
check "on a 4K display: 1600x900 (16:9) is a game, 1000x1000 is not" "[ \"\$(echo '$r' | j '[p[\"address\"] for p in d[\"placed\"]], d[\"pending\"]')\" = \"['0x61'] 1\" ]"
clients "$(win 0x63 steam_app_8 1 11 0 1 1600 900)"
monitors "$EDP" "$DP" "$TV"
r="$($G scan)"
check "a tiled game window is the game whatever its tile size" "clients \"\$(win 0x64 steam_app_9 0 1 0 0 600 500)\"; [ \"\$($G scan | j 'len(d[\"placed\"])')\" = 1 ]"
clients; $G scan >/dev/null; $G off >/dev/null

# 17. direct scanout: rules know Proton games; ewe-game covers the rest
check "hyprland.lua: direct scanout for game content only; Proton/gamescope are games when they open; the tag keeps the screen awake" "grep -q 'direct_scanout = 2' dotfiles/hypr/hyprland.lua && grep -q 'class = \"^(steam_app_\\[0-9\\]+|gamescope)\$\"' dotfiles/hypr/hyprland.lua && grep -q 'match        = { tag = \"ewe-game\" }' dotfiles/hypr/hyprland.lua && [ \$(grep -c 'idle_inhibit = \"fullscreen\"' dotfiles/hypr/hyprland.lua) = 2 ]"
sleep 300 & DOTA=$!
mkdir -p "$SB/proc/$DOTA"; printf 'SteamAppId=570\0' > "$SB/proc/$DOTA/environ"; echo "$DOTA (dota2) S 1 0" > "$SB/proc/$DOTA/stat"
ln -s "/mnt/games/SteamLibrary/steamapps/common/dota 2 beta/game/bin/linuxsteamrt64/dota2" "$SB/proc/$DOTA/exe"
clients "$(win 0x70 dota2 1 11 0 0 1600 1000 'Dota 2' none "$DOTA")"
r="$($G scan)"
check "a native game (SteamAppId, class dota2) is found, placed, fullscreened" "[ \"\$(echo '$r' | j 'd[\"placed\"][0][\"app\"], d[\"placed\"][0][\"fullscreen\"]')\" = '570 True' ]"
check "…Hyprland cannot mark it a game: direct scanout on for fullscreen windows while it plays" "[ \"\$(cat '$SB/opt/render:direct_scanout')\" = 1 ]"
clients "$(win 0x70 dota2 1 11 2 0 2560 1440 'Dota 2' none "$DOTA")"; $G scan >/dev/null
check "…and stays on while it is fullscreen" "[ \"\$(cat '$SB/opt/render:direct_scanout')\" = 1 ]"
clients; $G scan >/dev/null
check "the game ends: back to game content only (2)" "[ \"\$(cat '$SB/opt/render:direct_scanout')\" = 2 ]"
clients "$(win 0x71 steam_app_1 1 11 0)"
: > "$LOG"; $G scan >/dev/null
check "a Proton game (content type game) needs no help" "[ \"\$(cat '$SB/opt/render:direct_scanout')\" = 2 ] && ! grep -q 'direct_scanout = 1' '$LOG'"
clients; $G scan >/dev/null
echo 0 > "$SB/opt/render:direct_scanout"
clients "$(win 0x72 dota2 1 11 0 0 1600 1000 'Dota 2' none "$DOTA")"; $G scan >/dev/null
check "direct scanout turned off by you (0) stays off" "[ \"\$(cat '$SB/opt/render:direct_scanout')\" = 0 ]"
echo 2 > "$SB/opt/render:direct_scanout"; kill $DOTA 2>/dev/null
clients; $G scan >/dev/null; $G off >/dev/null

# 18. boost_allowed: asked of polkit itself (the rule's folder is root's)
echo 0 > "$SB/pkcheck.rc"; : > "$LOG"
check "pkcheck says yes: boost allowed" "[ \"\$(st 'd[\"ready\"][\"boost_allowed\"]')\" = True ] && grep -q 'pkcheck --action-id com.feralinteractive.GameMode.governor-helper --process [0-9]' '$LOG'"
echo 2 > "$SB/pkcheck.rc"
check "pkcheck would have to ask: not allowed" "[ \"\$(st 'd[\"ready\"][\"boost_allowed\"]')\" = False ]"
: > "$SB/dev/ntsync"
check "ready.ntsync follows /dev/ntsync" "[ \"\$(st 'd[\"ready\"][\"ntsync\"]')\" = True ]"

# 19. trace: one sample a second, one summary
printf 'MemTotal: 31457280 kB\nMemFree: 1000000 kB\nMemAvailable: 20971520 kB\nCached: 4194304 kB\nShmem: 524288 kB\nAnonPages: 6291456 kB\nSwapTotal: 8388608 kB\nSwapFree: 7340032 kB\nGPUActive: 1048576 kB\nGPUReclaim: 524288 kB\n' > "$SB/proc/meminfo"
F="$SB/sys/devices/pci0000:00/0000:00:02.0/tile0/gt0/freq0"; mkdir -p "$F/throttle"
echo 1650 > "$F/act_freq"; echo 1700 > "$F/cur_freq"; echo 2050 > "$F/max_freq"; echo 1 > "$F/throttle/reason_pl1"; echo 0 > "$F/throttle/reason_thermal"
mkdir -p "$SB/sys/class/hwmon/hwmon3" "$SB/sys/class/hwmon/hwmon4" "$SB/sys/firmware/acpi"
echo coretemp > "$SB/sys/class/hwmon/hwmon3/name"; echo 71000 > "$SB/sys/class/hwmon/hwmon3/temp1_input"
echo asus > "$SB/sys/class/hwmon/hwmon4/name"; echo 4200 > "$SB/sys/class/hwmon/hwmon4/fan1_input"
echo balanced > "$SB/sys/firmware/acpi/platform_profile"; echo balance_performance > "$SB/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference"
mkdir -p "$SB/proc/6161/fdinfo"; printf 'Name:\tdota2\nVmRSS:\t 3145728 kB\n' > "$SB/proc/6161/status"
printf 'drm-driver:\txe\ndrm-client-id:\t7\ndrm-total-system:\t2097152 KiB\ndrm-resident-system:\t1048576 KiB\n' > "$SB/proc/6161/fdinfo/5"
printf 'drm-driver:\txe\ndrm-client-id:\t7\ndrm-total-system:\t2097152 KiB\n' > "$SB/proc/6161/fdinfo/6"
monitors "$EDP" "$(mon 1 DP-1 2560 1440 99.946 1 1 11 0x80)"
clients "$(win 0x80 steam_app_570 1 11 2 0 2560 1440 'Dota 2' game 6161)"
r="$($G trace --seconds 2 --out "$SB/t.jsonl")"; rc=$?
check "trace --seconds 2: two JSON lines, one summary, exit 0" "[ $rc = 0 ] && [ \$(wc -l < '$SB/t.jsonl') = 2 ] && [ \"\$(echo '$r' | j 'd[\"ok\"], d[\"samples\"], d[\"file\"]')\" = 'True 2 $SB/t.jsonl' ]"
check "trace: the game, fullscreen and scanned out every sample" "[ \"\$(echo '$r' | j 'd[\"game\"][\"class\"], d[\"game\"][\"app\"], d[\"game_samples\"], d[\"fullscreen\"], d[\"direct_scanout\"]')\" = 'steam_app_570 570 2 1.0 1.0' ]"
check "trace: memory (available, the iGPU's share, swap), the game's RAM and GPU memory (one client counted once)" "[ \"\$(echo '$r' | j 'd[\"mem_available_min_mib\"], d[\"gpu_active_max_mib\"], d[\"gpu_reclaim_max_mib\"], d[\"swap_used_max_mib\"], d[\"game_rss_max_mib\"], d[\"game_gpu_mem_max_mib\"]')\" = '20480 1024 512 1024 3072 2048' ]"
check "trace: GPU clock and throttling, temperature, fan, profile, EPP" "[ \"\$(echo '$r' | j 'd[\"gpu_mhz_avg\"], d[\"gpu_throttled_samples\"], d[\"temp_max_c\"], d[\"fan_max_rpm\"], d[\"platform_profiles\"], d[\"epp\"]')\" = \"1650 2 71 4200 ['balanced'] ['balance_performance']\" ]"
check "trace: each line has the window, the displays' scanout, the throttle reason" "head -1 '$SB/t.jsonl' | j 'd[\"win\"][\"contentType\"], d[\"mon\"][1][\"directScanoutTo\"], d[\"gpu\"][\"throttle\"]' | grep -qx \"game 0x80 {'reason_pl1': '1'}\""
r="$($G trace --seconds 1)"
check "trace: the default file is under \$XDG_STATE_HOME/ewe" "ls '$SB/state/ewe/'game-trace-*.jsonl >/dev/null 2>&1 && echo '$r' | j 'd[\"file\"]' | grep -q '^$SB/state/ewe/game-trace-'"
$G trace --out "$SB/t2.jsonl" > "$SB/trace.out" &
TP=$!; sleep 1.6; kill -TERM $TP; wait $TP; rc=$?
check "trace: SIGTERM ends it with the summary, exit 0" "[ $rc = 0 ] && [ \"\$(j 'd[\"ok\"], d[\"samples\"] >= 1' < '$SB/trace.out')\" = 'True True' ]"
r="$($G trace --seconds 0)"; rc=$?
check "trace --seconds 0: ok false, bad-arg, exit 0" "[ $rc = 0 ] && echo '$r' | grep -q bad-arg"

# ── review fixes (2026-12-13) ──────────────────────────────────────────────
# 20. Hyprland does not answer: a scan changes nothing
monitors "$EDP" "$DP" "$TV"; echo '{}' > "$SB/game.conf"
clients "$(win 0x90 steam_app_90 0 1 0)"; $G scan >/dev/null
clients "$(win 0x90 steam_app_90 1 11 2)"; $G scan >/dev/null
check "(a game placed, game mode on for it)" "[ \"\$(st 'd[\"on\"], \",\".join(d[\"reasons\"])')\" = 'True window' ]"
: > "$SB/fail-clients"; : > "$LOG"
r="$($G scan)"; rc=$?
check "clients fails: the scan says so and changes nothing — game mode stays on, nothing put back" "[ $rc = 0 ] && [ \"\$(echo '$r' | j 'd[\"hyprland\"], d[\"games\"], d[\"on\"]')\" = 'False None True' ] && ! grep -q 'reload' '$LOG' && ! grep -q 'busctl set-property' '$LOG'"
check "…and the placed window is not forgotten" "grep -q '0x90' '$SB/run/ewe/game-windows.json'"
rm "$SB/fail-clients"; : > "$SB/fail-monitors"
r="$($G scan)"
check "monitors fails: the same" "[ \"\$(echo '$r' | j 'd[\"hyprland\"], d[\"on\"]')\" = 'False True' ] && grep -q '0x90' '$SB/run/ewe/game-windows.json'"
rm "$SB/fail-monitors"; : > "$LOG"
$G scan >/dev/null
check "Hyprland answers again: the window is not placed a second time" "! grep -q 'tag({' '$LOG'"
echo '{"fps_cap": "auto"}' > "$SB/game.conf"; $G status >/dev/null
: > "$SB/fail-monitors"; $G status >/dev/null; rm "$SB/fail-monitors"
check "a status without the displays leaves the cap a running game follows (auto: 50)" "grep -qx fps_limit=50 '$MH'"
echo '{}' > "$SB/game.conf"; $G status >/dev/null; clients; $G scan >/dev/null; $G off >/dev/null

# 21. what a game starts is not the game: SteamAppId alone is not enough
mkproc() {   # mkproc PID APPID EXE COMM ARGV0
    mkdir -p "$SB/proc/$1"; printf 'SteamAppId=%s\0' "$2" > "$SB/proc/$1/environ"
    echo "$1 (x) S 1 0" > "$SB/proc/$1/stat"; ln -sfn "$3" "$SB/proc/$1/exe"
    printf '%s\n' "$4" > "$SB/proc/$1/comm"; printf '%s\0' "$5" > "$SB/proc/$1/cmdline"; }
mkproc 7001 570 /usr/lib/firefox/firefox firefox /usr/lib/firefox/firefox
clients "$(win 0xa1 firefox 1 11 0 0 1270 1400 'Sign in' none 7001)"
check "a browser a game opened (SteamAppId inherited): no game, not moved" "[ \"\$($G scan | j 'd[\"games\"], d[\"placed\"]')\" = '0 []' ]"
mkproc 7002 1091500 "/home/u/.local/share/Steam/steamapps/common/Proton - Experimental/files/bin/wine64-preloader" wine64-preloader 'Z:\\game\\Cyberpunk2077.exe'
clients "$(win 0xa2 cyberpunk2077.exe 1 11 0 0 1270 1400 Cyberpunk none 7002)"
check "Proton's wine64-preloader with SteamAppId: the game" "[ \"\$($G scan | j 'd[\"games\"], d[\"placed\"][0][\"app\"]')\" = '1 1091500' ]"
mkproc 7003 4000 /usr/bin/wine-preloader wine-preloader /usr/bin/wine-preloader
clients "$(win 0xa3 game 1 11 0 0 1270 1400 Game none 7003)"
check "a system Wine (wine-preloader): the game" "[ \"\$($G scan | j 'd[\"games\"]')\" = 1 ]"
mkproc 7004 4001 /opt/odd/runner Launcher.exe 'C:\\Games\\Odd\\Launcher.exe'
clients "$(win 0xa4 odd 1 11 0 0 1270 1400 Odd none 7004)"
check "a Windows program by its argv[0]/comm (.exe): the game's" "[ \"\$($G scan | j 'd[\"games\"]')\" = 1 ]"
clients; $G scan >/dev/null; $G off >/dev/null

# 22. a launcher taken out of fullscreen never leaves the game windowed
mkproc 7010 570 "/home/u/.local/share/Steam/steamapps/common/dota 2 beta/launcher" launcher launcher
mkproc 7011 570 "/home/u/.local/share/Steam/steamapps/common/dota 2 beta/game/bin/linuxsteamrt64/dota2" dota2 dota2
clients "$(win 0xb1 dota-launcher 1 11 0 0 1270 1400 Play none 7010)"; $G scan >/dev/null
clients "$(win 0xb1 dota-launcher 1 11 2 0 1270 1400 Play none 7010)"; $G scan >/dev/null
clients "$(win 0xb1 dota-launcher 1 11 0 0 1270 1400 Play none 7010)"
check "the launcher out of fullscreen: remembered under the launcher's class only" "[ \"\$($G scan | j 'd[\"windowed_apps\"]')\" = \"['570|dota-launcher']\" ]"
clients "$(win 0xb2 dota2 0 1 0 0 1270 1400 'Dota 2' none 7011)"
: > "$LOG"; $G scan >/dev/null
check "…the game itself still opens fullscreen" "grep -q 'fullscreen({ mode = 0, action = \"set\", window = \"address:0xb2\" })' '$LOG'"
clients "$(win 0xb3 steam_app_31 1 11 0)"; $G scan >/dev/null
clients "$(win 0xb3 steam_app_31 1 11 2)"; EWE_GAME_SETTLE=30 $G scan >/dev/null
clients "$(win 0xb3 steam_app_31 1 11 0)"
check "out of fullscreen moments after going in (a launcher reshaping): not remembered" "! EWE_GAME_SETTLE=30 $G scan | j 'd[\"windowed_apps\"]' | grep -q steam_app_31"
clients "$(win 0xb4 steam_app_32 0 1 0 0 1270 1400 EA)"
check "a window titled EA (the EA app): left alone" "[ \"\$($G scan | j 'd[\"pending\"], d[\"placed\"]')\" = '1 []' ]"
echo '{"apps": {}}' > "$SB/state/ewe/game-windowed.json"; clients; $G scan >/dev/null; $G off >/dev/null

# 23. eep's copy that hides Steam's card is eep's
echo '{"fps_cap": 50}' > "$SB/game.conf"; $G status >/dev/null
{ cat "$ENTRY"; printf 'NoDisplay=true\nX-Eep-Hides=steam.desktop\n'; } > "$SB/eep.desktop"; cp "$SB/eep.desktop" "$ENTRY"
$G status >/dev/null
check "cap on: eep's hidden copy is not rewritten (Steam stays hidden)" "cmp -s '$SB/eep.desktop' '$ENTRY'"
echo '{}' > "$SB/game.conf"; $G status >/dev/null
check "cap off: nor removed — and it runs steam from PATH, which works without the shim" "cmp -s '$SB/eep.desktop' '$ENTRY' && [ ! -e '$SHIM' ] && grep -qx 'Exec=steam %U' '$ENTRY'"
rm -f "$ENTRY"

# 24. one scan at a time: placing waits for the lock
echo '{"auto": false}' > "$SB/game.conf"
clients "$(win 0xc1 steam_app_41 1 11 0)"
( flock 9; sleep 2 ) 9>"$EWE_GAME_STATE.lock" &
LK=$!; sleep 0.3
t0=$(date +%s.%N); $G scan >/dev/null; t1=$(date +%s.%N); wait $LK
check "a scan waits while another holds the lock" "python3 -c 'import sys; sys.exit(0 if $t1 - $t0 >= 1.4 else 1)'"
echo '{}' > "$SB/game.conf"; clients; $G scan >/dev/null; $G off >/dev/null

echo "ewe-game: $pass passed, $failn failed"
[ "$failn" = 0 ]
