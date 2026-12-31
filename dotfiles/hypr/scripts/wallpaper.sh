#!/usr/bin/env bash
# wallpaper.sh — set the desktop background (idempotent; per-monitor aware;
# static images, animated GIFs and videos).
#
# Reads ~/.config/hypr/generated/wallpapers.conf, written atomically by
# Settings → Wallpaper:
#     mode=fill|fit|stretch|tile|center
#     backend=swww|swaybg              # optional IMAGE backend override
#     mute=1|0                         # video audio (default 1 = muted)
#     *=/path/to/default.{png,gif,mp4,…}   # outputs without their own line
#     DP-1=/path/to/that-monitor.…         # per-output override
# No file, no `*` line, or a path that is not on this computer: the wallpaper
# ewe ships (system/branding/wallpapers/ewe-dark.png) — never a flat colour.
#
# Backend by file type — chosen automatically:
#     video (mp4/webm/mkv/mov/avi/m4v) → mpvpaper          (required for video)
#     image / animated GIF             → swww (or its Arch rename `awww`);
#                                        falls back to swaybg = static only
# Flags:
#     --reapply   re-assert everything (Settings after a change, HyprMon on
#                 monitor hotplug) so a newly plugged display gets covered
#     --backend   print "img=<swww|awww|swaybg|none> video=<mpvpaper|none>"
#     --pause     freeze video wallpaper (SIGSTOP) — the compositor keeps the
#                 last committed frame, so it becomes a still image at zero cost
#     --resume    thaw it again
#
# Problems are printed with an "error:"/"note:" prefix and a non-zero exit for
# errors — Settings runs this through a Process and shows the output inline.

set -u

REAPPLY=0; QUERY=0
case "${1:-}" in
    --reapply) REAPPLY=1 ;;
    --backend) QUERY=1 ;;
    # Wallpaper.qml drives these on battery, on lock and while the screensaver
    # is up. A frozen client keeps its last frame on screen but stops decoding
    # entirely, which on a laptop is the single biggest win available here.
    --pause)   pkill -STOP -x mpvpaper 2>/dev/null; exit 0 ;;
    --resume)  pkill -CONT -x mpvpaper 2>/dev/null; exit 0 ;;
esac

CONF="$HOME/.config/hypr/generated/wallpapers.conf"
MODE=fill
BACKEND=""
MUTE=1
DEFAULT=""
declare -A PER=()

if [ -r "$CONF" ]; then
    while IFS='=' read -r k v; do
        case "$k" in
            ''|\#*) ;;
            mode) MODE="$v" ;;
            backend) BACKEND="$v" ;;
            mute) MUTE="$v" ;;
            \*) DEFAULT="$v" ;;
            *) [ -n "$v" ] && PER["$k"]="$v" ;;
        esac
    done < "$CONF"
fi

# Drop the files that are not on THIS computer, so a dead path can't blank the
# desktop. It happens without anyone deleting anything: ewe.conf syncs, and a
# wallpaper picked on another computer names a file in that one's home
# (/home/<someone else>/Downloads/…). MISSING keeps them for the note below.
MISSING=()
if [ -n "$DEFAULT" ] && [ ! -r "$DEFAULT" ]; then MISSING+=("$DEFAULT"); DEFAULT=""; fi
for o in "${!PER[@]}"; do
    [ -r "${PER[$o]}" ] || { MISSING+=("${PER[$o]}"); unset 'PER[$o]'; }
done

# legacy single-image fallback when nothing (valid) is configured
if [ -z "$DEFAULT" ] && [ "${#PER[@]}" -eq 0 ]; then
    for f in \
        "${DE_WALLPAPER:-}" \
        "$HOME/.config/hypr/wallpaper.jpg" \
        "$HOME/.config/hypr/wallpaper.jpeg" \
        "$HOME/.config/hypr/wallpaper.png"
    do
        if [ -n "$f" ] && [ -r "$f" ]; then DEFAULT="$f"; break; fi
    done
fi

