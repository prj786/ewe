#!/bin/sh
# ewe quiet laptop power — the one place that puts the root half in place,
# enables it, or takes it away (docs/POWER-LIMITS.md), so the package's
# scriptlets, phase 30 and `uninstall.sh --purge` never drift apart. Run as
# root.
#
#   apply.sh            put the files in place where the package did not
#                       (an install.sh machine), then enable the service ONCE
#                       on a supported laptop, or restart a running one so it
#                       runs the new helper
#   apply.sh --upgrade  the same on a computer that already ran ewe (the
#                       package's post_upgrade; phase 30 when ewe.conf exists):
#                       the first time the feature arrives it is recorded OFF
#                       (/var/lib/ewe-power/mode) — the owner's decision
#                       (2026-12-13): on by default for NEW installs only; an
#                       existing install keeps the firmware's limits until its
#                       person turns it on (Settings → Power, `ewe-power set auto`)
#   apply.sh --remove   stop it (the firmware's values come back), disable it,
#                       delete the files this script installed
#
# Two homes, never both:
#   package     /usr/lib/ewe/ewe-power-helper, /usr/lib/systemd/system/
#               ewe-power{,-set@}.service + thermald.service.d/50-ewe-power.conf,
#               /usr/share/polkit-1/rules.d/70-ewe-power.rules (PKGBUILD)
#   install.sh  /usr/local/lib/ewe/ewe-power-helper, the same units in
#               /etc/systemd/system (pointed at /usr/local), the rule in
#               /etc/polkit-1/rules.d
# When the package's helper is there, this script's own copies are removed
# (they would shadow the package's units).
#
# Ours = carries the marker line "# ewe: managed copy, removed on upgrade"
# ("//" in the polkit rule), which every install.sh copy gets. Only a file
# with that line is ever refreshed or removed: an admin's own file of the
# same name (`systemctl edit --full`, a tightened polkit rule) never has it,
# and deleting the line from a copy makes it the admin's.
#
# "Once": /var/lib/ewe-power/enabled-once — an admin who disables the service
# later is not overruled by the next upgrade. Prints one ":: ewe:" line per
# change, always exits 0 (a package scriptlet must never fail an upgrade).
# Tests: EWE_POWER_ROOT=<dir> prefixes every path, EWE_POWER_NO_LIVE=1 skips
# systemctl, EWE_POWER_CHECK=<cmd> replaces `ewe-power-helper check`.

SRC="$(cd "$(dirname "$0")" && pwd)"
R="${EWE_POWER_ROOT:-}"
LIVE=1
[ "${EWE_POWER_NO_LIVE:-0}" = 1 ] && LIVE=0
REMOVE=0
UPGRADE=0
case "${1:-}" in
    --remove) REMOVE=1 ;;
    --upgrade) UPGRADE=1 ;;
esac

PKG_HELPER="$R/usr/lib/ewe/ewe-power-helper"
LOC_HELPER="$R/usr/local/lib/ewe/ewe-power-helper"
LOC_UNITS="$R/etc/systemd/system"
LOC_RULE="$R/etc/polkit-1/rules.d/70-ewe-power.rules"
LOC_DROPIN="$LOC_UNITS/thermald.service.d/50-ewe-power.conf"
ONCE="$R/var/lib/ewe-power/enabled-once"
MODE_FILE="$R/var/lib/ewe-power/mode"      # "off", or absent = auto (the helper reads it)
UNIT=ewe-power.service

say() { echo ":: ewe: $*"; }
live() { [ "$LIVE" = 1 ] && "$@" >/dev/null 2>&1; }

MARK="ewe: managed copy, removed on upgrade"

# a file carrying the marker line ("#" or "//" comment) — ours
ours() { grep -q -x -e "# $MARK" -e "// $MARK" "$1" 2>/dev/null; }

# $1 rendered for the install.sh home: the helper lives in /usr/local, and
# the marker goes on top (after a #! line)
local_copy() {
    case "$1" in *.rules) _c="//" ;; *) _c="#" ;; esac
    sed 's#/usr/lib/ewe/ewe-power-helper#/usr/local/lib/ewe/ewe-power-helper#g' "$1" \
        | awk -v m="$_c $MARK" \
              -v n="$_c Delete the line above to keep your own edits: ewe then leaves this file alone." \
              'NR == 1 && /^#!/ { print; print m; print n; next } NR == 1 { print m; print n } { print }'
}

