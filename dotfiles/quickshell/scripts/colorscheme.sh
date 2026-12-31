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
#   • Cursor                 (Mocu or ewe's own, forced everywhere so it never flips per-toolkit)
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
# the accent → 6 lowercase hex + decimal R,G,B. The token file's own comes
# first: it is the one the shell, the apps and the window borders wear, and a
# scheme can carry its own. $2 — what the caller believes the accent is — is
# only for a machine without a token file: the shell asks for this script at
# start-up, before it has read the tokens, and handed over the last picked
# accent instead of the scheme's, so kitty, Zed and GTK wore a colour that is
# nowhere in the scheme (2026-12-31). Neither: ewellow, the design system's
# default (bin/ewe-theme DEFAULTS).
ACC="$(tok accent "" | tr 'A-F' 'a-f')"
[ -n "$ACC" ] || ACC="$(printf '%s' "${2:-}" | tr -dc 'a-fA-F0-9' | tr 'A-F' 'a-f')"
if [ "${#ACC}" -ge 6 ]; then ACC="${ACC: -6}"; else ACC="eeb407"; fi
AR=$((16#${ACC:0:2})); AG=$((16#${ACC:2:2})); AB=$((16#${ACC:4:2}))

# The pointer's ink: white reads best on dark, black on light. Which theme draws
# it is decided further down ([desktop.cursor]).
INK="White"; CURSOR_SIZE=24

GTK_THEME="adw-gtk3-dark"; PREFER_DARK=1; CS="prefer-dark"; ICONS="Papirus-Dark"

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
# the roles every toolkit below shares, straight from the tokens in the dark
# and in the light: no colour in this file is anybody's but the scheme's. The
# hex beside each is Ewe Dark's own value, for a machine without a token file.
S_FG2="$(tok text-secondary d5d2cb)"; S_DIS="$(tok text-disabled 5d5a55)"
S_PRESS="$(tok surface-pressed 423f3a)"; S_SEL="$(tok accent-subtle 352206)"
S_ACT="$(tok accent-text f8c23a)"; S_FOCUS="$(tok focus-ring f8c23a)"
S_DANGER="$(tok danger ffa196)"; S_WARN="$(tok warning f9a870)"
S_OK="$(tok success 69d6aa)"; S_INFO="$(tok info 76c7ff)"
ZED_APPEARANCE="dark"
if [ "$VARIANT" = "light" ]; then
    GTK_THEME="adw-gtk3"; PREFER_DARK=0; CS="prefer-light"; ICONS="Papirus-Light"
    INK="Black"
    ZED_APPEARANCE="light"
fi
# ── the scheme's palette for text on a ground: the terminal's sixteen colours
# (Tinted Theming's Base24 mapping) and the code colours. kitty and Zed read
# the SAME variables, so a command looks alike in both. A scheme without the
# bright half (Base16) repeats the normal one.
base() { tok "base$1" "$2"; }
A0="$(base 00 "$S_BG")";   A8="$(base 03 5d5a55)"
A1="$(base 08 ffa196)";    A9="$(base 12 "$A1")"
A2="$(base 0B 69d6aa)";    A10="$(base 14 "$A2")"
A3="$(base 0A eeb407)";    A11="$(base 13 "$A3")"
A4="$(base 0D 76c7ff)";    A12="$(base 16 "$A4")"
A5="$(base 0E e0a4ee)";    A13="$(base 17 "$A5")"
A6="$(base 0C 64d1d7)";    A14="$(base 15 "$A6")"
A7="$(base 05 faf9f6)";    A15="$(base 07 fefdfc)"
B_DIM="$(base 04 a8a49d)"; B_NUM="$(base 09 f9a870)"
if [ "$VARIANT" = "light" ]; then
    # on a light ground the plain yellow is too pale to read (1.7:1 on Ewe
    # Light); its darker half is the same hue. And "bright white" is the
    # ground itself in Ewe Light's palette, so it is the ink there — a scheme
    # whose base07 is dark (Solarized Light) keeps its own.
    A3="$A11"
    [ $(( (16#${A15:0:2} * 299 + 16#${A15:2:2} * 587 + 16#${A15:4:2} * 114) / 1000 )) -gt 140 ] && A15="$A7"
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
# user-theme.json (ewe-conf THEME_MAP): a theme (mocu | delta-sight |
# facet-spine), a size in px and a colour, auto | white | black. auto is the
# line above — white on a dark scheme, black on a light one. Only sizes every
# theme draws (24 36 48 60 72 96), so the pointer is never scaled and blurry.
# start-hyprland.sh reads the result back from gtk-3.0/settings.ini at login,
# so this is the one place it is decided.
UT="$CFG/quickshell/user-theme.json"
_cs="$(sed -n 's/.*"cursorSize": *\([0-9][0-9]*\).*/\1/p' "$UT" 2>/dev/null | head -n1)"
case "$_cs" in 24|36|48|60|72|96) CURSOR_SIZE="$_cs" ;; esac
_cc="$(sed -n 's/.*"cursorColor": *"\([a-z]*\)".*/\1/p' "$UT" 2>/dev/null | head -n1)"
case "$_cc" in
    white) INK="White" ;;
    black) INK="Black" ;;
esac
CURSOR="Mocu-$INK-Right"
# ewe's own two are a package (ewe-cursor-theme). ewe.conf syncs, so a computer
# without it can be asked for one: it keeps Mocu, never a name nobody has.
_ct="$(sed -n 's/.*"cursorTheme": *"\([a-z-]*\)".*/\1/p' "$UT" 2>/dev/null | head -n1)"
case "$_ct" in
    delta-sight) _ct="Ewe-$INK" ;;
    facet-spine) _ct="Ewe-Facet-$INK" ;;
    *) _ct="" ;;
