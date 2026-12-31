#!/usr/bin/env bash
# start-hyprland.sh — the session-entry wrapper used by "Hyprland (DE)".
#
# This wrapper sets the pre-launch desktop identity (so portals resolve the
# Hyprland backend), the toolkit theming env, and a software-render escape
# hatch for the brand-new Lunar Lake iGPU, then exec's Hyprland.

# ── Session stdout/stderr → a log file, not the VT ───────────────────────────
# greetd leaves the session's stdio pointed at the virtual terminal, so every
# line Hyprland prints before hyprland.lua's `debug.enable_stdout_logs = 0`
# takes effect — the rlimit lines, the scheduling warning, the "launched
# without start-hyprland" warning, the Creating-the-*Manager dump — flashed
# raw over the screen on every login. Hyprland's full log already lands in
# $XDG_RUNTIME_DIR/hypr/<sig>/hyprland.log; this file catches only that
# pre-config chatter plus any wrapper-level failure. Truncated each login, so
# the last session is always available for post-mortem. If the redirect ever
# fails, bash keeps the old stdout (the VT) and login proceeds — verified: a
# failed bare `exec >` does not exit a non-interactive bash.
_hs_log_dir="${XDG_STATE_HOME:-$HOME/.local/state}/ewe"
# migrate: pre-rename installs kept state in .../hypr-shell (theme backups,
# the nemo seed stamp, old session logs) — carry it over once, then forget
_hs_old_dir="${XDG_STATE_HOME:-$HOME/.local/state}/hypr-shell"
[ -d "$_hs_old_dir" ] && [ ! -e "$_hs_log_dir" ] && mv "$_hs_old_dir" "$_hs_log_dir" 2>/dev/null
mkdir -p "$_hs_log_dir" 2>/dev/null && exec >"$_hs_log_dir/session.log" 2>&1

# migrate: the Electron ewe Browser is gone (0.57.1 — the ewe package
# replaces it; Web is the browser). Its profile stays in the home folder,
# and with it what pointed at a browser that no longer exists: its "open
# folders" handler, ~/.local/share/applications/ewe-browser-folders.desktop
# (when it was the default for folders, a folder opened nothing), a copy of
# its own entry there from before its 0.5, and defaults naming either. The
# entries go (only ours: their Exec runs ewe-browser); folders go back to
# Files and links to Web; any other line naming only the old browser
# goes, so GIO falls back to what is installed. This runs before the
# payload refresh below, so ewe-setup's seeds find no dead entry to keep. A
# login with nothing of it left costs a `command -v`, two file tests, a grep.
_hs_apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
_hs_mimeapps="${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list"
if ! command -v ewe-browser >/dev/null 2>&1 \
   && { [ -f "$_hs_apps/ewe-browser-folders.desktop" ] || [ -f "$_hs_apps/ewe-browser.desktop" ] \
        || grep -qsE '(=|;)ewe-browser(-folders)?\.desktop' "$_hs_mimeapps"; }; then
    for _hs_f in ewe-browser-folders.desktop ewe-browser.desktop; do
        grep -qs '^Exec=.*ewe-browser' "$_hs_apps/$_hs_f" && rm -f "$_hs_apps/$_hs_f"
    done
    if [ -f "$_hs_mimeapps" ]; then
        _hs_default() {
            awk -F= -v m="$1" '/^\[/{s=($0=="[Default Applications]")} s && $1==m {sub(/;.*/,"",$2); print $2; exit}' "$_hs_mimeapps"
        }
        case "$(_hs_default inode/directory)" in
            ewe-browser-folders.desktop|ewe-browser.desktop)
                [ -f /usr/share/applications/ewe-files-app.desktop ] \
                    && xdg-mime default ewe-files-app.desktop inode/directory 2>/dev/null ;;
        esac
        if [ -f /usr/share/applications/ewe-web.desktop ]; then
            for _hs_m in x-scheme-handler/http x-scheme-handler/https text/html application/xhtml+xml; do
                [ "$(_hs_default "$_hs_m")" = ewe-browser.desktop ] \
                    && xdg-mime default ewe-web.desktop "$_hs_m" 2>/dev/null
            done
        fi
        sed -i -E -e 's/(=|;)ewe-browser(-folders)?\.desktop(;|$)/\1/g' -e '/^[^=[]+=$/d' "$_hs_mimeapps"
        unset -f _hs_default
    fi
    update-desktop-database "$_hs_apps" 2>/dev/null
