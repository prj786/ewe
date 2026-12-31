#!/usr/bin/env bash
# lib/deploy.sh — symlink dotfiles into ~/.config with timestamped backups.
#
# Why a symlink farm and not `cp`: re-runnable (re-linking is a no-op), trivial
# to see what's managed (`ls -l ~/.config/hypr` shows the repo target), and
# clean to remove (uninstall just unlinks + restores the backup). Why not GNU
# stow: it isn't installed on a minimal base and its tree-folding surprises on
# configs that mix managed + user-written files (our generated/user.lua etc.).

# BACKUP_DIR is stamped once per run (timestamp passed in from install.sh so a
# --dry-run and a real run don't drift, and resume is deterministic).
backup_path() { printf '%s/%s.bak.%s' "$(dirname "$1")" "$(basename "$1")" "$RUN_STAMP"; }

# link_tree <src-dir> <dest-dir> — symlink dest-dir -> src-dir, backing up any
# pre-existing real dir/file/link at dest first.
link_tree() {
    local src="$1" dest="$2"
    [ -d "$src" ] || { warn "payload missing: $src"; return 1; }
    run mkdir -p "$(dirname "$dest")"
    if [ -L "$dest" ]; then
        local cur; cur="$(readlink -f "$dest" 2>/dev/null)"
        if [ "$cur" = "$(readlink -f "$src")" ]; then ok "already linked: $dest"; return 0; fi
        info "replacing stale symlink: $dest"
        run rm -f "$dest"
    elif [ -e "$dest" ]; then
        local bak; bak="$(backup_path "$dest")"
        info "backing up existing $dest -> $bak"
        run mv "$dest" "$bak"
    fi
    run ln -s "$src" "$dest"
    ok "linked $dest -> $src"
}

# seed_state — populate gitignored user-state files from their .default template
# only when absent, so a fresh clone has working defaults and re-runs never
# clobber the user's own theme/pins/overrides.
seed_state() {
    local f
    for f in "$DOTREPO/dotfiles/quickshell/user-theme.json" \
             "$DOTREPO/dotfiles/quickshell/pinned-apps.json" \
             "$DOTREPO/dotfiles/quickshell/places.json" \
             "$DOTREPO/dotfiles/quickshell/startup-apps.json" \
             "$DOTREPO/dotfiles/hypr/generated/user.lua"; do
        [ -e "$f" ] && continue
        [ -e "$f.default" ] || continue
        run cp "$f.default" "$f"
        ok "seeded $(basename "$f") from default"
    done
}

deploy_dotfiles() {
    seed_state
    link_tree "$DOTREPO/dotfiles/hypr"       "$HOME/.config/hypr"
    link_tree "$DOTREPO/dotfiles/quickshell" "$HOME/.config/quickshell"
    # dev environment: Zed, kitty, oh-my-posh, mise (themed to the DE palette)
    link_tree "$DOTREPO/dotfiles/zed"        "$HOME/.config/zed"
    link_tree "$DOTREPO/dotfiles/kitty"      "$HOME/.config/kitty"
    link_tree "$DOTREPO/dotfiles/oh-my-posh" "$HOME/.config/oh-my-posh"
    link_tree "$DOTREPO/dotfiles/mise"       "$HOME/.config/mise"
    # the shared shell config (zsh + bash + aliases + the rc-wiring script) and
    # the system-info fetch's configs (fastfetch, wearing the ewe logo)
    link_tree "$DOTREPO/dotfiles/shell"      "$HOME/.config/ewe-shell"
    link_tree "$DOTREPO/dotfiles/fastfetch"  "$HOME/.config/fastfetch"
    link_tree "$DOTREPO/dotfiles/fontconfig" "$HOME/.config/fontconfig"
    link_tree "$DOTREPO/dotfiles/mpv"        "$HOME/.config/mpv"
    # what Viewer replaced (0.44): their config only where one is still here
    link_tree_for zathura "$DOTREPO/dotfiles/zathura" "$HOME/.config/zathura"
    link_tree_for imv     "$DOTREPO/dotfiles/imv"     "$HOME/.config/imv"

    # systemd user units (portal-activation target + the shell respawn service)
    # are copied, not symlinked — systemd resolves symlinks oddly for unit files
    # and `daemon-reload` is cheap.
    run mkdir -p "$HOME/.config/systemd/user"
    run cp -f "$DOTREPO/systemd/hyprland-session.target" "$HOME/.config/systemd/user/"
    run cp -f "$DOTREPO/systemd/ewe.service"      "$HOME/.config/systemd/user/"
    # Remote (RFC-009): the per-user sshd behind "Share this computer" —
    # installed, never enabled here; `ewe-remote share on` enables it
    run cp -f "$DOTREPO/systemd/ewe-remote-sshd.service" "$HOME/.config/systemd/user/"
    # migrate: the unit was called hypr-shell.service before the ewe rename —
    # a stale copy would keep a second shell respawn loop alive
    if [ -f "$HOME/.config/systemd/user/hypr-shell.service" ]; then
        run systemctl --user disable --now hypr-shell.service 2>/dev/null || true
        run rm -f "$HOME/.config/systemd/user/hypr-shell.service"
    fi
    run systemctl --user daemon-reload 2>/dev/null || true
    ok "installed hyprland-session.target + ewe.service (shell respawn) + ewe-remote-sshd.service"
    neutralise_nextcloud_client
    seed_micro
    deploy_show_in_files
    deploy_portal              # ends with the bus and systemd re-reading their files
    hide_extra_entries
}