esac
if [ -n "$_ct" ]; then
    for _d in "${EWE_CURSOR_BASE:-/usr/share/icons}" "${XDG_DATA_HOME:-$HOME/.local/share}/icons" "$HOME/.icons"; do
        [ -e "$_d/$_ct/cursors/left_ptr" ] && { CURSOR="$_ct"; break; }
    done
fi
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
#    gtk.css, so GTK apps' selections follow the shell accent instead of
#    staying stock blue. Managed file: rewritten on every scheme apply. ──
# The ink on it is the token on-accent: black or white, whichever reads.
ACC_FG="$S_FG_INV"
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

# ── kitty — every colour it can draw, in flock.conf (included at the end of
#    kitty.conf, so it wins over the fallbacks there): the scheme's sixteen,
#    the chrome from the tokens. SIGUSR1 makes every running kitty re-read
#    its config live; the prompt and the shell's own colours are ANSI names
#    (oh-my-posh, fzf, bat), so they follow without a word. ──
mkdir -p "$CFG/kitty"
cat > "$CFG/kitty/flock.conf" <<EOF
# GENERATED by colorscheme.sh — the active scheme's colours (edits are overwritten)
background            #${S_BG}
foreground            #${A7}
cursor                #${ACC}
cursor_text_color     #${ACC_FG}
url_color             #${S_ACT}
selection_background  #${S_SEL}
selection_foreground  #${S_FG}
tab_bar_background      #${S_BG}
active_tab_background   #${ACC}
active_tab_foreground   #${ACC_FG}
inactive_tab_background #${S_PANEL}
inactive_tab_foreground #${S_FG_DIM}
active_border_color     #${ACC}
inactive_border_color   #${S_STROKE}
bell_border_color       #${S_WARN}
mark1_background #${A4}
mark1_foreground #${S_BG}
mark2_background #${A5}
mark2_foreground #${S_BG}
mark3_background #${A6}
mark3_foreground #${S_BG}
color0  #${A0}
color1  #${A1}
color2  #${A2}
color3  #${A3}
color4  #${A4}
color5  #${A5}
color6  #${A6}
color7  #${A7}
color8  #${A8}
color9  #${A9}
color10 #${A10}
color11 #${A11}
color12 #${A12}
color13 #${A13}
color14 #${A14}
color15 #${A15}
EOF
pkill -USR1 -x kitty 2>/dev/null || true

# ── zathura — only where it is still installed (Viewer replaced it in 0.44);
#    zathurarc includes this file ──
if command -v zathura >/dev/null 2>&1; then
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
fi