# put $1 (rendered) at $2 with mode $3 unless it is already there or the file
# there is not ours; 0 = changed
put() {
    if [ -e "$2" ] && ! ours "$2"; then
        say "left $2 as it is (it has no ewe marker, so it is yours)"
        return 1
    fi
    tmp="$(mktemp 2>/dev/null || echo "/tmp/ewe-power.$$")"
    local_copy "$1" > "$tmp"
    if cmp -s "$tmp" "$2"; then rm -f "$tmp"; return 1; fi
    install -D -m "$3" "$tmp" "$2" 2>/dev/null || { rm -f "$tmp"; say "could not write $2"; return 1; }
    rm -f "$tmp"
    return 0
}

# remove $1 if it carries the marker; anything else is an admin's and stays
drop() {
    [ -e "$1" ] || return 1
    if ours "$1"; then
        rm -f "$1"
        rmdir "$(dirname "$1")" 2>/dev/null
        return 0
    fi
    say "left $1 in place (it has no ewe marker, so it is yours)"
    return 1
}

drop_local() {   # 0 = something went
    _d=1
    for _f in "$LOC_HELPER" "$LOC_UNITS/ewe-power.service" "$LOC_UNITS/ewe-power-set@.service" \
              "$LOC_DROPIN" "$LOC_RULE"; do
        drop "$_f" && _d=0
    done
    return $_d
}

if [ "$REMOVE" = 1 ]; then
    if [ "$LIVE" = 1 ] && command -v systemctl >/dev/null 2>&1 \
       && systemctl is-enabled "$UNIT" >/dev/null 2>&1; then
        systemctl disable --now "$UNIT" >/dev/null 2>&1 \
            && say "quiet laptop power stopped — the firmware's own power limits are back"
    fi
    if drop_local; then
        live systemctl daemon-reload
        say "removed ewe's quiet laptop power files"
    fi
    rm -f "$ONCE"
    exit 0
fi

# ── the files ────────────────────────────────────────────────────────────────
if [ -x "$PKG_HELPER" ]; then
    HELPER="$PKG_HELPER"
    # the package brought its own: an install.sh copy would shadow its units
    drop_local && say "quiet laptop power now comes from the package (removed the install.sh copies)"
else
    HELPER="$LOC_HELPER"
    _n=0
    put "$SRC/ewe-power-helper" "$LOC_HELPER" 755 && _n=$((_n + 1))
    put "$SRC/ewe-power.service" "$LOC_UNITS/ewe-power.service" 644 && _n=$((_n + 1))
    put "$SRC/ewe-power-set@.service" "$LOC_UNITS/ewe-power-set@.service" 644 && _n=$((_n + 1))
    put "$SRC/thermald-50-ewe-power.conf" "$LOC_DROPIN" 644 && _n=$((_n + 1))
    # polkit watches its rules folder: no reload needed
    put "$SRC/70-ewe-power.rules" "$LOC_RULE" 644 && _n=$((_n + 1))
    [ "$_n" -gt 0 ] && say "quiet laptop power: $_n file(s) installed or refreshed"
fi
live systemctl daemon-reload

# ── on or not ───────────────────────────────────────────────────────────────
CHECK="${EWE_POWER_CHECK:-$HELPER check}"
facts="$($CHECK 2>/dev/null)"
case "$facts" in
    *'"supported": true'*) supported=1 ;;
    *) supported=0 ;;
esac
[ "$LIVE" = 1 ] && command -v systemctl >/dev/null 2>&1 || exit 0
state="$(systemctl is-enabled "$UNIT" 2>/dev/null)"
if [ "$supported" = 1 ]; then
    case "$state" in
        enabled)
            # the new helper takes over (stopping puts the firmware's values
            # back for a moment, starting sets them again)
            systemctl try-restart "$UNIT" >/dev/null 2>&1 ;;
        disabled)
            if [ ! -e "$ONCE" ]; then
                mkdir -p "$(dirname "$ONCE")"
                if [ "$UPGRADE" = 1 ] && [ ! -e "$MODE_FILE" ]; then
                    # an existing install: the service runs but holds nothing
                    printf 'off\n' > "$MODE_FILE" && chmod 644 "$MODE_FILE"
                    systemctl enable --now "$UNIT" >/dev/null 2>&1 \
                        && say "quiet laptop power is available and off here: turn it on in Settings → Power (ewe-power set auto) for a cooler, quieter laptop"
                else
                    systemctl enable --now "$UNIT" >/dev/null 2>&1 \
                        && say "quiet laptop power is on: the processor's sustained power follows the power profile (ewe-power status)"
                fi
                : > "$ONCE"
            fi ;;
    esac
fi
# not supported (AMD, a desktop, no RAPL): nothing is enabled and nothing is
# marked — a later helper that knows this machine may still turn it on once
exit 0