# link_tree_for <program> <src-dir> <dest-dir> — link_tree while the program is
# installed; without it, only our own old link goes (a user's folder never).
link_tree_for() {
    if command -v "$1" >/dev/null 2>&1; then link_tree "$2" "$3"; return; fi
    if [ -L "$3" ] && [ "$(readlink -f "$3")" = "$(readlink -f "$2")" ]; then
        run rm -f "$3"
        ok "removed $3 ($1 is not installed)"
    fi
}

# micro paints a colour theme of its own by default; `simple` uses the
# terminal's sixteen, which are the scheme's. Only while there are no settings:
# the file is the user's.
seed_micro() {
    [ -e "$HOME/.config/micro/settings.json" ] && return 0
    run mkdir -p "$HOME/.config/micro"
    run sh -c 'printf "{\n    \"colorscheme\": \"simple\"\n}\n" > "$1"' _ "$HOME/.config/micro/settings.json"
}

# "Show in folder" while Files is closed (bin/ewe-show-in-files says why).
deploy_show_in_files() {
    run install -Dm644 "$DOTREPO/system/files/org.freedesktop.FileManager1.service" \
        "$HOME/.local/share/dbus-1/services/org.freedesktop.FileManager1.service"
    run mkdir -p "$HOME/.local/bin"
    run ln -sfn "$DOTREPO/bin/ewe-show-in-files" "$HOME/.local/bin/ewe-show-in-files"
    run cp -f "$DOTREPO/systemd/ewe-show-in-files.service" "$HOME/.config/systemd/user/"
    ok "installed ewe-show-in-files (\"Show in folder\" opens Files)"
}

# One app per job in the launcher: system/applications/hidden.list names the
# entries that only came along with a package ewe needs for something else.
# Each gets a NoDisplay copy in the user's folder (it wins over the system's),
# ONLY while its package is installed as a dependency; an entry of the user's
# own, or eep's, is never touched, and a copy whose reason is gone goes too.
hide_extra_entries() {
    local list="$DOTREPO/system/applications/hidden.list"
    local sys="${EWE_SYSTEM_APPS:-/usr/share/applications}" dir="$HOME/.local/share/applications"
    local deps id pkg own kept=" " n=0
    [ -r "$list" ] && command -v pacman >/dev/null 2>&1 || return 0
    deps="$(pacman -Qdq 2>/dev/null)"
    run mkdir -p "$dir"
    while read -r id; do
        [ -r "$sys/$id" ] || continue
        pkg="$(pacman -Qqo "$sys/$id" 2>/dev/null)" || continue
        printf '%s\n' "$deps" | grep -qxF -- "$pkg" || continue
        own="$dir/$id"
        [ -e "$own" ] && ! grep -q '^X-Ewe-Hides=' "$own" && continue
        kept="$kept$id "; n=$((n + 1))
        # shellcheck disable=SC2016
        run sh -c 'awk -v id="$3" '"'"'
            /^\[/ { main = ($0 == "[Desktop Entry]"); print; if (main) print "NoDisplay=true\nX-Ewe-Hides=" id; next }
            main && /^NoDisplay=/ { next }
            { print }'"'"' "$1" > "$2"' _ "$sys/$id" "$own" "$id"
    done < <(sed 's/#.*//' "$list" | awk 'NF { print $1 }')
    for own in "$dir"/*.desktop; do
        [ -f "$own" ] && grep -q '^X-Ewe-Hides=' "$own" || continue
        case "$kept" in *" ${own##*/} "*) ;; *) run rm -f "$own" ;; esac
    done
    ok "launcher: $n entries that came along with other packages are hidden"
}

