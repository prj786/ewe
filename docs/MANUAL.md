# The ewe manual

Everything that used to live in the README, for people who want the deep dive.
The [README](../README.md) covers installing and the quick tour; this covers how
it works and what to expect. (A proper website will eventually replace this.)

## Status & versioning

**Beta — `0.26.0-beta` when this was last checked (2026-10-14; `VERSION` is
the truth).** Usable and daily-drivable, but expect rough edges and
breaking changes between versions. Tested on a minimal Arch install in a
QEMU/KVM VM and on Intel Lunar Lake hardware.

Versioning is **semver** (`MAJOR.MINOR.PATCH`) with an `-alpha`/`-beta`
pre-release suffix until the first stable cut. The canonical version lives in
the repo-root **`VERSION`** file; the shell mirrors it in
`dotfiles/quickshell/Globals.qml` (`Globals.version`, shown in the Settings
sidebar). Releases are git tags (`vX.Y.Z`) built by `release.sh`, which produces
the `ewe-<version>.tar.zst` artefact that `get.sh` installs.

> **Arch only.** Package install assumes `pacman` + the **AUR**. Arch
> derivatives (EndeavourOS, CachyOS, Garuda, Manjaro) should work. Artix
> (systemd-free) is detected but the service-enable phases are skipped — wire
> the equivalents into your init manually.

## Installing, in detail

```sh
bash install.sh              # prompts before each change
bash install.sh --dry-run    # show everything it would do, change nothing
bash install.sh --yes        # unattended
bash install.sh --check-only # just run the verification checklist
bash install.sh --gaming     # also install the optional gaming stack (Steam, …)
bash install.sh --dev        # also install the front-end dev toolchain (mise/Node, …)
```

The default install is lean: **no gaming and no dev packages** unless you ask.
`--gaming` opts in to Steam, gamescope, gamemode and mangohud (and only then are
[multilib] + the 32-bit GPU drivers enabled); `--dev` opts in to the front-end
dev toolchain (git-delta, lazygit, gh, mise + the Node/LSP stack, ripgrep, fd,
fzf, bat, cmake, meson). A plain `bash install.sh` asks once for each,
interactively; `--yes` skips both. Flags combine.

Run it as your **normal user** (not root) — the AUR helper and `makepkg` refuse
root, and the script uses `sudo` only where it must.

**Updating** — `./update.sh` in the install tree (`~/.local/share/ewe` for the
`get.sh` one-liner) fetches the latest, re-runs the installer unattended and
restarts the shell; `./update.sh --check` only says whether there is anything
new. A git clone pulls origin; a tarball install downloads the newest GitHub
release and unpacks it in place (0.35.3 — before that it only knew `git pull`
and told a tarball install "up to date" for ever), and re-running the
one-liner still does the same. A pacman install is pacman's: `sudo pacman -Syu`
(`./update.sh --check` still tells you when the `[ewe]` repository has a newer
`ewe` package — it is built from each release and lands about half an hour
after it). Either way the repo tree is the single source of truth and one command
converges the machine onto it.

The installer is fully **re-runnable**: package installs are skipped if already
present, dotfiles are a symlink farm (re-linking is a no-op), system files in
`/etc` are (re)installed idempotently, and a package that isn't in the repos is
**warned and skipped** rather than aborting the run — a single missing package
never blocks the rest of the install.

### Phases

| Phase | Does |
|------|------|
| 00 preflight | tool/network/disk checks; announces the backup policy |
| 10 repos | bootstraps **paru**; enables **[multilib]** only with `--gaming` |
| 20 packages | installs `packages/common.list` (pacman) + `packages/aur.list` (AUR); `packages/gaming.list` only with `--gaming`, `packages/dev.list` only with `--dev` |
| 30 services | pipewire/NM/bluetooth/ppd (+ NM drop-ins: DNS through systemd-resolved, a cable never gives up on DHCP); installs **greetd** + the themed greeter (ReGreet fallback) + the Wayland session entry |
| 35 bootsplash | **Plymouth** boot splash: installs the theme, adds the `plymouth` initramfs hook, and adds `quiet splash …` to the kernel cmdline (systemd-boot/GRUB/UKI, auto-detected + backed up) so no boot text ever hits the screen |
| 37 cpu microcode | detects the CPU and installs the matching **`intel-ucode`** / **`amd-ucode`**, then wires the early-boot microcode initrd into the bootloader. Skipped in a VM |
| 40 gpu | per-vendor Vulkan + VAAPI drivers for the detected GPU (Intel `xe` DPMS guard, NVIDIA suspend fix, AMD); mesa-only in a VM |
| 50 dotfiles | symlinks `~/.config/{hypr,quickshell,zed,kitty,oh-my-posh,mise}` (backing up any existing), installs the session target |
| 60 userconfig | default apps (**Zed** as editor, micro for `$EDITOR`), **mise** Node toolchain, zram swap (every machine since 2026-11 — a desktop with no swap ran out of memory) |
| 90 postcheck | green/red verification checklist |

Everything routes through one `run()`/`sudo_run()` choke point, so `--dry-run`
is genuinely safe and the whole thing is re-runnable.

### Packages

`packages/patched/<name>/` holds an official package rebuilt with upstream
fixes the repos don't carry yet (Arch's PKGBUILD, `pkgrel` N.1, the patches,
a header saying why). Phase 20 builds and installs it only while the repos
still offer that exact version, so it retires itself.

- **`packages/common.list`** — official-repo packages (real Arch names),
  installed with `pacman -S --needed`. Grouped: core session, greeter, audio,
  network, bluetooth, power, terminals, the codecs (GStreamer + `gst-libav`),
  small GTK utilities, editor, utilities, theming + fonts, `git`, core GPU
  userspace (mesa + `vulkan-swrast`), tuning, package tools. ewe's own apps
  come in the `ewe-apps` package (a dependency of `ewe`, phase 20 on get.sh).
- **`packages/aur.list`** — AUR packages (built via paru): just
  `gpu-screen-recorder`. Kept deliberately short.
