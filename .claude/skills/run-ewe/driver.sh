#!/usr/bin/env bash
# ewe driver — launch & drive the Quickshell shell WITHOUT installing to
# the live session. It nests a throwaway Hyprland compositor on its own Wayland
# socket (aquamarine's Wayland backend), runs `qs -p dotfiles/quickshell` inside
# it, and screenshots that virtual output with grim. Nothing touches the host's
# real screen, and the host's running shell (if any) is left untouched.
#
# REQUIRES: an existing host Wayland session (WAYLAND_DISPLAY set) — aquamarine's
# headless backend can't grab a seat when logind already owns it, so we nest via
# the Wayland backend instead. On a truly headless box, start a parent compositor
# first (e.g. `cage`/`sway --headless`) and point WAYLAND_DISPLAY at it.
#
# Binaries: Hyprland, qs (quickshell), grim, hyprctl, luac.
#
# Usage:
#   driver.sh up                 # start nested compositor + shell, wait for load
#   driver.sh ipc <tgt> <fn> ..  # call a shell IpcHandler (settings|store|quicksettings|...)
#   driver.sh open <tgt> [png]   # toggle a surface, screenshot it (default: <tgt>.png)
#   driver.sh shot [png]         # screenshot current nested output (default: shell.png)
#   driver.sh notify <notify-send args>  # post a notification INTO the nest (needs HS_PRIVATE_BUS=1)
#   driver.sh targets            # list all IpcHandler targets/functions
#   driver.sh log                # tail the shell's qs log
#   driver.sh check              # luac -p the Hyprland Lua config (static syntax check)
#   driver.sh down               # tear everything down
#
# SANDBOX (default): the shell runs with HOME and every XDG_* dir under
# $HS_WORK/home, so it never reads or writes the live ~/.config (no live
# theme-tokens.json, ewe.conf, user-theme.json; ewe-conf and colorscheme.sh
# are not reachable, so no sync hook can push). `up` writes a sandbox ewe.conf
# and generates theme-tokens.json with THIS checkout's bin/ewe-theme:
#   HS_SCHEME=ewe-light          # [desktop.theme] scheme (default ewe-dark)
#   HS_CONF=<file>               # use this ewe.conf instead (HS_SCHEME ignored)
#   HS_PREFS=<file>              # the sandbox's user-theme.json (shell prefs, e.g. {"barLayout":"merged"})
#   HS_WALLPAPER=<file>          # seed generated/wallpapers.conf (Overview/lock backdrop)
#   HS_DATA=<dir>                # merged into the sandbox ~/.local/share (test applications/*.desktop + icons/)
#   HS_WELCOME=1                 # let the first-run Welcome screen appear
#   HS_PLUGINS=1                 # install every add-on of the payload into the sandbox
#   HS_PAYLOAD=<dir>             # that payload (default $EWE_PAYLOAD_PLUGINS, else this checkout's plugins/)
#   HS_PLUGIN_DIRS=a:b           # add + enable these plugin directories too (fixtures)
#   HS_NO_APPS=1                 # hide Komble/ewe-settings/ewe-sync: the in-shell fallbacks open
#   HS_PRIVATE_BUS=1             # the shell on its OWN session D-Bus: no host tray/MPRIS/calendar, its own
#                                # notification server (the only way `notify` can reach it)
#   HS_NO_SYSTEMCTL=1            # the nested shell sees a no-op systemctl (logged to $HS_WORK/systemctl.log):
#                                # a flow that restarts ewe.service (Welcome's add-ons step) cannot reach the host's
#   HS_FAKE_MONITORS=<file>      # the nested shell's `hyprctl monitors … -j` answers with this JSON (re-read on
#                                # every call — rewrite it to "change" the displays) and its `hyprctl eval`
#                                # statements are logged to $HS_WORK/hyprctl.log and answered `ok`, never run:
#                                # nested outputs cannot really be disabled, so the lid/display logic is tested
#                                # by what it ASKS for (use with HS_NO_SYSTEMCTL=1: a lid close may ask to sleep)
#   HS_FAKE_LOGIND=1             # a stand-in logind bridge (fake-logind.py): what the shell sends goes to
#                                # $HS_WORK/logind.log, a line written to the FIFO $HS_WORK/logind.ctl reaches the
#                                # shell as an event ({"event":"sleep","starting":true}); HS_FAKE_LOCKED_HINT=1 =
#                                # its hello says the session is locked
#   HS_SANDBOX=0                 # old behaviour: the live HOME and config
#
# PARALLEL RUNS: HS_WORK=<dir> gives a run its own state, sandbox and logs
# (default /tmp/hs-driver — two checkouts driving at once must not share it).
# The nested compositor is a window on the HOST, so when two runs are up the
# host tiles them and each output shrinks (892x539 instead of 1920x1200).
# HS_HEADLESS=1 swaps the window's output for a headless 1920x1200 one (SHOT)
# before the shell starts, so screenshots keep their size whatever the host
# does with the window (the window itself then shows nothing).
set -u

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
QSDIR="$REPO/dotfiles/quickshell"
WORK="${HS_WORK:-/tmp/hs-driver}"
STATE="$WORK/state"
OUTDIR="${HS_OUT:-$WORK}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export AQ_DRM_DEVICES="${AQ_DRM_DEVICES:-/dev/dri/renderD128}"
# the nested shell tests THIS checkout's ewe-plugin, not the installed one
# (PluginHost.qml honours the override); reads real ~/.config/ewe/plugins
export EWE_PLUGIN_TOOL="${EWE_PLUGIN_TOOL:-$REPO/bin/ewe-plugin}"
export EWE_ICONS_TOOL="${EWE_ICONS_TOOL:-$REPO/bin/ewe-icons}"
# Shaun's plugin talks to ewe-companiond over a socket in XDG_RUNTIME_DIR,
# which the nest shares with the host: a nested notch said hello to the LIVE
# daemon and handed it the sandbox's settings (provider "none", which also
# empties the conversation) and the nest's Hyprland (2026-12-30). A socket
# nobody listens on, unless the caller runs a scratch daemon (island.sh does).
export EWE_COMPANION_SOCK="${EWE_COMPANION_SOCK:-$WORK/no-companion.sock}"
# Every ewe-plugin call the driver makes goes through here: the sandbox HOME
# (sandbox_env, set by the caller) and NEVER the host's compositor. The tool's
# keybind writer runs `hyprctl reload` against $HYPRLAND_INSTANCE_SIGNATURE and
# its placement verbs poke `qs ipc call plugins reload` at $WAYLAND_DISPLAY —
# from here both are the user's LIVE session (2026-10-04: HS_PLUGINS reloaded
# the live Hyprland). The nested compositor does not exist yet when the
# sandbox is prepared, so there is nothing to point them at: unset both.
plugin_tool() { env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY "$EWE_PLUGIN_TOOL" "$@"; }
mkdir -p "$WORK"
SANDBOX="${HS_SANDBOX:-1}"
SBHOME="$WORK/home"

