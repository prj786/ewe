#!/usr/bin/env bash
# ewe-icons — the icon theme painted in the scheme's colours. A tiny made-up
# Papirus and made-up apps in a throwaway HOME: nothing of this machine is
# read or written, and papirus-icon-theme need not be installed.
set -u
cd "$(dirname "$0")/.."
SB="$(mktemp -d)"; trap 'rm -rf "$SB"' EXIT
export HOME="$SB/home" XDG_CONFIG_HOME="$SB/cfg" XDG_DATA_HOME="$SB/data" XDG_DATA_DIRS="$SB/sys"
export EWE_ICON_BASE="$SB/base"
unset EWE_ICON_ART
mkdir -p "$HOME" "$SB/cfg/quickshell" "$SB/data" "$SB/sys/applications"
T="$PWD/bin/ewe-icons"
pass=0; fail=0
check() { if eval "$2"; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }
key() { python3 -c 'import json,sys; v=json.load(sys.stdin).get(sys.argv[1]); print(str(v).lower() if isinstance(v,bool) else v)' "$1"; }

# the base: one size drawn everywhere, one that is missing a context
B="$SB/base/Papirus"
for s in 16 22 24 32 48 64; do mkdir -p "$B/$s""x$s/"{apps,places,mimetypes,devices}; done
mkdir -p "$B/48x48/status"
echo '[Icon Theme]' > "$B/index.theme"
svg() { printf '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><rect style="fill:%s"/><path style="opacity:0.2;fill:#ffffff"/><path fill="%s"/></svg>\n' "$1" "$2"; }
for s in 16 22 24 32 48 64; do
    d="$B/$s""x$s"
    for c in blue red; do
        f='#5294e2'; k='#4877b1'; [ $c = red ] && { f='#e25252'; k='#b14848'; }
        for n in "folder-$c" "folder-$c-documents" "folder-$c-favorites" "folder-$c-download"; do svg "$f" "$k" > "$d/places/$n.svg"; done
        svg "$f" "#1d344f" > "$d/places/user-$c-home.svg"
    done
    ln -s folder-blue.svg "$d/places/folder.svg"; ln -s user-blue-home.svg "$d/places/user-home.svg"
    ln -s folder-blue-favorites.svg "$d/places/folder-favorites.svg"; ln -s folder-blue-download.svg "$d/places/folder-download.svg"
    ln -s folder-red.svg "$d/places/folder-crimson.svg"
    svg '#e4e4e4' '#cc0000' > "$d/places/user-trash.svg"
    svg '#3f3f3f' '#4caf50' > "$d/apps/rocket.svg"; ln -s rocket.svg "$d/apps/org.acme.Rocket.svg"
    svg '#8e8e8e' '#ff7043' > "$d/apps/blender.svg"
    svg '#123456' '#4877b1' > "$d/apps/komble.svg"
    svg '#8e8e8e' '#2196f3' > "$d/apps/late.svg"
    # an icon that moves (MOTION), drawn as Papirus draws it; and one Papirus has since redrawn
    printf '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><path style="opacity:0.2" d="M0 0Z"/><path style="fill:#4bae4f" d="M1 1Z"/><circle style="opacity:0.2" r="6"/><circle style="fill:#f9f9f9" r="6"/><path style="opacity:0.2;fill:#ffffff" d="M2 2Z"/></svg>\n' > "$d/apps/password-manager.svg"
    svg '#fe9700' '#ebebeb' > "$d/apps/internet-mail.svg"
    svg '#8e8e8e' '#2196f3' > "$d/apps/system-software-install.svg"; svg '#3f3f3f' '#8e8e8e' > "$d/devices/smartphone.svg"
    svg '#e4e4e4' '#f44336' > "$d/mimetypes/application-pdf.svg"
    for n in application-zip package-x-generic; do ln -s ../apps/blender.svg "$d/mimetypes/$n.svg"; done