- **`packages/gaming.list`** — **optional, off by default.** Steam, gamescope,
  gamemode, mangohud + the 32-bit graphics libs. Installed only with
  `--gaming`, which is also what enables [multilib] and the lib32 GPU drivers.
- **`packages/dev.list`** — **optional, off by default.** The front-end dev
  toolchain. A normal install ships just `git`.
- **GPU/Vulkan drivers** are *not* in the lists — phase 40 installs the right
  set for the detected vendor; the 32-bit ones only with `--gaming`.

## ewe's own apps (0.44)

Folders, media and documents open in **ewe's own apps** (repo `prj786/ewe-apps`,
package `ewe-apps`): **Files** (`ewe-files-app` — tabs, split view, copy and
move with progress and Undo, Trash with Restore, drives, phones and network
shares, Open with, archives: Extract here / Compress), **Player**
(`ewe-player` — video with subtitles and audio tracks, the music library,
media keys) and **Viewer** (`ewe-viewer` — PDFs, books, comics, Markdown
and code, Word and spreadsheet files, pictures). They share ewe's look
and the design-system tokens, follow the live theme, and nothing of them stays
running after the window closes. They replaced Nemo, Engrampa, imv, Zathura and
mpv (still installed for video wallpapers) as the defaults.

pacman keeps the old ones after an upgrade. ewe hides them from the launcher,
answers "Show in folder" with Files, and offers once to remove what it does not
use any more: `ewe-tidy list` shows it, `ewe-tidy review` opens pacman's own
question in a terminal. Anything you installed yourself is left alone.

Default apps stay **one `~/.config/mimeapps.list`**, read natively by **GIO** —
"Open With" sees every installed app, with no KDE `ksycoca` cache. Manage it from
**Settings → Default apps**. On the first login after 0.44, a type still set
to one of the old apps moves to the new one once (marker
`~/.local/state/ewe/default-apps-0.44.done`); any other choice stays yours. Stray
GTK apps are still themed through adw-gtk3; the dconf defaults
(`system/dconf/ewe.d/`) remain for anyone who keeps Nemo installed.

## Calendar

**Calendar** (repo `prj786/ewe-calendar`, package, binary and app id
`ewe-calendar`) is your days: your Nextcloud calendars, your Google calendars
and calendars that live on this computer, in one window. It is a dependency of
`ewe`, opens `.ics` files and invitations (`text/calendar`, seeded once;
Settings → Default apps → Calendar changes it) and **Super+C** opens it.

While it is installed it is the **one source of the desktop's calendar**: the
shell asks `ewe-calendar --agenda` every 15 minutes, after a wake and when
Calendar changes something, and reads no calendar server itself. Quick
settings' Calendar page opens an event or a day in it, and has **New event**
and **Open Calendar** in its head; clicking a reminder opens that event.
Without the app the page reads Nextcloud and Google as before. Scripts:
`qs ipc call agenda refresh` and `qs ipc call agenda status` (one JSON line:
`source`, `connected`, `offline`, `count`, `fetched_at`).

Accounts are **Sync's**. Adding and changing Google events needs the
`calendar.events` permission: a Google account connected before Calendar
shows events only until you reconnect it on **Sync → Google**.

## Mail (0.51)

**Mail** (repo `prj786/ewe-mail`, package `ewe-mail`, binary
`ewe-mail-app` — `/usr/bin/ewe-mail` is the account tool below it) is your
mail: **Gmail** and **any other mailbox**, as many as you like, in one inbox.
Read conversations, reply, reply all, forward, write with attachments and a
signature, archive, delete, star, search; new mail shows while the window is
open, a sent message waits five seconds for Undo. It is a dependency of `ewe`
and the default **mailto:** handler (seeded once; Settings → Default apps
→ Mail changes it). Pictures in HTML mail stay blocked until you allow them,
per message or per sender.

Accounts are **Sync's**: **Google** for Gmail (your own client file, see
below — Mail needs the `gmail.modify` permission: after upgrading from
0.50, Disconnect and Connect once there, or Gmail stays read-only), **Mail**
for any other mailbox (the address and the password; the servers are found
for you, and both incoming and outgoing are tested before anything is kept).
The **Mail plugin** (`ewe.mail`, an add-on) shows what Mail sees — the
envelope and count in the bar, the Inbox page, a notification per new
message that opens it in Mail — through `ewe-mail-app --inbox`. Nothing
of Mail stays running after its window closes. Its cache is
`~/.cache/ewe-mail/mail.sqlite`; its settings are `[mail]` in ewe.conf.

**Appearance** (a scheme + an accent: Ewe Dark by default; light mode is the
built-in Ewe Light, an imported light scheme or *From wallpaper (light)*) is
applied by `dotfiles/quickshell/scripts/colorscheme.sh` and changed live in
**Settings → Appearance**:

- **GTK** (primary) — gsettings + `gtk-3.0/4.0/settings.ini` (adw-gtk3[-dark]);
  accent changes recolour GTK apps live.
- **Qt** — `qt6ct`/`qt5ct` write a **Fusion** palette from the scheme
  (`QT_QPA_PLATFORMTHEME=qt6ct`) so any stray Qt app matches, dark or light. A
  `kdeglobals` fallback covers any KDE app added later. No `plasma-integration`.
- **Icons** — **Papirus**, painted in the scheme's own colours by
  `ewe-icons`: every red is the scheme's red, every grey its grey, and folders
  wear the accent. ewe's own apps and the dock's buttons are drawn in the same
  style (`icons/`). An app Papirus does not know keeps its own icon. The top
  bar keeps its line glyphs.
- **Apps** — kitty, Zed, mpv (video wallpapers), Web, Helium (while installed); ewe's own apps read theme-tokens.json themselves
  and ewe's own apps (Settings, Komble, Sync) take the scheme too; Zed switches to a light theme with
  the scheme's own syntax colours. The lock screen stays Ewe Dark over the
  wallpaper.
- **Cursor** — **Mocu** (`mocu-xcursor`), or ewe's own Delta Sight or Facet
  Spine (`ewe-cursor-theme`), forced via `XCURSOR_THEME`,
  `~/.icons/default`, GTK, gsettings and qt6ct so it never flips between
  toolkits.