die()  { echo "driver: $*" >&2; exit 1; }
load() { [ -f "$STATE" ] && . "$STATE" || die "not up — run 'driver.sh up' first"; }

# the sandbox: a throwaway HOME whose fontconfig is this checkout's (so the
# shipped Geist fonts resolve) and whose theme-tokens.json is generated here
sandbox_env() {
  [ "$SANDBOX" = "1" ] || return 0
  export HOME="$SBHOME" XDG_CONFIG_HOME="$SBHOME/.config" XDG_DATA_HOME="$SBHOME/.local/share" \
         XDG_STATE_HOME="$SBHOME/.local/state" XDG_CACHE_HOME="$SBHOME/.cache"
}
sandbox_prepare() {
  if [ "$SANDBOX" != "1" ]; then
    echo "driver: HS_SANDBOX=0 — the shell reads the LIVE ~/.config" >&2
    return 0
  fi
  rm -rf "$SBHOME"
  mkdir -p "$SBHOME/.config/quickshell" "$SBHOME/.config/ewe" "$SBHOME/.local/share" \
           "$SBHOME/.local/state" "$SBHOME/.cache"
  # Welcome shows once per fresh state dir and covers every screenshot;
  # HS_WELCOME=1 leaves the stamp off so it does appear.
  [ "${HS_WELCOME:-0}" = "1" ] || { mkdir -p "$SBHOME/.local/state/ewe"; : > "$SBHOME/.local/state/ewe/welcomed"; }
  ln -s "$REPO/dotfiles/fontconfig" "$SBHOME/.config/fontconfig"
  # the live icon theme, read-only (qt6ct.conf names it; QT_QPA_PLATFORMTHEME=
  # qt6ct comes from the session): with no theme every themed icon misses,
  # and a miss makes Quickshell 0.3.1's icon loader abort on its image thread
  # ("pure virtual method called", QIcon::pixmap → QPlatformPixmap::fromFile)
  # about one start in three (2026-09-20). Never written by the shell.
  [ -d "$HOME/.config/qt6ct" ] && ln -s "$HOME/.config/qt6ct" "$SBHOME/.config/qt6ct"
  # fontconfig's relative <dir> resolves beside the linked fontconfig dir
  ln -s "$REPO/dotfiles/quickshell/fonts" "$SBHOME/.config/quickshell/fonts"
  if [ -n "${HS_CONF:-}" ]; then
    cp "$HS_CONF" "$SBHOME/.config/ewe/ewe.conf" || die "HS_CONF $HS_CONF unreadable"
  else
    printf '[desktop.theme]\nscheme = "%s"\n' "${HS_SCHEME:-ewe-dark}" > "$SBHOME/.config/ewe/ewe.conf"
  fi
  # HS_PREFS=<file>: the sandbox's user-theme.json (the shell's prefs —
  # barLayout, barCollapse, dockIconSize …), e.g. {"barLayout": "merged"}
  if [ -n "${HS_PREFS:-}" ]; then
    cp "$HS_PREFS" "$SBHOME/.config/quickshell/user-theme.json" || die "HS_PREFS $HS_PREFS unreadable"
  fi
  # HS_WALLPAPER=<file>: seed the per-output wallpaper map so the Overview and
  # the lock screen have a real picture to paint (Wallpaper.qml reads this once
  # at start, and the sandbox is rebuilt on every `up`).
  if [ -n "${HS_WALLPAPER:-}" ]; then
    mkdir -p "$SBHOME/.config/hypr/generated"
    printf '*=%s\n' "$HS_WALLPAPER" > "$SBHOME/.config/hypr/generated/wallpapers.conf"
  fi
  # HS_DATA=<dir>: merged into the sandbox's ~/.local/share — test .desktop
  # entries (applications/*.desktop) and their icons (icons/hicolor/…) the
  # nested shell should see, e.g. a Steam game or a Komble AppImage entry
  # beside a `spawn kitty --class steam_app_570` window
  if [ -n "${HS_DATA:-}" ]; then
    [ -d "$HS_DATA" ] || die "HS_DATA $HS_DATA is not a directory"
    cp -r "$HS_DATA"/. "$SBHOME/.local/share/"
  fi
  ( sandbox_env
    "$REPO/bin/ewe-theme" build --json "$XDG_CONFIG_HOME/quickshell/theme-tokens.json" --css /dev/null >"$WORK/theme.log" 2>&1
  ) || die "ewe-theme build failed — see $WORK/theme.log"
  # the app, folder and file icons in the sandbox scheme's colours (needs
  # papirus-icon-theme; EWE_ICON_BASE=<dir holding Papirus/> points at an
  # unpacked copy). Without it the shell falls back to the live icon theme.
  ( sandbox_env; "$REPO/bin/ewe-icons" build >"$WORK/icons.log" 2>&1 )
  # HS_PLUGINS=1: install every add-on this checkout's payload carries
  # (plugins/ + bundle.json) into the sandbox — `seed` alone puts in only
  # the bundle's defaults (none since 0.25), so each id is `install`ed, which
  # is what an upgrader's `migrate` or a Komble click does. ewe-plugin
  # writes only the sandbox ewe.conf (--no-hooks), and --no-restart keeps it
  # off the HOST's ewe.service (systemctl --user is not sandboxed: without
  # it, seeding restarts the live shell). EWE_PAYLOAD_PLUGINS points the
  # tool at the payload for every later verb too: HS_PAYLOAD=<dir>, else an
  # EWE_PAYLOAD_PLUGINS already in the environment (an add-on agent's
  # scratch payload), else this checkout's plugins/.
  export EWE_PAYLOAD_PLUGINS="${HS_PAYLOAD:-${EWE_PAYLOAD_PLUGINS:-$REPO/plugins}}"
  if [ "${HS_PLUGINS:-0}" = "1" ]; then
    ( sandbox_env
      plugin_tool seed "$EWE_PAYLOAD_PLUGINS" --no-restart >"$WORK/plugins.log" 2>&1 || exit 1
      for d in "$EWE_PAYLOAD_PLUGINS"/*/; do
        [ -f "$d/manifest.json" ] || continue
        plugin_tool install "$(basename "$d")" --no-restart >>"$WORK/plugins.log" 2>&1 || exit 1
      done
    ) || die "ewe-plugin seed/install failed — see $WORK/plugins.log"
  fi
  # HS_PLUGIN_DIRS=dir1:dir2: extra plugin directories (test fixtures such as
  # tests/fixtures/plugins/acme.v3demo) copied in as hand-made plugins and
  # enabled — the API 3 slots can then be screenshotted.
  if [ -n "${HS_PLUGIN_DIRS:-}" ]; then
    ( sandbox_env
      IFS=: ; for d in $HS_PLUGIN_DIRS; do
        [ -f "$d/manifest.json" ] || { echo "HS_PLUGIN_DIRS: no manifest in $d" >&2; exit 1; }
        plugin_tool add "$d" --yes --enable --no-restart >>"$WORK/plugins.log" 2>&1 || exit 1
      done
    ) || die "ewe-plugin add (HS_PLUGIN_DIRS) failed — see $WORK/plugins.log"
  fi
  echo "sandbox: $SBHOME ($(python3 -c "import json,sys;j=json.load(open(sys.argv[1]));print(j['input']['scheme'])" "$SBHOME/.config/quickshell/theme-tokens.json"))"
}

cmd_up() {
  # tear down any prior instance first — `up` is idempotent and never leaks an
  # orphaned nested compositor (the state file only tracks the most recent one).
  [ -f "$STATE" ] && cmd_down >/dev/null 2>&1
  [ -n "${WAYLAND_DISPLAY:-}" ] || die "no host WAYLAND_DISPLAY — need a parent Wayland session to nest into"
  command -v Hyprland >/dev/null || die "Hyprland not found"
  command -v qs >/dev/null       || die "qs (quickshell) not found"
  sandbox_prepare

  cat > "$WORK/hypr-min.lua" <<'EOF'
-- minimal compositor just to host the shell — no autostart, no keybinds.
-- Lua, not .conf: the .conf format warns (and dies in 0.57), and the banner
-- polluted every screenshot. The aquamarine Wayland-backend output is named
-- WAYLAND-1; the wildcard rule pins ANY output to a sane size so screenshots
-- are consistent (without it the nested output defaults to a tiny ~350x420
-- and panels render off-viewport).
hl.monitor({ output = "", mode = "1920x1200@60", position = "0x0", scale = 1 })
hl.config({
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        disable_watchdog_warning = true,
        force_default_wallpaper = 0,
    },
    -- the nest shares the host's session bus: Hyprland's default gsettings
    -- sync wrote the nest's cursor over the user's real cursor-theme key
    -- (2026-11-19 — a black cursor turned white in every GTK3/X11 app)
    cursor = { sync_gsettings_theme = false },
})
EOF
  # HS_EXTRA_LUA=<file>: appended to the nested config — e.g. the glass blur
  # block from `ewe-conf`'s GLASS_LUA, to see translucent panels for real
  [ -n "${HS_EXTRA_LUA:-}" ] && [ -f "$HS_EXTRA_LUA" ] && cat "$HS_EXTRA_LUA" >> "$WORK/hypr-min.lua"
  # HS_HEADLESS: the SHOT output's place, beside the window's output
  [ "${HS_HEADLESS:-0}" = "1" ] && echo 'hl.monitor({ output = "SHOT", mode = "1920x1200@60", position = "1920x0", scale = 1 })' >> "$WORK/hypr-min.lua"

  local before after sock
  before="$(ls "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null)"
  Hyprland --config "$WORK/hypr-min.lua" > "$WORK/hypr.log" 2>&1 &
  local hpid=$!
  # wait for the new wayland socket the nested compositor opens
  for _ in $(seq 1 30); do
    sleep 0.3
    after="$(ls "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null)"
    sock="$(comm -13 <(echo "$before") <(echo "$after") | grep -v '\.lock$' | head -1)"
    [ -n "$sock" ] && break
    kill -0 $hpid 2>/dev/null || die "nested Hyprland died — see $WORK/hypr.log"
  done
  [ -n "$sock" ] || die "nested compositor never opened a socket — see $WORK/hypr.log"
  local nestwd; nestwd="$(basename "$sock")"

  # Find the nested instance's signature so the shell (Quickshell.Hyprland) and
  # our hyprctl talk to the NESTED compositor, not the host. Without this the
  # nested qs inherits the host HYPRLAND_INSTANCE_SIGNATURE and would read/move
  # the host's real windows — fine for static panes, dangerous for Overview drag.
  local nestsig=""
  for _ in $(seq 1 20); do
    nestsig="$(HYPRLAND_INSTANCE_SIGNATURE= hyprctl instances -j 2>/dev/null \
      | python3 -c "import sys,json
try:
  print(next(i['instance'] for i in json.load(sys.stdin) if i.get('wl_socket')=='$nestwd'))
except Exception: pass" 2>/dev/null)"
    [ -n "$nestsig" ] && break
    sleep 0.2
  done
  [ -n "$nestsig" ] || die "could not resolve nested Hyprland instance signature"

  # HS_HEADLESS=1: a headless SHOT output replaces the window's own, BEFORE
  # the shell starts (it binds its windows to the screens it sees at load)
  local shotout=""
  if [ "${HS_HEADLESS:-0}" = "1" ]; then
    HYPRLAND_INSTANCE_SIGNATURE="$nestsig" hyprctl output create headless SHOT >/dev/null 2>&1
    sleep 0.5
    HYPRLAND_INSTANCE_SIGNATURE="$nestsig" hyprctl eval 'hl.monitor({ output = "WAYLAND-1", disabled = true })' >/dev/null 2>&1
    # …and in the config too: a reload (ewe-conf's hooks run `hyprctl reload`
    # in the nest) re-reads hypr-min.lua and would turn the window's output
    # back on — the nest's window then showed on the HOST's desktop
    echo 'hl.monitor({ output = "WAYLAND-1", disabled = true })' >> "$WORK/hypr-min.lua"
    sleep 0.5
    shotout=SHOT
  fi

  # HS_PRIVATE_BUS=1: run the shell on its OWN session D-Bus (dbus-run-session).
  # The nested shell otherwise shares the host session bus + keyring, so panels
  # fill with the real user's calendar/mail/MPRIS/tray — exactly what must NOT
  # be in a README screenshot. A private bus renders every pane signed-out/empty.
  # That bus must not be able to start the accessibility bus: activated there
  # with the host's DISPLAY, at-spi-bus-launcher binds the LIVE session's
  # $XDG_RUNTIME_DIR/at-spi/bus_0 and repoints :0's AT_SPI_BUS (found
  # 2026-12-08). So the private bus gets every stock service except
  # org.a11y.Bus, and the shell under it runs without DISPLAY.
  local qs_wrap=()
  if [ "${HS_PRIVATE_BUS:-0}" = "1" ] && command -v dbus-run-session >/dev/null; then
    local bdir="$WORK/dbus-private" svc
    rm -rf "$bdir"; mkdir -p "$bdir/services"
    for svc in /usr/share/dbus-1/services/*.service /usr/local/share/dbus-1/services/*.service; do
      [ -e "$svc" ] || continue
      case "${svc##*/}" in org.a11y.*) continue ;; esac
      ln -sf "$svc" "$bdir/services/${svc##*/}"
    done
    cat > "$bdir/session.conf" <<CONF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <keep_umask/>
  <listen>unix:tmpdir=/tmp</listen>
  <auth>EXTERNAL</auth>
  <servicedir>$bdir/services</servicedir>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
CONF
    qs_wrap=(env -u DISPLAY dbus-run-session --config-file="$bdir/session.conf" --)
  fi
  # HS_NO_APPS=1: the shell sees a PATH without Komble, ewe-settings and
  # ewe-sync, so their entry points open the in-shell fallbacks (the
  # AppStore and Settings panels) instead of launching the installed apps.
  local qs_path="$PATH"
  if [ "${HS_NO_APPS:-0}" = "1" ]; then
    local pdir="$WORK/path-noapps" d f
    rm -rf "$pdir"; mkdir -p "$pdir"
    local IFS_OLD="$IFS"; IFS=:
    for d in $PATH; do
      [ -d "$d" ] || continue
      for f in "$d"/*; do
        case "${f##*/}" in komble|ewe-settings|hypr-settings|ewe-sync) continue ;; esac
        [ -x "$f" ] && [ ! -e "$pdir/${f##*/}" ] && ln -s "$f" "$pdir/${f##*/}"
      done
    done
    IFS="$IFS_OLD"
    qs_path="$pdir"
  fi
  # HS_NO_SYSTEMCTL=1: a systemctl shim first on the nested shell's PATH —
  # `ewe-plugin install <id>` (without --no-restart, as Welcome's Finish runs
  # it) would otherwise `systemctl --user restart ewe.service` on the HOST.
  # The shim records the call and exits 0, so the log proves the request.
  if [ "${HS_NO_SYSTEMCTL:-0}" = "1" ]; then
    local sdir="$WORK/path-nosystemctl"
    rm -rf "$sdir"; mkdir -p "$sdir"
    printf '#!/bin/sh\necho "systemctl $*" >> "%s/systemctl.log"\nexit 0\n' "$WORK" > "$sdir/systemctl"
    chmod +x "$sdir/systemctl"
    : > "$WORK/systemctl.log"
    qs_path="$sdir:$qs_path"
  fi
  if [ -n "${HS_FAKE_MONITORS:-}" ]; then
    [ -f "$HS_FAKE_MONITORS" ] || die "HS_FAKE_MONITORS $HS_FAKE_MONITORS is not a file"
    local hdir="$WORK/path-fakehyprctl" real fake
    real="$(command -v hyprctl)"; fake="$(readlink -f "$HS_FAKE_MONITORS")"
    rm -rf "$hdir"; mkdir -p "$hdir"; : > "$WORK/hyprctl.log"
    cat > "$hdir/hyprctl" <<SHIM