done
# at 16 Papirus has flat glyphs in the text colour for folders and devices
for f in places/folder-blue devices/drive-harddisk; do svg '#444444' '#444444' > "$B/16x16/$f.svg"; done
svg '#5294e2' '#3f3f3f' > "$B/24x24/devices/drive-harddisk.svg"
svg '#2196f3' '#ffffff' > "$B/48x48/status/dialog-information.svg"
entry() { printf '[Desktop Entry]\nType=Application\nName=%s\nIcon=%s\n[Desktop Action x]\nIcon=nope\n' "$1" "$2" > "$SB/sys/applications/$1.desktop"; }
entry rocket org.acme.Rocket; entry own acme-own; entry blend /home/x/.local/share/eep/icons/blender.svg; entry pic /opt/pics/rocket.png
scheme() { # variant accent palette…
    python3 - "$SB/cfg/quickshell/theme-tokens.json" "$@" <<'EOF'
import json, sys
out, variant, accent, *cols = sys.argv[1:]
keys = ["base0" + c for c in "0123456789ABCDE"]
json.dump({"color": {"accent": accent}, "scheme": {"slug": "t", "variant": variant, "accent": accent,
           "palette": dict(zip(keys, ("#" + c for c in cols)))}}, open(out, "w"))
EOF
}
TOKYO="1a1b26 24283b 33467c 565f89 787c99 a9b1d6 c0caf5 ffffff f7768e ff9e64 e0af68 9ece6a 7dcfff 7aa2f7 bb9af7"
LIGHT="f4f2ee faf9f6 e9e6e0 a8a49d 5d5a55 0b0a08 423f3a fefdfc a04038 964d09 eeb407 047554 057176 026a9d 814a8d"