# RFC-006: the Nextcloud DESKTOP CLIENT is not part of ewe. We depend on
# the package only for `nextcloudcmd`, the headless engine ewe-sync drives,
# so the package cannot simply be dropped — nextcloudcmd goes with it.
#
# Hiding the launcher entry (system/applications/) was not enough: the
# package also ships a D-Bus activation file, so ANY caller that pokes
# com.nextcloudgmbh.Nextcloud makes systemd start `/usr/bin/nextcloud
# --background` — a second tray icon, account wizard and sync engine,
# competing with ewe-sync over the same folders. A user-level activation
# file wins over /usr/share, so point it at true; and mask the user unit
# so nothing can enable it later either.
neutralise_nextcloud_client() {
    if [ -e /usr/share/dbus-1/services/com.nextcloudgmbh.Nextcloud.service ]; then
        run mkdir -p "$HOME/.local/share/dbus-1/services"
        run sh -c "printf '%s\n' \
'[D-BUS Service]' \
'# ewe: neutralises nextcloud-client D-Bus activation. The package stays for' \
'# nextcloudcmd (the engine ewe-sync drives); its GUI is not part of ewe.' \
'Name=com.nextcloudgmbh.Nextcloud' \
'Exec=/bin/true' \
> '$HOME/.local/share/dbus-1/services/com.nextcloudgmbh.Nextcloud.service'"
        # `systemctl --user mask` needs a running user manager, which the
        # installer (and a first boot's early phases) does not have — on such
        # machines the unit stayed merely "disabled; preset: enabled" and a
        # later preset run started the client. The mask IS a symlink to
        # /dev/null in the user unit dir; make it by hand, unconditionally.
        run mkdir -p "$HOME/.config/systemd/user"
        run ln -sfn /dev/null "$HOME/.config/systemd/user/com.nextcloud.desktopclient.nextcloud.service"
        run systemctl --user daemon-reload 2>/dev/null || true
        # the client's own "launch on system startup" entry (it writes one the
        # first time it runs): hide it from any XDG-autostart runner too
        run mkdir -p "$HOME/.config/autostart"
        run sh -c "printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Nextcloud' 'Hidden=true' \
'# ewe: the Nextcloud desktop client is not part of ewe (ewe-sync syncs)' \
> '$HOME/.config/autostart/Nextcloud.desktop'"
        ok "nextcloud desktop client neutralised (nextcloudcmd kept for Sync)"
    fi
}

# The file picker (RFC-011). xdg-desktop-portal reads the user's routing
# (~/.config/xdg-desktop-portal) and portal files (~/.local/share/
# xdg-desktop-portal/portals) before the system's (checked on x-d-p 1.22), and
# the session bus reads ~/.local/share/dbus-1/services — so the whole backend
# deploys per user, without root, on both install paths (phase 50 and
# ewe-setup both run deploy_dotfiles).
deploy_portal() {
    local was_ours=0 cfg="$HOME/.config/xdg-desktop-portal"
    if [ -L "$cfg" ] && [ "$(readlink -f "$cfg")" = "$(readlink -f "$DOTREPO/dotfiles/xdg-desktop-portal")" ]; then
        was_ours=1
    fi
    link_tree "$DOTREPO/dotfiles/xdg-desktop-portal" "$cfg"
    run install -Dm644 "$DOTREPO/system/portal/ewe.portal" \
        "$HOME/.local/share/xdg-desktop-portal/portals/ewe.portal"
    run install -Dm644 "$DOTREPO/system/portal/org.freedesktop.impl.portal.desktop.ewe.service" \
        "$HOME/.local/share/dbus-1/services/org.freedesktop.impl.portal.desktop.ewe.service"
    run mkdir -p "$HOME/.local/bin"
    run ln -sfn "$DOTREPO/bin/ewe-portal" "$HOME/.local/bin/ewe-portal"
    run cp -f "$DOTREPO/systemd/ewe-portal.service" "$HOME/.config/systemd/user/"
    run systemctl --user daemon-reload 2>/dev/null || true
    # the bus picks up the new activation file; a running backend restarts on
    # the new code (it is started again on the next file dialog)
    run busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig 2>/dev/null || true
    run systemctl --user try-restart ewe-portal.service 2>/dev/null || true
    # the frontend reads its routing once, at start: restart it the first time
    # only (a restart ends any screen share in progress)
    if [ "$was_ours" = 0 ]; then
        run systemctl --user try-restart xdg-desktop-portal.service 2>/dev/null || true
    fi
    ok "installed ewe-portal (the file picker for every app)"
}
