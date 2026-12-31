#!/usr/bin/env bash
# One Files (2026-12-31): nothing in ewe opens Nemo, "Show in folder" reaches
# Files while it is closed (bin/ewe-show-in-files, on a PRIVATE bus with a fake
# Files), and the launcher shows one app per job (lib/deploy.sh,
# hide_extra_entries, with a fake pacman). Never the live bus, HOME or pacman.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$PWD"
SB="$(mktemp -d)"; trap 'rm -rf "$SB"' EXIT
pass=0; failn=0
check() { if eval "$2"; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL: $1"; fi; }
H="$SB/home"; mkdir -p "$H/.config" "$H/.local/share" "$SB/bin" "$SB/run"; chmod 700 "$SB/run"

# 1. nothing starts Nemo ----------------------------------------------------
check "no command line in the shell, the plugins or the scripts starts nemo" \
      "! grep -rnE 'execDetached\(\[\"nemo|command: *\[\"nemo|^[^#]*\bexec.*[\"/ ]nemo[\" ]' dotfiles plugins bin --include=*.qml --include=*.sh --include=*.lua --include=*.py"

# 2. a request → Files' command line ----------------------------------------
S="$REPO/bin/ewe-show-in-files"
argv() { env HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/.local/share" python3 "$S" argv "$@"; }
check "ShowItems selects the file" "[ \"\$(argv ShowItems 'file:///home/a/My%20File.pdf')\" = '{\"ok\": true, \"argv\": [\"ewe-files-app\", \"--select=/home/a/My File.pdf\"]}' ]"
check "ShowFolders opens the folder" "argv ShowFolders file:///home/a | grep -q '\"--folders\", \"/home/a\"'"
check "ShowItemProperties asks for the properties" "argv ShowItemProperties file:///home/a/x | grep -q -- '--properties'"
check "only local, absolute paths pass: no other scheme, host or option" "[ \"\$(argv ShowItems 'http://x/y' 'file://host/etc' '--shot=/tmp/x' 'file://--quit')\" = '{\"ok\": true, \"argv\": [\"ewe-files-app\"]}' ]"
check "bad arguments still answer JSON and exit 0" "python3 '$S' | grep -q '\"ok\": false'"

# 3. the whole way, on a private bus -----------------------------------------
cat > "$SB/bin/ewe-files-app" <<X
#!/bin/sh
printf '%s\n' "\$@" > "$SB/files.args"
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \\
    --method org.freedesktop.DBus.NameHasOwner org.freedesktop.FileManager1 > "$SB/files.owner"
X
cp "$SB/bin/ewe-files-app" "$SB/bin/xdg-open"; sed -i 's/files\./other./g' "$SB/bin/xdg-open"
printf '#!/bin/sh\nexit 1\n' > "$SB/bin/systemd-run"      # never the live user manager
chmod +x "$SB/bin/"*
cat > "$SB/bus.sh" <<X
python3 "$S" serve & p=\$!
gdbus wait --session --timeout 10 org.freedesktop.FileManager1
gdbus call --session --dest org.freedesktop.FileManager1 --object-path /org/freedesktop/FileManager1 \\
    --method org.freedesktop.FileManager1.ShowItems "['file://$H/a%20b.txt']" "" > "$SB/reply"
wait \$p; echo \$? > "$SB/exit"; sleep 1
X
bus() { env -u DISPLAY -u WAYLAND_DISPLAY HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/.local/share" \
        XDG_RUNTIME_DIR="$SB/run" PATH="$SB/bin:$PATH" timeout 40 dbus-run-session -- bash "$SB/bus.sh" >/dev/null 2>&1 || true; }
if command -v dbus-run-session >/dev/null && command -v gdbus >/dev/null && python3 -c 'import gi' 2>/dev/null; then
    bus
    check "the caller gets its answer, the helper ends by itself" "grep -q '()' '$SB/reply' && [ \"\$(cat '$SB/exit')\" = 0 ]"
    check "Files is started with the file selected" "[ \"\$(cat '$SB/files.args')\" = '--select=$H/a b.txt' ]"
    check "the bus name is free by the time Files starts (it asks for it once)" "grep -q false '$SB/files.owner'"
    printf '[Default Applications]\ninode/directory=mine.desktop\n' > "$H/.config/mimeapps.list"
    mkdir -p "$H/.local/share/applications"; touch "$H/.local/share/applications/mine.desktop"
    rm -f "$SB/files.args"; bus
    check "someone who chose another file manager gets that one" "[ ! -e '$SB/files.args' ] && [ \"\$(cat '$SB/other.args')\" = '$H' ]"
    rm -rf "$H/.config/mimeapps.list" "$H/.local/share/applications"
else
    echo "SKIP: no dbus-run-session/gdbus/python-gobject — the bus half did not run"
fi

# 4. one app per job in the launcher ------------------------------------------
A="$SB/sys"; U="$H/.local/share/applications"; mkdir -p "$A" "$U"
for a in nemo mpv imv lstopo vkcube galculator; do
    printf '[Desktop Entry]\nType=Application\nName=%s\nNoDisplay=false\nExec=%s %%U\n\n[Desktop Action new]\nName=New\nExec=%s\n' "$a" "$a" "$a" > "$A/$a.desktop"
done
cat > "$SB/bin/pacman" <<'X'
#!/bin/sh
case "$1" in
    -Qdq) printf 'nemo\nimv\nlstopo\n' ;;                      # mpv: installed by the person
    -Qqo) b="${2##*/}"; echo "${b%.desktop}" ;;
esac
X
chmod +x "$SB/bin/pacman"
printf '[Desktop Entry]\nName=my own imv\n' > "$U/imv.desktop"
hide() { ( export HOME="$H" EWE_SYSTEM_APPS="$A" PATH="$SB/bin:$PATH" DOTREPO="$REPO"
           ok() { :; }; info() { :; }; warn() { :; }; run() { "$@"; }
           . "$REPO/lib/deploy.sh"; hide_extra_entries ); }
hide
check "an entry that came as a dependency is hidden, once, in the main group" "[ \"\$(grep -c '^NoDisplay=true' '$U/nemo.desktop')\" = 1 ] && ! grep -q 'NoDisplay=false' '$U/nemo.desktop' && grep -q '^X-Ewe-Hides=nemo.desktop' '$U/nemo.desktop' && grep -q '^\[Desktop Action new\]' '$U/nemo.desktop'"
check "an app the person installed stays" "[ ! -e '$U/mpv.desktop' ]"
check "an entry of the person's own is not touched" "grep -q 'my own imv' '$U/imv.desktop'"
check "an app that is not on the list stays" "[ ! -e '$U/galculator.desktop' ]"
sed -i 's/nemo\\n//' "$SB/bin/pacman"; hide
check "installed on purpose later: it shows again" "[ ! -e '$U/nemo.desktop' ] && [ -e '$U/lstopo.desktop' ]"

echo "ewe-one-files: $pass passed, $failn failed"
[ "$failn" = 0 ]