fi
unset _hs_f _hs_m

# ── Packaged installs: self-refresh at login ─────────────────────────────────
# When ewe is installed as a pacman package, `pacman -Syu` only updates the
# read-only payload at /usr/share/ewe. Pull it into the user tree now, and if
# a sync actually ran (exit 0; 3 = already current), re-enter the refreshed
# wrapper once so THIS login already runs the new version. EWE_SYNCED guards
# the exec from ever looping.
if [ -z "${EWE_SYNCED:-}" ] && command -v ewe-setup >/dev/null 2>&1; then
    export EWE_SYNCED=1
    if ewe-setup --sync-if-newer; then
        exec "$(readlink -f "$0")"
    fi
fi

export XDG_SESSION_TYPE=wayland
export XDG_CURRENT_DESKTOP=Hyprland
export XDG_SESSION_DESKTOP=Hyprland
export DESKTOP_SESSION=hyprland
# first-party apps (Komble, ewe-settings) detect the DE by this — e.g. Komble
# skips its own tray icon because the bar's indicator is the tray here
export EWE_SESSION=1

# ── Toolkit theming env — MUST be exported HERE, before `exec Hyprland`, not only
#    via hl.env() in hyprland.lua. hl.env applies to Hyprland's children, but its
#    propagation is unreliable for apps launched on-demand, and the symptom is a
#    GTK or Qt app that comes up with a WHITE palette because the theme env never
#    reached it. Exporting here puts these in the real process environment of
#    Hyprland AND every descendant, however it's spawned. Keep in sync with
#    scripts/colorscheme.sh (writes the GTK settings.ini + qt6ct/kdeglobals fallback)
#    and ~/.icons/default (cursor inheritance).
export QT_QPA_PLATFORM="wayland;xcb"

# ── X11 apps on a HiDPI screen (Steam, JetBrains Toolbox — still XWayland in
#    2026). At a fractional monitor scale Hyprland UPSCALES their pixels, so
#    they look blurry. The fix is the wiki's: xwayland.force_zero_scaling (set
#    in hyprland.lua when EWE_X11_SCALE is present) makes them draw at native
#    pixels, and each toolkit scales itself from its own variable — GDK_SCALE
#    for GTK/X11 and the JetBrains runtime (a Wayland GTK app ignores it),
#    Steam's own STEAM_FORCE_DESKTOPUI_SCALING. Below 1.5 nothing is set.
#    X11 has ONE scale for every screen (Hyprland #6281, not planned), so with
#    a 1x external monitor beside a 1.8x laptop the SMALLEST lit scale wins:
#    X11 apps are the right size everywhere — sharp on the external, softly
#    upscaled on the laptop. Following the laptop instead made them nearly
#    twice too big on the external (0.24.1: Steam, ProjectLibre). The monitor
#    set is read from DRM, not `lastKey` — that only changes when Settings →
#    Displays saves, so a docked login used the undocked profile. Decided at
#    login; docking later needs a re-login for X11 apps to follow.
_x11scale="$(python3 - "$HOME/.config/quickshell/display-profiles.json" 2>/dev/null <<'PY'
import glob, json, os, re, sys
try:
    d = json.load(open(sys.argv[1]))
    profs = d.get("profiles", {}) or {}
    # connected outputs, from DRM (Hyprland is not running yet)
    conn = set()
    for st in glob.glob("/sys/class/drm/card*-*/status"):
        try:
            if open(st).read().strip() == "connected":
                conn.add(os.path.basename(os.path.dirname(st)).split("-", 1)[1])
        except OSError:
            pass
    # the profile saved for exactly this set (lastKey breaks a tie between two
    # externals on the same port); no profile for it → the last one committed
    last = profs.get(d.get("lastKey", ""), []) or []
    match = [v for v in profs.values() if v and {m.get("name") for m in v} == conn]
    specs = last if last in match else (match[0] if match else last)
    by_name = {m.get("name"): m for m in specs}
    lid_shut = any("closed" in open(f).read() for f in glob.glob("/proc/acpi/button/lid/*/state"))
    scales = []
    for n in (conn or set(by_name)):
        m = by_name.get(n)
        if m is None:
            scales.append(1.0)      # never configured: Hyprland picks; assume 1x
        elif m.get("disabled") or m.get("mirror"):
            continue
        elif lid_shut and re.match(r"(eDP|LVDS|DSI)", n or "") and len(conn) > 1:
            continue                # docked, lid shut: the panel is dark
        else:
            scales.append(float(m.get("scale", 1)))
    s = min(scales) if scales else 1.0
    print("%.2f" % s if s >= 1.5 else "")
