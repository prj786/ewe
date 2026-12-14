#!/usr/bin/env bash
# 0.57.1: the Electron ewe Browser is gone (the ewe package replaces it). Its
# profile stays in the home folder, and start-hyprland.sh drops what in it
# points at a browser that no longer exists: its "open folders" handler
# (ewe-browser-folders.desktop), a pre-0.5 copy of its own entry, and the
# defaults naming either — folders back to ewe Files, links to ewe Web.
# Runs the block exactly as start-hyprland.sh has it, in a throwaway HOME /
# XDG_CONFIG_HOME / XDG_DATA_HOME with a fake xdg-mime (never the live
# mimeapps.list) and a no-op update-desktop-database.
set -u
cd "$(dirname "$0")/.."
S="$(mktemp -d)"; trap 'rm -rf "$S"' EXIT
export HOME="$S/home" XDG_CONFIG_HOME="$S/config" XDG_DATA_HOME="$S/data"
APPS="$XDG_DATA_HOME/applications"; MA="$XDG_CONFIG_HOME/mimeapps.list"
mkdir -p "$HOME" "$APPS" "$XDG_CONFIG_HOME" "$S/bin"
fail=0
ok() { echo "ok    $*"; }
no() { echo "FAIL  $*"; fail=1; }
[ -r /usr/share/applications/ewe-web.desktop ] && [ -r /usr/share/applications/ewe-files-app.desktop ] \
    || { echo "skip  ewe Web or ewe Files is not installed here (the cleanup's gates)"; exit 0; }
command -v ewe-browser >/dev/null 2>&1 \
    && { echo "skip  ewe-browser is installed on this machine (the cleanup only runs without it)"; exit 0; }

# xdg-mime default <desktop> <mime>: the line in [Default Applications]
cat > "$S/bin/xdg-mime" <<'EOF'
#!/bin/sh
[ "$1" = default ] || exit 0
exec python3 -I - "${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list" "$3" "$2" <<'PY'
import sys
path, mime, desk = sys.argv[1:4]
try:
    lines = open(path).read().splitlines()
except OSError:
    lines = []
out, sec, done = [], None, False
for l in lines:
    if l.startswith("["):
        if sec == "[Default Applications]" and not done:
            out.append(f"{mime}={desk};"); done = True
        sec = l
    elif sec == "[Default Applications]" and l.split("=", 1)[0] == mime:
        if not done:
            out.append(f"{mime}={desk};"); done = True
        continue
    out.append(l)
if not done:
    if sec != "[Default Applications]":
        out.append("[Default Applications]")
    out.append(f"{mime}={desk};")
open(path, "w").write("\n".join(out) + "\n")
PY
EOF
printf '#!/bin/sh\nexit 0\n' > "$S/bin/update-desktop-database"
chmod +x "$S/bin/"*

seed() {
    cat > "$APPS/ewe-browser-folders.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=ewe Browser
Exec="/usr/lib/ewe-browser/ewe-browser" %U
NoDisplay=true
MimeType=inode/directory;
EOF
    printf '[Desktop Entry]\nType=Application\nName=ewe Browser\nExec=ewe-browser %%U\nMimeType=inode/directory;\n' \
        > "$APPS/ewe-browser.desktop"
    printf '[Desktop Entry]\nType=Application\nName=Mine\nExec=mine\n' > "$APPS/mine.desktop"
    cat > "$MA" <<'EOF'
[Default Applications]
inode/directory=ewe-browser-folders.desktop;
x-scheme-handler/https=ewe-browser.desktop;
x-scheme-handler/http=firefox.desktop;
application/pdf=ewe-viewer.desktop;
image/png=ewe-browser.desktop;ewe-viewer.desktop;
x-scheme-handler/ewe=ewe-browser.desktop

[Added Associations]
inode/directory=ewe-browser-folders.desktop;ewe-files-app.desktop;
text/html=ewe-browser.desktop;
EOF
}
# the block exactly as start-hyprland.sh has it
code="$(sed -n '/^_hs_apps=/,/^unset _hs_f _hs_m$/p' dotfiles/hypr/start-hyprland.sh)"
[ -n "$code" ] || { echo "FAIL  the block is not in start-hyprland.sh"; exit 1; }
run() { PATH="$S/bin:$PATH" bash -c "$code"; }
def() { awk -F= -v m="$1" '/^\[/{s=($0=="[Default Applications]")} s && $1==m {print $2; exit}' "$MA"; }

seed
run || no "the block failed"
[ ! -e "$APPS/ewe-browser-folders.desktop" ] && ok "the folder handler entry is gone" || no "ewe-browser-folders.desktop is still there"
[ ! -e "$APPS/ewe-browser.desktop" ] && ok "the pre-0.5 copy of the browser's entry is gone" || no "ewe-browser.desktop is still there"
[ -e "$APPS/mine.desktop" ] && ok "other entries stay" || no "mine.desktop was removed"
[ "$(def inode/directory)" = "ewe-files-app.desktop;" ] && ok "folders open in ewe Files" || no "inode/directory = $(def inode/directory)"
[ "$(def x-scheme-handler/https)" = "ewe-web.desktop;" ] && ok "links open in ewe Web" || no "https = $(def x-scheme-handler/https)"
[ "$(def x-scheme-handler/http)" = "firefox.desktop;" ] && ok "a browser you picked stays" || no "http = $(def x-scheme-handler/http)"
[ "$(def application/pdf)" = "ewe-viewer.desktop;" ] && ok "other defaults stay" || no "pdf = $(def application/pdf)"
[ "$(def image/png)" = "ewe-viewer.desktop;" ] && ok "the old browser leaves a list, the rest stays" || no "png = $(def image/png)"
grep -q '^x-scheme-handler/ewe=' "$MA" && no "a line naming only the old browser stays" || ok "a line naming only the old browser goes"
grep -q 'ewe-browser' "$MA" && no "mimeapps.list still names it: $(grep ewe-browser "$MA")" || ok "nothing in mimeapps.list names the old browser"
grep -qx 'inode/directory=ewe-files-app.desktop;' "$MA" && ok "its \"Open with\" association goes, the rest of the line stays" \
    || no "Added Associations: $(sed -n '/Added/,$p' "$MA" | tr '\n' ' ')"
cp "$MA" "$S/after"
run; cmp -s "$MA" "$S/after" && ok "a second login changes nothing" || no "a second run changed mimeapps.list"

# someone else's ewe-browser.desktop (not running ewe-browser) is left alone
seed
printf '[Desktop Entry]\nType=Application\nName=Not it\nExec=firefox %%U\n' > "$APPS/ewe-browser.desktop"
run
[ -e "$APPS/ewe-browser.desktop" ] && ok "an entry that does not run ewe-browser stays" || no "a foreign ewe-browser.desktop was removed"

# while the browser is still installed (the get.sh path before phase 20), nothing is touched
seed
printf '#!/bin/sh\nexit 0\n' > "$S/bin/ewe-browser"; chmod +x "$S/bin/ewe-browser"
run
[ -e "$APPS/ewe-browser-folders.desktop" ] && [ "$(def inode/directory)" = "ewe-browser-folders.desktop;" ] \
    && ok "with ewe-browser installed nothing changes" || no "the cleanup ran with the browser installed"
exit $fail
