#!/usr/bin/env bash
# refresh.sh — put ewe's boot splash in place, and in the initramfs.
#
#   refresh.sh                          the pacman hook (91-ewe-splash.hook): an
#       upgraded machine gets the payload's splash. Only where ewe's theme is
#       already installed (phase 35 or the ISO put it there), only when a file
#       differs, and the initramfs only when ewe is the theme in use.
#   refresh.sh --files-only SRC DST     the files alone (phase 35, the ISO):
#       the caller builds the initramfs itself.
#
# Without this a machine kept the splash of the day it was installed for ever.
# Never fails the transaction: a missing piece says so and exits 0.
set -u
stock=/usr/share/plymouth/themes/spinner

files() {   # SRC DST — 0 when something was written
    local src="$1" dst="$2" f n moved=1
    install -d "$dst" || return 1
    # what an older ewe left: the sheep's watermark and the stock spinner's frames
    for f in "$dst"/watermark.png "$dst"/animation-*.png "$dst"/throbber-*.png; do
        [ -e "$f" ] || continue
        n="${f##*/}"
        [ -e "$src/$n" ] || { rm -f "$f"; moved=0; }
    done
    # the password box: everything stock that is not an animation
    for f in "$stock"/*.png; do
        [ -e "$f" ] || continue
        n="${f##*/}"
        case "$n" in animation-*|throbber-*|watermark.png) continue ;; esac
        [ -e "$dst/$n" ] || { install -m 644 "$f" "$dst/$n"; moved=0; }
    done
    for f in "$src"/*.png "$src"/ewe.plymouth; do
        [ -e "$f" ] || continue
        n="${f##*/}"
        cmp -s "$f" "$dst/$n" || { install -m 644 "$f" "$dst/$n"; moved=0; }
    done
    return $moved
}

if [ "${1:-}" = "--files-only" ]; then
    files "$2" "$3" || true
    exit 0
fi

src="${EWE_SPLASH_SRC:-/usr/share/ewe/system/plymouth/ewe}"
dst="${EWE_SPLASH_DST:-/usr/share/plymouth/themes/ewe}"
[ -f "$dst/ewe.plymouth" ] && [ -f "$src/ewe.plymouth" ] || exit 0
files "$src" "$dst" || exit 0
command -v plymouth-set-default-theme >/dev/null 2>&1 || exit 0
[ "$(plymouth-set-default-theme 2>/dev/null)" = ewe ] || exit 0
echo ":: ewe: a new boot splash — rebuilding the initramfs"
plymouth-set-default-theme -R ewe >/dev/null 2>&1 \
    || echo ":: ewe: that failed; the old splash stays. Run: sudo plymouth-set-default-theme -R ewe"
exit 0