#!/bin/sh
echo "\$(date +%s.%N) \$*" >> "$WORK/hyprctl.log"
case "\$1" in
  monitors) case " \$* " in *" -j "*) cat "$fake"; exit 0 ;; esac ;;
  eval) echo ok; exit 0 ;;
esac
exec "$real" "\$@"
SHIM
    chmod +x "$hdir/hyprctl"
    qs_path="$hdir:$qs_path"
  fi
  if [ "${HS_FAKE_LOGIND:-0}" = "1" ]; then
    local ldir="$WORK/path-fakelogind" py
    py="$(command -v python3)"
    rm -rf "$ldir"; mkdir -p "$ldir"; : > "$WORK/logind.log"
    rm -f "$WORK/logind.ctl"; mkfifo "$WORK/logind.ctl"
    cat > "$ldir/python3" <<SHIM
#!/bin/sh
case "\$1" in */logind-bridge.py) HS_WORK="$WORK" HS_FAKE_LOCKED_HINT="${HS_FAKE_LOCKED_HINT:-0}" exec "$py" "$REPO/.claude/skills/run-ewe/fake-logind.py" ;; esac
exec "$py" "\$@"
SHIM
    chmod +x "$ldir/python3"
    qs_path="$ldir:$qs_path"
  fi
  ( sandbox_env
    export PATH="$qs_path"
    # what qs-launch.sh does before qs (ewe.service): LF copies of CRLF
    # .desktop files, their folder in the shell's XDG_DATA_DIRS
    # (sandbox only: it writes under XDG_CACHE_HOME)
    _dedir=""
    [ "$SANDBOX" = "1" ] && _dedir="$(python3 "$QSDIR/scripts/desktop-entries.py" --dir 2>/dev/null)"
    [ -n "$_dedir" ] && export XDG_DATA_DIRS="$_dedir:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    exec env WAYLAND_DISPLAY="$nestwd" HYPRLAND_INSTANCE_SIGNATURE="$nestsig" QT_QPA_PLATFORM=wayland \
      "${qs_wrap[@]}" qs -p "$QSDIR" ) > "$WORK/qs.log" 2>&1 &
  local qpid=$!
  for _ in $(seq 1 30); do
    sleep 0.3
    grep -q "Configuration Loaded" "$WORK/qs.log" 2>/dev/null && break
    kill -0 $qpid 2>/dev/null || die "qs died — see $WORK/qs.log"
  done

  # under dbus-run-session, $qpid is the wrapper — qs ipc needs the REAL qs pid
  local qwrap=""
  if [ ${#qs_wrap[@]} -gt 0 ]; then
    qwrap=$qpid
    for _ in $(seq 1 20); do
      local real; real="$(pgrep -P "$qpid" -x qs 2>/dev/null | head -1)"
      [ -n "$real" ] && { qpid=$real; break; }
      sleep 0.2
    done
  fi
  { echo "HYPR_PID=$hpid"; echo "QS_PID=$qpid"; echo "QS_WRAP_PID=$qwrap"; echo "NEST_WD=$nestwd"; echo "NEST_SIG=$nestsig"; echo "SHOT_OUT=$shotout"; } > "$STATE"
  echo "up: nested compositor on $nestwd (hypr pid $hpid, sig $nestsig), shell qs pid $qpid"
  echo "    config loaded — try: driver.sh open settings  |  driver.sh spawn foot"
}

cmd_ipc()     { load; WAYLAND_DISPLAY="$NEST_WD" qs ipc --pid "$QS_PID" call "$@"; }
cmd_targets() { load; WAYLAND_DISPLAY="$NEST_WD" qs ipc --pid "$QS_PID" show; }
cmd_shot()    { load; WAYLAND_DISPLAY="$NEST_WD" grim ${SHOT_OUT:+-o "$SHOT_OUT"} "$OUTDIR/${1:-shell.png}" && echo "wrote $OUTDIR/${1:-shell.png}"; }
cmd_log()     { tail -n "${1:-25}" "$WORK/qs.log"; }
cmd_hc()      { load; HYPRLAND_INSTANCE_SIGNATURE="$NEST_SIG" hyprctl "$@"; }
# Hyprland 0.56 (Lua config) rejects the old `dispatch exec <cmd>` form: a
# dispatch is a Lua expression, so the command goes in as a Lua string
# (backslashes and double quotes escaped).
cmd_spawn()   {
  load
  local cmd="$*"; cmd="${cmd//\\/\\\\}"; cmd="${cmd//\"/\\\"}"
  HYPRLAND_INSTANCE_SIGNATURE="$NEST_SIG" hyprctl dispatch "hl.dsp.exec_cmd(\"$cmd\")" >/dev/null && echo "spawned: $*"
}
# A notification for the NESTED shell only. Without HS_PRIVATE_BUS the nest
# shares the host's session bus, whose notification server is the LIVE
# shell — a test notification would land on the real desktop — so refuse.
cmd_notify()  {
  load
  [ -n "${QS_WRAP_PID:-}" ] || die "notify needs HS_PRIVATE_BUS=1 on up (otherwise it would reach the host's shell)"
  local addr; addr="$(tr '\0' '\n' < "/proc/$QS_PID/environ" 2>/dev/null | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p')"
  [ -n "$addr" ] || die "could not read the nested shell's bus address"
  DBUS_SESSION_BUS_ADDRESS="$addr" notify-send -p "$@"
}
cmd_check()   { command -v luac >/dev/null || die "luac not found"; ( cd "$REPO/dotfiles/hypr" && luac -p hyprland.lua colors.lua workspaces.lua && echo "lua config: syntax OK" ); }

cmd_open() {
  load
  local tgt="$1" out="${2:-$1.png}"
  # NOTE: use `toggle`, not `show` — quickshell's `qs ipc call <tgt> show` collides
  # with the `ipc show` listing subcommand and just prints the target list. After
  # `up` every surface starts hidden, so toggle == open.
  WAYLAND_DISPLAY="$NEST_WD" qs ipc --pid "$QS_PID" call "$tgt" toggle
  sleep 2
  WAYLAND_DISPLAY="$NEST_WD" grim ${SHOT_OUT:+-o "$SHOT_OUT"} "$OUTDIR/$out" && echo "wrote $OUTDIR/$out"
  # close with `hide` (not a 2nd toggle — toggle can race) so the next open()/shot
  # starts from a hidden surface. The settle lets the close render before any
  # following screenshot.
  WAYLAND_DISPLAY="$NEST_WD" qs ipc --pid "$QS_PID" call "$tgt" hide >/dev/null 2>&1
  sleep 1
}

cmd_down() {
  [ -f "$STATE" ] && . "$STATE"
  # qs first: dbus-run-session then ends its private bus by itself. Killing
  # the wrapper first orphaned the bus daemon and every service it had
  # started (portals, gvfsd), one set per run.
  [ -n "${QS_PID:-}" ]   && kill "$QS_PID"   2>/dev/null
  if [ -n "${QS_WRAP_PID:-}" ]; then
    for _ in $(seq 1 25); do kill -0 "$QS_WRAP_PID" 2>/dev/null || break; sleep 0.2; done
    kill "$QS_WRAP_PID" 2>/dev/null
  fi
  [ -n "${HYPR_PID:-}" ] && kill "$HYPR_PID" 2>/dev/null
  rm -f "$STATE"
  echo "down"
}

case "${1:-}" in
  up)      cmd_up ;;
  ipc)     shift; cmd_ipc "$@" ;;
  open)    shift; cmd_open "$@" ;;
  shot)    shift; cmd_shot "$@" ;;
  targets) cmd_targets ;;
  hc)      shift; cmd_hc "$@" ;;
  spawn)   shift; cmd_spawn "$@" ;;
  notify)  shift; cmd_notify "$@" ;;
  log)     shift; cmd_log "$@" ;;
  check)   cmd_check ;;
  down)    cmd_down ;;
  *) sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' ; exit 1 ;;
esac
