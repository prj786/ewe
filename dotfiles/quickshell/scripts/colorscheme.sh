#!/bin/bash
# colorscheme.sh <mode> [accent-hex] — apply the ewe appearance (the active
# scheme, dark or light, tinted with the shell accent) across the whole app
# ecosystem. Dark is the default; light mode is supported since 2026-10-14
# (owner): a scheme whose variant is "light" (Ewe Light, an imported light
# scheme, "From wallpaper (light)") flips every toolkit below.
#   • GTK 3/4 + libadwaita   (settings.ini + gsettings)        ← PRIMARY (first-party apps)
#   • Qt 5/6                 (qt6ct/qt5ct, Fusion + dark palette) ← any stray Qt app
#   • KDE / KF6              (kdeglobals)                       ← only if you add a KDE app
#   • Icon theme             (Papirus painted in the scheme's colours — ewe-icons)
#   • Cursor                 (Mocu, forced everywhere so it never flips per-toolkit)
#
# Called by: Settings → Theme (live), Quickshell at startup (re-sync), phase 60
# (install default). Writes config files always; gsettings is a best-effort live
# nudge for already-running apps.
#
# First-party apps are GTK now, so the GTK config is what matters; the qt6ct/kdeglobals
# writes keep any stray Qt/KDE app you install on the same palette. `set -u` only (NOT -e),
# so a stray non-zero line never aborts before every file is written.
set -u

# $1 (the old <dark|light> mode) is accepted and IGNORED so every existing
# caller — Globals.applyColorScheme, Settings → Theme, ewe-conf apply, phase 60,
# ewe-setup — keeps working unchanged. Light or dark comes from the active
# scheme's "variant" in theme-tokens.json (below), never from $1.