# Still nothing for the displays without a picture of their own: the wallpaper
# ewe ships. Never a flat colour while that file exists — a fresh account with
# no wallpapers.conf yet, and a synced path that is not on this computer, both
# came up grey before (2026-11-27). Looked for beside this script first (the
# tree it runs from: ~/.config/hypr is a link into it), then where every kind
# of install keeps the payload.
SHIPPED=""
_self="$(readlink -f "$0" 2>/dev/null || true)"
for f in \
    "${_self%/dotfiles/hypr/scripts/*}/system/branding/wallpapers/ewe-dark.png" \
    "${EWE_HOME:-$HOME/.local/share/ewe}/system/branding/wallpapers/ewe-dark.png" \
    /usr/share/ewe/system/branding/wallpapers/ewe-dark.png
do
    if [ -r "$f" ]; then SHIPPED="$f"; break; fi
done
unset _self
[ -z "$DEFAULT" ] && DEFAULT="$SHIPPED"

have() { command -v "$1" >/dev/null 2>&1; }
SWWW="$(command -v swww || command -v awww || true)"
SWWWD="$(command -v swww-daemon || command -v awww-daemon || true)"

IMGBACK=""
if [ "$BACKEND" = "swaybg" ] && have swaybg; then IMGBACK=swaybg
elif [ -n "$SWWW" ]; then IMGBACK="$(basename "$SWWW")"
elif have swaybg; then IMGBACK=swaybg
fi
VIDBACK=""
have mpvpaper && VIDBACK=mpvpaper

if [ "$QUERY" -eq 1 ]; then echo "img=${IMGBACK:-none} video=${VIDBACK:-none}"; exit 0; fi

# Say what happened to a picture that is not here (Settings shows this line).
# The choice itself stays in ewe.conf — on the computer that has the file it
# is still the wallpaper.
if [ "${#MISSING[@]}" -gt 0 ]; then
    if [ -n "$DEFAULT" ]; then
        echo "note: ${MISSING[0]} is not on this computer — showing the default wallpaper instead"
    else
        echo "note: ${MISSING[0]} is not on this computer"
    fi
fi

is_video() { case "${1##*.}" in mp4|webm|mkv|mov|avi|m4v|MP4|WEBM|MKV|MOV|AVI|M4V) return 0 ;; *) return 1 ;; esac }
is_gif()   { case "${1##*.}" in gif|GIF) return 0 ;; *) return 1 ;; esac }

# ── resolve what each connected output should show ────────────────────────────
# Parse the PLAIN listing ("Monitor eDP-1 (ID 0):"), not -j: the JSON carries a
# "name" key inside every monitor's activeWorkspace too, and grepping those in
# handed workspace names ("1", "2") to swww as outputs — which it rightly
# rejected with "none of the requested outputs are valid" on every re-apply.
OUTPUTS=()
while IFS= read -r n; do [ -n "$n" ] && OUTPUTS+=("$n"); done \
    < <(hyprctl monitors 2>/dev/null | awk '/^Monitor /{print $2}')

declare -A SHOW=()   # output → file
if [ "${#OUTPUTS[@]}" -gt 0 ]; then
    for o in "${OUTPUTS[@]}"; do
        f="${PER[$o]:-$DEFAULT}"
        [ -n "$f" ] && SHOW["$o"]="$f"
    done
else
    # no output list available: explicit entries only, plus '*' default
    for o in "${!PER[@]}"; do SHOW["$o"]="${PER[$o]}"; done
    [ -n "$DEFAULT" ] && SHOW['*']="$DEFAULT"
fi

declare -A VID=() IMG=()
for o in "${!SHOW[@]}"; do
    if is_video "${SHOW[$o]}"; then VID["$o"]="${SHOW[$o]}"; else IMG["$o"]="${SHOW[$o]}"; fi
done

st=0
if [ "${#VID[@]}" -gt 0 ] && [ -z "$VIDBACK" ]; then
    echo "error: a video wallpaper is set but mpvpaper is not installed — sudo pacman -S mpvpaper"
    st=1
    # the displays that were to play it still get a picture
    if [ -n "$SHIPPED" ]; then for o in "${!VID[@]}"; do IMG["$o"]="$SHIPPED"; done; fi
    VID=()
