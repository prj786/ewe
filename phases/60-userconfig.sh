#!/usr/bin/env bash
# phase 60 — per-user defaults that don't need root: default apps, EDITOR, zram.

phase_userconfig() {
    step "60 · user config"

    # default applications (writes ~/.config/mimeapps.list — no Hyprland involvement)
    #
    # SEED, never clobber: these run on every re-run of the installer, and the
    # user's own choices (browser set to Zen, a different image viewer…) must
    # survive. A default is only written when the current handler is unset or
    # points at a desktop file that no longer exists (a dead default = the link/
    # double-click opens nothing, which is worse than re-seeding).
    _desktop_ok() { [ -n "$1" ] && { [ -r "/usr/share/applications/$1" ] || [ -r "$HOME/.local/share/applications/$1" ]; }; }
    if command -v xdg-settings >/dev/null 2>&1; then
        local cur_browser
        cur_browser="$(xdg-settings get default-web-browser 2>/dev/null)"
        if _desktop_ok "$cur_browser"; then
            info "default browser: keeping your choice ($cur_browser)"
        else
            for b in ewe-web.desktop helium.desktop firefox.desktop firefox-esr.desktop org.mozilla.firefox.desktop; do
                [ -r "/usr/share/applications/$b" ] && { run xdg-settings set default-web-browser "$b" && break; }
            done
        fi
    fi
    # Shipped desktop-entry overrides. Same id as the package's own entry, and
    # the user apps dir wins over /usr/share/applications, so each file here
    # replaces upstream's outright. Two live today: Zed (upstream declares only
    # text/plain; ours carries the full text/code MimeType list) and the
    # Nextcloud client (hidden — ewe-sync is the sync app; see the file).
    if [ -d "$DOTREPO/system/applications" ]; then
        run mkdir -p "$HOME/.local/share/applications"
        for _d in "$DOTREPO/system/applications/"*.desktop; do
            [ -r "$_d" ] || continue
            run cp -f "$_d" "$HOME/.local/share/applications/$(basename "$_d")"
        done
        unset _d
        run update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
    fi

    # Default apps. _mime <desktop> <mimes…> — sets each mime's default handler.
    # WARNS (not a silent skip) when the desktop file is missing: a wrong/renamed
    # id would otherwise leave the *previous* default in place (e.g. an uninstalled
    # KDE app from an earlier install), and a dead default = double-click in the
    # file manager opens nothing. The warning surfaces the bad id in the log.
    # Seed-only, same rule as the browser above: a mime the user has explicitly
    # set (in ~/.config/mimeapps.list) to a WORKING desktop file is their choice
    # — leave it. NOT `xdg-mime query default`, which falls back to the
    # mimeinfo cache's first claimant when nothing was chosen — that fallback
    # must not count as a choice, or fresh installs would never get seeded.
    _user_default() {
        awk -F= -v m="$1" '/^\[/{s=($0=="[Default Applications]")} s && $1==m {sub(/;.*/,"",$2); print $2; exit}' \
            "$HOME/.config/mimeapps.list" 2>/dev/null
    }
    _mime() {
        local d="$1"; shift
        if [ ! -r "/usr/share/applications/$d" ] && [ ! -r "$HOME/.local/share/applications/$d" ]; then
            warn "default-apps: $d not installed — no handler set for: $*"
            return 0
        fi
        local m cur; for m in "$@"; do
            cur="$(_user_default "$m")"
            if _desktop_ok "$cur"; then continue; fi
            run xdg-mime default "$d" "$m"
        done
    }
    # 0.44: ewe's own apps replaced Nemo, Engrampa, imv, Zathura and mpv. A mime
    # still pointing at one of those RETIRED ewe defaults moves once (same marker
    # as packaging/ewe-setup); any other choice is the user's and stays.
    _mime_take() {
        local old="$1" new="$2"; shift 2
        [ -r "/usr/share/applications/$new" ] || [ -r "$HOME/.local/share/applications/$new" ] || return 0
        local m; for m in "$@"; do
            [ "$(_user_default "$m")" = "$old" ] && run xdg-mime default "$new" "$m"
        done
        return 0
    }
    if command -v xdg-mime >/dev/null 2>&1; then
        _mime ewe-files-app.desktop    inode/directory
        # Zed is the default text + code editor (micro covers \$EDITOR in a TTY).
        _mime dev.zed.Zed.desktop text/plain text/markdown text/html text/css text/javascript \
              application/json application/javascript application/xml text/xml application/x-yaml \
              text/x-python text/x-csrc text/x-chdr text/x-c++src application/x-shellscript \
              text/x-rust text/x-go
        _mime ewe-viewer.desktop       application/pdf application/epub+zip application/vnd.comicbook+zip application/vnd.comicbook-rar \
              application/vnd.openxmlformats-officedocument.wordprocessingml.document \
              application/vnd.openxmlformats-officedocument.spreadsheetml.sheet application/vnd.oasis.opendocument.spreadsheet \
              text/csv image/png image/jpeg image/gif image/webp image/bmp image/tiff image/avif image/svg+xml
        _mime ewe-player.desktop       video/mp4 video/x-matroska video/webm video/quicktime video/x-msvideo video/mpeg video/ogg video/x-flv \
              video/3gpp video/x-ms-wmv audio/mpeg audio/flac audio/ogg audio/x-vorbis+ogg audio/opus audio/x-opus+ogg \
              audio/wav audio/x-wav audio/mp4 audio/x-m4a audio/aac audio/x-ms-wma audio/x-ape audio/webm
        _mime ewe-files-app.desktop    application/zip application/x-tar application/gzip application/x-xz \
              application/x-bzip2 application/x-7z-compressed application/x-rar application/vnd.rar application/zstd \
              application/x-compressed-tar application/x-xz-compressed-tar application/x-zstd-compressed-tar
        # Double-clicking a downloaded .AppImage opens Komble's install flow
        # (shared-mime-info tags type-2 AppImages as vnd.appimage, type-1 as
        # x-iso9660-appimage; x-appimage covers older tag variants).
        _mime komble.desktop           application/vnd.appimage application/x-iso9660-appimage application/x-appimage
        # Mail (0.51) writes the mail a mailto: link starts — unless you chose
        # another mail app (Settings → Default apps → Mail)
        _mime io.github.prj786.ewe-mail.desktop x-scheme-handler/mailto
        local apps_stamp="${XDG_STATE_HOME:-$HOME/.local/state}/ewe/default-apps-0.44.done"
        if [ ! -e "$apps_stamp" ] && [ -r /usr/share/applications/ewe-files-app.desktop ]; then
            _mime_take nemo.desktop ewe-files-app.desktop inode/directory
            _mime_take engrampa.desktop ewe-files-app.desktop application/zip application/x-tar application/gzip application/x-xz \
              application/x-bzip2 application/x-7z-compressed application/x-rar application/vnd.rar application/zstd \
              application/x-compressed-tar application/x-xz-compressed-tar application/x-zstd-compressed-tar
            _mime_take imv.desktop ewe-viewer.desktop application/pdf application/epub+zip application/vnd.comicbook+zip application/vnd.comicbook-rar \
              application/vnd.openxmlformats-officedocument.wordprocessingml.document \
              application/vnd.openxmlformats-officedocument.spreadsheetml.sheet application/vnd.oasis.opendocument.spreadsheet \
              text/csv image/png image/jpeg image/gif image/webp image/bmp image/tiff image/avif image/svg+xml
            _mime_take org.pwmt.zathura.desktop ewe-viewer.desktop application/pdf application/epub+zip application/vnd.comicbook+zip application/vnd.comicbook-rar \
              application/vnd.openxmlformats-officedocument.wordprocessingml.document \
              application/vnd.openxmlformats-officedocument.spreadsheetml.sheet application/vnd.oasis.opendocument.spreadsheet \
              text/csv image/png image/jpeg image/gif image/webp image/bmp image/tiff image/avif image/svg+xml
            _mime_take mpv.desktop ewe-player.desktop video/mp4 video/x-matroska video/webm video/quicktime video/x-msvideo video/mpeg video/ogg video/x-flv \
              video/3gpp video/x-ms-wmv audio/mpeg audio/flac audio/ogg audio/x-vorbis+ogg audio/opus audio/x-opus+ogg \
              audio/wav audio/x-wav audio/mp4 audio/x-m4a audio/aac audio/x-ms-wma audio/x-ape audio/webm
            if [ "${DRY_RUN:-0}" != "1" ]; then mkdir -p "${apps_stamp%/*}"; touch "$apps_stamp"; fi
        fi
        # 0.54: Web is ewe's browser (RFC-013's cut-over). A default still
        # on the Electron ewe Browser — ewe's own earlier default — moves to
        # Web once (marker below); a browser you picked is left alone.
        local web_stamp="${XDG_STATE_HOME:-$HOME/.local/state}/ewe/default-browser-ewe-web.done"
        if [ ! -e "$web_stamp" ] && [ -r /usr/share/applications/ewe-web.desktop ]; then
            _mime_take ewe-browser.desktop ewe-web.desktop x-scheme-handler/http x-scheme-handler/https \
              text/html application/xhtml+xml
            [ "$(xdg-settings get default-web-browser 2>/dev/null)" = ewe-browser.desktop ] \
                && run xdg-settings set default-web-browser ewe-web.desktop
            if [ "${DRY_RUN:-0}" != "1" ]; then mkdir -p "${web_stamp%/*}"; touch "$web_stamp"; fi
        fi
        # 0.54: the dock's ewe Browser pin moves to Web with the default
        # browser, once (marker below), in its place; a pin list without it, or
        # one that has Web already, is left as it is.
        local pin_stamp="${XDG_STATE_HOME:-$HOME/.local/state}/ewe/pin-ewe-web.done"
        if [ ! -e "$pin_stamp" ] && [ -r /usr/share/applications/ewe-web.desktop ] && command -v ewe-conf >/dev/null 2>&1; then
            local pins="$(ewe-conf get apps.pinned 2>/dev/null | python3 -c '
import json, sys
try:
    a = json.load(sys.stdin)
except ValueError:
    sys.exit()
if isinstance(a, list) and "ewe-browser.desktop" in a and "ewe-web.desktop" not in a:
    print(json.dumps(["ewe-web.desktop" if p == "ewe-browser.desktop" else p for p in a]))
')"
            [ -n "$pins" ] && run ewe-conf set apps.pinned "$pins" >/dev/null 2>&1
            if [ "${DRY_RUN:-0}" != "1" ]; then mkdir -p "${pin_stamp%/*}"; touch "$pin_stamp"; fi
        fi
        # 0.55: the Electron ewe Browser's own "Start with ewe" entry kept it
        # running at every login after Web replaced it (~740 MB doing
        # nothing): it goes, once (marker below) — packaging/ewe-setup's twin.
        # 0.57.1: the package is gone too (phase 20 removes it, the ewe
        # package replaces it), so the sweep runs once more under a new marker
        # (the 0.55 one was startup-ewe-browser.done).
        local sa_stamp="${XDG_STATE_HOME:-$HOME/.local/state}/ewe/startup-ewe-browser-gone.done"
        if [ ! -e "$sa_stamp" ] && [ -r /usr/share/applications/ewe-web.desktop ] && command -v ewe-conf >/dev/null 2>&1; then
            local sa="$(ewe-conf get apps.startup 2>/dev/null | python3 -c '
import json, sys
try:
    a = json.load(sys.stdin)
except ValueError:
    sys.exit()
if not isinstance(a, list):
    sys.exit()
def old(e):
    w = str(e.get("exec", "")).split()
    return bool(w) and w[0].rsplit("/", 1)[-1] == "ewe-browser"
b = [e for e in a if not (isinstance(e, dict) and old(e))]
if len(b) != len(a):
    print(json.dumps(b))
')"
            [ -n "$sa" ] && run ewe-conf set --no-hooks apps.startup "$sa" >/dev/null 2>&1
            if [ "${DRY_RUN:-0}" != "1" ]; then mkdir -p "${sa_stamp%/*}"; touch "$sa_stamp"; fi
        fi
    fi


    # GTK/GIO reads ~/.config/mimeapps.list directly — there is no KDE ksycoca cache
    # to rebuild. Just refresh the desktop-file/mimeinfo cache so "Open With" lists
    # are current (covers the Zed override we copied into the user apps dir above).
    if command -v update-desktop-database >/dev/null 2>&1; then
        run update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
    fi

    # Verify: print what the common types now resolve to. If any row shows a dead
    # handler (e.g. a leftover org.kde.*.desktop that's no longer installed),
    # double-click won't open it — and this surfaces it instead of failing silently.
    if command -v xdg-mime >/dev/null 2>&1 && [ "${DRY_RUN:-0}" != "1" ]; then
        info "default handlers (double-click targets):"
        for t in inode/directory text/plain image/png image/jpeg application/pdf video/mp4 application/zip; do
            printf '    %-20s → %s\n' "$t" "$(xdg-mime query default "$t" 2>/dev/null || echo '(none)')"
        done
    fi

    # Nemo right-click actions: "Compress…" / "Extract Here" / "Extract To…" via
    # engrampa, "Set as Wallpaper" (+ its script, run from the same folder).
    # Shipped in the repo, copied to the user's Nemo actions dir (Nemo loads
    # *.nemo_action). packaging/ewe-setup does the same for pacman installs.
    if [ -d "$DOTREPO/system/nemo-actions" ] && command -v nemo >/dev/null 2>&1; then
        run mkdir -p "$HOME/.local/share/nemo/actions"
        run sh -c "cp -f '$DOTREPO/system/nemo-actions/'*.nemo_action '$DOTREPO/system/nemo-actions/'*.sh '$HOME/.local/share/nemo/actions/' 2>/dev/null || true"
    fi

    # Nemo: bare window — no sidebar, menubar, toolbar, or status bar; just the
    # folder contents (the window is already titlebar-less under Hyprland).
    # Seeded ONCE (stamp): these are the very keys Nemo rewrites when the user
    # toggles the UI back on (F9 = sidebar, Alt = menubar), so re-applying every
    # run would keep reverting the user's own choice. gsettings needs a session
    # DBus — best-effort here; autostart.sh runs the identical seed at login to
    # cover an install done from a bare TTY.
    local nemo_stamp="${XDG_STATE_HOME:-$HOME/.local/state}/ewe/nemo-chrome.seeded"
    if command -v gsettings >/dev/null 2>&1 && command -v nemo >/dev/null 2>&1 && [ ! -e "$nemo_stamp" ]; then
        if run gsettings set org.nemo.window-state start-with-sidebar false 2>/dev/null; then
            run gsettings set org.nemo.window-state start-with-menu-bar false 2>/dev/null || true
            run gsettings set org.nemo.window-state start-with-toolbar false 2>/dev/null || true
            run gsettings set org.nemo.window-state start-with-status-bar false 2>/dev/null || true
            if [ "${DRY_RUN:-0}" != "1" ]; then mkdir -p "${nemo_stamp%/*}"; touch "$nemo_stamp"; fi
            ok "nemo set to bare-window mode (pure folder view; F9 brings the sidebar back)"
        else
            info "gsettings has no session bus here — nemo bare-window seed will run at first login instead."
        fi
    fi

    # Nemo "Open in Terminal" now comes from the dconf SYSTEM db that phase 30
    # installs (system/dconf/ewe.d/10-terminal), because a `gsettings set` here
    # only ever helped a machine that reached this phase — and one that had
    # not was left with Cinnamon's schema default, gnome-terminal, which ewe
    # does not install.
    #
    # What is left to do is undo our own past writes: a value in the USER db
    # SHADOWS the system default forever, so an earlier ewe that set this key
    # would permanently pin the machine to whatever it wrote. Reset it — but
    # only when it still holds a value we recognise as ours or as the broken
    # default, never a terminal the user deliberately chose.
    #
    # The key lives at /org/cinnamon/desktop/APPLICATIONS/terminal/ (the
    # schema's path, not its id) — until 0.43.1 this read and reset
    # .../default-applications/terminal/, which nothing uses, so an old
    # `gsettings set … kitty` stayed in the user db. `dconf read` shows the
    # user db first, so a value equal to the system default reads the same;
    # resetting it is harmless either way.
    if command -v dconf >/dev/null 2>&1; then
        _term_now="$(dconf read /org/cinnamon/desktop/applications/terminal/exec 2>/dev/null || true)"
        case "$_term_now" in
            "'kitty'"|"'gnome-terminal'")
                run dconf reset /org/cinnamon/desktop/applications/terminal/exec || true
                run dconf reset /org/cinnamon/desktop/applications/terminal/exec-arg || true
                ok "nemo: dropped the per-user terminal override; the system default (ewe-terminal-here) applies"
                ;;
        esac
        unset _term_now
    fi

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

    # (The Mocu cursor and Papirus, the icons' drawings, are installed system-wide
    # in phase 20; colorscheme.sh below paints Papirus in the scheme's colours.)

    # default app appearance: dark across GTK + Qt + KDE, tinted with the default
    # accent. Writes the toolkit config files now (gsettings is best-effort from a
    # TTY; Quickshell re-applies it live at first login, then honours user-theme.json).
    # Coexist: colorscheme.sh writes GLOBAL GTK/gsettings theming (and the shell
    # re-applies it at every startup), so your OTHER session (e.g. Sway) picks up
    # the DE's dark + accent look too. Snapshot the current theme first so a single
    # `theme-backup.<stamp>/restore.sh` reverts it. (Run install.sh as your normal
    # user — under sudo, gsettings would read root's empty theme, not yours.)
    # The snapshot lives in the XDG state dir — NOT under ~/.config/hypr, which is
    # a symlink into the git checkout (link_tree), where it would dirty the repo.
    # Only the FIRST run snapshots: a re-run would capture the already-recoloured
    # theme — restoring that is exactly what this backup exists to undo.
    if [ "${COEXIST:-0}" = "1" ]; then
        local tbroot="${XDG_STATE_HOME:-$HOME/.local/state}/ewe"
        local tb="$tbroot/theme-backup.$RUN_STAMP"
        if compgen -G "$tbroot/theme-backup.*" >/dev/null 2>&1; then
            info "pre-ewe theme snapshot already exists under $tbroot — keeping it."
        elif [ "${DRY_RUN:-0}" = "1" ]; then
            info "would back up current GTK/gsettings theme to $tb/ (with restore.sh)"
        else
            mkdir -p "$tb"
            [ -r "$HOME/.config/gtk-3.0/settings.ini" ] && cp -f "$HOME/.config/gtk-3.0/settings.ini" "$tb/gtk-3.0-settings.ini"
            [ -r "$HOME/.config/gtk-4.0/settings.ini" ] && cp -f "$HOME/.config/gtk-4.0/settings.ini" "$tb/gtk-4.0-settings.ini"
            {
                printf '#!/usr/bin/env bash\n# Restore the GTK/gsettings theme that was active before ewe (coexist mode).\nset -u\n'
                if command -v gsettings >/dev/null 2>&1; then
                    local k v
                    for k in gtk-theme icon-theme cursor-theme color-scheme font-name; do
                        v="$(gsettings get org.gnome.desktop.interface "$k" 2>/dev/null)"
                        [ -n "$v" ] && printf 'gsettings set org.gnome.desktop.interface %s %s\n' "$k" "$v"
                    done
                fi
                # $(dirname)-relative so the snapshot keeps working if the dir moves
                [ -f "$tb/gtk-3.0-settings.ini" ] && printf 'cp -f "$(dirname "$0")/gtk-3.0-settings.ini" "$HOME/.config/gtk-3.0/settings.ini"\n'
                [ -f "$tb/gtk-4.0-settings.ini" ] && printf 'cp -f "$(dirname "$0")/gtk-4.0-settings.ini" "$HOME/.config/gtk-4.0/settings.ini"\n'
                printf 'echo "Restored the pre-ewe GTK theme."\n'
            } > "$tb/restore.sh"
            chmod +x "$tb/restore.sh"
            ok "backed up current GTK theme -> $tb/restore.sh"
        fi
    fi

    local cs="$HOME/.config/quickshell/scripts/colorscheme.sh"
    if [ -r "$cs" ]; then
        run sh "$cs" dark && ok "default appearance set to dark (GTK + Qt fallback)"
    else
        info "colorscheme.sh not found yet (dotfiles not linked?) — skipping appearance default."
    fi

    # EDITOR/VISUAL for the user shell (idempotent: only append once)
    local rc="$HOME/.profile"
    if [ -w "$rc" ] || [ ! -e "$rc" ]; then
        if ! grep -q 'hypr-shell: default editor\|ewe: default editor' "$rc" 2>/dev/null; then
            run sh -c "printf '\n# ewe: default editor (terminal — a GUI editor cannot serve a TTY)\nexport EDITOR=micro VISUAL=micro\n' >> '$rc'"
        fi
    fi

    # ── Node toolchain via mise (no system nodejs) ──
    # mise owns Node here. Provision Node LTS + pnpm + the front-end language
    # servers/formatter declared in dotfiles/mise/config.toml. The shims dir is
    # also added to PATH by start-hyprland.sh so GUI-launched apps (Zed, kitty
    # tools) find them without an interactive shell. The mise ACTIVATION in the
    # rc files is done by shell-setup.sh below, which owns all rc wiring.
    if [ "${DEV:-0}" != "1" ]; then
        info "dev toolchain: skipped (opt-in) — re-run with --dev to provision the Node/LSP stack via mise."
    elif command -v mise >/dev/null 2>&1; then
        run mise trust "$HOME/.config/mise/config.toml" 2>/dev/null || true
        if [ "${DRY_RUN:-0}" = "1" ]; then
            info "would run 'mise install' (node LTS, pnpm, TS/CSS/HTML/JSON/Tailwind/Vue/Svelte servers, prettier)"
        else
            info "provisioning Node toolchain via mise (this builds/downloads node + npm tools)…"
            run mise install || warn "mise install reported errors — run 'mise install' again after login."
        fi
    else
        warn "mise not installed — Node toolchain not provisioned (install mise, then 'mise install')."
    fi

    # ── shell wiring: zsh (the terminal shell), the prompt, and mise activation ──
    # ONE place, used by BOTH install paths (this phase AND packaging/ewe-setup):
    # dotfiles/shell/shell-setup.sh idempotently adds ONE marked block to
    # ~/.zshrc / ~/.bashrc that sources the shared config (~/.config/ewe-shell/),
    # and migrates the old inline blocks this phase used to write directly (the
    # oh-my-posh prompt + mise activation) so the prompt is never set up twice.
    # The user's own rc lines are untouched; their overrides go after the marker.
    if [ -x "$DOTREPO/dotfiles/shell/shell-setup.sh" ]; then
        run "$DOTREPO/dotfiles/shell/shell-setup.sh"
    else
        warn "shell-setup.sh not found — shell config not wired into the rc files."
    fi

    # Game mode (0.42): GameMode's config (ewe-game setup — the start/end
    # hooks, and no pinned CPU governor on an integrated-GPU-only machine);
    # a gamemode.ini the user wrote is left alone. ewe-setup does the same.
    if [ -x "$DOTREPO/bin/ewe-game" ]; then
        run "$DOTREPO/bin/ewe-game" setup || true
    fi
    # the shell's copy of [desktop.game] from ewe.conf (no level written
    # there = auto, not the "ultra" older versions put in user-theme.json);
    # same as packaging/ewe-setup
    if [ -x "$DOTREPO/bin/ewe-conf" ]; then
        run "$DOTREPO/bin/ewe-conf" apply --only game --no-hooks >/dev/null 2>&1 || true
        # Glass's blur rule covers every panel now (2026-12): write user.lua
        # again where Glass is on; same as packaging/ewe-setup
        if grep -q ewe-bar-blur "${XDG_CONFIG_HOME:-$HOME/.config}/hypr/generated/user.lua" 2>/dev/null; then
            run "$DOTREPO/bin/ewe-conf" apply --only layout --no-hooks >/dev/null 2>&1 || true
        fi
    fi

    # ── First-party plugins (0.25, plan D1–D3) — the same two steps
    # packaging/ewe-setup runs, for the git/tarball path that never seeded
    # anything before: `seed` puts in the bundle's default plugins (none
    # today) and refreshes bundled copies; `migrate` installs, ONCE, the
    # plugins that replace features an upgrader had built in. EWE_PREVIOUS
    # (install.sh, decided before phase 50 could create ewe.conf) says a
    # previous ewe lived on this account; a fresh machine records them as
    # considered and installs none. --no-restart: the shell is not running under the
    # installer, and systemctl --user is not what this phase is for.
    if [ -x "$DOTREPO/bin/ewe-plugin" ] && [ -d "$DOTREPO/plugins" ]; then
        run "$DOTREPO/bin/ewe-plugin" seed "$DOTREPO/plugins" --no-restart || warn "ewe-plugin seed reported errors"
        if [ "${EWE_PREVIOUS:-0}" = "1" ]; then
            run "$DOTREPO/bin/ewe-plugin" migrate --no-restart || warn "ewe-plugin migrate reported errors"
            ok "plugins: previous ewe install detected — the ones that replace built-in features were kept"
        else
            run "$DOTREPO/bin/ewe-plugin" migrate --fresh --no-restart || true
            info "plugins: fresh install — none installed (opt in from Komble → Plugins or the Welcome screen)"
        fi
    fi

    # RFC-001 [system]: record what this run made the machine into. Only ever
    # raises flags — the file is the memory, not the off switch.
    if [ -x "${EWE_CONF_BIN:-}" ] && [ "${DRY_RUN:-0}" != "1" ]; then
        [ "${GAMING:-0}" = "1" ] && run "$EWE_CONF_BIN" set --no-hooks system.gaming true
        [ "${DEV:-0}" = "1" ]    && run "$EWE_CONF_BIN" set --no-hooks system.development true
        ok "profiles recorded in $("$EWE_CONF_BIN" path)"
    fi

    # zram — compressed swap in RAM — on EVERY machine, not only laptops. It
    # was laptop-only, and the owner's work desktop (no swap at all) ran out
    # of memory on 2026-10-28: the browser was OOM-killed and Tailscale's
    # relay timed out under the pressure. A desktop has more RAM, not
    # unlimited RAM. Ship a sane generator config only if none exists — an
    # admin's own zram-generator.conf is never overwritten. It takes effect
    # at the next boot (systemd-zram-setup@zram0 is generated from it).
    if [ ! -e /etc/systemd/zram-generator.conf ]; then
        info "writing /etc/systemd/zram-generator.conf (zstd, capped at 8G)"
        if [ "${DRY_RUN:-0}" != "1" ]; then
            printf '[zram0]\nzram-size = min(ram, 8192)\ncompression-algorithm = zstd\n' \
                | sudo_run tee /etc/systemd/zram-generator.conf >/dev/null && ok "zram configured (active after the next boot)"
        fi
    fi
    # memory/journal/file-index tuning to match (2026-11-08): zswap off and
    # swappiness 180 with zram, THP madvise, 1 GB journal, no plocate scan at
    # boot. One script for this phase, the package and uninstall --purge.
    sudo_run sh "$DOTREPO/system/tuning/apply.sh" || true

    ok "user config done"
}