# shellcheck disable=SC2086
scheme dark '#7aa2f7' $TOKYO
r="$($T build)"; code=$?
one="$(echo "$r" | key theme)"; D="$SB/data/icons/$one"
check "build: one JSON line, exit 0, a theme named Ewe-<hash>" "[ $code = 0 ] && [ \"\$(echo '$r' | wc -l)\" = 1 ] && echo '$one' | grep -qE '^Ewe-[0-9a-f]{8}$' && [ -f '$D/index.theme' ]"
check "a dark scheme inherits Papirus-Dark; every folder it names exists" "grep -q '^Inherits=Papirus-Dark,' '$D/index.theme' && for d in \$(sed -n 's/^Directories=//p' '$D/index.theme' | tr , ' '); do [ -d '$D'/\$d ] || exit 1; done"
check "a folder's front is the accent, exactly" "grep -q 'fill:#7aa2f7' '$D/64x64/places/folder-blue.svg'"
check "a small folder and a small drive are the coloured drawings too, not Papirus's flat glyphs" "grep -q 'fill:#7aa2f7' '$D/16x16/places/folder.svg' && ! cmp -s '$D/16x16/devices/drive-harddisk.svg' '$D/16x16/places/folder.svg' && [ -s '$D/16x16/devices/drive-harddisk.svg' ] && cmp -s '$D/16x16/devices/drive-harddisk.svg' '$D/24x24/devices/drive-harddisk.svg'"
check "no Papirus blue is left on it" "! grep -qiE '5294e2|4877b1|1d344f' '$D/64x64/places/folder-blue.svg' '$D/64x64/places/user-blue-home.svg'"
check "folder and user-home are links to it" "[ \"\$(readlink '$D/64x64/places/folder.svg')\" = folder-blue.svg ] && [ -e '$D/64x64/places/user-home.svg' ]"
check "Papirus's other folder colours stay out, and the links to them" "[ ! -e '$D/64x64/places/folder-red.svg' ] && [ ! -e '$D/64x64/places/user-red-home.svg' ] && [ ! -L '$D/64x64/places/folder-crimson.svg' ]"
check "a file type drawn by an app's icon (zip) is painted too, not left to the base theme" "for n in application-zip package-x-generic; do f='$D/64x64/mimetypes/'\$n.svg; [ -f \$f ] && ! grep -q '#ff7043' \$f || exit 1; done"
check "white highlights stay white" "grep -q 'fill:#ffffff' '$D/64x64/places/folder-blue.svg'"
hue() { python3 - "$1" "$2" <<'EOF'
import importlib.machinery, importlib.util, re, sys
l = importlib.machinery.SourceFileLoader("t", "bin/ewe-theme"); sys.dont_write_bytecode = True
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("t", l)); l.exec_module(m)
c = re.findall(r"#[0-9a-f]{6}", open(sys.argv[1]).read())[int(sys.argv[2])]
print("%d %d" % (round(m.oklch(c)[2]), round(m.oklch(c)[1] * 1000)))
EOF
}
read -r h c <<< "$(hue "$D/64x64/apps/org.acme.Rocket.svg" 0)"
check "a grey takes the scheme's tint: bluish on Tokyo Night, never pink (hue $h)" "[ $c -gt 5 ] && [ $h -gt 240 ] && [ $h -lt 300 ]"
read -r h c <<< "$(hue "$D/64x64/places/user-trash.svg" 0)"
check "a light grey too — mixed toward white it once turned pink (hue $h, chroma $c)" "[ $c -lt 5 ] || { [ $h -gt 240 ] && [ $h -lt 300 ]; }"
read -r h c <<< "$(hue "$D/64x64/apps/org.acme.Rocket.svg" 2)"
check "a green goes to the scheme's green (hue $h, base0B's is 126)" "[ $h -gt 118 ] && [ $h -lt 135 ]"
check "the app of an entry is there under its Icon= name; an unknown app is not" "[ -f '$D/64x64/apps/org.acme.Rocket.svg' ] && [ ! -e '$D/64x64/apps/acme-own.svg' ]"
S="$SB/cfg/quickshell/icon-theme.json"
check "the shell's map: Icon= value → file, eep's own path included, somebody's picture not" "python3 -c 'import json; a=json.load(open(\"$S\"))[\"apps\"]; assert a[\"org.acme.Rocket\"]==\"org.acme.Rocket\" and a[\"/home/x/.local/share/eep/icons/blender.svg\"]==\"blender\" and \"acme-own\" not in a and \"/opt/pics/rocket.png\" not in a and \"nope\" not in a'"
check "every file the map names exists" "python3 -c 'import json,os; j=json.load(open(\"$S\")); d=j[\"dir\"]+\"/64x64/\"; assert all(os.path.isfile(d+\"apps/\"+f+\".svg\") for f in j[\"apps\"].values()); assert all(os.path.isfile(d+c+\"/\"+n+\".svg\") for c in (\"places\",\"mimetypes\",\"status\") for n in j[c]); assert \"folder\" in j[\"places\"] and \"dialog-information\" in j[\"status\"]'"
check "ewe's own apps wear Papirus's drawings (APPS), not one of that name" "cmp -s '$D/64x64/apps/komble.svg' '$D/64x64/apps/system-software-install.svg' && cmp -s '$D/64x64/apps/ewe.store.svg' '$D/64x64/apps/komble.svg'"
check "Mobile is a plain phone, from Papirus's devices" "cmp -s '$D/64x64/apps/io.github.prj786.ewe-mobile.svg' '$D/64x64/devices/smartphone.svg'"
check "the logo: windows in the scheme's text colour, the head in the accent" "grep -q '#a9b1d6' '$D/64x64/apps/ewe.apps.svg' && grep -q '#7aa2f7' '$D/64x64/apps/ewe.apps.svg' && ! grep -qiE 'faf9f6|eeb407' '$D/64x64/apps/ewe.apps.svg'"
check "the dock's buttons: Places and Downloads are folders, the phone is Mobile" "grep -q '#7aa2f7' '$D/64x64/apps/ewe.places.svg' && [ -f '$D/64x64/apps/ewe.downloads.svg' ] && cmp -s '$D/64x64/apps/ewe.phone.svg' '$D/64x64/apps/io.github.prj786.ewe-mobile.svg'"
check "the only drawing of ewe's own is the logo, in the two colours the paint knows" "python3 -c 'import glob,re; from xml.etree import ElementTree as E; fs=glob.glob(\"icons/apps/*.svg\"); assert fs==[\"icons/apps/ewe.apps.svg\"]; E.parse(fs[0]); assert set(re.findall(\"#[0-9a-f]{6}\", open(fs[0]).read()))=={\"#faf9f6\",\"#eeb407\"}'"
check "an icon that moves: its parts are written and named, painted like the icon" "python3 -c 'import json,os; j=json.load(open(\"$S\")); m=j[\"motion\"]; p=m[\"ewe-safe\"]; assert len(p)==1 and p[0][\"turn\"]==-20 and p[0][\"at\"]==[0.3125,0.5], p; assert all(os.path.isfile(j[\"dir\"]+\"/\"+q[\"file\"]) for ps in m.values() for q in ps)' && ! grep -q '#4bae4f' '$D/parts/password-manager/0.svg'"
check "the logo comes apart: every window, the head and the earring, nothing lost" "python3 -c 'import json,re; j=json.load(open(\"$S\")); shapes=lambda f: sorted(x.strip() for x in re.findall(r\"M[^M\\\"]*\", \" \".join(re.findall(r\"\\bd=.([^\\\"]*)\", open(j[\"dir\"]+\"/\"+f).read())))); p=j[\"motion\"][\"ewe.apps\"]; assert len(p)==8 and sorted(sum((shapes(q[\"file\"]) for q in p), []))==shapes(\"64x64/apps/ewe.apps.svg\")'"
check "a drawing that is not the one the parts were chosen from stays still" "python3 -c 'import json; m=json.load(open(\"$S\"))[\"motion\"]; assert \"io.github.prj786.ewe-mail\" not in m and \"komble\" not in m and \"org.acme.Rocket\" not in m'"