fi
if [ "$IMGBACK" = "swaybg" ]; then
    for f in "${IMG[@]}"; do
        if is_gif "$f"; then echo "note: GIFs are static with swaybg — install swww (packaged as 'awww': sudo pacman -S awww) for animation"; break; fi
    done
fi

# nothing to show → solid background so the root is never garbage. Only a
# broken install gets here now (no shipped wallpaper to fall back to above),
# or a video-only setup on a machine without mpvpaper.
if [ "${#IMG[@]}" -eq 0 ] && [ "${#VID[@]}" -eq 0 ]; then
    if have swaybg; then
        if [ "$REAPPLY" -eq 1 ] || ! pgrep -x swaybg >/dev/null 2>&1; then
            pkill -x swaybg 2>/dev/null
            # the desktop's own ground (surface-base), Ewe Dark's without a token file
            bg="$(sed -n 's/.*"surface-base": *"\(#[0-9a-fA-F]\{6\}\)".*/\1/p' "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/theme-tokens.json" 2>/dev/null | head -n1)"
            swaybg -c "${bg:-#0b0a08}" >/dev/null 2>&1 &
        fi
    fi
    exit "$st"
fi

# at plain login with everything already up, do nothing (idempotent autostart)
if [ "$REAPPLY" -eq 0 ]; then
    ok=1
    [ "${#VID[@]}" -gt 0 ] && ! pgrep -x mpvpaper >/dev/null 2>&1 && ok=0
    if [ "${#IMG[@]}" -gt 0 ]; then
        case "$IMGBACK" in
            swaybg) pgrep -x swaybg >/dev/null 2>&1 || ok=0 ;;
            *) pgrep -f "$(basename "${SWWWD:-swww-daemon}")" >/dev/null 2>&1 || ok=0 ;;
        esac
    fi
    [ "$ok" -eq 1 ] && exit "$st"
fi

# ── videos → mpvpaper (one instance per output; never '*' to avoid overlap) ──
# CONT first: SIGTERM to a SIGSTOPped process stays pending until it is
# continued, so killing a paused wallpaper without this leaves it alive forever.
pkill -CONT -x mpvpaper 2>/dev/null
pkill -x mpvpaper 2>/dev/null
if [ "${#VID[@]}" -gt 0 ]; then
    BASEOPTS="loop"
    [ "$MUTE" = "1" ] && BASEOPTS="$BASEOPTS no-audio"
    case "$MODE" in
        fill) BASEOPTS="$BASEOPTS panscan=1.0" ;;
        stretch) BASEOPTS="$BASEOPTS keepaspect=no" ;;
        center) BASEOPTS="$BASEOPTS video-unscaled=yes" ;;
    esac
    # Hardware decode. On Lunar Lake the media engine decodes without waking the
    # CPU or the render engine — the difference between a video wallpaper costing
    # a little battery and costing a lot. gpu-next is mpv's current renderer and
    # pairs with vaapi; both are verified below rather than assumed.
    FASTOPTS="$BASEOPTS hwdec=vaapi vo=gpu-next"

    start_video() {   # $1 = mpv option string; remaining args = extra mpvpaper flags
        local opts="$1"; shift
        local rc=0 o out
        for o in "${!VID[@]}"; do
            out=$(mpvpaper -f "$@" -o "$opts" "$o" "${VID[$o]}" 2>&1) \
                || { echo "error: mpvpaper $o: ${out:-failed}"; rc=1; }
        done
        return $rc
    }

    # --auto-pause stops decoding while the wallpaper is covered by a fullscreen
    # or opaque window: there is no reason to decode video nobody can see.
    #
    # Both that flag and the hwdec options are checked by confirming the process
    # SURVIVED. mpvpaper forks immediately with -f, so an unsupported option or a
    # missing renderer makes it exit after the fork — an exit status alone would
    # report success and leave a black desktop.
    if start_video "$FASTOPTS" --auto-pause >/dev/null 2>&1 \
       && { sleep 0.4; pgrep -x mpvpaper >/dev/null 2>&1; }; then
        :   # hardware path is up
    else
        pkill -CONT -x mpvpaper 2>/dev/null; pkill -x mpvpaper 2>/dev/null
        echo "note: mpvpaper rejected hwdec/gpu-next or --auto-pause — falling back to software decode"
        start_video "$BASEOPTS" || st=1
    fi

    # Explains an unexpectedly expensive video wallpaper: without a VLD
    # entrypoint the media engine is not being used no matter what we asked for.
    if have vainfo && ! vainfo 2>/dev/null | grep -q 'VAEntrypointVLD'; then
        echo "note: no VA-API decode entrypoints — video wallpaper is decoding in software"
    fi