## Terminal

The terminal is **kitty** running **zsh**. The login shell stays **bash** —
nothing here runs `chsh`, and scripts that assume bash keep working. kitty
launches zsh through a wrapper (`~/.config/kitty/ewe-shell.sh`) that falls back
to your login shell if zsh is ever missing, so the terminal can never fail to
open.

- **What is set up** — zsh with autosuggestions, syntax highlighting, extra
  completions and history-substring-search; fzf (Ctrl-R / Ctrl-T / Alt-C),
  bash-completion, `eza` (a modern `ls`), `bat`, `zoxide` (a `cd` that remembers
  where you go), and `fastfetch` (neofetch's replacement) as the system-info
  fetch, wearing the ewe logo. The prompt is oh-my-posh with the `flock` theme.
- **Where it lives** — one shared config, `~/.config/ewe-shell/` (`ewe.zsh`,
  `ewe.bash`, `aliases.sh`), linked from the repo. `~/.zshrc` and `~/.bashrc`
  each get ONE marked block that sources it:
  `# >>> ewe shell >>>` … `# <<< ewe shell <<<`. Everything outside that block
  stays exactly as you left it.
- **Opt out of zsh** — put the word `bash` in `~/.config/ewe/shell` (or
  `export EWE_SHELL=bash`) and kitty starts bash instead.
- **Customise** — your rc files are yours. Add overrides AFTER the closing
  marker, where they win over the shared config; the block itself is rewritten
  by ewe, so don't edit inside it.

## Safety model

- **Never clobbers configs.** An existing `~/.config/hypr` (etc.) is moved to
  `…​.bak.<timestamp>` before the symlink is created; `uninstall.sh` restores it.
- **Symlink farm, not copy** — re-running re-links (no-op); `uninstall.sh`
  unlinks and restores the newest backup. Packages are left installed (use
  `--purge` to also disable the display manager).
- The single most important step is the **`hyprland-session.target`** user unit
  (`BindsTo=graphical-session.target`) — it activates `xdg-desktop-portal` on a
  non-uwsm session. Without it, screen sharing, file pickers, and app/URL
  handoff silently fail.
- **User-state files** (`user-theme.json`, `pinned-apps.json`,
  `generated/user.lua`, …) are gitignored; committed `*.default` templates seed
  them only when missing, so a fresh install has working defaults while your
  edits are never committed or clobbered.

## Your account (Nextcloud)

**Commands from another computer wait for you.** Your settings follow you, but an
app or a shortcut that runs a command does not start on a computer until you say so
there: a notification names it, and Settings → Startup apps shows it switched off
with "Added on another computer". `ewe-conf held` lists what waits, `ewe-conf allow
--all` lets all of it in. Apps you have installed on both start as before.

ewe's account is **your own Nextcloud** — a server you run, or a hosted
account from a provider such as Murena, Disroot or Infomaniak
([RFC-005](RFC-005-nextcloud-account.md)). Nothing about it is baked into
ewe: no project client, no vendor console, nobody's verification. One
sign-in (Welcome on the first login, or Sync afterwards) and the desktop
lights up around it:

| what | how |
|---|---|
| **the one file** | `ewe.conf` syncs to `ewe/` in the account; every change — Settings, Komble, the terminal — pushes ~20 s later once this machine has made its first backup ([EWE-CONF](EWE-CONF.md)) |
| **restore** | a machine that signs in and finds a backup is offered it, out loud; your apps line up in Komble → For you |
| **files** | the account mounted at `~/Nextcloud` (Files → sidebar); full folder sync, your machines and a tray are the account app, Sync (below) |
| **calendar** | CalDAV — Calendar, the Control Center's calendar and reminders |
| **mail** | any IMAP account (Sync → Mail adds it): the **Mail plugin** (`ewe.mail`, Komble → Plugins) shows the unread badge, the latest mail and new-mail notifications (its *Notifications for new mail* option) |

Signing in asks for the server, your username or email and your password,
right in Sync (or the installer) — no Nextcloud page: the password goes
to your server once and comes back as an **app password** for *ewe (<your
computer>)*, which lives only in the keyring; the password itself is never
kept. Accounts with two-step verification or single sign-on use **Sign in
with the browser instead** (Nextcloud's own Login Flow v2: your server's
page, then grant access). Revoke it any time in
Nextcloud → Settings → Security. Details, the terminal tools and the
troubleshooting: [NEXTCLOUD.md](NEXTCLOUD.md).

**Sync** ([RFC-006](RFC-006-flock.md)) is the account app that comes
with the account: a tray icon that shows the sync state, and a window with
your account, this machine's backup, **your machines** (every machine that
backed up to the account, which one saved last) and **folder sync** — pairs
of a local folder and a folder in the account, two-way through the Nextcloud
sync engine or one-way copies, on change, on a timer or at login, with
conflicts resolved in place. It starts with the session (`ewe-sync.service`,
enabled by `ewe-setup`); Welcome and Settings → User open it with
**Open Sync** / **Manage in Sync**. Komble and Settings keep
no sync buttons — they only write the one file, Sync moves it.

If the browser never opened, Welcome and Sync offer **Open the sign-in
page / Copy the link**. The keyring should never prompt at all — PAM creates
and unlocks it with your login password — but a machine carrying an older
"Default keyring" needs one `ewe-auth keyring-reset` and a re-login first
([Troubleshooting](TROUBLESHOOTING.md)).

## Google (optional)

Google is an extra, not the account: Google **Calendar** in Calendar and the
Control Center, **Google Drive** as `~/Google Drive`, and **Gmail** in Mail (and
so in the Mail plugin). ewe ships **no Google client** — to use
it, create your own OAuth client of type *Desktop app* (Calendar, Gmail and Drive APIs)
and save it as `~/.config/ewe/oauth-client.json`
([GOOGLE-CLIENT.md](GOOGLE-CLIENT.md)); **Sync → Google** says whether
the file parses and connects the account. A personal client needs no Google verification — the
consent screen shows a warning you click through once. A personal client asks
for `gmail.modify` (read, label, archive, send — never a permanent delete) so
Mail can answer and organise, and for `calendar.events` so Calendar can add
and change events; `ewe-auth status` says `mail: read` and
`calendar: read` until you connect again. Settings sync never uses Google.