r="$($T build)"
check "a second build changes nothing" "[ \"\$(echo '$r' | key built)\" = false ] && [ \"\$(echo '$r' | key added)\" = 0 ] && [ \"\$(echo '$r' | key theme)\" = '$one' ]"
entry late late
r="$($T build)"
check "an app installed later joins the same theme" "[ \"\$(echo '$r' | key built)\" = false ] && [ \"\$(echo '$r' | key added)\" = 1 ] && [ -f '$D/16x16/apps/late.svg' ] && grep -q '\"late\"' '$S'"

# shellcheck disable=SC2086
scheme light '#eeb407' $LIGHT
two="$($T build | key theme)"
check "a light scheme: a new name, Papirus-Light under it, the last theme kept" "[ '$two' != '$one' ] && grep -q '^Inherits=Papirus-Light,' '$SB/data/icons/$two/index.theme' && [ -d '$D' ] && grep -q '#eeb407' '$SB/data/icons/$two/64x64/places/folder.svg'"
python3 - "$SB/cfg/quickshell/theme-tokens.json" <<'EOF'
import json, sys
j = json.load(open(sys.argv[1])); j["color"]["accent-pressed"] = "#a77607"; json.dump(j, open(sys.argv[1], "w"))
EOF
lit="$($T build | key dir)"
check "on a light scheme the logo's head is the accent's darker step, its windows the dark ink" "grep -q '#a77607' '$lit/64x64/apps/ewe.apps.svg' && grep -q '#0b0a08' '$lit/64x64/apps/ewe.apps.svg'"
# shellcheck disable=SC2086
scheme light '#eeb407' $LIGHT; two="$($T build | key theme)"
mkdir -p "$SB/data/icons/Ewe-00000000" "$SB/data/icons/Somebody"
# shellcheck disable=SC2086
scheme dark '#ff0000' $TOKYO
three="$($T build | key theme)"
check "another accent: the one before stays, the oldest goes" "[ -d '$SB/data/icons/$three' ] && [ -d '$SB/data/icons/$two' ] && [ ! -e '$D' ]"
check "folders it did not make are never removed" "[ -d '$SB/data/icons/Ewe-00000000' ] && [ -d '$SB/data/icons/Somebody' ]"
check "show answers the theme in use" "[ \"\$($T show | key theme)\" = '$three' ]"
for i in 1 2 3 4; do $T build --force > "$SB/par.$i" & done; wait
check "four at once: all fine, no half-written folder left behind" "[ \"\$(cat '$SB'/par.* | grep -c '\"ok\": true')\" = 4 ] && ! ls -A '$SB/data/icons' | grep -q '^\\.ewe-icons-'"
rm "$SB/cfg/quickshell/theme-tokens.json"
check "no tokens yet (a first boot): Ewe Dark's colours" "[ \"\$($T build | key ok)\" = true ] && grep -q '#eeb407' '$SB/data/icons/'\"\$($T show | key theme)\"'/64x64/places/folder.svg'"
r="$(EWE_ICON_BASE="$SB/nowhere" XDG_DATA_DIRS="$SB/sys" $T build)"; code=$?
check "without papirus-icon-theme: ok false and why, exit 0" "[ $code = 0 ] && echo '$r' | grep -q 'no-base' && [ \"\$(echo '$r' | key theme)\" = '' ]"

echo "$pass passed, $fail failed"
[ $fail = 0 ]