except Exception:
    print("")
PY
)"
if [ -n "$_x11scale" ]; then
    export EWE_X11_SCALE="$_x11scale"
    export GDK_SCALE="$(python3 -c "import sys; print(max(1, round(float(sys.argv[1]))))" "$_x11scale")"
    export STEAM_FORCE_DESKTOPUI_SCALING="$_x11scale"
fi
unset _x11scale
# glibc per-thread malloc arenas trade RSS for lock contention; heavily
# threaded desktop apps (browsers, Qt, the shell) bloat noticeably with the
# default (8×cores). 4 is the sweet spot measured for desktop workloads —
# every session process inherits this.
export MALLOC_ARENA_MAX=4
# Stray GTK apps are themed via GTK below; ewe's own apps (Files / Player / Viewer,
# 0.44) follow theme-tokens.json themselves.
# qt6ct is just a fallback so any stray Qt app you install gets a dark Fusion
# palette instead of blinding white — there are no KDE apps, so no plasma-integration
# / "kde" platform theme. (The shell itself is Quickshell/Qt, themed by Theme.qml.)
export QT_QPA_PLATFORMTHEME=qt6ct
export QT_STYLE_OVERRIDE=Fusion
# One file picker for every app (RFC-011): GTK 3's "native" chooser — Firefox,
# WebKitGTK's <input type=file> inside ewe's own apps, most GTK 3 apps — asks
# the portal instead of drawing GTK's dialog in the app, and the portal hands
# it to ewe-portal (the shell's picker). GTK 4 asks the portal by itself; Qt
# apps do it through qt6ct (colorscheme.sh: standard_dialogs).
export GTK_USE_PORTAL=1
export QT_WAYLAND_DISABLE_WINDOWDECORATION=1
export QT_AUTO_SCREEN_SCALE_FACTOR=1
# One cursor everywhere (XWayland + every toolkit). colorscheme.sh decides it
# — [desktop.cursor] theme, size and colour, auto = white on dark, black on light —
# and writes it to gtk-3.0/settings.ini; read it back here so the session
# starts with the same pointer (it used to be white/24 even on a light scheme
# or after Settings → Cursor). Unknown values fall back to the default.
_cur="Mocu-White-Right"; _cursz=24
_gtkini="${XDG_CONFIG_HOME:-$HOME/.config}/gtk-3.0/settings.ini"
if [ -r "$_gtkini" ]; then
    _v="$(sed -n 's/^gtk-cursor-theme-name=\(\(Mocu\|Ewe\)-[A-Za-z-]*\)$/\1/p' "$_gtkini" | head -n1)"
    [ -n "$_v" ] && _cur="$_v"
    _v="$(sed -n 's/^gtk-cursor-theme-size=\([0-9][0-9]*\)$/\1/p' "$_gtkini" | head -n1)"
    case "$_v" in 24|36|48|60|72|96) _cursz="$_v" ;; esac
fi
# The THEME is exported as "default" (0.43): ~/.icons/default/index.theme,
# which colorscheme.sh points at the chosen cursor, so an app started AFTER
# Settings → Cursor gets the new pointer. A concrete name here froze the
# login-time choice into every process the session starts — Quickshell,
# Hyprland's own exec, systemd — and X11 apps (Steam, Office) kept the old
# pointer until the next login ("the pointer is not changing").
if grep -qs '^Inherits=\(Mocu\|Ewe\)-' "$HOME/.icons/default/index.theme"; then
    export XCURSOR_THEME=default
else
    export XCURSOR_THEME="$_cur"
fi
export XCURSOR_SIZE="$_cursz"
export HYPRCURSOR_SIZE="$_cursz"
unset _cur _cursz _gtkini _v
export GDK_BACKEND="wayland,x11"