# ── Zed (the editor) — the theme "ewe" that dotfiles/zed/settings.json names.
#    EVERY key Zed knows is written: a key left out is filled in from Zed's own
#    One Dark, a colour from nobody's scheme. Until 0.61 the syntax was
#    Gruvbox on every dark scheme (owner, 2026-12-31: "we shouldn't be
#    creating new colors"). The code wears the scheme's palette by Base24's
#    own rule (0E keywords, 0B strings, 0D functions, 0A types, 09 numbers and
#    constants, 0C operators and escapes, 08 tags), the chrome the tokens, the
#    terminal the same sixteen as kitty. An 8-digit value is one of those
#    colours with an opacity, never another colour. Zed watches its themes
#    folder, so an open window changes with the next write. ──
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
        "accents": ["#${A4}", "#${A5}", "#${A6}", "#${A2}", "#${A3}", "#${B_NUM}", "#${A1}"],
        "background": "#${S_PANEL}",
        "surface.background": "#${S_PANEL}",
        "elevated_surface.background": "#${S_FRAME}",
        "border": "#${S_STROKE}",
        "border.variant": "#${S_STROKE}",
        "border.focused": "#${S_FOCUS}",
        "border.selected": "#${ACC}",
        "border.transparent": "#${S_BG}00",
        "border.disabled": "#${S_STROKE}",
        "element.background": "#${S_ELEV}",
        "element.hover": "#${S_HOVER}",
        "element.active": "#${S_PRESS}",
        "element.selected": "#${S_SEL}",
        "element.disabled": "#${S_ELEV}",
        "element.selection_background": "#${S_SEL}",
        "ghost_element.background": "#${S_BG}00",
        "ghost_element.hover": "#${S_HOVER}",
        "ghost_element.active": "#${S_PRESS}",
        "ghost_element.selected": "#${S_SEL}",
        "ghost_element.disabled": "#${S_BG}00",
        "drop_target.background": "#${ACC}33",
        "drop_target.border": "#${ACC}",
        "text": "#${S_FG}",
        "text.muted": "#${S_FG_DIM}",
        "text.placeholder": "#${S_DIS}",
        "text.disabled": "#${S_DIS}",
        "text.accent": "#${S_ACT}",
        "icon": "#${S_FG}",
        "icon.muted": "#${S_FG_DIM}",
        "icon.disabled": "#${S_DIS}",
        "icon.placeholder": "#${S_DIS}",
        "icon.accent": "#${S_ACT}",
        "debugger.accent": "#${S_DANGER}",
        "status_bar.background": "#${S_PANEL}",
        "title_bar.background": "#${S_PANEL}",
        "title_bar.inactive_background": "#${S_PANEL}",
        "toolbar.background": "#${S_BG}",
        "tab_bar.background": "#${S_PANEL}",
        "tab.active_background": "#${S_BG}",
        "tab.inactive_background": "#${S_PANEL}",
        "panel.background": "#${S_PANEL}",
        "panel.focused_border": "#${S_FOCUS}",
        "panel.indent_guide": "#${S_STROKE}",
        "panel.indent_guide_hover": "#${S_FG_DIM}",
        "panel.indent_guide_active": "#${S_FG_DIM}",
        "panel.overlay_background": "#${S_PANEL}",
        "panel.overlay_hover": "#${S_HOVER}",
        "pane.focused_border": "#${S_FOCUS}",
        "pane_group.border": "#${S_STROKE}",
        "scrollbar.thumb.background": "#${S_FG_DIM}40",
        "scrollbar.thumb.hover_background": "#${S_FG_DIM}73",
        "scrollbar.thumb.active_background": "#${S_FG_DIM}99",
        "scrollbar.thumb.border": "#${S_BG}00",
        "scrollbar.track.background": "#${S_BG}",
        "scrollbar.track.border": "#${S_BG}00",
        "minimap.thumb.background": "#${S_FG_DIM}26",
        "minimap.thumb.hover_background": "#${S_FG_DIM}40",
        "minimap.thumb.active_background": "#${S_FG_DIM}59",
        "minimap.thumb.border": "#${S_BG}00",
        "editor.background": "#${S_BG}",
        "editor.foreground": "#${A7}",
        "editor.gutter.background": "#${S_BG}",
        "editor.subheader.background": "#${S_PANEL}",
        "editor.active_line.background": "#${S_ELEV}",
        "editor.highlighted_line.background": "#${S_SEL}",
        "editor.debugger_active_line.background": "#${S_WARN}26",
        "editor.line_number": "#${S_DIS}",
        "editor.active_line_number": "#${S_FG}",
        "editor.hover_line_number": "#${S_FG_DIM}",
        "editor.invisible": "#${S_DIS}",
        "editor.wrap_guide": "#${S_STROKE}",
        "editor.active_wrap_guide": "#${S_FG_DIM}",
        "editor.indent_guide": "#${S_STROKE}",
        "editor.indent_guide_active": "#${S_FG_DIM}",
        "editor.document_highlight.read_background": "#${A4}26",
        "editor.document_highlight.write_background": "#${A3}26",
        "editor.document_highlight.bracket_background": "#${A4}40",
        "search.match_background": "#${S_ACT}40",
        "search.active_match_background": "#${S_ACT}73",
        "link_text.hover": "#${S_ACT}",
        "terminal.background": "#${S_BG}",
        "terminal.foreground": "#${A7}",
        "terminal.ansi.background": "#${S_BG}",
        "terminal.bright_foreground": "#${A15}",
        "terminal.dim_foreground": "#${B_DIM}",
        "terminal.ansi.black": "#${A0}",
        "terminal.ansi.bright_black": "#${A8}",
        "terminal.ansi.dim_black": "#${A0}b3",
        "terminal.ansi.red": "#${A1}",
        "terminal.ansi.bright_red": "#${A9}",
        "terminal.ansi.dim_red": "#${A1}b3",
        "terminal.ansi.green": "#${A2}",
        "terminal.ansi.bright_green": "#${A10}",
        "terminal.ansi.dim_green": "#${A2}b3",
        "terminal.ansi.yellow": "#${A3}",
        "terminal.ansi.bright_yellow": "#${A11}",
        "terminal.ansi.dim_yellow": "#${A3}b3",
        "terminal.ansi.blue": "#${A4}",
        "terminal.ansi.bright_blue": "#${A12}",
        "terminal.ansi.dim_blue": "#${A4}b3",
        "terminal.ansi.magenta": "#${A5}",
        "terminal.ansi.bright_magenta": "#${A13}",
        "terminal.ansi.dim_magenta": "#${A5}b3",
        "terminal.ansi.cyan": "#${A6}",
        "terminal.ansi.bright_cyan": "#${A14}",
        "terminal.ansi.dim_cyan": "#${A6}b3",
        "terminal.ansi.white": "#${A7}",
        "terminal.ansi.bright_white": "#${A15}",
        "terminal.ansi.dim_white": "#${A7}b3",
        "version_control.added": "#${S_OK}",
        "version_control.modified": "#${S_WARN}",
        "version_control.deleted": "#${S_DANGER}",
        "version_control.renamed": "#${S_INFO}",
        "version_control.conflict": "#${A5}",
        "version_control.ignored": "#${S_DIS}",
        "version_control.word_added": "#${S_OK}40",
        "version_control.word_deleted": "#${S_DANGER}40",
        "version_control.conflict_marker.ours": "#${S_OK}26",
        "version_control.conflict_marker.theirs": "#${S_INFO}26",
        "conflict": "#${A5}",
        "conflict.background": "#${A5}26",
        "conflict.border": "#${A5}59",
        "created": "#${S_OK}",
        "created.background": "#${S_OK}26",
        "created.border": "#${S_OK}59",
        "deleted": "#${S_DANGER}",
        "deleted.background": "#${S_DANGER}26",
        "deleted.border": "#${S_DANGER}59",
        "error": "#${S_DANGER}",
        "error.background": "#${S_DANGER}26",
        "error.border": "#${S_DANGER}59",
        "hidden": "#${S_DIS}",
        "hidden.background": "#${S_DIS}26",
        "hidden.border": "#${S_DIS}59",
        "hint": "#${S_INFO}",
        "hint.background": "#${S_INFO}26",
        "hint.border": "#${S_INFO}59",
        "ignored": "#${S_DIS}",
        "ignored.background": "#${S_DIS}26",
        "ignored.border": "#${S_DIS}59",
        "info": "#${S_INFO}",
        "info.background": "#${S_INFO}26",
        "info.border": "#${S_INFO}59",
        "modified": "#${S_WARN}",
        "modified.background": "#${S_WARN}26",
        "modified.border": "#${S_WARN}59",
        "predictive": "#${S_DIS}",
        "predictive.background": "#${S_DIS}26",
        "predictive.border": "#${S_DIS}59",
        "renamed": "#${S_INFO}",
        "renamed.background": "#${S_INFO}26",
        "renamed.border": "#${S_INFO}59",
        "success": "#${S_OK}",
        "success.background": "#${S_OK}26",
        "success.border": "#${S_OK}59",
        "unreachable": "#${S_DIS}",
        "unreachable.background": "#${S_DIS}26",
        "unreachable.border": "#${S_DIS}59",
        "warning": "#${S_WARN}",
        "warning.background": "#${S_WARN}26",
        "warning.border": "#${S_WARN}59",
        "players": [
          { "cursor": "#${ACC}", "selection": "#${S_SEL}", "background": "#${ACC}" },
          { "cursor": "#${A4}", "selection": "#${A4}40", "background": "#${A4}" },
          { "cursor": "#${A5}", "selection": "#${A5}40", "background": "#${A5}" },
          { "cursor": "#${A6}", "selection": "#${A6}40", "background": "#${A6}" },
          { "cursor": "#${A2}", "selection": "#${A2}40", "background": "#${A2}" },
          { "cursor": "#${B_NUM}", "selection": "#${B_NUM}40", "background": "#${B_NUM}" },
          { "cursor": "#${A3}", "selection": "#${A3}40", "background": "#${A3}" },
          { "cursor": "#${A1}", "selection": "#${A1}40", "background": "#${A1}" }
        ],
        "syntax": {
          "attribute": { "color": "#${B_NUM}" },
          "boolean": { "color": "#${B_NUM}" },
          "comment": { "color": "#${B_DIM}", "font_style": "italic" },
          "comment.doc": { "color": "#${B_DIM}", "font_style": "italic" },
          "constant": { "color": "#${B_NUM}" },
          "constant.builtin": { "color": "#${B_NUM}" },
          "constructor": { "color": "#${A3}" },
          "embedded": { "color": "#${A7}" },
          "emphasis": { "color": "#${A7}", "font_style": "italic" },
          "emphasis.strong": { "color": "#${A7}", "font_weight": 700 },
          "enum": { "color": "#${A3}" },
          "function": { "color": "#${A4}" },
          "function.builtin": { "color": "#${A6}" },
          "hint": { "color": "#${B_DIM}" },
          "keyword": { "color": "#${A5}" },
          "label": { "color": "#${A4}" },
          "link_text": { "color": "#${A4}" },
          "link_uri": { "color": "#${A6}" },
          "namespace": { "color": "#${A3}" },
          "number": { "color": "#${B_NUM}" },
          "operator": { "color": "#${A6}" },
          "predictive": { "color": "#${S_DIS}", "font_style": "italic" },
          "preproc": { "color": "#${A5}" },
          "primary": { "color": "#${A7}" },
          "property": { "color": "#${A6}" },
          "punctuation": { "color": "#${B_DIM}" },
          "punctuation.bracket": { "color": "#${B_DIM}" },
          "punctuation.delimiter": { "color": "#${B_DIM}" },
          "punctuation.list_marker": { "color": "#${A1}" },
          "punctuation.markup": { "color": "#${A1}" },
          "punctuation.special": { "color": "#${A6}" },
          "selector": { "color": "#${A3}" },
          "selector.pseudo": { "color": "#${A6}" },
          "string": { "color": "#${A2}" },
          "string.escape": { "color": "#${A6}" },
          "string.regex": { "color": "#${A6}" },
          "string.special": { "color": "#${A6}" },
          "string.special.symbol": { "color": "#${A6}" },
          "tag": { "color": "#${A1}" },
          "text.literal": { "color": "#${A2}" },
          "title": { "color": "#${A4}", "font_weight": 700 },
          "type": { "color": "#${A3}" },
          "type.builtin": { "color": "#${A3}" },
          "variable": { "color": "#${A7}" },
          "variable.parameter": { "color": "#${A7}" },
          "variable.special": { "color": "#${A1}" },
          "variant": { "color": "#${B_NUM}" },
          "diff.plus": { "color": "#${S_OK}" },
          "diff.minus": { "color": "#${S_DANGER}" }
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
C_NEG="$(tokrgb danger ffa196)"; C_NEU="$(tokrgb warning f9a870)"; C_POS="$(tokrgb success 69d6aa)"
C_INK="$(tokrgb on-accent 020202)"   # on the accent fill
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
ForegroundNegative=$C_NEG
ForegroundNeutral=$C_NEU
ForegroundPositive=$C_POS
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
    for _k in Normal Inactive Active Link Visited Negative Neutral Positive; do echo "Foreground$_k=$C_INK"; done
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