fi

# ── images/GIFs → swww (animated) or swaybg (static) ─────────────────────────
if [ "${#IMG[@]}" -gt 0 ]; then
    if [ "$IMGBACK" != "swaybg" ] && [ -n "$SWWW" ]; then
        if ! pgrep -f "$(basename "${SWWWD:-swww-daemon}")" >/dev/null 2>&1; then
            [ -n "$SWWWD" ] && "$SWWWD" >/dev/null 2>&1 &
            sleep 0.4   # usually enough; asked any sooner, the first query below waits longer
        fi
        pkill -x swaybg 2>/dev/null   # static backend no longer owns any output
        case "$MODE" in
            fit) RS=fit ;;
            stretch) RS=stretch ;;
            tile|center) RS=no ;;
            *) RS=crop ;;
        esac
        # The daemon takes a picture for a display only once it is up and has
        # that display in its list. On a quick machine that is at once; on a
        # first start from a USB stick it is seconds, and a picture sent too
        # early is lost: the desktop stayed a flat colour (it used to be one
        # try after 0.4 s, 2026-12-28). So ask what it lists and draw each
        # display as it appears. "query" itself waits 0.5 s for a daemon that
        # is not there, so 40 tries are 10 to 30 s — a limit, not a wait.
        left=("${!IMG[@]}")
        for ((try = 0; try < 40 && ${#left[@]} > 0; try++)); do
            [ "$try" -eq 0 ] || sleep 0.25
            known="$("$SWWW" query 2>/dev/null)" && [ -n "$known" ] || continue
            known=" ${known//$'\n'/ }"   # lines read "<namespace>: DP-1: 2560x1440, …"
            later=()
            for o in "${left[@]}"; do
                args=()
                if [ "$o" != "*" ]; then
                    case "$known" in *" $o: "*) args=(-o "$o") ;; *) later+=("$o"); continue ;; esac
                fi
                out=$("$SWWW" img "${IMG[$o]}" "${args[@]}" --resize "$RS" 2>&1) || { echo "error: ${IMGBACK} $o: ${out:-failed}"; st=1; }
            done
            left=("${later[@]}")
        done
        for o in "${left[@]}"; do
            echo "error: ${IMGBACK} $o: its daemon is not ready for this display"; st=1
        done
    elif have swaybg; then
        args=()
        for o in "${!IMG[@]}"; do
            if [ "$o" = "*" ]; then args+=(-i "${IMG[$o]}" -m "$MODE")
            else args+=(-o "$o" -i "${IMG[$o]}" -m "$MODE"); fi
        done
        pkill -x swaybg 2>/dev/null
        swaybg "${args[@]}" >/dev/null 2>&1 &
    else
        echo "error: no image wallpaper backend — install swww (sudo pacman -S awww) or swaybg"
        st=1
    fi
fi

# ── "follow the wallpaper": ewe.conf desktop.theme.scheme = "wallpaper" means
# the palette is derived from the image (ewe-theme scheme from-wallpaper).
# Re-derive after a successful apply; --if-changed makes the login re-apply
# a no-op when the image is the same one the scheme was made from.
if [ "$st" -eq 0 ] && [ "${#IMG[@]}" -gt 0 ] && command -v ewe-theme >/dev/null 2>&1; then
    if [ "$(ewe-conf get desktop.theme.scheme 2>/dev/null)" = "wallpaper" ]; then
        ewe-theme scheme from-wallpaper --apply --if-changed >/dev/null 2>&1 &
    fi
fi

exit "$st"