# accent → 6 lowercase hex + decimal R,G,B. No accent given: ewellow, the
# design system v3 default (bin/ewe-theme DEFAULTS) — the old blue fallback
# themed every GTK app, kitty and Zathura blue on a first boot until the
# shell re-applied its own accent (2026-09-20).
ACC="$(printf '%s' "${2:-}" | tr -dc 'a-fA-F0-9' | tr 'A-F' 'a-f')"
if [ "${#ACC}" -ge 6 ]; then ACC="${ACC: -6}"; else ACC="eeb407"; fi
AR=$((16#${ACC:0:2})); AG=$((16#${ACC:2:2})); AB=$((16#${ACC:4:2}))

# Mocu theme names are Mocu-{White,Black}-{Right,Left}; white reads best on dark.
CURSOR="Mocu-White-Right"; CURSOR_SIZE=24

GTK_THEME="adw-gtk3-dark"; PREFER_DARK=1; CS="prefer-dark"; ICONS="Papirus-Dark"

CFG="${XDG_CONFIG_HOME:-$HOME/.config}"

# The neutral surfaces come from the token file ewe-theme builds from
# ewe.conf — the same ramp the shell and the apps paint with — so GTK, Qt,
# kitty, Zed, zathura and mpv sit on the desktop's own greys instead of a
# second palette. Fallbacks are the engine's defaults (design/tokens.css).
# A token may carry alpha (#AARRGGBB); the toolkits below want opaque hex,
# so the alpha byte is dropped — the layer step, not the alpha, is the look.
TOK="$CFG/quickshell/theme-tokens.json"
tok() {  # tok <role> <fallback-6hex> → 6 hex chars, no '#'
    local v
    v="$(sed -n "s/.*\"$1\": *\"#\([0-9a-fA-F]*\)\".*/\1/p" "$TOK" 2>/dev/null | head -n1)"
    case "${#v}" in 8) v="${v:2}";; 6) ;; *) v="$2";; esac
    printf '%s' "$v"
}
S_BG="$(tok surface-base 0b0a08)"; S_PANEL="$(tok surface-raised 151411)"; S_ELEV="$(tok surface-raised 151411)"
S_STROKE="$(tok border-subtle 2c2a26)"; S_HOVER="$(tok surface-hover 2c2a26)"; S_FRAME="$(tok surface-overlay 201e1a)"
S_FG="$(tok text-primary faf9f6)"; S_FG_DIM="$(tok text-muted a8a49d)"; S_FG_INV="$(tok on-accent 020202)"
S_BG_R=$((16#${S_BG:0:2}));    S_BG_G=$((16#${S_BG:2:2}));    S_BG_B=$((16#${S_BG:4:2}))
tokrgb() {  # tok as "r,g,b" (kdeglobals' spelling)
    local h; h="$(tok "$1" "$2")"
    printf '%d,%d,%d' "$((16#${h:0:2}))" "$((16#${h:2:2}))" "$((16#${h:4:2}))"
}
# ── variant: dark by default; a LIGHT scheme (ewe-theme scheme … variant
# light) flips the toolkit-level switches. Everything else already follows
# the tokens, which are the scheme's own colours either way.
VARIANT="$(sed -n 's/.*"variant": *"\([a-z]*\)".*/\1/p' "$TOK" 2>/dev/null | head -n1)"
# Zed's own appearance and the few roles below that a dark palette
# hard-coded: on light they come from the scheme's tokens, or grey-on-cream
# and pastel syntax would be unreadable.
ZED_APPEARANCE="dark"; Z_DIM="636366"
S_FG2="aeaeb2"; S_DANGER="ff453a"; S_WARN="ff9f0a"; S_OK="30d158"
if [ "$VARIANT" = "light" ]; then
    GTK_THEME="adw-gtk3"; PREFER_DARK=0; CS="prefer-light"; ICONS="Papirus-Light"
    CURSOR="Mocu-Black-Right"
    ZED_APPEARANCE="light"; Z_DIM="$(tok text-disabled a8a49d)"
    S_FG2="$(tok text-secondary 423f3a)"; S_DANGER="$(tok danger a04038)"
    S_WARN="$(tok warning 964d09)"; S_OK="$(tok success 047554)"
fi
# ── the icons: Papirus in the scheme's own colours, folders in the accent.
# ewe-icons writes them once per scheme + accent as the icon theme Ewe-<hash>
# and prints that name — a new NAME each time, which is what makes running GTK
# and Qt apps look again. It reads theme-tokens.json like everything here.
# Without it (or without papirus-icon-theme) the stock Papirus above stands.
EI="$(dirname "$(readlink -f "$0")")/../../../bin/ewe-icons"
[ -x "$EI" ] || EI="$(command -v ewe-icons 2>/dev/null)"
if [ -n "$EI" ]; then
    _it="$("$EI" build 2>/dev/null | sed -n 's/.*"theme": *"\(Ewe-[0-9a-f]*\)".*/\1/p')"
    [ -n "$_it" ] && ICONS="$_it"
fi
# ── the pointer: [desktop.cursor] in ewe.conf, carried here by
# user-theme.json (ewe-conf THEME_MAP): a size in px and a colour, auto |
# white | black. auto is the line above — white on a dark scheme, black on a
# light one. Only sizes Mocu draws (24 36 48 60 72 96), so the pointer is
# never scaled and blurry. start-hyprland.sh reads the result back from
# gtk-3.0/settings.ini at login, so this is the one place it is decided.
UT="$CFG/quickshell/user-theme.json"
_cs="$(sed -n 's/.*"cursorSize": *\([0-9][0-9]*\).*/\1/p' "$UT" 2>/dev/null | head -n1)"
case "$_cs" in 24|36|48|60|72|96) CURSOR_SIZE="$_cs" ;; esac
_cc="$(sed -n 's/.*"cursorColor": *"\([a-z]*\)".*/\1/p' "$UT" 2>/dev/null | head -n1)"
case "$_cc" in
    white) CURSOR="Mocu-White-Right" ;;
    black) CURSOR="Mocu-Black-Right" ;;