# ── Typing in other languages (fcitx5, on demand — Settings → Keyboard and
#    mouse). bin/ewe-ime writes hypr/generated/ime.env only while it is on:
#    XMODIFIERS for X11 apps, QT_IM_MODULE(S) for Qt, SDL_IM_MODULE. GTK and
#    kitty speak the Wayland text-input protocol and need nothing (no
#    GTK_IM_MODULE). Read, never sourced — only these names, one KEY=value a
#    line — and only while fcitx5 is installed: ewe.conf syncs, so a computer
#    without it must not get an input method nobody answers.
_ime_env="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/generated/ime.env"
if [ -r "$_ime_env" ] && command -v fcitx5 >/dev/null 2>&1; then
    while IFS='=' read -r _k _v; do
        case "$_k" in
            XMODIFIERS|QT_IM_MODULE|QT_IM_MODULES|SDL_IM_MODULE)
                case "$_v" in *[!A-Za-z0-9@=\;_.-]*) ;; *) export "$_k=$_v" ;; esac ;;
        esac
    done < "$_ime_env"
fi
unset _ime_env _k _v
export SDL_VIDEODRIVER=wayland
export CLUTTER_BACKEND=wayland
export MOZ_ENABLE_WAYLAND=1
export _JAVA_AWT_WM_NONREPARENTING=1

# Locally-built tools (e.g. hyprland-per-window-layout in step 6 of install.sh)
# live in ~/.local/bin — make sure the session and its children can find them.
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac

# mise shims — the mise-managed dev toolchain (pnpm, extra language servers).
# The shims are static executables, so putting them on PATH here makes them
# resolve for GUI-launched apps (Zed, opened from a file association) without
# needing an interactive shell's `mise activate`.
case ":$PATH:" in *":$HOME/.local/share/mise/shims:"*) ;; *) export PATH="$HOME/.local/share/mise/shims:$PATH" ;; esac

# Default editor for the whole session: micro in terminals ($EDITOR must work
# in a TTY), Zed for everything graphical (mime defaults, phase 60).
export EDITOR=micro VISUAL=micro

# Default browser for link hand-offs (gh auth login, python's webbrowser, and
# xdg-open's own fallback — which is how an app's "Sign in" reaches a browser
# when xdg-open rejects a quoted AppImage entry). Plain xdg-open under
# Hyprland blocks until the FIRST browser instance exits — `gh auth login`
# sat forever on the owner's machine (2026-09-02). open-url.sh opens the
# user's CHOSEN browser through GIO and returns at once; it used to be a
# hard-coded `gio launch` of ewe browser, which ignored the choice and, from
# Unity Hub, crashed on the inherited CHROME_DESKTOP (2026-10-21).
export BROWSER="$HOME/.config/hypr/scripts/open-url.sh"

# GPU escape hatch: if the Arc 140V (xe) driver ever tears/hangs/corrupts, log
# in once with DE_SOFTWARE_RENDER=1 in your environment to fall back to Mesa
# software rendering. (The cursor-plane bug is already handled in hyprland.lua
# via cursor:use_cpu_buffer.)
if [ "${DE_SOFTWARE_RENDER:-0}" = "1" ]; then
    export LIBGL_ALWAYS_SOFTWARE=1
    export WLR_RENDERER_ALLOW_SOFTWARE=1
fi

# WebKitGTK's DMA-BUF renderer aborts (SIGABRT) under VM GPUs (virtio/llvmpipe)
# — Komble kept "closing automatically" in QEMU testing — and on the NVIDIA
# driver under Wayland, where Komble and Settings opened and vanished within
# a blink on a freshly installed desktop (2026-09-09). The standard Tauri/
# WebKitGTK remedy: disable that renderer there; other bare metal is untouched.
if systemd-detect-virt --vm --quiet 2>/dev/null || [ -d /sys/module/nvidia ]; then
    export WEBKIT_DISABLE_DMABUF_RENDERER=1
    # …and no compositor blur there either: the glass surface (ewe.conf
    # desktop.theme.surface) falls back to solid panels. generated/user.lua
    # and Theme.qml both read this.
    export EWE_NO_BLUR=1
fi

exec Hyprland