## VPN

ewe ships the NetworkManager plugins for **OpenVPN** and **L2TP/IPsec**
(the corporate/ISP kind: server, username, password, pre-shared key);
WireGuard is native. The IPsec half of L2TP is **libreswan** with IKEv1
enabled (`ikev1-policy=accept` in `/etc/ipsec.conf`, set by the installer):
L2TP/IPsec *is* IKEv1, and strongSwan 6.1 as Arch ships it no longer speaks
it — on such a box every L2TP profile fails with "The VPN service failed to
start" and `journalctl -u NetworkManager` shows "Could not establish IPsec
connection". Re-running `install.sh` (or `install.sh --check-only` to just
look) swaps the backend and flips the policy. Add a VPN in **Settings → Network → Add VPN** — an
L2TP one from its four facts, an OpenVPN or WireGuard one from its file —
or import from a terminal (`nmcli connection import type openvpn file
x.ovpn`). Then toggle it in the **Control Center → VPN** card — the **VPN
plugin** (`ewe.vpn`, Komble → Plugins; Settings → Network works without it).
The first connect asks for the credentials once, inline, and keeps them in the
profile (root-only, under `/etc/NetworkManager`); the one file records the
definition, never the secrets, so a restored machine asks once again.

## Remote: your other computers, over SSH

Share a computer, then reach it from your other ewe computers: a terminal
on it, its files (SFTP), and a Web workspace whose web traffic
leaves from it (RFC-009). Not screen sharing: a full SSH login as you.

1. On the computer to share: **Control Centre → Sharing** (the tile's
   arrow, or the bar's share glyph) → **Share this computer** on. It shows an **8-digit code**.
2. On the other computer: **Control Centre → Sharing → Your computers** →
   the shared one → **Pair** → type the code. Nobody needs to be at the
   shared computer when you do this; it can be locked, across town.
3. From then on: the row's terminal icon opens kitty on it, the globe opens
   Web's remote workspace for it. In a terminal:
   `ssh -F ~/.local/share/ewe/remote/ssh_config <name>`.

Nothing on the shared computer asks you anything. `git` and `ssh` in a remote
session use Safe there without a question on its screen. If that computer
restarted and its Safe is locked, the terminal asks for the master password
right there, once. A short Wi-Fi drop only freezes the terminal; it carries on
when the network is back (up to about 15 minutes), and after a longer one the
window reconnects by itself. Programs from the old session are gone then: start
long jobs in `tmux` if they must survive that.

Sharing runs as your user, so it starts when you log in. If the computer
restarts and nobody logs in, the Sharing page says it can't be reached. A plain
SSH login still works when `sshd` is on (`ssh <host>`), and that login starts
sharing again for as long as it lasts.

While a computer is shared the bar shows the share icon; it turns the
accent colour with a count while someone is connected, and its page lists
who, with **Disconnect** and **Remove**. Turning sharing off ends every
remote session.

How it works: a per-user `sshd` (`ewe-remote-sshd.service`, a systemd
**user** unit — no root, port 3933 or `ewe.conf` `[remote] port`), key-only,
with ewe's own `authorized_keys` in `~/.local/share/ewe/remote/` (never
`~/.ssh/authorized_keys`). Your Nextcloud account only says where your
computers are (`<sync folder>/remote/<id>.json`); trust comes from the code:
pairing checks it with SPAKE2 inside an SSH connection, which also pins the
shared computer's key. The code works once; ten wrong tries make a new one.
Sharing is this computer's choice — `[remote]` never syncs.

Between networks (home ↔ work) the computers need **Tailscale**: it ships
with ewe and stays off until you set it up — **Set up Tailscale** on the
Sharing page or the Wi-Fi page (one admin password), then **Sign in**
(`ewe-tailscale setup`, `ewe-tailscale up`). Without it, only computers on the same network can
reach each other. Needs `python-spake2` and `openssh` (both ewe dependencies).

CLI: `ewe-remote status | share on|off | code [--new] | pair <name|id> <code>
| terminal <id> | tunnel <id> | untunnel <id> | revoke <id> | disconnect <id>
| forget <id>` — JSON, exit 0, like every ewe tool.

## Phone (KDE Connect, optional) — a plugin

The **Phone plugin** (`ewe.phone`, Komble → Plugins) gives the control centre
a **Mobile** card that pairs your Android phone through
**KDE Connect's daemon** (only the daemon — the UI is all ewe): device
discovery + pairing (both directions), phone battery in the bar, the phone's
notifications (read, dismiss, inline-reply), and **SMS** — full conversation
list and thread view with send, right in the control centre.