esac
# the active scheme's palette (base00…base0F), for the terminal's sixteen
# colours — absent in accent mode, where kitty keeps its defaults
SCH_BASE00="$(tok base00 "")"
S_PN_R=$((16#${S_PANEL:0:2})); S_PN_G=$((16#${S_PANEL:2:2})); S_PN_B=$((16#${S_PANEL:4:2}))
S_EL_R=$((16#${S_ELEV:0:2}));  S_EL_G=$((16#${S_ELEV:2:2}));  S_EL_B=$((16#${S_ELEV:4:2}))
S_ST_R=$((16#${S_STROKE:0:2}));S_ST_G=$((16#${S_STROKE:2:2}));S_ST_B=$((16#${S_STROKE:4:2}))
S_HV_R=$((16#${S_HOVER:0:2})); S_HV_G=$((16#${S_HOVER:2:2})); S_HV_B=$((16#${S_HOVER:4:2}))

# ── universal cursor: ~/.icons/default is the fallback every toolkit reads ──
mkdir -p "$HOME/.icons/default"
cat > "$HOME/.icons/default/index.theme" <<EOF
[Icon Theme]
Name=Default
Comment=Default cursor theme
Inherits=$CURSOR
EOF

# ── GTK3 / GTK4 settings.ini ──────────────────────────────────────────────────
for v in 3.0 4.0; do
    mkdir -p "$CFG/gtk-$v"
    cat > "$CFG/gtk-$v/settings.ini" <<EOF
[Settings]
gtk-theme-name=$GTK_THEME
gtk-icon-theme-name=$ICONS
gtk-font-name=Geist 11
gtk-application-prefer-dark-theme=$PREFER_DARK
gtk-cursor-theme-name=$CURSOR
gtk-cursor-theme-size=$CURSOR_SIZE
gtk-decoration-layout=:
EOF
done

# ── GTK accent — adw-gtk3 and libadwaita both read these named colors from
#    gtk.css, so Nemo/Engrampa selections follow the shell accent instead of
#    staying stock blue. Managed file: rewritten on every scheme apply. ──
# accent_fg follows luminance like the shell's Theme.onAccent — white text
# on a yellow selection is unreadable. Threshold 140 (~0.55), matching the
# shell: mid-luminance accents (system green) already need ink, not white.
# The ink is on-accent (Ewe's one black) or neutral-0 (its one white).
if [ $(( (AR * 299 + AG * 587 + AB * 114) / 1000 )) -gt 140 ]; then ACC_FG="$S_FG_INV"; else ACC_FG="$(tok neutral-0 fefdfc)"; fi
# GTK surfaces on the derived ramp: the window is the app ground
# (surface-base), the sidebar the frame step (surface-overlay), views and
# cards one step up (surface-raised), popovers and dialogs the panel level
# (surface-raised) — the same layering the shell
# and the Tauri apps use, so a GTK window beside them reads as one system.
BS_CSS="
/* ewe surfaces — the derived ramp, managed by colorscheme.sh */
@define-color window_bg_color #${S_BG};
@define-color headerbar_bg_color #${S_BG};
@define-color headerbar_backdrop_color #${S_BG};
@define-color view_bg_color #${S_PANEL};
@define-color sidebar_bg_color #${S_FRAME};
@define-color sidebar_backdrop_color #${S_FRAME};
@define-color secondary_sidebar_bg_color #${S_FRAME};
@define-color secondary_sidebar_backdrop_color #${S_FRAME};
@define-color card_bg_color #${S_ELEV};
@define-color dialog_bg_color #${S_PANEL};
@define-color popover_bg_color #${S_PANEL};
@define-color thumbnail_bg_color #${S_ELEV};"
for v in 3.0 4.0; do
    cat > "$CFG/gtk-$v/gtk.css" <<EOF
/* ewe accent — managed by colorscheme.sh; edits here are overwritten */
@define-color accent_color #${ACC};
@define-color accent_bg_color #${ACC};
@define-color accent_fg_color #${ACC_FG};${BS_CSS}
EOF
done

# ── kitty — the style + accent chrome lives in flock.conf (included at the
#    end of kitty.conf, so it overrides the committed fallbacks). The terminal
#    is DE chrome: it follows the shell style (flock greys / blacksheep black)
#    and the accent. SIGUSR1 makes every running
#    kitty re-read its config live. ──
mkdir -p "$CFG/kitty"
# selection: accent blended 35 % into the terminal background
SR=$(( (AR * 35 + S_BG_R * 65) / 100 )); SG=$(( (AG * 35 + S_BG_G * 65) / 100 )); SB=$(( (AB * 35 + S_BG_B * 65) / 100 ))
SEL="$(printf '%02x%02x%02x' "$SR" "$SG" "$SB")"
cat > "$CFG/kitty/flock.conf" <<EOF
# GENERATED by colorscheme.sh — style + accent colours (edits are overwritten)
background            #${S_BG}
cursor                #${ACC}
cursor_text_color     #${S_BG}
url_color             #${ACC}
selection_background  #${SEL}
active_tab_background   #${ACC}
active_tab_foreground   #${ACC_FG}
inactive_tab_background #${S_PANEL}
active_border_color     #${ACC}
EOF
if [ -n "$SCH_BASE00" ]; then
    # Tinted Theming's kitty mapping: normal = the eight hues, bright = the
    # same hues (base24's brights when the scheme has them), 7/15 = text
    _b() { tok "$1" "$2"; }
    cat >> "$CFG/kitty/flock.conf" <<EOF
foreground            #$(_b base05 "${S_FG}")
color0  #$(_b base00 "$S_BG")
color1  #$(_b base08 f1707b)
color2  #$(_b base0B 54b054)
color3  #$(_b base0A fdea3d)
color4  #$(_b base0D "$ACC")
color5  #$(_b base0E b38aff)
color6  #$(_b base0C 9ea2a6)
color7  #$(_b base05 d6d6d6)
color8  #$(_b base03 5b5c5f)
color9  #$(_b base12 "$(_b base08 f1707b)")
color10 #$(_b base14 "$(_b base0B 54b054)")
color11 #$(_b base13 "$(_b base0A fdea3d)")
color12 #$(_b base16 "$(_b base0D "$ACC")")
color13 #$(_b base17 "$(_b base0E b38aff)")
color14 #$(_b base15 "$(_b base0C 9ea2a6)")
color15 #$(_b base07 fefdfc)
EOF
fi
pkill -USR1 -x kitty 2>/dev/null || true

# ── zathura — style palette + accent; zathurarc includes this file ──
mkdir -p "$CFG/zathura"
cat > "$CFG/zathura/flock-colors" <<EOF
# GENERATED by colorscheme.sh — style palette (edits are overwritten)
set default-bg              "#${S_BG}"
set default-fg              "#${S_FG}"
set statusbar-bg            "#${S_PANEL}"
set statusbar-fg            "#${S_FG2}"
set inputbar-bg             "#${S_PANEL}"
set inputbar-fg             "#${S_FG}"
set completion-bg           "#${S_ELEV}"
set completion-fg           "#${S_FG}"
set completion-group-bg     "#${S_PANEL}"
set completion-group-fg     "#${S_FG_DIM}"
set completion-highlight-bg "#${ACC}"
set completion-highlight-fg "#${ACC_FG}"
set index-bg                "#${S_BG}"
set index-fg                "#${S_FG}"
set index-active-bg         "#${ACC}"
set index-active-fg         "#${ACC_FG}"
set highlight-color         "rgba(${AR},${AG},${AB},0.35)"
set highlight-active-color  "rgba(${AR},${AG},${AB},0.55)"
set notification-bg         "#${S_PANEL}"
set notification-fg         "#${S_FG}"
set notification-error-bg   "#${S_PANEL}"
set notification-error-fg   "#${S_DANGER}"
set notification-warning-bg "#${S_PANEL}"
set notification-warning-fg "#${S_WARN}"
set recolor-lightcolor      "#${S_BG}"
set recolor-darkcolor       "#${S_FG}"
EOF

# ── Zed (the editor) — generated theme following style + accent.
#    settings.json (committed, dotfiles/zed) points at "ewe"; this file is
#    gitignored like kitty's flock.conf. Zed watches its themes dir, so a
#    running window recolours on the next write. Syntax colours stay Gruvbox
#    (same ANSI family as kitty); only the chrome + accent follow the shell. ──
# Syntax: Gruvbox on dark (as it always was); on light the scheme's own
# Base24 hues, whose "bright" half (base12…base17) is the darker, readable
# one on a light ground. Status colours follow the same split.
Z_KW="fb4934"; Z_STR="b8bb26"; Z_FN="83a598"; Z_TYPE="fabd2f"; Z_NUM="d3869b"
Z_CONST="fe8019"; Z_OP="d5c4a1"; Z_PROP="8ec07c"
Z_ERR="fb4934"; Z_WARN="fabd2f"; Z_INFO="83a598"
if [ "$VARIANT" = "light" ]; then
    Z_KW="$(tok base0E 814a8d)"; Z_STR="$(tok base0B 047554)"; Z_FN="$(tok base0D 026a9d)"
    Z_TYPE="$(tok base13 7f3f02)"; Z_NUM="$(tok base09 964d09)"; Z_CONST="$(tok base09 964d09)"
    Z_OP="$S_FG_DIM"; Z_PROP="$(tok base0C 057176)"
    Z_ERR="$S_DANGER"; Z_WARN="$S_WARN"; Z_INFO="$(tok info 026a9d)"
fi
mkdir -p "$CFG/zed/themes"
cat > "$CFG/zed/themes/ewe.json" <<EOF
{
  "\$schema": "https://zed.dev/schema/themes/v0.2.0.json",
  "name": "ewe",
  "author": "ewe",
  "themes": [
    {
      "name": "ewe",
      "appearance": "${ZED_APPEARANCE}",
      "style": {
        "background": "#${S_PANEL}",
        "surface.background": "#${S_PANEL}",
        "elevated_surface.background": "#${S_ELEV}",
        "editor.background": "#${S_BG}",
        "editor.foreground": "#${S_FG}",
        "editor.gutter.background": "#${S_BG}",
        "editor.line_number": "#${Z_DIM}",
        "editor.active_line_number": "#${S_FG}",
        "editor.active_line.background": "#${S_ELEV}",
        "border": "#${S_STROKE}",
        "border.variant": "#${S_STROKE}",
        "panel.background": "#${S_PANEL}",
        "status_bar.background": "#${S_ELEV}",
        "title_bar.background": "#${S_PANEL}",
        "toolbar.background": "#${S_BG}",
        "tab_bar.background": "#${S_PANEL}",
        "tab.active_background": "#${S_ELEV}",
        "tab.inactive_background": "#${S_PANEL}",
        "element.background": "#${S_ELEV}",
        "element.hover": "#${S_STROKE}",
        "element.selected": "#${ACC}40",
        "ghost_element.hover": "#${S_ELEV}",
        "ghost_element.selected": "#${ACC}40",
        "drop_target.background": "#${ACC}30",
        "text": "#${S_FG}",
        "text.muted": "#${S_FG_DIM}",
        "text.placeholder": "#${Z_DIM}",
        "text.accent": "#${ACC}",
        "icon.accent": "#${ACC}",
        "link_text.hover": "#${ACC}",
        "scrollbar.thumb.background": "#${S_FG_DIM}40",
        "scrollbar.track.background": "#${S_BG}",
        "terminal.background": "#${S_BG}",
        "terminal.foreground": "#${S_FG}",
        "error": "#${Z_ERR}",
        "warning": "#${Z_WARN}",
        "info": "#${Z_INFO}",
        "hint": "#${S_FG_DIM}",
        "players": [
          { "cursor": "#${ACC}", "selection": "#${ACC}59", "background": "#${ACC}" }
        ],
        "syntax": {
          "keyword":     { "color": "#${Z_KW}" },
          "string":      { "color": "#${Z_STR}" },
          "comment":     { "color": "#${S_FG_DIM}" },
          "comment.doc": { "color": "#${S_FG_DIM}" },
          "function":    { "color": "#${Z_FN}" },
          "type":        { "color": "#${Z_TYPE}" },
          "number":      { "color": "#${Z_NUM}" },
          "constant":    { "color": "#${Z_CONST}" },
          "boolean":     { "color": "#${Z_CONST}" },
          "operator":    { "color": "#${Z_OP}" },
          "variable":    { "color": "#${S_FG}" },
          "property":    { "color": "#${Z_PROP}" },
          "tag":         { "color": "#${Z_KW}" },
          "attribute":   { "color": "#${Z_TYPE}" },
          "punctuation": { "color": "#${S_FG_DIM}" }
        }
      }
    }
  ]
}
EOF

# ── asyar (the Raycast-style launcher) — generated theme extension. Only
#    when asyar has ever run (its data dir exists): the extension appears in
#    its Theme settings as "ewe" and follows style + accent live, exactly
#    like kitty/zed. Everything additive — asyar without the theme selected
#    is untouched. ──
ASYAR_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/org.asyar.app"
if [ -d "$ASYAR_DIR" ]; then
    AEXT="$ASYAR_DIR/extensions/org.ewe.theme"
    mkdir -p "$AEXT"
    cat > "$AEXT/manifest.json" <<EOF
{
  "id": "org.ewe.theme",
  "name": "ewe",
  "version": "1.0.0",
  "description": "The ewe desktop's own look — follows your style and accent.",
  "author": "ewe",
  "type": "theme",
  "icon": "icon:palette",
  "asyarSdk": "^4.3.0",
  "platforms": ["linux"]
}
EOF
    A_SEL="${S_HV_R}, ${S_HV_G}, ${S_HV_B}"
    cat > "$AEXT/theme.json" <<EOF
{
  "variables": {
    "--bg-primary": "rgba($S_PN_R, $S_PN_G, $S_PN_B, 0.96)",
    "--bg-secondary": "#${S_BG}",
    "--bg-tertiary": "#${S_BG}",
    "--bg-hover": "rgba($A_SEL, 0.6)",
    "--bg-selected": "rgba($A_SEL, 0.9)",
    "--bg-popup": "rgba($S_PN_R, $S_PN_G, $S_PN_B, 0.97)",
    "--bg-secondary-full-opacity": "#${S_ELEV}",
    "--text-primary": "#${S_FG}",
    "--text-secondary": "#${S_FG2}",
    "--text-tertiary": "#${S_FG_DIM}",
    "--border-color": "#${S_STROKE}",
    "--separator": "#${S_STROKE}",
    "--accent-primary": "#${ACC}",
    "--accent-primary-rgb": "$AR, $AG, $AB",
    "--accent-success": "#${S_OK}",
    "--accent-warning": "#${S_WARN}",
    "--accent-danger": "#${S_DANGER}",
    "--shadow-color": "rgba(0, 0, 0, 0.6)",
    "--shadow-xs": "0 1px 2px var(--shadow-color)",
    "--shadow-sm": "0 2px 4px var(--shadow-color)",
    "--shadow-md": "0 4px 8px var(--shadow-color)",
    "--shadow-lg": "0 8px 16px var(--shadow-color)",
    "--shadow-xl": "0 12px 24px var(--shadow-color)",
    "--shadow-popup": "0 8px 32px rgba(0, 0, 0, 0.35), 0 2px 8px rgba(0, 0, 0, 0.25)",
    "--shadow-focus": "0 0 0 3px rgba($AR, $AG, $AB, 0.4)",
    "--radius-xs": "3px",
    "--radius-sm": "6px",
    "--radius-md": "8px",
    "--radius-lg": "12px",
    "--radius-xl": "16px",
    "--radius-full": "9999px",
    "--font-ui": "\"Geist\", \"Noto Sans Georgian\", \"Noto Sans Arabic UI\", \"Noto Sans Hebrew\", sans-serif",
    "--font-mono": "\"Geist Mono\", \"Noto Sans Georgian\", \"Noto Sans Arabic UI\", \"Noto Sans Hebrew\", monospace",
    "--asyar-brand": "#${ACC}",
    "--asyar-brand-hover": "#${ACC}",
    "--asyar-brand-muted": "rgba($AR, $AG, $AB, 0.15)",
    "--asyar-brand-subtle": "rgba($AR, $AG, $AB, 0.08)",
    "--scrollbar-thumb": "#${S_STROKE}"
  }
}
EOF
fi

# ── gsettings — live nudge for libadwaita/GTK + cursor ──
if command -v gsettings >/dev/null 2>&1; then
    gsettings set org.gnome.desktop.interface color-scheme "$CS"        2>/dev/null || true
    gsettings set org.gnome.desktop.interface gtk-theme    "$GTK_THEME" 2>/dev/null || true
    gsettings set org.gnome.desktop.interface icon-theme   "$ICONS"     2>/dev/null || true
    gsettings set org.gnome.desktop.interface cursor-theme "$CURSOR"    2>/dev/null || true
    gsettings set org.gnome.desktop.interface cursor-size  "$CURSOR_SIZE" 2>/dev/null || true
    gsettings set org.gnome.desktop.interface font-name    "Geist 11"  2>/dev/null || true
    gsettings set org.gnome.desktop.interface document-font-name "Geist 11" 2>/dev/null || true
    # no close/min/max buttons in headerbars — Hyprland has no titlebars and
    # windows close via Super+Q; GTK3 reads gtk-decoration-layout from
    # settings.ini, GTK4/libadwaita follows this key
    gsettings set org.gnome.desktop.wm.preferences button-layout ':' 2>/dev/null || true
fi
# the live pointer — Hyprland's own and XWayland's; GTK follows gsettings
# above. Only inside a session (phase 60 runs this without one).
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && command -v hyprctl >/dev/null 2>&1; then
    hyprctl setcursor "$CURSOR" "$CURSOR_SIZE" >/dev/null 2>&1 || true
    # apps the session starts from now on (systemd / D-Bus activation): the
    # theme is "default" = ~/.icons/default above, which follows the choice;
    # the SIZE has to be the number itself (start-hyprland.sh, 0.43)
    systemctl --user set-environment XCURSOR_THEME=default XCURSOR_SIZE="$CURSOR_SIZE" HYPRCURSOR_SIZE="$CURSOR_SIZE" >/dev/null 2>&1 || true
    dbus-update-activation-environment XCURSOR_THEME=default XCURSOR_SIZE="$CURSOR_SIZE" HYPRCURSOR_SIZE="$CURSOR_SIZE" >/dev/null 2>&1 || true
fi

# the click effect: two small themes drawn from this pointer, which the shell
# switches between while a button is down (PointerClick.qml). Half a second when
# the pointer is new, nothing otherwise; in the background, nobody waits for it.
EC="$(dirname "$(readlink -f "$0")")/../../../bin/ewe-cursor"
[ -x "$EC" ] || EC="$(command -v ewe-cursor 2>/dev/null)"
[ -n "$EC" ] && ( "$EC" build --theme "$CURSOR" --size "$CURSOR_SIZE" >/dev/null 2>&1 </dev/null & )

# ── Qt (qt6ct + qt5ct) — the scheme's Fusion palette for any stray Qt app ──
# First-party apps are GTK; this keeps a Qt app you install (and the Quickshell
# shell's own Qt dialogs) on the scheme's palette, dark or light. Style = Fusion
# (QT_QPA_PLATFORMTHEME=qt6ct is set in start-hyprland.sh).
COLORS="$CFG/qt6ct/colors"
mkdir -p "$COLORS"
# QPalette role order: WindowText Button Light Midlight Dark Mid Text BrightText
# ButtonText Base Window Shadow Highlight HighlightedText Link LinkVisited
# AlternateBase NoRole ToolTipBase ToolTipText PlaceholderText — every value
# a token, so a scheme (or a light one) reaches Qt apps too (was a frozen
# grey palette with only the accent substituted).
Q_FG="$(tok text-primary faf9f6)"; Q_FG3="$(tok text-muted a8a49d)"; Q_DIS="$(tok text-disabled 5d5a55)"
Q_BTN="$(tok surface-raised 151411)"; Q_LIGHT="$(tok surface-hover 2c2a26)"; Q_MIDL="$(tok surface-raised 151411)"
Q_DARK="$(tok surface-sunken 020202)"; Q_MID="$(tok surface-base 0b0a08)"; Q_BASE="$(tok surface-base 0b0a08)"
Q_WIN="$(tok surface-base 0b0a08)"; Q_SHADOW="$(tok surface-sunken 020202)"; Q_ALT="$(tok surface-hover 2c2a26)"
Q_LINKV="$(tok accent-text f8c23a)"; Q_ACC_FG="${ACC_FG}"
cat > "$COLORS/ewe-dark.conf" <<EOF
[ColorScheme]
active_colors=#ff${Q_FG}, #ff${Q_BTN}, #ff${Q_LIGHT}, #ff${Q_MIDL}, #ff${Q_DARK}, #ff${Q_MID}, #ff${Q_FG}, #ff${Q_FG}, #ff${Q_FG}, #ff${Q_BASE}, #ff${Q_WIN}, #ff${Q_SHADOW}, #ff${ACC}, #ff${Q_ACC_FG}, #ff${ACC}, #ff${Q_LINKV}, #ff${Q_ALT}, #ff${Q_BTN}, #ff${Q_MIDL}, #ff${Q_FG}, #ff${Q_FG3}
inactive_colors=#ff${Q_FG}, #ff${Q_BTN}, #ff${Q_LIGHT}, #ff${Q_MIDL}, #ff${Q_DARK}, #ff${Q_MID}, #ff${Q_FG}, #ff${Q_FG}, #ff${Q_FG}, #ff${Q_BASE}, #ff${Q_WIN}, #ff${Q_SHADOW}, #ff${Q_LIGHT}, #ff${Q_FG}, #ff${ACC}, #ff${Q_LINKV}, #ff${Q_ALT}, #ff${Q_BTN}, #ff${Q_MIDL}, #ff${Q_FG}, #ff${Q_FG3}
disabled_colors=#ff${Q_DIS}, #ff${Q_BTN}, #ff${Q_LIGHT}, #ff${Q_MIDL}, #ff${Q_DARK}, #ff${Q_MID}, #ff${Q_DIS}, #ff${Q_FG}, #ff${Q_DIS}, #ff${Q_BASE}, #ff${Q_WIN}, #ff${Q_SHADOW}, #ff${Q_LIGHT}, #ff${Q_FG3}, #ff${ACC}, #ff${Q_LINKV}, #ff${Q_ALT}, #ff${Q_BTN}, #ff${Q_MIDL}, #ff${Q_DIS}, #ff${Q_DIS}
EOF
SCHEME="$COLORS/ewe-dark.conf"
# migrate: drop the pre-rename scheme files (and the deleted light scheme) so
# qt6ct never lists a stale entry
rm -f "$COLORS/hyprshell-dark.conf" "$COLORS/hyprshell-light.conf" "$COLORS/ewe-light.conf" 2>/dev/null
# standard_dialogs=xdgdesktopportal: a Qt app's Open/Save goes through the
# portal, so it gets ewe's file picker like every other app (RFC-011). qt6ct
# loads Qt's own xdgdesktopportal theme for the dialogs only; without that
# plugin (qt5) it falls back to Qt's dialog.
for q in qt6ct qt5ct; do
    mkdir -p "$CFG/$q"
    cat > "$CFG/$q/$q.conf" <<EOF
[Appearance]
custom_palette=true
color_scheme_path=$SCHEME
icon_theme=$ICONS
standard_dialogs=xdgdesktopportal
style=Fusion
EOF
done

# ── KDE / KF6 fallback — kdeglobals (only matters if you add a KDE app) ──
# We ship no KDE apps, but writing this keeps any KColorScheme-aware app you install
# later on the scheme's palette (incl. its item views), dark or light.
# Accent = Selection + Decoration*.
C_WIN="$(tokrgb surface-base 0b0a08)";   C_WINA="$(tokrgb surface-raised 151411)"
C_VIEW="$(tokrgb surface-base 0b0a08)";  C_VIEWA="$(tokrgb surface-base 0b0a08)"
C_BTN="$(tokrgb surface-raised 151411)";   C_FG="$(tokrgb text-primary faf9f6)"
C_FGI="$(tokrgb text-muted a8a49d)";   C_TIP="$(tokrgb surface-raised 151411)"
C_VIS="$(tokrgb accent-text f8c23a)"
A="$AR,$AG,$AB"
_cgroup() {  # $1 bg  $2 bgAlt
    cat <<EOF
BackgroundNormal=$1
BackgroundAlternate=$2
ForegroundNormal=$C_FG
ForegroundInactive=$C_FGI
ForegroundActive=$A
ForegroundLink=$A
ForegroundVisited=$C_VIS
ForegroundNegative=218,68,83
ForegroundNeutral=246,116,0
ForegroundPositive=39,174,96
DecorationFocus=$A
DecorationHover=$A
EOF
}
{
    echo "[General]";  echo "ColorScheme=Ewe"; echo
    echo "[KDE]";      echo "widgetStyle=Fusion";    echo
    echo "[Icons]";    echo "Theme=$ICONS";          echo
    echo "[Colors:Window]";        _cgroup "$C_WIN"  "$C_WINA";  echo
    echo "[Colors:View]";          _cgroup "$C_VIEW" "$C_VIEWA"; echo
    echo "[Colors:Button]";        _cgroup "$C_BTN"  "$C_WINA";  echo
    echo "[Colors:Tooltip]";       _cgroup "$C_TIP"  "$C_TIP";   echo
    echo "[Colors:Complementary]"; _cgroup "$C_VIEW" "$C_VIEWA"; echo
    echo "[Colors:Selection]"
    echo "BackgroundNormal=$A"; echo "BackgroundAlternate=$A"
    echo "ForegroundNormal=255,255,255"; echo "ForegroundInactive=220,220,220"
    echo "ForegroundActive=255,255,255"; echo "ForegroundLink=255,255,255"
    echo "ForegroundVisited=235,235,235"; echo "ForegroundNegative=255,255,255"
    echo "ForegroundNeutral=255,255,255"; echo "ForegroundPositive=255,255,255"
    echo "DecorationFocus=$A"; echo "DecorationHover=$A"
} > "$CFG/kdeglobals"

# ── live update: nudge any already-running KDE app to re-read kdeglobals ──
# Legacy KGlobalSettings signal; a harmless no-op when no KDE app is listening.
if command -v dbus-send >/dev/null 2>&1; then
    dbus-send --session --type=signal /KGlobalSettings org.kde.KGlobalSettings.notifyChange int32 0 int32 0 2>/dev/null || true
fi

# ── live update: Hyprland's window-group chrome (tab strip + group borders) ──
# The groupbar is the one piece of Hyprland-drawn chrome that follows the accent
# AND the flock/blacksheep surfaces, so it has to be re-applied here rather than
# waiting for a config reload. We do NOT restate the palette in shell: busting
# the two module caches and re-require'ing group-theme.lua re-reads
# user-theme.json through colors.lua and re-applies exactly the same Lua the
# config runs at startup — one definition, two callers.
# No-op off Hyprland, on a non-Lua config, or before the dotfiles are linked.
if command -v hyprctl >/dev/null 2>&1 && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    hyprctl eval 'package.loaded["colors"]=nil package.loaded["group-theme"]=nil require("group-theme")' >/dev/null 2>&1 || true
fi

# ── mpv: surface behind letterboxing + the uosc controller in our palette ────
MPVDIR="$CFG/mpv"
mkdir -p "$MPVDIR/script-opts"
{ echo "# Generated by ewe (colorscheme.sh) — do not edit; theme via Settings."
  echo "background-color=\"#${S_BG}\""
} > "$MPVDIR/theme.conf"
{ echo "# Generated by ewe (colorscheme.sh) — do not edit; theme via Settings."
  # uosc 5.x: one comma-joined color option
  echo "color=foreground=${ACC},foreground_text=${ACC_FG},background=${S_BG},background_text=${S_FG}"
  echo "font=Geist"
} > "$MPVDIR/script-opts/uosc.conf"

# ── Helium, when a machine still has it: chrome surface + vertical tabs ─────
# Web (the DE browser; the Electron ewe Browser before it replaced Helium)
# reads theme-tokens.json itself and needs no hook; this one only runs while Helium is installed, so a
# machine without it never grows a Helium profile. A light scheme hands Helium
# its surfaces (it has no token reader of its own).
HT="$(dirname "$0")/helium-theme.sh"
if [ -x "$HT" ] && command -v helium-browser >/dev/null 2>&1; then
    if [ "$VARIANT" = "light" ]; then
        HELIUM_BG="$S_BG" HELIUM_TOOL="$S_PANEL" HELIUM_ELEV="$S_HOVER" \
            HELIUM_FG="$S_FG" HELIUM_DIM="$S_FG_DIM" "$HT" light "$ACC" || true
    else
        "$HT" "${STYLE:-flock}" "$ACC" || true
    fi
fi

# ── fcitx5 (typing in other languages), when installed: the candidate window
# from the same tokens (fcitx5-theme.sh reads theme-tokens.json itself, so the
# variant and the accent follow with nothing passed). A machine without fcitx5
# never grows its config.
FT="$(dirname "$0")/fcitx5-theme.sh"
if [ -f "$FT" ] && command -v fcitx5 >/dev/null 2>&1; then
    bash "$FT" || true
fi

exit 0
