#!/usr/bin/env bash
# phase 90 — verification checklist. Read-only; prints a green/red summary.
# Most session checks only pass once logged into Hyprland; re-run after login:
#   bash install.sh --check-only

# _check "<label>" <cmd...> — green tick on success, red cross on fail
_check() { local label="$1"; shift; if "$@" >/dev/null 2>&1; then printf '  %s✓%s %s\n' "$C_G" "$C_0" "$label"; else printf '  %s✗%s %s\n' "$C_R" "$C_0" "$label"; fi; }
# _note "<label>" — neutral, non-failing line (for things that are expected to be N/A)
_note()  { printf '  %s•%s %s\n' "$C_DIM" "$C_0" "$1"; }
# running under a VM/container? hardware GPU accel is expected to be absent there.
_in_vm() { systemd-detect-virt -q 2>/dev/null; }

phase_postcheck() {
    step "90 · verification"
    echo "  (✗ on session items is expected until you log into the Hyprland session)"

    _check "binaries: Hyprland + qs present"      sh -c 'command -v Hyprland && command -v qs'
    _check "AUR helper present (paru or yay)"     sh -c 'command -v paru || command -v yay'
    # greetd is skipped on purpose by --coexist (your own login manager stays in
    # charge), so only verify the greeter stack when greetd was actually installed.
    if pkg_present greetd; then
        _check "greeter: greetd + regreet + cage"     sh -c 'pacman -Qq greetd && pacman -Qq greetd-regreet && pacman -Qq cage'
        _check "greeter: Quickshell config installed"  test -r /etc/xdg/quickshell/ewe-greeter/shell.qml
        _check "greeter: Geist installed system-wide"  sh -c 'test -r /usr/share/fonts/ewe/Geist-Variable.woff2 && test -r /etc/fonts/conf.d/60-ewe-geist.conf'
    else
        _note "greeter: not installed (coexist — your login manager lists 'Ewe')"
    fi
    _check "fully Wayland: no xorg-server"         sh -c '! pacman -Qq xorg-server 2>/dev/null'
    _check "apps: Files"                       sh -c 'command -v ewe-files-app'
    _check "apps: Player + Viewer"         sh -c 'command -v ewe-player && command -v ewe-viewer'
    # apps live in /Applications (ewe 0.53): eep 0.5 or newer, whose package
    # makes the folder (an older eep keeps its cards in ~/Applications)
    _check "apps: eep 0.5+ and /Applications"      sh -c '[ "$(vercmp "$(pacman -Q eep 2>/dev/null | awk "{print \$2}")" 0.5.0beta)" -ge 0 ] && test -d /Applications'
    _check "codecs: FFmpeg in GStreamer (gst-libav)" sh -c 'gst-inspect-1.0 avdec_h264 >/dev/null 2>&1'
    _check "theming: qt6ct fallback present"       sh -c 'pacman -Qq qt6ct'
    _check "theming: Papirus icons installed"      test -d /usr/share/icons/Papirus-Dark
    _check "theming: icons in the scheme's colours" sh -c 'd="$(sed -n "s/^gtk-icon-theme-name=//p" "${XDG_CONFIG_HOME:-$HOME/.config}/gtk-3.0/settings.ini")"; case "$d" in Ewe-*) test -f "${XDG_DATA_HOME:-$HOME/.local/share}/icons/$d/index.theme" ;; *) false ;; esac'
    _check "theming: Mocu cursor installed"        test -d /usr/share/icons/Mocu-White-Right
    _check "theming: ewe's cursors installed"      test -e /usr/share/icons/Ewe-White/cursors/left_ptr
    _check "session target active"                systemctl --user is-active hyprland-session.target
    _check "portal: xdg-desktop-portal active"    systemctl --user is-active xdg-desktop-portal.service
    _check "portal: hyprland backend active"      systemctl --user is-active xdg-desktop-portal-hyprland.service
    _check "portal: gtk backend active"           systemctl --user is-active xdg-desktop-portal-gtk.service
    # RFC-011: every app's Open/Save/Open with goes to ewe-portal (the shell
    # draws it); routing.ewe is what xdg-desktop-portal will actually use
    _check "portal: files and Open with go to ewe" sh -c '"$0" status | grep -q "\"ewe\": true"' "$DOTREPO/bin/ewe-portal"
    _check "portal: ewe file picker can start"    sh -c '"$0" status | grep -q "\"backend_activatable\": true"' "$DOTREPO/bin/ewe-portal"
    _check "audio: a default sink exists"         sh -c 'wpctl status 2>/dev/null | grep -qi sink'
    _check "audio: SOF + UCM firmware present"     sh -c 'pacman -Qq sof-firmware && pacman -Qq alsa-ucm-conf'
    _check "network: NetworkManager active"       systemctl is-active NetworkManager.service
    # without it a slow DHCP server gets 45 s, then NM blocks the cable ~5 min
    _check "network: a cable keeps asking for an address" test -r /etc/NetworkManager/conf.d/20-ewe-wired.conf
    _check "network: Wi-Fi keeps its radio awake" test -r /etc/NetworkManager/conf.d/30-ewe-wifi.conf
    # every chassis since 2026-10-28 (a desktop with no swap ran out of memory)
    _check "memory: zram swap configured"           test -r /etc/systemd/zram-generator.conf
    # a VPN client (Tailscale) rewriting a plain resolv.conf = no DNS without the VPN
    _check "dns: systemd-resolved owns resolv.conf" sh -c 'systemctl is-active -q systemd-resolved && [ "$(readlink /etc/resolv.conf)" = /run/systemd/resolve/stub-resolv.conf ]'
    # L2TP/IPsec = IKEv1; only libreswan still speaks it (strongSwan 6.1 does not)
    # and only with the policy line phase 30 writes — both, or "The VPN service
    # failed to start" on every L2TP profile
    _check "vpn: L2TP/IPsec backend is libreswan" sh -c 'ipsec --version 2>/dev/null | grep -qi libreswan'
    _check "vpn: IKEv1 accepted (ipsec.conf)"      grep -qE '^[[:space:]]*ikev1-policy[[:space:]]*=[[:space:]]*accept' /etc/ipsec.conf
    _check "power: power-profiles-daemon active"   systemctl is-active power-profiles-daemon.service
    _check "bluetooth: service active"            systemctl is-active bluetooth.service
    # the shell's pairing agent (BtAgent) is python — without these two nothing
    # answers "confirm 123456?" and only Just-Works devices pair from the GUI
    _check "bluetooth: agent deps (python-dbus, python-gobject)" sh -c 'pacman -Qq python-dbus && pacman -Qq python-gobject'
    _check "bluetooth: main.conf re-pairing enabled" grep -qE '^[[:space:]]*JustWorksRepairing[[:space:]]*=[[:space:]]*always' /etc/bluetooth/main.conf
    # Cast to TV (control-centre tile). Miracast additionally needs a Wi-Fi card
    # with Wi-Fi Direct (P2P) — hardware, so a note rather than a red cross; the
    # Chromecast path works regardless.
    _check "portal: ewe share picker installed"      test -x /usr/local/bin/ewe-share-picker
    _check "gtk: 'Find New Applications' opens Komble" sh -c 'test -x /usr/local/bin/gnome-software || test -x /usr/bin/gnome-software'
    # screencopy freeze fix: three upstream commits after xdph 1.4.1 (#424/#425); we ship them as 1.4.1-2.1 (packages/patched; Arch's stock 1.4.1-2 of 2026-09 is the freeze build, so -1.1 would pass it)
    _check "portal: screencopy freeze fix (xdph ≥ 1.4.1-2.1)" sh -c '[ "$(vercmp "$(pacman -Q xdg-desktop-portal-hyprland 2>/dev/null | awk "{print \$2}")" 1.4.1-2.1)" -ge 0 ]'
    if gst-inspect-1.0 vah264enc >/dev/null 2>&1; then _note "cast: hardware H.264 encoder (vah264enc) available"
    else _note "cast: no VA-API H.264 encoder — software x264 (sudo pacman -S gst-plugin-va)"; fi
    if iw reg get 2>/dev/null | grep -q 'country 00'; then _note "wifi: regulatory domain unset (world) — 5 GHz Wi-Fi Direct/hotspot disabled; set WIRELESS_REGDOM in /etc/conf.d/wireless-regdom"
    else _note "wifi: regulatory domain $(iw reg get 2>/dev/null | awk '/^country/{print $2; exit}' | tr -d :)"; fi
    _check "cast: Wi-Fi power-save hook (Miracast stays connected)" test -x /etc/NetworkManager/dispatcher.d/50-ewe-cast-powersave
    _check "cast: gnome-network-displays installed"  sh -c 'command -v gnome-network-displays'
    _check "cast: avahi-daemon active (Chromecast discovery)" systemctl is-active avahi-daemon.service
    if ! command -v iw >/dev/null 2>&1; then _note "cast: iw missing — can't verify Wi-Fi Direct (Miracast) support"
    elif iw list 2>/dev/null | grep -qE 'P2P-client|P2P-GO'; then _note "cast: Wi-Fi card supports Wi-Fi Direct (Miracast OK)"
    else _note "cast: Wi-Fi card reports NO Wi-Fi Direct — Miracast unavailable, Chromecast still works"; fi
    # Wi-Fi/GPU firmware lives in linux-firmware; usually pulled by the kernel, but a
    # truly stripped base can lack it — note (don't fail) so a dead radio is explained.
    if pkg_present linux-firmware; then _note "firmware: linux-firmware present"
    else _note "firmware: linux-firmware NOT found — Wi-Fi/GPU may fail (sudo pacman -S linux-firmware)"; fi
    # CPU microcode: the vendor ucode package should be installed on real hardware.
    # In a VM the host applies microcode, so it's a neutral note, not a red ✗.
    if _in_vm; then
        _note "CPU microcode: skipped (VM — host applies it)"
    elif [ "${CPU_VENDOR:-unknown}" = intel ] || [ "${CPU_VENDOR:-unknown}" = amd ]; then
        _check "CPU microcode: ${CPU_VENDOR}-ucode installed" sh -c "pacman -Qq ${CPU_VENDOR}-ucode"
    else
        _note "CPU microcode: CPU vendor unknown — no intel/amd-ucode"
    fi
    # GPU hardware accel is expected to be unavailable in a VM (software rendering),
    # so don't flag it red there — just note it.
    if _in_vm; then
        _note "GPU: hardware accel skipped (VM — software rendering)"
    else
        _check "GPU: VAAPI entrypoint available"      sh -c 'vainfo 2>/dev/null | grep -q VAEntrypoint'
        _check "GPU: a Vulkan device is visible"      sh -c 'vulkaninfo --summary 2>/dev/null | grep -qi deviceName'
    fi
    # grim uses wlr-screencopy, which is unreliable on a VM's software-rendered
    # virtio-gpu (the capture can come back empty). Real check on hardware; in a
    # VM it's a neutral note, not a red ✗ — screenshots work fine on real GPUs.
    if _in_vm; then
        _note "screenshot: grim (screencopy unreliable under VM software rendering)"
    else
        _check "screenshot: grim can capture"         sh -c 'grim - 2>/dev/null | head -c1 | grep -q .'
    fi
    _check "keyring agent running"                pgrep -f gnome-keyring-daemon
    # The first metal install (2026-09-02): the daemon was running (D-Bus
    # activation satisfies the check above) but PAM had created no login
    # keyring, so the first Google sign-in popped a "new keyring" prompt
    # nobody could see. Notes, not failures — a first login before any
    # keyring exists is legitimate; the point is to SAY what will happen.
    # The socket unit is the whole bug (2026-09-03): while it is live, systemd
    # starts a password-less daemon at login and PAM never gets to create the
    # login keyring. Check the CAUSE, not only the symptom.
    if [ "$(readlink -f /etc/systemd/user/gnome-keyring-daemon.socket 2>/dev/null)" = /dev/null ]; then
        _note "keyring: gnome-keyring socket masked — PAM owns the daemon"
    else
        _note "keyring: gnome-keyring-daemon.socket is NOT masked — systemd will race PAM and the login keyring will never be created; re-run install.sh"
    fi
    if [ -r "$HOME/.local/share/keyrings/login.keyring" ]; then
        _note "keyring: login keyring present (PAM unlocks it at the greeter — no prompt)"
    else
        _note "keyring: no login keyring yet — it is created and unlocked by your login password at the next sign-in (docs/TROUBLESHOOTING.md → keyring)"
    fi
    if command -v secret-tool >/dev/null 2>&1; then
        timeout 5 secret-tool lookup service ewe account google >/dev/null 2>&1
        case $? in
            0|1) _note "keyring: Secret Service answers promptly" ;;
            124) _note "keyring: Secret Service did NOT answer within 5 s — a locked keyring or a stuck prompt; see docs/TROUBLESHOOTING.md → Google sign-in" ;;
            *)   _note "keyring: secret-tool could not reach a Secret Service (is gnome-keyring installed?)" ;;
        esac
    fi
    _check "kb layout: english (us)"              sh -c 'hyprctl getoption input:kb_layout 2>/dev/null | grep -qw us'
    # gaming is opt-in (--gaming); only verify it when it was actually installed,
    # so a normal install never shows a red ✗ for packages it deliberately skipped.
    if pkg_present steam; then
        _check "gaming: gamemode + steam installed"   sh -c 'pacman -Qq gamemode && pacman -Qq steam'
        _check "gaming: multilib repo enabled"        sh -c 'pacman-conf --repo-list | grep -qx multilib'
    else
        _note "gaming: not installed (opt-in — re-run with --gaming)"
    fi
    _check "editor: Zed (zeditor) on PATH"        sh -c 'command -v zeditor'
    _check "editor: micro (\$EDITOR) on PATH"     sh -c 'command -v micro'
    _check "terminal: kitty installed"            sh -c 'command -v kitty'
    # dev toolchain is opt-in (--dev); only verify it when mise was actually installed.
    if pkg_present mise; then
        _check "dev: node via mise shims"             sh -c 'command -v mise && [ -x "$HOME/.local/share/mise/shims/node" ]'
        _check "dev: TypeScript language server"      sh -c '[ -x "$HOME/.local/share/mise/shims/typescript-language-server" ] || command -v typescript-language-server'
    else
        _note "dev: toolchain not installed (opt-in — re-run with --dev)"
    fi

    # ── Laptop hardening (0.4.x). Only meaningful on a laptop, and every item is
    # something a user would otherwise discover missing days later — a lid that
    # suspends when docked, a charge ceiling that silently refuses to write, a
    # keyboard backlight key that does nothing.
    if [ "$CHASSIS" = "laptop" ]; then
        echo
        _check "laptop: logind lid drop-in installed"  test -r /etc/systemd/logind.conf.d/10-ewe-lid.conf
        _check "laptop: panel backlight present"       sh -c 'ls /sys/class/backlight/*/brightness >/dev/null 2>&1'
        # The bridge is what locks BEFORE suspend and makes loginctl lock-session
        # work; without it those silently do nothing.
        _check "laptop: logind bridge script"          test -r "$HOME/.config/quickshell/scripts/logind-bridge.py"
        _check "laptop: python D-Bus deps for it"      sh -c 'python3 -c "import dbus, gi" 2>/dev/null'

        if ls /sys/class/power_supply/BAT*/charge_control_end_threshold >/dev/null 2>&1; then
            # Present-but-root-only is the normal state WITHOUT the udev rule, and
            # is exactly the case worth reporting: Settings hides the control and
            # the user is left wondering where it went.
            _check "laptop: charge ceiling writable"   sh -c 'test -w /sys/class/power_supply/BAT*/charge_control_end_threshold'
        else
            _note "laptop: no battery charge-ceiling control on this hardware"
        fi

        if ls /sys/class/leds/*kbd_backlight >/dev/null 2>&1; then
            _check "laptop: keyboard backlight"        sh -c 'ls /sys/class/leds/*kbd_backlight/max_brightness >/dev/null 2>&1'
        else
            _note "laptop: no keyboard backlight on this hardware"
        fi

        _check "laptop: hypridle (idle timing)"        sh -c 'command -v hypridle'
        _check "laptop: checkupdates (safe updates)"   sh -c 'command -v checkupdates'

        # Sleep that can actually survive a day in a bag: zzz.sh asks for
        # suspend-then-hibernate; without a resumable swapfile it silently (and
        # safely) degrades to s2idle-only, which drains for real. Surface that.
        if grep -q 'resume=' /proc/cmdline 2>/dev/null; then
            _check "laptop: hibernate backing (resume=)" true
        else
            _note "laptop: hibernate not active yet (phase 32 sets it up; needs one reboot) — long sleeps stay on s2idle"
        fi

        # A 2024/2025 thin laptop on launch-day BIOS is where poweroff hangs and
        # sleep drain live. fwupd can often fix that from Linux; say so.
        if command -v fwupdmgr >/dev/null 2>&1; then
            _note "laptop: BIOS $(cat /sys/class/dmi/id/bios_version 2>/dev/null) ($(cat /sys/class/dmi/id/bios_date 2>/dev/null)) — check for updates: fwupdmgr refresh && fwupdmgr get-updates"
        fi
    fi

    echo
    info "manual: Firefox → about:support → Compositing = 'WebRender'; play a video and watch \`intel_gpu_top\` Video engine."
    ok "verification done"
}