Setup: `kdeconnect` is in the package set (phase 20); install the KDE Connect
app on the phone ([F-Droid](https://f-droid.org/packages/org.kde.kdeconnect_tp/)
/ Play Store), put both devices on the same Wi-Fi, open the Mobile card and tap
**Pair** — accept on the phone, then grant the app's notification/SMS
permissions there. The plugin D-Bus-activates `kdeconnectd` on demand and
talks to it through its own `kdeconnect-bridge.py`. Pairing keys stay in
kdeconnectd; the plugin only persists which notifications you've seen and the
chosen device (`~/.config/quickshell/kdeconnect-state.json`). MMS bodies often aren't exposed over D-Bus — threads label them
instead of showing garbage.

## Cast to TV (screen mirroring) — a plugin

The **Cast plugin** (`ewe.cast`, Komble → Plugins; the system side — avahi,
the Wi-Fi power-save hook, the packages — is installed for everyone) gives the
control centre a **Cast** tile (also `Super+Shift+C`) that mirrors the
desktop to a smart TV. It runs **`gnome-network-displays`** (AUR, phase 20),
the one app that speaks both protocols a TV may offer, and captures the screen
through the xdg-desktop-portal ScreenCast — the Hyprland portal — so it works
fine outside GNOME:

- **Miracast** — Samsung "Screen Mirroring" (Tizen) and most Android TVs. Uses
  Wi-Fi Direct (P2P) through NetworkManager + wpa_supplicant, so the Wi-Fi card
  must support P2P (`iw list | grep -E 'P2P-client|P2P-GO'`). NetworkManager's
  **iwd** backend has no P2P — keep `wifi.backend=wpa_supplicant` (the default).
- **Chromecast** — Chromecast built-in / Google TV. Found over mDNS, which is
  why phase 30 enables **`avahi-daemon`**.

Turning the tile on launches the app: its window lists the TVs it can see, you
pick one, and the TV asks you to accept. Closing that window (or toggling the
tile off, which SIGTERMs the app so the session ends cleanly) stops the
mirror; the tile and the bar's screencast glyph follow the process, not the
other way round. The first toggle of a session runs the plugin's
`cast-check.sh`, which toasts anything missing together with the
fix (`paru -S gnome-network-displays`, `sudo pacman -S iw`,
`sudo systemctl enable --now avahi-daemon`); a missing app is the only fatal
case — a Chromecast-only or Miracast-only setup still launches.

**Which screen?** When the app asks the portal for the picture, the portal
pops **ewe's own share picker** (`SharePicker.qml`) — every display as a
live thumbnail named by its model, every window with a live preview, or a
region — instead of xdg-desktop-portal-hyprland's stock white list of
connector names. It's wired through `hypr/xdph.conf`
(`screencopy:custom_picker_binary = /usr/local/bin/ewe-share-picker`, the
wrapper phase 30 installs from `system/bin/`); the wrapper asks the running
shell over `qs ipc call picker …` and falls back to `hyprland-share-picker`
when the shell is down, so screen sharing never silently breaks. The same
picker serves every portal ScreenCast — browser calls, OBS, recorders.

**When a connect fails**, the app shows one line and nothing else. The real
reason is in the system journal — NetworkManager drives the Wi-Fi Direct link
and wpa_supplicant does the handshake — so while casting the shell tails both
and toasts a translation: *TV found*, *link up*, or the failure with what to
do (e.g. "the TV never answered the handshake — open Source → Screen
Mirroring on the TV so it's listening, then pick it again"). The app's own
debug output is kept in `~/.local/state/ewe/cast.log`; for the raw story run
`journalctl -f -u NetworkManager -u wpa_supplicant` during an attempt.

**Why it needs a patched portal.** xdg-desktop-portal-hyprland 1.4.1 freezes
a screen share for good the first time the consumer returns a buffer late —
on the TV that's a static image, or a connect that drops after ~10 s. The
three upstream fixes (#422/#424/#425) landed after the release, so phase 20
builds **`xdg-desktop-portal-hyprland 1.4.1-2.1`** from `packages/patched/`
(Arch's PKGBUILD + the patches; it retires itself once the repos ship newer).
For quality, `gst-plugin-va` gives hardware H.264 (the app prefers it), and
phase 30 sets the Wi-Fi regulatory domain so Wi-Fi Direct may use 5 GHz —
see *Troubleshooting → Cast to TV*.

Expectations: Miracast works on most 2018+ Samsung sets but Samsung's
implementation is finicky (retry, keep the laptop close to the TV; a 5 GHz
Wi-Fi network — or no Wi-Fi at all while casting — avoids sharing a 2.4 GHz
channel with the mirror). Chromecast-with-Google-TV devices don't do Miracast
at all — `gnome-network-displays` uses its Chromecast path for them, which
needs the laptop and TV on the same network.

**Audio.** The mirror carries sound too: while casting, `cast-audio.sh` routes
the desktop's audio into the sink gnome-network-displays streams to the TV
(GND makes the sink but doesn't redirect audio itself), and puts your speakers
back when you stop. To keep sound on the laptop instead, pick your speaker
again in `pavucontrol` while casting.

**Streaming apps (Stremio, browsers) and their own "Cast" button.** That button
is the *app's* casting (Chromecast/DLNA), not ewe's — it hands the TV a stream
URL to fetch itself, and only works with a device that speaks that protocol
(Chromecast built-in / DLNA renderer). A Samsung/Miracast TV isn't one, so the
button pauses local playback and nothing appears on the TV. For those TVs, use
ewe's **Cast** tile to mirror the whole desktop, then play the video normally —
picture and sound both go over Miracast. (A real Chromecast/Google TV *does*
answer Stremio's cast, and also shows up under ewe's Chromecast path.)

## Colours: accent, a scheme, or the wallpaper

By default every colour on the desktop derives from one accent. A **scheme**
is a whole palette instead — Gruvbox, Catppuccin, Nord, your own, or one
pulled out of the wallpaper. Nothing is bundled; you add what you like:

```sh
ewe-theme scheme import https://raw.githubusercontent.com/tinted-theming/schemes/spec-0.11/base16/gruvbox-dark-medium.yaml --apply
ewe-theme scheme import ~/omarchy/themes/tokyo-night/colors.toml --apply
ewe-theme scheme from-wallpaper --apply
ewe-theme scheme apply accent          # back to the accent
```

Formats: Base16 / Base24 YAML (Tinted Theming's 500+ schemes), Omarchy
`colors.toml`, Catppuccin `palette.json` (`--flavour mocha`), Gogh terminal
themes. The accent still works on top of a scheme (`ewe-theme scheme set
accent '#…'`), and `export` writes your current palette as Base24 for
another machine or a friend. Schemes sync with `ewe.conf`.

ewe is dark by default; a scheme that declares itself light is honoured
end to end — GTK, Qt, kitty, icons and the shell. Settings'
Appearance pane has the same controls: Accent · Scheme · Wallpaper, an
Import… button and a small editor for the palette.

### Text in every language, and the cursor

Chinese, Japanese and Korean come from **Source Han Sans**
(`adobe-source-han-sans-otc-fonts`, a dependency since 0.42); the fallback
picks the Japanese, Korean or Traditional Chinese cut when the text says its
language, Simplified Chinese otherwise. Georgian comes from Noto Sans
Georgian.

Arabic, Hebrew and Armenian come from Noto Sans (Arabic UI, Hebrew,
Armenian), right after Georgian.

**Typing** Chinese, Japanese, Korean, Vietnamese, Hindi and other scripts:
Settings → Keyboard and mouse → **Typing in other languages** → Add a
language. The first one installs fcitx5 and the language's engine (one
password prompt; nothing of it is on a computer until someone adds a
language). **Ctrl+Space** switches between your keyboard layout and the
language (hold Ctrl and tap Space again to step through several);
**Super+Space** still changes the keyboard layout. While a language is on,
the layout letters in the bar show its mark — 拼, あ, 한. Most apps follow
at once; older X11 apps after you sign out and back in. Removing the last
language turns it off; the programs stay installed (Komble removes them).
Chinese Pinyin's online suggestions ("cloud Pinyin", which would send what
you type to an online service) are off and never asked about; turn them on
in Language options if you want them.
`ewe-ime status` shows what is on.

The pointer's **style** (Mocu, or ewe's own Delta Sight and Facet Spine),
**size** (24, 36, 48 or 72 px) and **colour** (automatic — white on a dark
scheme, black on a light one —, white or black) are in Settings → Keyboard and
mouse → Cursor, or `ewe-conf set desktop.cursor.theme delta-sight` and
`ewe-conf set desktop.cursor.size 48`. Apps that were already open keep the old
pointer until they restart.

The pointer shrinks a little while you hold a mouse button, so a click feels
like one. `ewe-conf set desktop.cursor.click_effect false` turns it off; it is
off by itself with Reduce motion, in game mode and over a fullscreen window.
X11 apps and most games draw their own pointer, which stays as it is.

### Spelling, formats and your apps' language

Settings → **Language** holds the display language, **Spell checking**
and **Also for your apps**. Spelling languages are kept in your ewe.conf
(`[desktop.language] spellcheck`, synced; `check_spelling` turns it off).
US English ships with ewe; "Add a language…" downloads another dictionary
(one password prompt), or opens Komble when only the AUR has it (Georgian,
Ukrainian, Portuguese…). Web checks with every dictionary on the
computer (right-click a text field → Languages); it does not follow the
list or the switch yet.
"Also for your apps" offers the language packs of Firefox, Thunderbird and
LibreOffice for the display language — only for the ones you have.

Settings → Time and place → **Formats** picks how dates, times,
numbers, money, measurements and paper are written, separately from the
language (an English desktop with German formats: 24-hour clock, weeks
from Monday, 1.234,5). The bar, the calendar and the lock screen follow it
after you sign out and back in.

## Game mode

The **Game mode** tile in Quick settings (also Settings → Power → Gaming,
"game mode on" to Shaun, `ewe-game on`, or `qs ipc call game toggle` for a
keybind of your own) clears the way for a game, and puts everything back when
it ends. Two levels:

- **Balanced** — banners wait in the notification list, window animations,
  blur and shadows are off, and Feral GameMode boosts the CPU (when the
  gaming stack is installed).
- **Ultra** — all of that, and the **Performance** power profile (on a
  laptop this raises the processor's power limit: the one knob that feeds an
  integrated GPU — and the fans get loud), Sync's background service
  closes until the game ends, desktop widgets hide and a
  video wallpaper stands still.

The level is **Auto** unless you pick one: Balanced on a laptop, Ultra on a
desktop.

It turns on **by itself** while a Steam game (native or Proton), gamescope,
or a game started with `gamemoderun` runs, and off when it ends — unless you
turned it on yourself. `ewe-game status` says what it did and what it could
not. On a computer whose only GPU is the processor's own, ewe never pins the
CPU at full speed: the CPU and GPU share one power budget, and a pinned CPU
costs the game frames.

**Games open like games**, with game mode on or off. A game opens on the
game display — the biggest screen you have plugged in, or the one you pick
in Settings → Power → Gaming — and fullscreen. Its launcher, splash and
settings windows are left as they are, and so is a browser or helper the
game opens. Take a game out of fullscreen (Super+F) and ewe remembers: that
game opens in a window from then on, until you make it fullscreen again. A fullscreen game goes straight to the display
without ewe drawing it again, and the screen stays on while you play.

**Frame cap** (off by default). On a screen without VRR, an even frame rate
looks smoother than a higher, uneven one: 50 fps on a 100 Hz screen beats
55–75. **Auto** holds games at half the refresh rate (the refresh rate on a
60 Hz screen, no cap with VRR); you can also pick a number. It applies to
games Steam starts and draws nothing on screen. It needs MangoHud (the
gaming stack has it); after you turn it on, restart Steam once.

**Look back at a game** with `ewe-game trace`: one line a second while you
play — the game's window, whether it went straight to the display, memory,
GPU speed and throttling, temperature, fan — and a short summary when you
stop it (Ctrl+C).

## "No application found" — and where the store button goes

When nothing can open a link or file (a `claude://` link before Claude
Desktop is installed, a file type with no app), GTK shows "No applications
found" with a **Find New Applications** button. That button runs a program
called `gnome-software`; on ewe it is a stand-in that turns the type into a
search — `x-scheme-handler/claude` → "claude", `application/pdf` → "pdf" —
and opens **Komble** on it (`komble --search=…`). No GNOME store, no second
error. If Komble is missing, a notification says so instead.

## Network: saved networks, the wired switch, X11 apps, JetBrains

**A saved Wi-Fi network never asks for its password again.** The shell and
Settings match networks to saved profiles by SSID (a profile need not
be named after its network — one on this box is called `786  `, trailing
spaces included) and join through the profile. You are asked only for a
network NetworkManager has no profile for, or whose key sits in a secret
agent ewe does not run; the key you type is then stored in that profile, not
in a duplicate "SSID 1" one. The row keeps its spinner until NetworkManager
confirms the join, and the panel re-reads on every NetworkManager event, so a
cable plug or a VPN coming up shows at once.

**Wired has a switch.** Quick settings → Wi-Fi and Settings → Networking show
the ethernet port with its own toggle: off keeps you on Wi-Fi with the cable
still in (`nmcli device disconnect`, autoconnect resumes on re-plug or when
you switch it back on). With both links up the tile says so, the link that
carries traffic first ("Wired · SSID") instead of hiding the cable behind the
SSID.

**The network says what is really going on.** The bar shows the glyph of the
link your traffic actually takes — a cable that is the default route wins
over Wi-Fi. It is **muted** while there is no internet yet (a cable still
getting an address, Wi-Fi still joining) and muted **with a warning dot**
when the link is up but NetworkManager finds no internet behind it. Quick
Settings → Wi-Fi puts it in words:

| The wired row says | It means |
|---|---|
| No cable detected | the port sees no link — unplugged, or a dead cable/port/dock |
| Waiting for an address · 3 min | link is up, nobody answers DHCP yet; after a minute: *The network isn't answering — try another port or cable*, and **Reconnect** asks again right away |
| Connected | an address and the internet |
| Connected · no internet | an address, but nothing gets out (Reconnect is offered) |
| Sign in to this network | a captive portal — **Open sign-in page** opens `http://neverssl.com`, which the portal redirects |
| Off | you turned the port off here |

*Cable runs at 100 Mb/s — the cable or port may be faulty* appears only when
the network card can do 1 Gb/s or more and the other end does not say it is
slower itself (a gigabit link stuck at 100 is the classic half-broken cable).
When a VPN is up and the internet is not, the page says *No internet through
<the VPN>*. A cable never "gives up" any more: phase 30 installs
`/etc/NetworkManager/conf.d/20-ewe-wired.conf` (no DHCP timeout on ethernet),
so a slow DHCP server no longer gets the port blocked for five minutes —
the lease lands the moment the server answers, no reboot needed. Wi-Fi keeps
its radio awake while connected (`30-ewe-wifi.conf`), so an SSH session from a
laptop doesn't feel sticky; this costs a little battery.

**Tailscale is built in.** Every install has the `tailscale` package, but its
daemon only runs once you press **Set up Tailscale** (Quick Settings →
Wi-Fi): one admin password enables `tailscaled` and makes you its operator,
then **Sign in** opens the login page in your browser. After that the row is
a switch (on/off), says *Connected* or *Connected through a relay* (no direct
path to your devices — usually UDP blocked by the network), shows Tailscale's
own health messages, and names an exit node in use (*Using exit node X*, red
*offline* when it is down) with **Stop using**. **Reconnect** runs `down` +
`up`. ewe always brings Tailscale up with `--accept-routes=false` (a tailnet
subnet router cannot take over your LAN or another VPN's routes) and
`--accept-dns=true` (MagicDNS goes to systemd-resolved beside the other
links). From a terminal: `ewe-tailscale status|setup|up|down|reconnect|logout|exit-node off`
(JSON, see docs/SETTINGS-BACKEND.md).

**X11 apps on a HiDPI screen** (Steam, JetBrains Toolbox — still XWayland in
2026) looked blurry because Hyprland upscaled them. At login ewe reads the
primary display's saved scale; at 1.5 or more it sets
`xwayland.force_zero_scaling`, `GDK_SCALE` and Steam's own scaling variable, so
they draw at native pixels. Trade-off Hyprland cannot avoid: with a 1x
external monitor beside the laptop, X11 apps are one size on both. Changing
the display scale takes effect at the next login.

**JetBrains IDEs show minimise / maximise / close in their header** on
Hyprland (they were hidden on GNOME). The IDE reads GNOME's button layout
only when the desktop *is* GNOME or KDE; anywhere else it draws all three.
Two one-time fixes inside the IDE, either works:

- Help → Find Action → *Registry* → set `ide.linux.window.buttons.config` to
  `icon:` (no buttons at all, like GNOME) and restart.
- Or Settings → Advanced Settings → User Interface → untick *Merge main menu
  with window title*: the IDE gives up its own header and, since Hyprland
  draws no title bars, nothing is shown.

On 2026.1+ (Wayland by default) `-Dsun.awt.wl.WindowDecorationStyle=server`
in Help → Edit Custom VM Options does the same for the runtime's own title
bar. ewe does not write into IDE configs; these are yours to set once.

## Clipboard, screenshots, passwords — plugins from ewe

The clipboard history (scissors), screenshots (camera, and the `Print` keys),
the password fill picker (`Super+P`), the Alt+Tab window switcher
(`ewe.switcher`: the open windows as icons while Alt is held, most recent
first — this workspace, this display or everywhere, its one setting), the
dock and the rest are plugins
rather than parts of the shell. They ship inside ewe, but none is on at the
first login: pick them in Welcome, in **Komble → Plugins → From ewe**, or with
`ewe-plugin install ewe.clipboard`. (A machine that upgraded from a version
where a feature was built in gets its plugin installed once.) They are
ordinary plugins — `ewe-plugin list` shows them, `ewe-plugin remove
ewe.clipboard` takes one away, and `ewe-plugin set ewe.screenshot copy false`
changes what they do.
Their code is public — `prj786/ewe-plugin-clipboard`, `-screenshot`,
`-passwords` — and they are the reference for writing your own
(`docs/PLUGINS.md`).

### Passwords — filling logins into any app

Linux has no password-autofill standard, and no password manager fills into
native Wayland apps: 1Password and Bitwarden can only copy on Linux,
KeePassXC and Proton Pass need a RemoteDesktop portal Hyprland does not
have, and Google Password Manager exists only inside Chrome. So ewe does it.

**`Super+P`** in any window opens the fill picker. It lists the logins that
match the focused app (the login's website against the app's name and
window title, an `app:<class>` tag on the item, anything you pinned) with the
rest below, searchable. **Enter** types username, Tab, password into the
field you were in; **Ctrl+Enter** types the password only; **Ctrl+C** /
**Ctrl+Shift+C** copy the username / password; **Ctrl+P** pins the login to
this app so it sorts first next time. The picker closes before typing and
refuses to type if focus went to another window meanwhile. Nothing is typed
into the picker's own search box, and secrets never touch the clipboard
history.

Which manager: `ewe-plugin set ewe.passwords provider 1password` (or in
Komble → Plugins → Passwords → Options; `auto`, the default, picks the first
installed).
Providers and their one-time setup:

| provider | needs | setup |
|---|---|---|
| 1Password | `1password-cli` (Komble) | in the 1Password app: Settings → Developer → **Integrate with 1Password CLI**, and Settings → Security → **Unlock using system authentication**. Unlock prompts are the app's own; the vault password never enters ewe. |
| Bitwarden | `rbw` | `rbw login`, then `rbw unlock` |
| pass | `pass` | an existing `~/.password-store`; `login:`/`username:` line = username |

`~/.config/ewe/plugins/ewe.passwords/ewe-pass status` tells you what the
picker will do and why not. The typing
goes through `wtype` (a Wayland virtual keyboard): it works in every window,
XWayland included, but an app that drops characters wants a slower
`[passwords] type_delay_ms` in `ewe.conf`. The plugin's `press_enter`
setting submits after the password (off by default — desktop apps vary).

**1Password Quick Access (`Ctrl+Shift+Space`) and other apps' global
shortcuts** also work under ewe: apps register them through the desktop
portal, and Hyprland only fires a registered shortcut once something binds
it. The shell does that for you — a new app's shortcut is live within a few
seconds of it starting (`ewe-globalshortcuts list` shows what is bound, and
what was skipped because ewe already uses the key). Discord push-to-talk,
Slack and OBS hotkeys fall out of the same mechanism.

## Desktop widgets

A plugin of kind `desktop-widget` (a clock, a note, a reminder — whatever
its author drew) sits on the desktop. Point at one and a small toolbar
appears in its corner: **drag** the grip (or the card itself) to move it any
time, and the **pin** keeps it above your windows — or above everything,
fullscreen apps too, if its Options say so (Komble → Plugins → the plugin →
Options → *When pinned*). **Lock position** there stops dragging.
**Super+Shift+W** enters arrange mode: every widget gets its name and the
Pinned, Lock and Hide chips, the arrow keys nudge, Esc ends it. Its options —
whatever the plugin declared — are in the same Options dialog. To make one:
`ewe-plugin create you.clock --kinds desktop-widget`.

## Plugins

**Komble → Plugins** is one page for both kinds. *From ewe* lists the
plugins that ship with ewe — the dock, music, Places, phone, mail, Cast to
TV, VPN, SSH and the rest — none installed until you pick one (`ewe-plugin
install <id>` does the same). Every installed plugin has an **Options**
dialog there: its own settings and, for one with something in the bar,
**Show in bar** (`ewe-plugin bar <id> on|off`).

Plugins from a git URL are third-party bar widgets, panels and services for
the shell — the Omarchy
model: `ewe-plugin add <git-url> --enable`, and the code runs inside the shell
process, unsandboxed, the moment it is on. Installing never executes anything;
`list` shows what is on; a shell that restarts three times in a minute boots
with plugins off and says which were enabled. Plugins are code, not settings:
they live in `~/.config/ewe/plugins/`, only the on/off list and the sources
travel in `ewe.conf`. The manifest, the kinds, the bar-widget contract and the
public API are in [docs/PLUGINS.md](PLUGINS.md); start from
[ewe-plugin-example](https://github.com/prj786/ewe-plugin-example).

## Repo layout

```
install.sh  uninstall.sh  update.sh  get.sh (curl bootstrap)  release.sh
VERSION (project semver)  VERSIONS (min tool versions)
lib/      log.sh detect.sh pkg.sh deploy.sh
packages/ common.list  aur.list  gaming.list  dev.list
phases/   00…90
dotfiles/ hypr/  quickshell/      ← the actual configs, symlinked into ~/.config
bin/      ewe-conf ewe-theme ewe-icons ewe-plugin … ← the CLI tools (also /usr/bin via the package)
icons/    apps/                   ← ewe's own app and dock icons, painted by ewe-icons
systemd/  hyprland-session.target ← the portal-activation fix
system/   greetd/ branding/ …     ← installed to /etc (+ the ewe logos)
templates/hyprland-de.desktop.in  ← rendered into the wayland-sessions dir
```

## Hardware notes: Intel Lunar Lake / Arc 140V

On Intel Lunar Lake (Arc 140V), the `xe` kernel driver has a DPMS-resume bug
that can strand a black screen, so the shipped `hypridle.conf` locks but
**never powers the panel off**. If the iGPU tears or hangs, logging in once
with `DE_SOFTWARE_RENDER=1` set falls back to software rendering (see
`dotfiles/hypr/start-hyprland.sh`). Hardware without this bug is unaffected and
can re-enable panel-off in `hypridle.conf`.

## Known limitations

Set expectations before you daily-drive it:

- **The screen never powers off on idle** (only locks) — a deliberate
  workaround for the Lunar Lake `xe` DPMS-resume bug above. Re-add a `dpms off`
  listener in `hypridle.conf` on hardware without the bug.
- **Idle behaviour, laptop on battery:** locks at 5 min, **suspends at 15 min**
  (only on battery — never on a desktop or while plugged in). Delete the second
  listener in `hypridle.conf` to disable.
- **Low battery is handled automatically:** a warning at 20% and 10%, and a
  **suspend at 5%** to protect unsaved work.
- **The shell auto-respawns.** Quickshell runs as a `Restart=on-failure`
  systemd user service, so a crash brings the bar, lock and plugins back on their own.
  The lock uses the Wayland session-lock protocol, so outputs stay locked even
  if the shell dies while locked.
- **The session lock is a young component**, not battle-tested hyprlock. It
  works, but it's the youngest security-relevant piece — report anything off.
- **Multi-monitor hotplug is lightly tested.**
- **Typing in other languages (fcitx5) is new** — verified in the nested
  harness (GTK, Qt, kitty, the launcher), not yet on real hardware with a
  physical keyboard; X11 apps need a sign-out after it is first turned on.
- Real-hardware coverage is still thin. Issues and PRs welcome.

## Roadmap

Live on the [project board](https://github.com/users/prj786/projects/5) ·
[Issues](https://github.com/prj786/ewe/issues) ·
[Discussions](https://github.com/prj786/ewe/discussions).
