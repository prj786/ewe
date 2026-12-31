#!/usr/bin/env bash
# ewe-tidy — offers what an older ewe left behind, and only that. A fake pacman
# (Qi/Rsp answers from files), fake kitty and notify-send; nothing real is asked
# or removed.
set -u
cd "$(dirname "$0")/.." || exit 1
fail=0
ok() { echo "ok    $*"; }
no() { echo "FAIL  $*"; fail=1; }
SB=$(mktemp -d); trap 'rm -rf "$SB"' EXIT
mkdir -p "$SB/bin" "$SB/state" "$SB/pci/0" "$SB/db"
export XDG_CONFIG_HOME="$SB/config" XDG_STATE_HOME="$SB/state" EWE_TIDY_PCI="$SB/pci" SB PYTHONDONTWRITEBYTECODE=1
export PATH="$SB/bin:$PATH"
echo 0x8086 > "$SB/pci/0/vendor"
pkg() {   # pkg NAME dep|explicit "really needed by" SIZE
    [ "$3" = None ] || echo "$3" > "$SB/db/$1.needed"
    printf 'Name            : %s\nRequired By     : %s\nOptional For    : None\nInstalled Size  : %s\nInstall Reason  : %s\n\n' \
        "$1" "$3" "$4" "$([ "$2" = dep ] && echo "Installed as a dependency for another package" || echo "Explicitly installed")" > "$SB/db/$1"
}
cat > "$SB/bin/pacman" <<'FAKE'
#!/bin/sh
echo "pacman $*" >> "$SB/calls"
case "$1" in
    -Qi) shift; for p in "$@"; do [ -f "$SB/db/$p" ] && cat "$SB/db/$p"; done; exit 1 ;;
    -Ql) shift; for p in "$@"; do [ -f "$SB/db/$p" ] && echo "$p /usr/share/applications/" && echo "$p /usr/share/applications/$p.desktop"; done ;;
    -Rsp)
        shift 3; bad=0
        for p in "$@"; do
            n=$(cat "$SB/db/$p.needed" 2>/dev/null) || continue
            case " $* " in *" $n "*) ;; *) echo ":: removing $p breaks dependency '$p' required by $n" >&2; bad=1 ;; esac
        done
        [ $bad = 0 ] || exit 1
        echo 1000000000; echo 700000000 ;;
esac
FAKE
printf '#!/bin/sh\necho "kitty $*" >> "$SB/calls"\n' > "$SB/bin/kitty"
printf '#!/bin/sh\necho "notify $*" >> "$SB/calls"\necho "${ANSWER:-no}"\n' > "$SB/bin/notify-send"
chmod +x "$SB"/bin/*
get() { python3 -c 'import json,sys; j=json.load(sys.stdin); print(eval(sys.argv[1]))' "$1"; }
names() { bin/ewe-tidy list | get '" ".join(p["name"] for p in j["packages"])'; }

[ "$(bin/ewe-tidy list)" = '{"ok": true, "packages": [], "size": 0, "command": ""}' ] && ok "nothing left over, nothing to say" || no "$(bin/ewe-tidy list)"
pkg nemo dep None "10.00 MiB"
pkg imv explicit None "1.00 MiB"
pkg webkit2gtk-4.1 dep "some-app" "138.96 MiB"
pkg zathura dep "zathura-pdf-mupdf" "2.00 MiB"
pkg zathura-pdf-mupdf dep None "3.00 MiB"
pkg nvidia-utils dep "lib32-nvidia-utils" "1012.78 MiB"
pkg lib32-nvidia-utils dep None "576.22 MiB"
pkg firefox dep None "200.00 MiB"
got=$(names)
[ "$got" = "lib32-nvidia-utils nemo nvidia-utils zathura zathura-pdf-mupdf" ] && ok "retired, a dependency, needed by nothing but each other" || no "list: $got"
case "$got" in *imv*) no "took what the user installed" ;; *) ok "what you installed yourself stays" ;; esac
case "$got" in *webkit*) no "took what another package needs" ;; *) ok "what another package needs stays" ;; esac
case "$got" in *firefox*) no "took a package ewe never retired" ;; *) ok "other orphans are none of its business" ;; esac
[ "$(bin/ewe-tidy list | get 'j["size"]')" = 1700000000 ] && ok "the size is pacman's, libraries included" || no "size"
mkdir -p "$SB/config/quickshell"
printf '[Added Associations]\nx/y=zathura.desktop;\n[Default Applications]\ninode/directory=nemo.desktop;\n' > "$SB/config/mimeapps.list"
case "$(names)" in *nemo*) no "took the app that opens your folders" ;; *zathura*) ok "an app you chose as a default stays" ;; *) no "took too little: $(names)" ;; esac
rm "$SB/config/mimeapps.list"; echo '["zathura"]' > "$SB/config/quickshell/pinned-apps.json"
case "$(names)" in *" zathura "*) no "took an app from the dock" ;; *) ok "an app in the dock stays" ;; esac
rm "$SB/config/quickshell/pinned-apps.json"
echo 0x10de > "$SB/pci/0/vendor"
case "$(names)" in *nvidia*) no "took the driver of the card that is there" ;; *) ok "an NVIDIA card keeps its driver" ;; esac
rm -r "$SB/pci/0"
case "$(names)" in *nvidia*) no "took the driver blindly" ;; *) ok "no answer from the PCI bus keeps it too" ;; esac

: > "$SB/calls"
[ "$(bin/ewe-tidy offer | get 'j["offered"]')" = True ] && grep -q '^notify .*nemo' "$SB/calls" && ok "it asks once" || no "no offer: $(cat "$SB/calls")"
[ "$(bin/ewe-tidy offer | get 'j["offered"]')" = False ] && [ "$(grep -c ^notify "$SB/calls")" = 1 ] && ok "and not again" || no "asked twice"
grep -qE '^kitty|pacman -R[^s]|pacman -Rs[^p]' "$SB/calls" && no "it acted without a yes" || ok "a no removes nothing"
pkg engrampa dep None "8.00 MiB"
ANSWER=review bin/ewe-tidy offer >/dev/null
grep -q '^kitty .*sudo pacman -Rns' "$SB/calls" && ok "something new is asked about; Review opens pacman's question" || no "review: $(tail -2 "$SB/calls")"
bin/ewe-tidy nonsense | get 'j["error"]' | grep -qx usage && ok "a wrong verb is JSON too" || no "usage"

# the lists agree: nothing is both shipped and retired
both=$(comm -12 <(sed 's/#.*//' packages/common.list packages/aur.list | awk 'NF{print $1}' | sort -u) \
                <(sed 's/#.*//; s/^nvidia://' packages/retired.list | awk 'NF{print $1}' | sort -u))
[ -z "$both" ] && ok "nothing is both shipped and retired" || no "shipped and retired: $both"
[ $fail = 0 ] && echo "ALL PASS" || exit 1
