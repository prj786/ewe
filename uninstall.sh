#!/usr/bin/env bash
# uninstall.sh — unlink the dotfiles and restore the most recent backup.
# Does NOT remove packages (leaving them is safer than guessing). Pass --purge
# to also disable the services this installer enabled.
set -u
DOTREPO="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"; export DOTREPO
. "$DOTREPO/lib/log.sh"

DRY_RUN=0; PURGE=0
for a in "$@"; do case "$a" in --dry-run) DRY_RUN=1;; --purge) PURGE=1;; esac; done
export DRY_RUN

# restore <dest> — if it's our symlink, remove it and restore the newest .bak.
restore() {
    local dest="$1"
    if [ -L "$dest" ] && readlink -f "$dest" | grep -q "$DOTREPO/dotfiles"; then
        run rm -f "$dest"; ok "unlinked $dest"
        local bak; bak="$(ls -dt "$dest".bak.* 2>/dev/null | head -1)"
        if [ -n "$bak" ]; then run mv "$bak" "$dest"; ok "restored $dest from $(basename "$bak")"; fi
    else
        info "not a hyprdots symlink, leaving as-is: $dest"
    fi
}

step "uninstall"
restore "$HOME/.config/hypr"
restore "$HOME/.config/quickshell"
restore "$HOME/.config/zed"
restore "$HOME/.config/kitty"
restore "$HOME/.config/oh-my-posh"
restore "$HOME/.config/mise"
restore "$HOME/.config/ewe-shell"
restore "$HOME/.config/fastfetch"
restore "$HOME/.config/xdg-desktop-portal"

# the file picker (RFC-011): files go back to the stock GTK dialog
run systemctl --user stop ewe-portal.service 2>/dev/null || true
for f in "$HOME/.config/systemd/user/ewe-portal.service" \
         "$HOME/.local/share/xdg-desktop-portal/portals/ewe.portal" \
         "$HOME/.local/share/dbus-1/services/org.freedesktop.impl.portal.desktop.ewe.service"; do
    [ -e "$f" ] && { run rm -f "$f"; ok "removed $(basename "$f")"; }
done
[ -L "$HOME/.local/bin/ewe-portal" ] && run rm -f "$HOME/.local/bin/ewe-portal"
run systemctl --user try-restart xdg-desktop-portal.service 2>/dev/null || true

# "Show in folder" goes back to whoever else answers it
for f in "$HOME/.config/systemd/user/ewe-show-in-files.service" \
         "$HOME/.local/share/dbus-1/services/org.freedesktop.FileManager1.service"; do
    [ -e "$f" ] && grep -q ewe-show-in-files "$f" && { run rm -f "$f"; ok "removed $(basename "$f")"; }
done
[ -L "$HOME/.local/bin/ewe-show-in-files" ] && run rm -f "$HOME/.local/bin/ewe-show-in-files"

# launcher entries ewe hid (hidden.list): the packages' own show again
for f in "$HOME/.local/share/applications"/*.desktop; do
    [ -f "$f" ] && grep -q '^X-Ewe-Hides=' "$f" && run rm -f "$f"
done

# the frame cap's way into Steam (ewe-game, written only while fps_cap is
# on): a `steam` in ~/.local/bin and a copy of Steam's entry — only ewe's,
# never the copy eep keeps to hide Steam's card (NoDisplay, X-Eep-Hides)
for f in "$HOME/.local/bin/steam" "$HOME/.local/share/applications/steam.desktop"; do
    if [ -f "$f" ] && grep -q -e '^# ewe-game: frame cap' -e '^X-Ewe-Game=frame-cap' "$f" 2>/dev/null \
       && ! grep -q -e '^X-Eep-Hides' -e '^NoDisplay=true' "$f" 2>/dev/null; then
        run rm -f "$f"; ok "removed $(basename "$f") (ewe's frame cap for Steam)"
    fi
done

# the Zed mime-override we copied into the user apps dir
if [ -e "$HOME/.local/share/applications/dev.zed.Zed.desktop" ]; then
    run rm -f "$HOME/.local/share/applications/dev.zed.Zed.desktop"; ok "removed dev.zed.Zed.desktop"
fi

if [ -e "$HOME/.config/systemd/user/hyprland-session.target" ]; then
    run rm -f "$HOME/.config/systemd/user/hyprland-session.target"
    run systemctl --user daemon-reload 2>/dev/null || true
    ok "removed hyprland-session.target"
fi

if [ -e /usr/local/share/wayland-sessions/hyprland-de.desktop ]; then
    sudo_run rm -f /usr/local/share/wayland-sessions/hyprland-de.desktop && ok "removed session entry"
fi

if [ "$PURGE" = "1" ]; then
    for u in greetd.service sddm.service; do
        systemctl is-enabled "$u" >/dev/null 2>&1 && sudo_run systemctl disable "$u"
    done
    warn "purge: display manager disabled — re-enable one before next boot or you'll land on a TTY."
    # the greeter's system-wide Geist (phase 30)
    if [ -d /usr/share/fonts/ewe ] || [ -e /etc/fonts/conf.d/60-ewe-geist.conf ]; then
        sudo_run rm -rf /usr/share/fonts/ewe && ok "removed /usr/share/fonts/ewe (the greeter's Geist)"
        sudo_run rm -f /etc/fonts/conf.d/60-ewe-geist.conf
        command -v fc-cache >/dev/null 2>&1 && { sudo_run fc-cache -f || true; }
    fi
    # the memory/journal/file-index drop-ins (system/tuning, phase 60)
    sudo_run sh "$DOTREPO/system/tuning/apply.sh" --remove || true
    # quiet laptop power (phase 30): the firmware's limits back, files gone
    sudo_run sh "$DOTREPO/system/power/apply.sh" --remove || true
fi

ok "uninstall done (packages left installed; use your package manager to remove them)"
