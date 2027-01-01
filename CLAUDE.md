# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**ewe** (as in the sheep; repo `prj786/ewe`, formerly `hypr-shell` — old URLs
redirect) is an installable, **Arch-Linux-only**, clean dark desktop
environment: **Hyprland** (Wayland compositor, configured in Lua) + **Quickshell**
(a QML shell — bar, launcher, notifications, quick settings, settings,
app store, lock, OSD; the dock and the other extras are first-party plugins). `install.sh` turns a minimal Arch install into the full DE.
Read `README.md` for the user-facing rationale (it is the source of truth). The
project is **Arch-only** end to end — no Fedora/COPR/`dnf`/GDM paths remain.

There is **no application source to compile and no test suite.** "Building" means
running the installer; "testing" means the verification commands below.

**Branding vs. plumbing:** the user-facing name is **ewe** (README, session
entry "Ewe", plymouth theme `ewe`, the logo: a sheep made of five tiled windows
with an earring (2026-12-30; the line-art sheep in a circle before)). The logo's
source is `design/system/assets/Logos/` (its README has the meaning of the parts,
the colours and which file goes where); `system/branding/ewe-logo-{dark,light}.png`
and `dotfiles/fastfetch/ewe-logo.png` are rendered from it. **Apps go by plain
names** (Settings, Sync, Files, Player, Viewer, Web, Safe, Mail, Calendar, Mobile, Komble;
no "ewe" in front, owner 2026-12-30); ids, binaries, packages and repos keep
`ewe-…`. The deep
rename landed 2026-08-19: the user unit is `ewe.service`, state lives in
`~/.local/state/ewe`, and every system file is `*ewe*`-named. The old-name
references that remain in phases 20/30/32/35 and the deploy/startup scripts
are MIGRATIONS (remove old unit/drop-ins/state on upgrade) — leave them until
a release or two has passed. The dev checkout may still sit in a directory
called `hypr-shell`; that's outside the repo. Distribution:
`get.sh` (curl bootstrap → `~/.local/share/ewe`) installs the
`ewe-<version>.tar.zst` artefact built by `release.sh` (`--publish` creates the
GitHub release, then fires `prj786/ewe-repo`'s `publish` workflow by
`repository_dispatch` — that workflow builds the `ewe` pacman package of the
`[ewe]` repository from the LATEST release tag and takes ~35 min; until
0.35.3 it was a manual step, so a release was "not ready" for pacman installs
until someone ran it or the Monday cron did). `update.sh` knows three installs
(0.35.3): a git clone pulls origin, a tarball install (no `.git`) downloads the
newest release the way get.sh does and unpacks it in place, a pacman install
is pointed at `pacman -Syu` (`--check` reads `checkupdates` for a newer `ewe`
package); `--check`/`--json` keep Komble's exit-code contract (0/10/20/30/1).
Test: `tests/ewe-update-test.sh` (fake curl/pacman/checkupdates/systemctl on
PATH).

## Design system

- The design system in `design/system/` is the source of truth for how every surface looks.
- Read `design/system/guidelines/40-implementation.md` before UI work.

## Development workflow (critical)

- **Work in the repo, then push — do not edit the live `~/.config`.** This repo is
  developed on a non-Arch dev host and deployed by the user pulling + re-running
  `install.sh` inside a throwaway QEMU/KVM Arch VM. Everything must work from a
  clean `git clone`. Never run `dotfiles/quickshell/scripts/colorscheme.sh`
  against the dev host — it rewrites the real `~/.config` (GTK/Qt/cursor theming).
- **Pushing requires the user's 1Password SSH agent (must be unlocked):**
  `SSH_AUTH_SOCK=/home/<user>/.1password/agent.sock git push origin main`
- **Commit/push only when asked.** Branch off if on the default branch otherwise.

## What comes from the account is data, never code (decision 111)

`ewe.conf` syncs, so whoever can write the account's copy writes yours. That must never be
enough to run something here (`docs/SETTINGS-BACKEND.md` has the contract):
- **Generators check, they do not trust.** In `bin/ewe-conf`: `_num`/`_lua_num` (finite),
  `_hex6`, `_CURVE_IDS`, `_STYLE_RE`, `_lua_esc`, `_SSH_*`; the twins are
  `libewe/crates/ewe-conf`, `HyprMon.qml` (`luaNum`, `luaMode`, `luaEsc`) and
  ewe-settings' `settings-core`. Change one, change all, and add the hostile value to
  `tests/ewe-conf-untrusted-test.sh`.
- **Commands are held.** A start-up command or custom keybind another computer added is off
  here until allowed (`ewe-conf held [--ask]`, `ewe-conf allow <command>|--all`, or its switch in
  Settings → Startup apps). `startup-apps.json` marks it `held: true, enabled: false`; pages pass
  the mark along untouched. Record: `~/.local/state/ewe/commands-allowed.json`, per computer.
  Tests set `EWE_CONF_NO_NOTIFY=1`.
- **`textFormat: Text.PlainText`** on every `Text` whose words ewe did not write (the
  `Text*` components have it): QML's default reads HTML and fetches `<img>`.

## One app per job (decision 112)

`bin/ewe-show-in-files` answers `org.freedesktop.FileManager1` while Files is closed (else D-Bus
starts Nemo where it is still installed). `system/applications/hidden.list` = launcher entries that
only came along with a package. **Dropping a package from `packages/*.list`: add it to
`packages/retired.list`**, or it stays on every computer that has it; `bin/ewe-tidy` (`list`,
`review`, `offer`; JSON, exit 0) offers to remove those and never does it by itself. Tests:
`tests/ewe-one-files-test.sh`, `tests/ewe-tidy-test.sh`.

## Commands

Iterate on the Quickshell QML and Hyprland Lua **without installing**, via the
project skill `run-ewe` (`.claude/skills/run-ewe/driver.sh`), which
nests a throwaway Hyprland on its own Wayland socket and screenshots it with grim —
the host's real session is untouched:

```bash
.claude/skills/run-ewe/driver.sh check          # luac -p on hyprland.lua + colors.lua
.claude/skills/run-ewe/driver.sh up             # launch nested compositor + shell; waits for "Configuration Loaded"
.claude/skills/run-ewe/driver.sh open settings  # toggle a surface + screenshot -> /tmp/hs-driver/<name>.png
.claude/skills/run-ewe/driver.sh targets        # list every IpcHandler target + function
.claude/skills/run-ewe/driver.sh log            # tail the shell's qs log (QML errors name file:line)
.claude/skills/run-ewe/driver.sh down           # tear down
```

- **Edit → `down && up`** — Quickshell 0.3.2 does reload by itself when a
  `*.qml` changes (`Reloading configuration...` in the log), but the reload
  drops in-memory state (the notification history, open pages), so a clean
  `down && up` is the reliable loop; then `open <surface>` (or `ipc
  quicksettings tab <key>`), then **read the PNG** to confirm. A ~15 KB shot = bar only
  (surface didn't open); a real window is ~40–57 KB.
- A QML error makes `qs` die on `up`; inspect with the `log` subcommand. Ignore the
  benign "already registered" D-Bus / PolkitAgent / "hyprland-guiutils not
  installed" warnings (artifacts of nesting beside a live session).
- After editing shell scripts: `bash -n <file>`.
- **Keys in the nest:** a virtual keyboard (`wtype`) never reaches the nested
  Hyprland's binds (plain keys do reach the focused surface — `wtype -k
  Escape` tests a panel's keyboard focus). Exercise a bind by what it does:
  `driver.sh hc eval '<the hl.bind line>'` registers it, `driver.sh hc
  dispatch 'hl.dsp.global("<id>:<name>")'` fires a global shortcut; windows
  come from `driver.sh spawn kitty --title win1`, a group from
  `hc dispatch 'hl.dsp.group.toggle()'` (new windows then auto-join). Kill a
  stale nest by process name (`pgrep -a -x Hyprland | grep hs-driver`), never
  with `pkill -f` on a string your own shell command contains.

Installer (only meaningfully runs on Arch, but the dry-run is safe anywhere):

```bash
bash install.sh --dry-run     # print every action, change nothing (verify the pipeline)
bash install.sh --check-only  # run only phase 90's green/red verification checklist
bash install.sh               # full install (prompts before each change)
```

## Architecture

Two independent halves: a **shell-script install pipeline** and the **QML shell**.

### Install pipeline (`install.sh` + `lib/` + `phases/`)

`install.sh` sets `DOTREPO` (repo root) and `RUN_STAMP` (one fixed backup
timestamp per run — there is no `Date.now`-style drift), sources `lib/*.sh` then
`phases/NN-*.sh`, calls `detect_all`, and runs the phases in order:

| | |
|---|---|
| 00 preflight · 10 repos (paru; multilib only with --gaming) · 20 packages · 30 services (greetd/ReGreet) · 32 hibernate (swapfile + resume= for suspend-then-hibernate) · 35 bootsplash (plymouth) · 37 cpu microcode (intel/amd-ucode) · 40 gpu · 50 dotfiles · 60 userconfig · 90 postcheck | each phase is a `phase_<name>` function |

Cross-cutting mechanisms — understand these before touching any phase:

- **One choke point: `run()` / `sudo_run()` in `lib/log.sh`.** Every mutating action
  goes through them, which is what makes `--dry-run` honest and the whole thing
  re-runnable. Never call `cp`/`ln`/`pacman`/`systemctl` directly in a phase — wrap
  it in `run`.
- **Resilient package install (`lib/pkg.sh`).** `pacman -S` is all-or-nothing, so
  `install_official`/`install_aur` try the batch, then on failure retry
  package-by-package, **warn-and-skip** the missing ones, and always `return 0`. A
  single bad/unavailable package name must never abort the run (this was the root
  cause of a "no greeter" failure). Package lists are `packages/common.list`
  (pacman) and `packages/aur.list` (paru); the opt-in `packages/gaming.list` is
  installed only with `--gaming` (which also flips on [multilib] in phase 10 and
  the lib32 GPU drivers in phase 40). Real Arch names, `#` comments stripped.
- **Symlink farm with backups (`lib/deploy.sh`).** `link_tree` symlinks
  `dotfiles/<x>` → `~/.config/<x>`, moving any existing real dir to
  `<dest>.bak.<RUN_STAMP>` first (re-linking is a no-op). systemd user units are
  *copied*, not symlinked.
- **User-state seeding.** Files matching `*.default` (committed) seed their
  gitignored runtime counterparts only when missing — see `.gitignore`
  (`user-theme.json`, `pinned-apps.json`, `places.json`, `hypr/generated/user.lua`).
  Edit the `.default`; never commit the runtime file.

### Quickshell shell (`dotfiles/quickshell/`)

`shell.qml`'s `ShellRoot` instantiates every top-level component (`Bar`,
`QuickSettings`, `Launcher`, `Overview`, `Notifications`, `Toast`, `Lock`,
`Osd`, `Auth`, `SharePicker`, `Welcome`, the lazy `Settings`/`AppStore`
fallbacks, …). Components are registered in `qmldir`. **Since 0.25 the
dock (+ launcher panel), Places, the music player, Insomnia (keep awake),
the CPU/memory meters, SSH, VPN, the phone (KDE Connect), mail (+ the Gmail
half of Google.qml) and Cast are NOT shell components — they are
first-party plugins (`ewe.dock ewe.places ewe.media ewe.insomnia ewe.sysmon
ewe.ssh ewe.vpn ewe.phone ewe.mail ewe.cast ewe.switcher`, repos
`prj786/ewe-plugin-<name>`; `ewe.switcher` — the Alt+Tab window switcher,
2026-10-27 — was written straight into `plugins/`, its repo is still to be
created and vendored), carved out on 2026-10-04; their prefs
(`apps.pinned`, `apps.places`, `network.*`, the mail account) stay in
ewe.conf and the shell exposes what they need through `Shell` (pinnedApps,
bottomInset…). The dock's auto-hide / icon size are its own plugin settings
since Dock 1.1.0 (`desktop.dock.*` is only their `legacy` fallback,
`Shell.dockPrefs`).** Two singletons tie everything together:

- **`Globals.qml`** — shared mutable shell state (`quickSettingsOpen`, `settingsOpen`,
  `accentColor`, `version`, pinned lists, the live `NotificationServer`, …).
  In-shell toggles flip a `Globals` bool directly (no IPC round-trip).
  **Which app is this window (0.43):** `Globals.entryForClass(cls)` /
  `iconForClass(cls, fallback)` (plugins: `Shell.entryForClass` /
  `Shell.iconForClass`) is the ONE class → desktop-entry answer — id,
  `StartupWMClass`, reverse-DNS tail, Komble's AppImages (`komble-<id>`,
  no StartupWMClass, window class `google-chrome`) and Steam games
  (`steam_app_N` → the entry with `rungameid/N`); cached, emptied when
  `DesktopEntries.applications` changes. The dock, Overview, switcher, share
  picker, bar and `focusAppWindow` (so a launch focuses the running game or
  AppImage instead of starting a second copy) all go through it — never add
  another `heuristicLookup(class)` beside them. In the nest `HS_DATA=<dir>`
  drops test `.desktop` files + icons into the sandbox.
  **An app's icon (0.55):** `Globals.appIconPath(name, fallback)` (plugins:
  `Shell.appIconPath`; `iconForClass` uses it) is the ONE Icon= → image
  source. Qt reads an icon theme's `icon-theme.cache` once per process and
  never sees an icon installed later (Web after the 0.54 upgrade showed
  a generic icon until the next sign-in); `scripts/desktop-entries.py`
  (re-run on every app-list change) maps each entry's Icon name to its
  hicolor/pixmaps file, used when `Quickshell.iconPath(name, true)` is
  empty. Never `Quickshell.iconPath(e.icon, …)` for an app directly. A nest
  repro needs an `icon-theme.cache` in the sandbox hicolor at start.
- **`Theme.qml`** — the palette/metrics; `accent` binds to `Globals.accentColor`
  so changing the accent recolours the whole shell live. Values come from
  `bin/ewe-theme` (scheme + accent in `ewe.conf` → every token of the Ewe
  design system v3, `design/system/`); `design/check-spec.sh` holds the
  generated `design/tokens.css` to `design/system/tokens.json` and
  `design/check-contrast.sh` holds the derivation to the contrast rules.
- **`FilePicker.qml` + `AppChooser.qml` + `bin/ewe-portal`** (RFC-011,
  2026-11-22) — ONE Open / Save / Select folder / Open with for every app.
  `dotfiles/xdg-desktop-portal/hyprland-portals.conf` (linked to
  `~/.config/xdg-desktop-portal` by `deploy_portal` in lib/deploy.sh, with
  the user-level `ewe.portal`, D-Bus activation file and
  `ewe-portal.service`; x-d-p 1.22 reads all of them per user, no root)
  routes the portal's FileChooser + AppChooser to `ewe-portal` (Python,
  dbus-python). It writes the request to `$XDG_RUNTIME_DIR/ewe-portal/<id>.json`
  and calls `qs ipc call filepicker|appchooser open <file>`. The shell draws an
  Overlay layer (above every window, fullscreen included; Exclusive keyboard
  only while the LazyLoader window exists) and answers on the daemon's bus
  name, `org.ewe.Portal1.Answer(id, json)`; `b false` keeps the picker open.
  No `ok` from `open`, or two missed `ping`s, and the request goes to
  xdg-desktop-portal-gtk, so a file dialog never breaks. Apps are made to ask:
  `GTK_USE_PORTAL=1` (start-hyprland.sh), qt6ct
  `standard_dialogs=xdgdesktopportal` (colorscheme.sh), and the Tauri apps'
  `tauri-plugin-dialog` with `xdg-portal` instead of `gtk3`. `qs ipc call` to a
  missing target prints "Target not found." and EXITS 0: every verb returns a
  word and the daemon checks the word. Test: `tests/ewe-portal-test.sh`
  (helpers + the real frontend on a private bus with a fake `qs`). In the nest:
  `HS_PRIVATE_BUS=1 HS_HEADLESS=1 driver.sh up`, then run `ewe-portal serve`
  and `ewe-portal test <kind> --direct` with the nested qs's environment and
  `EWE_QS_IPC="--pid <qs pid>"` (it goes between `ipc` and `call`).
  Editing a QML file reloads the nested shell and drops an open picker; that
  is the GTK fallback working, not a bug.
- **`BtAgent.qml`** — the bluez pairing agent (`scripts/bt-agent.py`, default
  `org.bluez.Agent1`, NDJSON over stdio like the Phone plugin’s bridge); `BtPairing.qml`
  is its dialog. Device state still comes from `Quickshell.Bluetooth`; pairing
  and connecting go through `BtAgent.pair()/connectDevice()` so failures have a
  reason. `bin/ewe-bt` is the same for the Settings app (see
  `docs/SETTINGS-BACKEND.md`).
- **First-party plugins (2026-09-16, `plugins/`)** — the clipboard history
  (`ewe.clipboard`: scissors bar widget + popup + the `wl-paste --watch`
  service that used to live in autostart.sh), screenshots (`ewe.screenshot`:
  camera widget, preview stack, Print keybinds) and the password fill picker
  (`ewe.passwords`: Super+P, its own `ewe-pass` honouring `EWE_PASS_PROVIDER`/
  `EWE_PASS_ENTER` from the plugin's settings) are **plugins, not shell
  components**. Their repos are `prj786/ewe-plugin-{clipboard,screenshot,
  passwords}`; `scripts/vendor-plugins.sh` copies them into `plugins/<id>/`
  (vendored copies — `git archive` ships them; a submodule would arrive
  empty) and records repo + commit + version in `plugins/bundle.json`.
  **First-party plugins in the payload (0.25, plugin API 3 —
  `docs/PLUGINS.md`; the UI called them "add-ons" until 0.25.1, now
  "Plugins" everywhere):** nothing in the
  payload is installed on a FRESH machine; `ewe-setup` and phase 60 run
  `ewe-plugin seed` (bundle `default` ids only, none today, plus a refresh
  of installed bundled copies) then `ewe-plugin migrate` (once per plugin,
  upgraders only — marker `~/.local/state/ewe/addons-migrated`, local). A
  user installs one with `ewe-plugin install <id>` (Komble → Plugins, the
  Welcome screen); `list --json` lists them under `available`. API 3 adds
  the kinds `quick-tile`, `quick-page`, `bar-status`, `dock-item`, the
  public `Shell` singleton (`Shell.qml`: toast, openQuickSettings, actions,
  `bottomInset` — every panel that used to read `Theme.dockClearance` /
  `Globals.dockEnabled` for layout reads it), `AnchoredPopup`, and the
  promoted components (`Qs*`, `Text*`, `Glyph`, `BarModule`, `BarSep`,
  `BarStatusGlyph`); the host loads apiVersion 2 and 3. The harness:
  `HS_PLUGINS=1` installs every payload plugin (`HS_PAYLOAD=<dir>` picks
  the payload), `HS_PLUGIN_DIRS=a:b` adds fixtures
  (`tests/fixtures/plugins/acme.v3demo` exercises every kind),
  `HS_NO_SYSTEMCTL=1` puts a logging no-op `systemctl` on the nested
  shell's PATH (Welcome's plugins step ends in `ewe-plugin install <last>`
  WITHOUT --no-restart = the tool's restart — the shim keeps it off the
  host's ewe.service; `welcome pick|install|finish` drive it). The driver
  runs every `ewe-plugin` call with `HYPRLAND_INSTANCE_SIGNATURE` and
  `WAYLAND_DISPLAY` unset — the tool's `hyprctl reload` / `qs ipc` pokes
  would otherwise hit the LIVE session; do the same by hand.
  `ewe-plugin remove` puts
  the id in `[plugins].removed` so a later seed leaves it alone
  (`install <id>` or `seed --restore <id>` undoes that). Manifest `keybinds` become
  `generated/plugin-keybinds.lua` (written by every state-changing verb,
  sourced by hyprland.lua) — the Print keys and Super+P are no longer in
  hyprland.lua. A keybind is `ipc` (`qs ipc call …`, a spawn) or, API 3 /
  0.36, `global` (`hl.dsp.global("<id>:<name>")` → a `GlobalShortcut
  { appid: "<id>"; name }` in the plugin, no spawn) with Hyprland's
  `release` / `repeat` / `transparent` flags. `transparent` matters: Hyprland
  shadows a modifier's release bind once another bind fired during the hold
  (`src/keybinds/Manager.cpp` `shadowBinds`), so the switcher's "Alt up →
  commit" after Alt+Tab must be transparent — and the panel hears the Alt
  release itself too (ON-DEMAND keyboard focus while open, never Exclusive:
  Hyprland refuses to focus a window while a layer surface holds the
  keyboard exclusively, so the commit's `hl.dsp.focus` was silently lost in
  the race with the panel letting go — verified in the nest 2026-10-27). Reserved `ewe.` ids validate only in the payload, with
  `--first-party`, or INSTALLED as a copy of an id the payload ships
  (`payload_ships` — NOT only `[plugins.sources]` = bundled: ewe.conf syncs,
  and a Restore from the account once left all 13 INVALID; `enable`/`seed`
  write the record back). `GlobalShortcuts.qml` + `bin/ewe-globalshortcuts` (portal
  global shortcuts, 1Password Quick Access…) stay in the shell. Tests:
  `tests/ewe-plugin-test.sh` (seed/remove/keybinds), the passwords plugin's
  own `test.sh`, `tests/ewe-globalshortcuts-test.sh`.
- **Plugin kit (2026-09-16):** `ewe-plugin create|dev|place|set|get` (+ `bar`,
  Show in bar, 0.25.1);
  manifest v1 gains kind `desktop-widget`, `desktopWidget` defaults and a
  typed `settings` schema (5 types, validated). User side in ewe.conf
  `[plugins.widgets]` / `[plugins.settings]` keyed by quoted id (dots!) —
  always written as whole tables. `DesktopWidgets.qml` = three full-output
  layer windows per screen (Bottom = desktop, Top = pinned above the
  windows, Overlay = pinned above everything), input mask = union of widget
  rects; every widget drags and pins from its hover toolbar any time (lock
  stops dragging), arrange mode via `Globals.widgetsArrange`
  (Super+Shift+W, IPC `widgets`). `PluginHost.reload()` (IPC
  `plugins reload`) re-reads placement + settings without a restart and
  pushes `settings` into every instance that declares the property. Inside
  a Scope use `Variants`, never `Repeater` (needs an Item parent — silently
  creates nothing). Test: `tests/ewe-plugin-test.sh`.
- **Languages (wave A+L, 2026-11-21, ewe 0.46)** — `[desktop.language]` in
  ewe.conf: `spellcheck` (hunspell names, e.g. `["en_US", "ka_GE"]`; unset =
  the display language's dictionary when installed + `en_US`, decided by each
  reader; a name with no dictionary on a machine is skipped there, the file
  syncs) and `check_spelling` (bool, default true; `ewe-conf get` answers it
  unset). Both have their own `_domain` ("language"): a set applies nothing
  else (no theme rebuild, no `hyprctl reload`). Settings → Language writes
  them; their reader was the Electron ewe Browser (retired 0.57.1) — Web
  checks with every installed hunspell dictionary and does not follow them
  yet (an open question for the owner); hunspell
  + `hunspell-en_us` ship (common.list), other dictionaries are on demand
  (Settings' `install_packages`, one polkit prompt). The display language
  (LANG) and the regional formats (LC_TIME, LC_NUMERIC, LC_MONETARY,
  LC_MEASUREMENT, LC_PAPER — Settings → Time and place → Formats) are the
  machine's locale (`localectl`), never ewe.conf. The session runs
  /etc/profile (its env has MOTD_SHOWN, DEBUGINFOD_URLS), whose locale.sh
  reads /etc/locale.conf only while LANG is unset — whether a sign-out is
  enough or it takes a reboot (PID 1 reads locale.conf at boot) is NOT
  verified yet; Settings says "Applies after you sign out".
  **The clock:** `Globals.clock24` reads the region's short time pattern
  (`Qt.locale()` on Unix reads the LC_* categories) and
  `Globals.formatTime(d, padded)` / `timeFormat(padded)` are the ONE answer
  for every clock (bar, lock, screensaver, agenda, notifications, Remote) —
  never hard-code `"hh:mm AP"` again. Date strings stay English (the shell
  is not translated); the calendar starts the week where LC_TIME says and
  names the days in the display language. **Apps in the launcher:**
  `scripts/desktop-entries.py` (run by `qs-launch.sh` before qs and by
  Globals whenever `DesktopEntries.applications` changes) writes LF copies of
  CRLF `.desktop` files — Quickshell drops "[Desktop Entry]\r" entirely, so
  LinOffice's Word/Excel/… were missing everywhere — to
  `$XDG_CACHE_HOME/ewe/desktop-entries/applications` (in the shell's
  XDG_DATA_DIRS, after XDG_DATA_HOME; the user's files are never touched;
  Quickshell still logs its "invalid line" warning for the originals), and
  reports the untranslated `Name` of translated entries
  (`Globals.englishName(e)`): the launcher matches either. The harness does
  the same (sandbox only). Test: `tests/ewe-desktop-entries-test.sh`.
  **Right-to-left text:** paragraphs (notification bodies) follow their own
  direction; short labels in rows (launcher, Overview chips) sit by their
  icon (`AlignLeft`) and stop before trailing keys; LayoutMirroring stays
  off. Fonts: every Geist stack names Noto Sans Arabic UI, Noto Sans Hebrew,
  Noto Sans Armenian and Noto Sans after Georgian (Arabic drew unjoined in
  FreeMono before) and the CSS stacks drop `system-ui` (no family on Arch).
- **`AudioState.qml`** — where sound goes (headset / headphones / external /
  built-in, from the default sink's PipeWire properties), the level, whether an
  app has the mic open (a link from the default source to a stream — Quickshell
  0.3.1 never reports link STATE, so "open" is the signal), and the
  follow-the-device policy: a headset that appears becomes the output (and
  input), and output returns to where it was when the headset leaves.
  WirePlumber will not do this once a user ever picked a default. The bar's
  sound and mic glyphs read it.
- **`NetState.qml`** (2026-11) — ONE network reading for the bar and Quick
  settings: it owns the `nmcli monitor` (moved out of Bar.qml; still bumps
  `Globals.netEpoch`) and runs `scripts/net-state.py` (devices + states,
  NM connectivity, the device traffic leaves by and the physical link under
  it, each port's carrier/speed/`ethtool` modes, VPNs) per debounced event.
  The bar shows the glyph of the link that CARRIES traffic (a cable that is
  the default route beats Wi-Fi), muted with no internet, + a warning dot
  when connectivity is limited/none/portal; the wired row says "No cable
  detected / Waiting for an address · N min / Connected · no internet".
  Tailscale comes through `bin/ewe-tailscale` (JSON, exit 0; `setup` = one
  pkexec: enable tailscaled + operator; `up` always `--accept-routes=false
  --accept-dns=true`). `system/networkmanager/20-ewe-wired.conf` (phase 30)
  makes ethernet DHCP never time out — NM's 45 s fail + 5-minute block cost
  the owner two reboots. Tests: `tests/ewe-netstate-test.sh`,
  `tests/ewe-tailscale-test.sh` (fakes only — never touch the live network).
- **`QuickSettings.qml`** (the control centre, revamped 0.39) — no icon rail:
  home is the account row (avatar + name + date → Sync; Screenshot ·
  Settings · Lock · Power), the tiles, a row of small shortcut tiles
  (Calendar + every plugin quickPage whose plugin has no tile on home that
  opens it from its chevron — read off the grid by `readTiles()`, since a
  plugin hides its own slot), volume (chevron → output list) and
  brightness, the newest two apps' notifications inline (Show all → the
  `notifs` page), and a foot with the battery and the power mode (each only
  when present). Every page opens IN PLACE (QsPageHead: back, name over
  status, switch); the height follows the page up to 80% of the screen; Esc
  = back one page, then close. Keys: `home wifi bt audio cal notifs remote
  power` + plugin keys (`quicksettings tab <key>`, `Shell.openQuickSettings`);
  a plugin page with a built-in key is never shown. Never bind a size to a
  Row's implicit width that depends on that size — the head's account plate
  did and the shell spun at 100% CPU. Test notifications go in with
  `HS_PRIVATE_BUS=1` and `driver.sh notify …` (never the host bus).
- **`RemoteState.qml` + `RemotePage.qml`** (2026-11, RFC-009) — Share this
  computer: the Control Centre **Sharing** tile + the built-in `remote` tab +
  the bar's share glyph (a SECURITY indicator, not a bar preference: shown
  whenever sharing is on, accent + count while someone is connected). All
  actions are `bin/ewe-remote` (JSON, exit 0): a per-user sshd
  (`systemd/ewe-remote-sshd.service`, port 3933, key-only, ewe's own
  `authorized_keys` in `~/.local/share/ewe/remote/`, never root), pairing by
  an 8-digit code checked with SPAKE2 (`python-spake2`) inside SSH via a
  PUBLIC pairing key whose only power is the forced command `ewe-remote
  pair-serve`; the account's `ewe/remote/<id>.json` is discovery only.
  `[remote]` in ewe.conf is LOCAL_ONLY. Test: `tests/ewe-remote-test.sh`
  (two sandboxed computers, a real sshd on loopback — `EWE_REMOTE_NO_SYSTEMD`
  keeps it off the user manager).
- **`GameMode.qml`** (0.42) — the shell's half of game mode; `bin/ewe-game`
  (JSON, exit 0) owns the rest and its state file
  `$XDG_RUNTIME_DIR/ewe/game.json`, which this watches (the tile,
  Settings, Shaun and GameMode's `[custom]` hooks all change it). Levels
  `balanced` (banners held — never by flipping `Globals.dnd` —, Hyprland
  animations/blur/shadows off, `gamemoded -r` held) and `ultra` (+ the
  Performance power profile, Sync's service
  closed and reopened — the Electron ewe Browser's windowless process too,
  until 0.57.1 retired that browser —
  desktop widgets hidden, video wallpaper frozen); `level = auto` (the
  default since 2026-12) is Balanced on a laptop (a battery with scope ≠
  Device, or DMI chassis 8/9/10/14/31/32), Ultra otherwise
  (`GameMode.effectiveLevel`). Reasons `manual` /
  `window` / `gamemode`: an automatic off removes only its own. Automatic:
  `ewe-game scan` on `openwindow` (SteamAppId in the window's process or its
  parent, `steam_app_N`, `gamescope`). **Games behave like games
  (2026-12, whatever game mode does):** scan sends a game's main window
  (tiled, or floating at ≥ half the game display / a 1280x720+ game shape,
  never titled like a launcher) ONCE to the game display's active workspace
  (`[desktop.game] display`, auto = largest lit external, else the panel)
  and fullscreen (`fullscreen`), tags it `ewe-game`; leaving fullscreen is
  remembered per app id + the window's initialClass
  (`$XDG_STATE_HOME/ewe/game-windowed.json`; only after 5 s of fullscreen;
  minimising or another window taking the workspace's fullscreen is not
  leaving). A game = class steam_app_N/gamescope, or SteamAppId AND the
  window's process is the game's own (exe under `/steamapps/common/` or
  Wine's, argv[0]/comm `.exe`) — everything a game starts inherits
  SteamAppId. A failed `hyprctl clients`/`monitors` is None, never "no
  windows": scan then changes nothing (game mode once ended mid-game on
  one). The shell scans on openwindow, and on closewindow/fullscreen
  while a game is on screen, plus retries while `pending`; the tile shows
  status's `effective_level`, never `Globals.gameLevel` (old versions
  wrote "ultra" into everyone's user-theme.json; ewe-setup/phase 60 run
  `ewe-conf apply --only game`). `desktop.game.display` is LOCAL_ONLY. hyprland.lua
  ships `render.direct_scanout = 2` + a class rule (`steam_app_N`,
  gamescope → `content = "game"`, `idle_inhibit = "fullscreen"`) + the tag
  rule. **Hyprland 0.57 cannot set a mapped window's content type** (setprop
  has no `content`; a later tag does not re-run static rules — verified in
  the nest), so for a game known only by SteamAppId scan sets
  `direct_scanout = 1` while it is fullscreen and back to 2 after. Ultra no
  longer touches direct scanout. `fps_cap` (off | auto | 30–360) =
  MangoHud (`no_display`, `fps_limit`, `early`) for what Steam starts only:
  ewe-game writes `~/.local/bin/steam` (starts /usr/bin/steam with
  `MANGOHUD=1 MANGOHUD_CONFIGFILE=$XDG_STATE_HOME/ewe/mangohud.conf`) + a
  copy of Steam's entry whose Exec is `steam` from PATH (marked, only while
  the cap is on; a user's own file and eep's hidden copy — NoDisplay,
  X-Eep-Hides — are never touched). ewe-conf's `desktop.game.*` is its own domain: a `set` (or
  an `absorb` that changes only game keys) writes user-theme.json and
  nothing else — a Hyprland reload mid-game would undo game mode.
  `ewe-game trace` records a session (JSONL + one summary).
  `system/tuning/70-ewe-gamemode.rules`
  lets `wheel` use GameMode's helpers (its own rule wants the `gamemode`
  group, which nobody is in — every boost was refused); `boost_allowed`
  asks polkit (`pkcheck`: `/etc/polkit-1/rules.d` is unreadable to users).
  `ewe-game setup`
  writes `~/.config/gamemode.ini` without a pinned governor on an
  integrated-only machine. Test: `tests/ewe-game-test.sh`; in the nest set
  `EWE_GAME_TOOL` to a wrapper with fake busctl/systemctl/gamemoded,
  `EWE_GAME_NO_SCOPE=1` and its own `EWE_GAME_STATE`/HOME/XDG dirs — a real
  toggle there changes the LIVE power profile and closes the LIVE Sync
  and browser, and the default state file is the LIVE game.json; the nest
  does not load hyprland.lua, so pass its game blocks with `HS_EXTRA_LUA`.
  A second display is `hyprctl output create headless DP-9`.
- **Typing in other languages (0.46, `ImeState.qml` + `bin/ewe-ime`)** —
  fcitx5 ON DEMAND (never a dependency): Settings → Keyboard and mouse
  adds a language through its `install_packages` (one pkexec) then
  `ewe-ime add <im>`; `[desktop.ime]` {enabled, engines} goes through
  ewe-conf (its own table — `[desktop.input]` is written whole), and
  ewe-conf re-runs `ewe-ime apply` after a `desktop.input` write too.
  `apply` writes fcitx5's profile (ONE group on ewe's FIRST layout:
  `keyboard-<it>` then the engines — no key conversion, so Super+Space stays
  Hyprland's xkb switch; fcitx5's group keys cleared; Ctrl+Space toggles the
  engine) — stopping a running fcitx5 FIRST, it rewrites the profile on
  exit —, `hypr/generated/ime.env` (XMODIFIERS, QT_IM_MODULE,
  QT_IM_MODULES=wayland;fcitx, SDL_IM_MODULE; read by start-hyprland.sh
  only with fcitx5 installed; no GTK_IM_MODULE), the Chromium/Electron flags
  blocks, the candidate theme (`scripts/fcitx5-theme.sh`, tokens; also run by
  colorscheme.sh) and the systemd/D-Bus env push. A synced ewe.conf on a
  computer without fcitx5 does nothing. The bar's layout module shows the
  engine's mark (fcitx5's tray icon is filtered out; ImeState listens to
  that item's icon changes, no polling). A text field's placeholder must
  check `preeditText` too, or it shows through the letters being composed.
  Privacy: `apply` seeds `conf/pinyin.conf` with `CloudPinyinEnabled=False`
  + `FirstRun=False` (only absent keys — the engine's cloud question never
  shows). The bar's tray delegate for fcitx5's item loads NO icon (a
  Loader): an icon name the theme lacks (`fcitx-rime`) crashed Quickshell
  0.3.2 in the nest (QSocketNotifier from another thread).
  Test: `tests/ewe-ime-test.sh` (fakes); in the nest run fcitx5 from a
  `pacman -Sp` root overlaid on /usr with the shell's PRIVATE bus
  (`HS_PRIVATE_BUS=1`), `DISPLAY` unset, `EWE_IME_NO_SCOPE=1
  EWE_IME_NO_SESSION=1` — never against the live bus or X server.
- **`HyprMon.qml`** — display manager: per-monitor-set profiles
  (`display-profiles.json` → `hypr/generated/monitors.lua`), live apply via
  `hyprctl eval 'hl.monitor{…}'`, re-assert on hotplug/AC events. The Settings
  app also generates `hypr/generated/input.lua` and `wallpapers.conf`. See
  `docs/SETTINGS-BACKEND.md` for the full write-through contract.
  **0.55 (decision 89):** Hyprland 0.57's `hl.monitor()` MERGES into the
  rule it holds, so `luaArgs` says `disabled = false`, `transform` and
  `mirror` (`""` ends one) for every enabled output — the saved layout
  never relit a panel the lid had blanked. Hyprland's `FALLBACK` output
  (no real output on) is no display (`isPlaceholder`: not in a key, not an
  external, never saved). `Lid.qml` never leaves the desk dark: a blanked
  panel is lit before a sleep (`Logind.holdSleep()`/`releaseSleep()`;
  `sleepReady()` waits for the end of the event-loop turn), 1.5 s after the
  last external goes and on a wake with the lid open (`reopenIfDark`,
  Resume step 3), and checked again 1.2 s after an open. The "crash screen"
  after a wake was `lockdead.png` (no lock surface on an output), not a
  crash; `misc.allow_session_lock_restore` + `Lock.qml` retaking the lock
  under logind's LockedHint cover a shell that dies while locked. Test:
  `tests/ewe-lid-nest-test.sh` — nested outputs cannot be disabled, so the
  driver fakes them (`HS_FAKE_MONITORS`: `hyprctl monitors -j` from a file,
  `eval` logged, never run), logind (`HS_FAKE_LOGIND`, events through the
  FIFO `$HS_WORK/logind.ctl`) and the lid sensor (`EWE_LID_STATE`); always
  with `HS_NO_SYSTEMCTL=1` (a lid close on battery runs `zzz.sh`).
- **Hibernation (0.55, decision 90):** `system/tuning/70-ewe-hibernate.tmpfiles.conf`
  (through `apply.sh`: phase 60 + the package scriptlets) sets the
  compressor to lz4 and `/sys/power/image_size` to a third of THIS
  machine's RAM — a lid shut longer than `HibernateDelaySec` (2 h) wrote a
  12.5 GB LZO image. The Electron ewe Browser's own "Start with ewe" entry
  (`ewe-browser --background` in `apps.startup`) is dropped once
  (`startup-ewe-browser.done`, ewe-setup + phase 60; once more in 0.57.1,
  when the browser itself went: `startup-ewe-browser-gone.done`).
- **Quiet laptop power (`bin/ewe-power` + `system/power/`,
  docs/POWER-LIMITS.md):** on an Intel laptop the root service
  `ewe-power.service` (`ewe-power-helper daemon`) sets PL1 — and only PL1 —
  per power profile: Power saver 0.7 × base power (≥ 8 W), Balanced the base
  power (`constraint_<long_term>_max_power_uw` = PKG_POWER_INFO), Performance
  the firmware's own; never above the firmware's value, on every package zone
  (intel-rapl AND intel-rapl-mmio), firmware values back on off/stop; re-applied
  on a profile change, wake, charger change and each minute. Own helper, not
  thermald (why: the doc). One owner per knob: thermald running → ewe steps
  aside; thermald's `ExecCondition` drop-in skips it while ewe manages.
  The person's only choice is `[system.power] limits = auto|off`; root follows
  through `ewe-power-set@auto|off.service`, the one unit polkit lets a local
  active session start. Files land via the package (/usr/lib) or
  `system/power/apply.sh` (phase 30: /usr/local + /etc), enabled ONCE on a
  supported laptop. **On by default for NEW installs only (owner,
  2026-12-13):** an upgrade that brings it (`post_upgrade` / phase 30 with
  ewe.conf present → `apply.sh --upgrade`) records `/var/lib/ewe-power/mode
  = off`; the system side is the default's source, ewe.conf's key unset =
  no opinion, status `mode` = what is in effect, `set auto` enables + starts.
  install.sh copies carry `# ewe: managed copy, removed on upgrade` — only
  those are refreshed/removed. Test: `tests/ewe-power-test.sh`
  (`EWE_POWER_SYS/PROC/RUN/LIB`).

**Apps are cards (0.49, RFC-010); apps live in `/Applications` (0.53, eep
0.5):** `ewe` depends on **eep ≥ 0.5** (`prj786/eep` → `/usr/bin/eep`,
pulls `extra/nix`; the PKGBUILD says `eep>=0.5.0beta`, phase 90 checks it).
`/Applications` is one folder for the whole computer, made by eep's package
(root's, 1777, sticky) — ewe never makes it. Everything in it is
`<Name>.eep`: an app eep installed (from Arch's repositories or an
AppImage) is a root-owned FOLDER with a `card.toml` and the app's own files
— ONE app, never a folder to walk into; an app from the Nix cache and every
app already installed (pacman, Komble's AppImages, Steam games, the user's
own entries, ewe's apps — `source = "system"` cards, `sys-<desktop id>`) is
a small card FILE. Removing a found app's card HIDES it (eep writes a
`NoDisplay` copy of its entry marked `X-Eep-Hides=<id>` into
`~/.local/share/applications`; file types keep opening with it); restoring
the card shows it again. The launcher's file search is home-scoped, so
nothing in `/Applications` is a result (the app already is one); it also
drops anything inside a `*.eep/` folder and — a MIGRATION, drop it once no
eep older than 0.5 is left — the cards in `~/Applications`, the apps folder
until eep 0.5 (eep moves them over by itself). A card elsewhere opens
through `application/x-eep` → `eep open --ask`: an installed app starts,
any other card goes to Files' small Install window (`ewe-files-app
--install=<card>` — icon and name over an Install button, which hands the
card to `eep add`: it moves into `/Applications`, eep asks for the
password and says how far the install is). hyprland.lua's `eep-install`
rule floats that window, centred, 400×380 — it matches the title the
window OPENS with (`Install an app`, ewe-apps `INSTALL_TITLE`); change one,
change both. The contract is `eep/docs/CARD.md` (and `eep/docs/SOURCES.md`
for how an app gets into its folder).

Two first-party apps live in their own repos and are installed by phase 20 from
prebuilt GitHub releases: **Komble** (`prj786/komble-arch` — THE software
manager: pacman + AUR + AppImages) and **ewe-settings**
(`prj786/ewe-settings` — THE settings UI; binary `ewe-settings`, with a
`hypr-settings` compat symlink). When their binaries are
present every entry point launches them (`Globals.openStore()/openSettings()`);
the in-shell AppStore/Settings panels remain only as fallbacks. ewe-settings
writes the same generated files as the in-shell panel (see
`docs/SETTINGS-BACKEND.md`) and pokes `qs ipc call settings reload`.

External control (keybinds, scripts) uses **`qs ipc call <target> <fn>`** against an
`IpcHandler { target: "<name>" }` in a component — core targets: `bar picker quicksettings
lock osd overview settings applauncher store updates plugins widgets sync cloud google
agenda display power saver welcome toast game filepicker appchooser` (plus each plugin's own, `ewe.clipboard ewe.screenshot
ewe.passwords ewe.safe ewe.companion ewe.slack`…; the legacy targets `cast launcher places player mail` are the first-party
plugins' `ipcAliases` now — present only while that plugin is installed). Most expose
`toggle`/`show`/`hide`. Gotcha: `qs ipc call <t> show` collides with the `qs ipc
show` subcommand and no-ops — bind to **`toggle`**. **The shell's OWN keys
(0.35.2)** — Super+D/N/comma, Super+Alt+L, Super+Shift+B/W/R, the power
button, the swipe-up — are `hl.dsp.global("ewe:<name>")` in hyprland.lua and a
`GlobalShortcut { appid: "ewe"; name }` beside the matching IpcHandler: the
global-shortcuts protocol, no `sh -c qs ipc call` process per press. A press
bind delivers pressed+released, a gesture/dispatch pressed only, a release
bind released only — toggle on `pressed` (the Overview's Super tap is the
release-bind exception, so the swipe has its own `overview-swipe`). Plugin
manifest keybinds still go through `qs ipc call` (the shell cannot reach a
plugin's IpcHandler in-process).

Drag-out idiom (used by the Places plugin and the screenshot plugin's preview): an invisible proxy `Item` with
`Drag.active` + `Drag.mimeData: ({"text/uri-list": "file://"+path+"\r\n"})`, plus a
box-only `mask: Region { item: box }` so clicks/drags outside the panel pass
through to apps behind it.

### Theming (single source: `scripts/colorscheme.sh`)

**Schemes + the v3 generator (2026-09-17, branch `ewe-design-v3`, Phase 1):**
`bin/ewe-theme` derives the Ewe design system v3 token set from a Base24
scheme + an accent (`design/system/guidelines/10-color-schemes.md`): Ewe
Dark (`ewe-dark`, the default) and Ewe Light are records embedded in the
tool and marked `builtin` (tests hold them to
`design/system/assets/Schemes/*.json`); user schemes live in
`[[desktop.theme.schemes]]`. Derivation → `overrides` → guarantees (text
4.5:1, borders 3:1, surfaces 2 L apart, warning ≠ accent hue; every move
recorded in `adjusted`, shown by `scheme show`) → look presets and
accessibility modes as remaps. **One source (2026-09-18):** the built-ins
are palette + accent only (no `overrides`); accent roles are ramp steps
(`ACCENT_STEP`); shadows and gradients are derived; `black` (#020202) is
the floor and `neutral-0` (#fefdfc) the ceiling of every emitted colour
(`in_range`) — never add a literal hex outside the FOUNDATIONS tables. The pre-v3 value `scheme = "accent"` reads
as ewe-dark wearing `desktop.theme.accent`; `corner = round` reads as
`large`. **Ewe names only (Phase 6, 2026-09-18):** the Fluent aliases
(`bg-1`, `fg-2`, `brand-bg` …) and the old `themes` block are gone from
theme-tokens.json and tokens.css; every reader (Theme.qml, colorscheme.sh,
colors.lua, the greeter, plugins) uses the design system's names.
**Text size** scales the type AND the control heights (`control-*`, whole
px) — rows, fields, buttons and, via `line-height-xs`, badges grow with
their text; icons, spacing, panels stay; the bar steps up an icon size at
130 and the dock keeps its cells (the JSON's `dock` block). In QML never
wrap a `control*` in `Theme.grow()` — it has grown already. `ewe-theme scheme list|show|apply|import|duplicate|remove|
export|set|from-wallpaper` is the CLI (imports: base16/24 YAML via a mini
parser, Omarchy TOML, Catppuccin JSON, Gogh; wallpaper via ImageMagick
histogram, Pillow fallback); `set overrides.<role> <hex|none>` edits an
override. `build --scheme SLUG --selector SEL` builds the CSS for another
scheme without touching ewe.conf (the website's light/dark toggle).
`colorscheme.sh` reads `input.variant` and `scheme.palette` from
theme-tokens.json (GTK light switch, Qt/KDE palettes from tokens, kitty
ANSI); `ewe-conf effective_accent()` gives the border and the colorscheme
hook the scheme's accent; `Globals.schemeActive` stops the in-shell accent
pick from overriding a scheme. `wallpaper.sh` re-derives when scheme =
"wallpaper".

**Fonts + Theme.qml (2026-09-17, Phases 2-3):** the DE faces are **Geist**
and **Geist Mono** (OFL, not in the Arch repos): the variable woff2 files
ship in `dotfiles/quickshell/fonts/geist/` and `dotfiles/fontconfig/fonts.conf`
adds that folder with a relative `<dir>` (no installer change) and prefers
**Noto Sans Georgian** (noto-fonts) next in every stack, then **Source Han
Sans SC** (adobe-source-han-sans-otc-fonts, 0.42 — CJK drew as boxes before)
with `lang` rules for the JP (`Source Han Sans`), `K`, `TC` and `HC` cuts — Geist has no
Georgian glyphs, and Georgian is NEVER uppercased (small headers are the
`overline` style, which spaces letters and never changes case). GTK, kitty (with the Nerd PUA mapped to Symbols Nerd
Font Mono), Zed, mpv, the groupbar, Web (theme-tokens.json) and Helium (when installed) follow; the greeter (another user, reads no dotfiles) gets them system-wide: phase 30 copies
the geist/ files + OFL to `/usr/share/fonts/ewe/` and
`system/fontconfig/60-ewe-geist.conf` (Noto Sans Georgian next) to
`/etc/fonts/conf.d/`; `uninstall.sh --purge` removes both. `Theme.qml` is now one
property per v3 token (QML names from `40-implementation.md`), plus
`Theme.type.<style>` (both `body-strong` and `bodyStrong`), the motion
table (`durFast/Base/Slow/Dim`, OutCubic + InOutCubic, no OutBack), the
Glass trio (`glass`, `barAlpha`, `glassBlur` — `EWE_NO_BLUR=1` keeps the
translucency, drops the blur) and the accessibility modes. **No Fluent
name is left** (`bg1`, `fg2`, `radiusControl`, `fsBody`, `barIconPx` … were
deleted in Phase 6, along with `Sheen.qml`); the "Theme.qml today → Ewe"
table in `40-implementation.md` maps any old name. No raw colour, size or
duration in QML: literals live only in `bin/ewe-theme` and as Theme.qml's
fallbacks.
**Gotcha:** `onAccent: <expr>` beside a property called `accent` parses as a
signal handler — the token is declared bare and filled by a `Binding`.
Iterating: `.claude/skills/run-ewe/driver.sh` now sandboxes HOME/XDG and
generates the tokens itself (`HS_SCHEME=ewe-light`, `HS_CONF=<ewe.conf>`),
so the live config and ewe-conf's sync hooks are never touched;
`HS_PLUGINS=1` seeds the bundled plugins into the sandbox and
`HS_NO_APPS=1` hides Komble/ewe-settings so the in-shell fallbacks open.
`ewe-plugin` verbs restart the host's `ewe.service` unless given
`--no-restart` — systemctl is not sandboxed.

**Glass (`desktop.theme.bar_opacity = 0..100`, Settings → Appearance slider; every
panel since 0.60, owner: "we need everything to be following same theming"):**
the bar and dock are painted at `Theme.barAlpha` (`barGround`, `dockGround`), every
panel, menu, notification and plugin popup at `Theme.panelAlpha` (the same value,
never under `panelAlphaMin` 0.5: they sit over windows). That is in the ROLES: while
`Theme.glass`, `surface*`, `accentSubtle`, `border*` and `textMuted` answer their glass
values, so a component does nothing for it. What must hide the thing behind it
(dialogs, Welcome, the Overview, the in-shell Settings/AppStore) uses
`Theme.solidRaised/solidOverlay/solidSunken`. Between 10 and 99 `ewe-conf` writes the
compositor blur + two layer rules into `generated/user.lua`: `ewe-bar-blur` for
`^quickshell:.*$`, then `ewe-no-layer-blur` for the solid ones; ewe-setup and phase
60 rewrite an older user.lua. No plugin sets a blur rule of its own.
`Theme._f()` answers a STRING: `withAlpha()` on it is black — go through a `color`
property first. `EWE_NO_BLUR=1` (VMs, NVIDIA — `start-hyprland.sh`)
skips the blur. `desktop.theme.app_blur` draws every WINDOW at 85 % with blur
behind it (`decoration.active/inactive_opacity`, fullscreen opaque) — fixed, not
the slider. Prefs the
Settings app writes MUST be in `ewe-conf`'s `THEME_MAP`, or `absorb` drops
them on the next write (that was the 0.12.7 "Top bar settings do nothing").

`colorscheme.sh <mode> [accent-hex]` writes *every* toolkit's config in one
pass — ewe is **dark by default with a light mode (owner, 2026-10-14; it was
dark-only from 2026-09-01)**: light or dark comes from the active scheme's
`variant` in `theme-tokens.json`, and the mode argument is accepted and
ignored for caller compatibility. Every generated config must follow the
variant (no dark-only literals; take colours from the tokens), and
`tests/ewe-theme-test.sh` applies Ewe Light to check it. GTK is **primary** (adw-gtk3 + gsettings + `gtk-3.0/4.0/settings.ini`); Qt
gets the scheme's Fusion palette via `qt6ct` (`QT_QPA_PLATFORMTHEME=qt6ct`) as a fallback
for stray Qt apps; a `kdeglobals` fallback covers any KDE app added later; plus the
icons (below) and the cursor. It is `set -u`
(not `-e`) on purpose so a stray non-zero line never aborts before all files are
written. Called live by Settings → Theme, at shell startup, and by phase 60.

**Icons (0.58, decision 107): `bin/ewe-icons`** (JSON, exit 0) paints Papirus
(`papirus-icon-theme`, a deliberate dependency) in the active scheme: each hue
goes to the scheme's nearest of base08…0E in OKLCH, greys to its neutral ramp,
folders (Papirus's blue set: `#5294e2` / `#4877b1` / `#1d344f`) to the accent;
the lightness steps inside a drawing stay. ewe's own apps wear
Papirus's drawings too (`APPS` in the tool: Settings → `preferences-system` …;
owner, 2026-12-30: "remove ewe icons and use original icons"). The one drawing in
`icons/apps/` is `ewe.apps.svg`, the logo on the dock's Apps button: its ink takes
the scheme's text colour, its head the accent (`accent-pressed` on a light
scheme). Output:
`~/.local/share/icons/Ewe-<hash>/` — folders, file types, devices and only the
apps THIS computer has, everything else inherited — ~0.4 s for a new scheme,
~0.1 s when it is there. The hash covers palette, accent, Papirus's version,
the drawings and `ENGINE` (raise it when the colours or layout change), so a
new look is a new theme NAME: running GTK/Qt/libewe apps notice that, never new
files under an old name; the last theme is kept, older ones go.
`colorscheme.sh` runs it and writes the name to GTK, Qt and KDE; the shell runs
it at start and when the app list changes, and reads
`~/.config/quickshell/icon-theme.json`. In QML: `Globals.appIconPath` (an
app), `Globals.iconPath` (anything else), `Globals.themedIcon` (only a painted
one) — never `Quickshell.iconPath` directly. The TOP BAR keeps its line glyphs
(owner). An app with no Papirus drawing keeps its own icon, unpainted. In the
nest: `EWE_ICON_BASE=<dir holding Papirus/>` when papirus-icon-theme is not
installed. Test: `tests/ewe-icons-test.sh`.
**Icons that move (0.60):** the dock's icons change a little under the pointer
(the logo's windows part, a letter comes out of its envelope); never the whole icon
growing (owner). `MOTION` in `bin/ewe-icons` says which layers of a drawing move and
where to; it writes them to `Ewe-<hash>/parts/` and names them in icon-theme.json's
`motion`; `Shell.iconParts(source)` hands them out and the dock's `LiveIcon.qml` moves
them (one 0…1 value, `durSlow`). Keyed by the drawing's file name with its list of
tags: a Papirus that redraws an icon makes it still, not broken. To look at a new
one, compare the layers laid on each other with the icon: they must be the same
picture at rest.

**The pointer under a click (0.60, `desktop.cursor.click_effect`):** `bin/ewe-cursor`
(JSON, exit 0; run by colorscheme.sh) draws two small Xcursor themes from the chosen
one — `Ewe-pointer-<hash>-rest` and `-press` — and names them in
`~/.config/quickshell/cursor-theme.json`. hyprland.lua passes every mouse button on
as the global `ewe:pointer-click` (`non_consuming`: the click still reaches the app)
and `PointerClick.qml` asks Hyprland for one theme or the other over its socket, no
process per click. Trimmed themes because `setcursor` loads the whole theme: ~30 ms
for Mocu at 48 px, 4–6 ms for these. Off with Reduce motion, in game mode and over a
FULLSCREEN window: read `lastIpcObject.fullscreen >= 2` — the Wayland toplevel's
`fullscreen` is true for a maximized window, `HyprlandWorkspace.hasFullscreen` was
true over two tiled ones. A `FileView` on a file that does not exist yet is not
watched: reload it by hand. The nest has no cursor-theme.json until `ewe-cursor build`
is run against its sandbox (and `XCURSOR_PATH` names the themes): without it the
effect is simply off. Test: `tests/ewe-cursor-test.sh`.

**ewe's own cursors (0.62, `desktop.cursor.theme` = `mocu` | `delta-sight` | `facet-spine`):**
package `ewe-cursor-theme` (repo `prj786/ewe-cursors`, a dependency; all geometry in its
`build.py`, every size drawn for itself) installs `Ewe-White`, `Ewe-Black`, `Ewe-Facet-White` and
`Ewe-Facet-Black`. `colorscheme.sh` picks one from theme + colour and keeps Mocu where the package
is missing (ewe.conf syncs). Mocu is the default, and the greeter's. Xcursor only, like Mocu.

**kitty, Zed and the prompt hold no colour of their own** (owner, 2026-12-31): `colorscheme.sh`
writes all of kitty's colours and a whole Zed theme (`Ewe`) from the scheme's roles and palette;
`flock.omp.json` names ANSI colours, `bat`/fzf/micro use the terminal's sixteen.
`tests/ewe-theme-test.sh` fails on a colour that is not in the scheme. **Zed cannot read a
woff2** (its text engine takes TTF and OTF): `dotfiles/quickshell/fonts/geist-ttf/` holds Geist
for it, listed in `fontconfig/fonts.conf` and rejected there for everybody else.

### Key design decisions (don't relitigate)

- **The QML shell's successor is ewe-shell (RFC-016, `docs/RFC-016-libewe-shell-plugins.md`)**
  — a Rust shell on libewe, repo `prj786/ewe-shell`, package `ewe-shell`
  (opt-in, not a dependency yet). It is a login entry of its own, **"Ewe
  (ewe-shell preview)"**, beside "Ewe": the same session with ewe-shell in
  place of Quickshell, through a `/run/user` drop-in for `ewe.service` that
  only that login's Hyprland honours — nothing in ewe changes for it. Since
  Phase 2 the QML shell gets **fixes, not features** (RFC-016 decision 6),
  so the new shell is not chasing a moving target. `[desktop.place]` in
  ewe.conf is ewe-shell's module placement (store-only).

- **The browser is Web (0.54, RFC-013's cut-over)** — `prj786/ewe-web`
  (Firefox's engine + ewe's chrome + a Rust sidecar), pacman package
  `ewe-web` in `[ewe]`, a dependency of `ewe` in place of the Electron
  `ewe-browser`. **That browser is retired (0.57.1, owner: "i want ewe
  browser to be deleted and replace it ewe web")**: the `ewe` package
  `conflicts` + `replaces` it (the strongswan pattern — `pacman -Syu
  --noconfirm` removes it by itself), `[ewe]` no longer carries it, phase 20
  removes it on the get.sh path, and start-hyprland.sh drops what its
  profile left pointing at it (its `ewe-browser-folders.desktop` folder
  handler, a pre-0.5 `ewe-browser.desktop` copy, defaults naming either —
  folders back to Files, links to Web; `tests/ewe-browser-retired-test.sh`).
  The profile itself (`~/.config/ewe-browser`) stays. Desktop id,
  binary, WM class `ewe-web`; profile `~/.mozilla/ewe-web`. Seeded as the
  default browser and moved over ONCE from `ewe-browser.desktop`
  (`default-browser-ewe-web.done`; the dock pin likewise, `pin-ewe-web.done`)
  by `packaging/ewe-setup` and phase 60; a browser the user picked is left
  alone. Super+B falls back to `ewe-web`; its four-finger swipe sends
  Ctrl+Alt+→/← (`hl.dsp.send_shortcut`);
  RemoteState's "Browse from" runs `ewe-web --ewe-remote-workspace <id>`.

- **The calendar is Calendar's (0.63, decision 114)** — `prj786/ewe-calendar`,
  package, binary and window class `ewe-calendar`, a dependency of `ewe`.
  `Agenda.qml` asks `ewe-calendar --agenda --days 14` (15 min, a wake,
  `qs ipc call agenda refresh` after a change in the app) and then nothing
  else in the shell reads a calendar: `Cloud`'s and `Google`'s fetches run
  only at `Agenda.app === 0` (no app). Reminders stay in `Agenda.qml`,
  remembered by id AND by what the event says, so a change of source never
  reminds twice; bodies go out unescaped (the server draws plain text).
  Test: `tests/ewe-agenda-test.sh`.

- **Folders, media and documents are ewe's own apps (0.44, decision 56)** —
  Files (`ewe-files-app`), Player (`ewe-player`), Viewer (`ewe-viewer`),
  repo `prj786/ewe-apps` (Tauri + Solid, ewe Browser's UI), package `ewe-apps`, a
  dependency of `ewe`. They replaced the traditional-GTK set (Nemo, Engrampa,
  imv, Zathura, mpv); what still stands from that decision: one
  `~/.config/mimeapps.list` read by GIO is the single source for default apps
  (no KDE `ksycoca` cache), no libadwaita, no Qt/KDE apps or
  `plasma-integration`. Defaults are seeded by `packaging/ewe-setup` and phase 60;
  a type still pointing at a retired default moves once
  (`default-apps-0.44.done`). Launch flags are `--key=value`
  (`ewe-files-app --select=<path>`, `--open-with=<path>`).
- **The package diet (0.44, decision 57)** — `vulkan-swrast` is front-pinned in
  `packaging/PKGBUILD` and listed in common.list: zed needs a `vulkan-driver`
  and, unclaimed, pacman picked nvidia-utils (1 GB) on every machine because the
  installer runs `pacman -S ewe` before it adds the GPU driver. base-devel,
  kdeconnect, gnome-network-displays, ewe-cast, qt5-wayland, the JetBrains Nerd
  font and the old apps are not dependencies any more (Komble installs
  base-devel before the first AUR build; plugins `require` their packages).
  **`fakeroot` is listed on its own (0.55.1)**: `checkupdates` needs it and
  base-devel was the only thing that brought it — without it every update
  check (the bar's count, Welcome, Komble's Updates, `update.sh --check`)
  failed and read "up to date". Dropping a group: list what its members
  did for us.
- **The phone is two processes (0.49.2, decision 76)** — the bar glyph and the
  Quick settings *Mobile* page are the `ewe.phone` plugin (layer surfaces stay
  in the shell); the window with everything else — messages with the
  contacts' names, the address book, the phone's player, files, a remote,
  pairing — is **Mobile** (`prj786/ewe-mobile`, private for now; Tauri +
  Svelte over `kdeconnectd`, package `ewe-mobile`, NOT a dependency and not
  in `[ewe]` yet). The plugin's page shows an "Open Mobile" button only
  where `Shell.entryForClass("ewe-mobile")` finds the app, and runs
  `ewe-mobile --page messages|phone` (public page ids). ewe.phone 1.1.0 also
  fixed the bridge: KDE Connect's conversations interface is on the DEVICE
  object (there is no `/conversations` child) and a message is a STRUCT in a
  variant — the Messages tab had never worked against a real phone.
  **`sshfs` is in `packages/common.list`** (owner: "make sshfs installed by
  default"): KDE Connect mounts the phone's storage with it and lists it only
  as optional, so "Browse its files" failed on every machine.
  **0.50 (ewe.phone 1.2.0, the "one ecosystem" wave, RFC-012 +
  `ewe-mobile/docs/ECOSYSTEM.md`):** the plugin adds a `dock-item` (the
  phone's apps with their icons — open here as a window or on the phone —
  and its folders into Files), reads the apps list ewe Mobile for Android
  publishes through `remotecommands` into the shared cache
  `~/.cache/ewe-mobile/<device>/`, and hides every KDE Connect launcher entry
  (`hide_kdeconnect`, default on, reversible). Mobile 0.2.0-beta opens a
  phone app as a window (scrcpy, class `ewe-mobile-app-<package>`) and the
  mirrored screen (`ewe-mobile-screen`, floated by hyprland.lua).
- **Toolkit theming env is exported in `dotfiles/hypr/start-hyprland.sh` before
  `exec Hyprland`**, not via `hl.env()` in `hyprland.lua` — `hl.env` propagation to
  on-demand-launched apps is unreliable.
- **Hyprland config is Lua** (`hyprland.lua` requires `colors.lua`), needs Hyprland
  **≥ 0.55**. User overrides land in `hypr/generated/user.lua` (sourced last).
- **The bar's height is its icons plus `space-xs` above and below** (36 / 40 / 48
  by `[desktop.bar] icon_size` small / normal / large — the old 44 / 48 / 56
  used `space-s`). The right cluster has one rhythm: every gap between tray
  icons, widgets, modules and dividers is `space-xs` (4px). The clock (date and
  time) lives **inside the Quick settings button** — the two share the click
  (toggle Quick settings) and the wheel (volume); there is no separate clock
  module. The Bar card (`design/system/components/Bar/README.md`) is the spec.
  Do not "fix" any of this back.

- **The merged bar (0.52, `[desktop.bar] layout = "split" | "merged"`)** —
  merged = the SAME Bar.qml anchored to the bottom (anchors bound to
  `Globals.barLayout`; live switching works), full width like a Windows
  taskbar. The dock plugin is not rebuilt in the shell: each bar window
  registers a `dockSlot` (`Shell._setBarSlot`), and Dock 1.6.0 binds its
  content Item's `parent` to `Shell.barSlot(screen)` — one surface, no
  overlapping layers — and unmaps its own window. The bar publishes its strip
  as `Shell.setBottomInset("ewe.bar", …)`; `dockPresent` ignores that key but
  counts a filled slot (else Places/Music's "auto" bar widgets doubled).
  `Shell.anchorFor` answers a one-edge window by its edge. Top-bar
  assumptions read `Globals.barMerged` (AnchoredPopup topGap, TrayMenu,
  QuickSettings rises bottom-right, DesktopWidgets chips) — plugins read
  `Shell.barMerged`: Shaun's notch kept a top bar's height above itself and
  hung in the air until ewe.companion 0.7.1 (0.52.1); a top-anchored
  overlay's top gap is `Globals.barVisible && !Shell.barMerged ?
  Theme.barHeight : 0`. Globals reads
  `barLayout` SYNCHRONOUSLY once (`FileView` + blockLoading) so the bars open
  on the right edge — the async `_themeLoad` would move a bar already on
  screen. Never read a slot child's `visible` (effective visibility = the
  slot's own → loop). Test: `HS_PREFS=<json>` seeds the sandbox's
  user-theme.json (`{"barLayout":"merged"}`); `tests/ewe-conf-roundtrip.sh`.

- **The terminal shell is zsh, started by kitty; the login shell stays bash
  (2026-09-21).** `dotfiles/shell/` (`ewe.zsh`, `ewe.bash`, `aliases.sh`,
  `shell-setup.sh`) is linked to `~/.config/ewe-shell`; `shell-setup.sh` is the
  ONLY writer of the rc files and runs from phase 60 AND `packaging/ewe-setup`
  (the packaged path used to wire nothing — a bare prompt). kitty's `shell` is
  `dotfiles/kitty/ewe-shell.sh`: falls back to `$SHELL` without zsh, honours
  `~/.config/ewe/shell = bash`, and wires a missing `~/.zshrc` itself (zsh's
  new-user questionnaire otherwise). Every package is in the official repos
  (`packages/common.list`). `fastfetch` replaced the vanished neofetch
  (`dotfiles/fastfetch/`, PNG logo in kitty, braille text elsewhere). Test:
  `tests/ewe-shell-test.sh`; to run real zsh/fastfetch without installing
  them, see the vault note "Terminal Shell — zsh in kitty, bash at login".
- **Workspaces per display (2026-10-23, 0.35):** `dotfiles/hypr/workspaces.lua`
  (required by hyprland.lua) gives every display a block of ten Hyprland ids
  (1–10, 11–20 …) shown as 1, 2, 3 … (`Globals.wsNumber`, plugins:
  `Shell.workspaceNumber`) — never show a raw workspace id. ewe.conf
  `[desktop.workspaces] mode` = `separate` (default, macOS "Displays have
  separate Spaces") | `shared` (one set; the `workspace.active` hook moves
  every display along). Super+N/Shift+N/wheel and the swipe-down are Lua
  functions in the compositor (no process per key); a display that leaves
  merges its workspaces into the same numbers of the one its windows land on.
  Nothing may hand Hyprland a raw id (0.35.1 hotfix: a window rule's
  `workspace = "3"` made id 3 on the second display, beside its own 13 —
  two "3"s): window rules carry a `+ewe-ws-N` tag that `M.place` resolves on
  `window.open_early`, and `workspace.created` re-homes any stray id.
  Never start an `hl.timer` from `config.reloaded`: it also fires while the
  config is first parsed (`Hyprland --verify-config` segfaulted). A
  workspace's `id` can be NIL (`HL.Workspace.id` is `integer|nil`: one being
  torn down) — read it through `wsid()`, never compare `w.id` directly (0.51.1:
  "attempt to compare number with nil" from the `workspace.created` timer). Test:
  `tests/ewe-workspaces-test.sh`; a second display in the nested harness is
  `hyprctl output create headless`.
- **Who may move you (0.43, 2026-11-19 polish pass):** a window that a
  Window Rules "open on workspace N" places (tag `ewe-ws-N`) opens WITHOUT
  focus — hyprland.lua's `ewe-ws-quiet-1..10` static rules, defined AFTER
  the generated windowrules.lua (a rule matches tags earlier rules set;
  exact tag only, a pattern does not match; a tag added at `open_early`
  comes too late) — and `workspaces.lua` focuses it on `window.open` only
  when the user launched that app (or it opens on the workspace they are
  on). A launch is marked with a class hint: `ws.launch(cmd[, hint])` in
  binds and ewe-conf's generated keybinds (`(ewe_launch or
  hl.dsp.exec_cmd)("…")`), `Globals.markLaunch(hint)` in the shell (a Lua
  FUNCTION through `Hyprland.dispatch` — `hl.dispatch` accepts one; hint
  sanitised to `[A-Za-z0-9._-]`); only a window of that app spends it
  (30 s). Before, every Steam toast (`steam` class) dragged the user to
  Steam's workspace; `follow = false` alone did not help — Hyprland focuses
  a new window at map and switches to it. `misc.focus_on_activate = true`
  (token-checked Wayland activation: a clicked link brings the browser
  forward) with `x11-activate-urgent-only` for XWayland. Steam's toasts
  (`notificationtoasts_N_desktop`) are pinned, no focus, no follow-mouse,
  and `M.place` leaves them (and any pinned window) alone. Focusing a
  window on `special:minimized` restores it to the current workspace
  (`Globals.focusToplevel`); `binds.hide_special_on_workspace_change`.
  **Hyprland captures no window on a hidden special workspace** (the
  toplevel export fails: "Ending recording due to screencopy failure"), so
  Super+Z goes to the dock first (Dock 1.8.0, global `ewe.dock:minimize`):
  the dock claims the window with `ewe_minimize_claim(<address>)` (a Lua
  function dispatched into the compositor), takes its picture while it is
  on screen, then moves it; unclaimed after 120 ms, hyprland.lua moves it
  itself. Keep both names. In the nest: `hc eval` the bind block with the
  `hl.bind(...)` turned into a global function, then dispatch it.
  A notification click with no window and no default action launches the
  sender's desktop-entry hint (`Globals.openNotification`).
  **Phone notifications** (KDE Connect, contract C5 of ewe-mobile's
  ECOSYSTEM.md): `Globals.phoneNote(n)` says whether one is the phone's
  (`x-kdeconnect-source-device` / `x-kde-origin-name` hints, or the daemon's
  desktop entry / app name "KDE Connect") and gives app ("Mobile" when
  none, never "KDE Connect"), phone name, group key. The card (banners and
  Quick settings alike) gets an accent outline, the app icon as header tile
  and a `PhoneChip` (no picture of its own → Mobile's entry icon, else the
  phone glyph, never `appIcon`: Quickshell's `image` falls back to
  `image://icon/<appIcon>`, so `Globals.hasPicture` tells them apart); a click runs `ewe-mobile --page notifications`, else the
  Mobile page, else dismisses. The server advertises `x-kde-display-appname`
  and `inlineReplySupported`; `NoteReply` is the inline reply field (banner
  countdown pauses while it has focus). The nest's minimal Hyprland config
  does not load `hyprland.lua`: test window rules with `HS_EXTRA_LUA`.
- **Cursor env (0.43):** the session exports `XCURSOR_THEME=default`
  (`~/.icons/default/index.theme`, which colorscheme.sh points at the
  chosen cursor) so apps started after Settings → Cursor follow it; the
  size stays a number, refreshed in the systemd/D-Bus env by colorscheme.sh.
  `cursor.sync_gsettings_theme = false` (also in the nest: it shares the
  host's session bus and once turned the owner's black cursor white).
- **Tiling styles (0.36, 2026-10-27):** `[desktop.layout] mode` = `dwindle`
  (default, emits nothing) · `master` · `scrolling` · `monocle` (Hyprland
  ≥ 0.54, one window at a time); ewe-conf writes `general.layout` into
  user.lua for the three, ewe-settings' Layout page lists all four. On
  monocle `hl.dsp.window.cycle_next()` is a no-op — Super+Tab checks the
  live layout and sends the `cyclenext` / `cycleprev` layout messages there.
- **Overview, groups and the new-workspace drop (0.36):** a Hyprland group
  is ONE card (members with `lastIpcObject.hidden` + a `grouped` list of >1
  are filtered from the cards and thumbnails; the tab on top carries a pill
  of the tabs' icons). Dropping a card on the strip beside the workspaces,
  or on the "+" cell that shows while dragging, moves the window to a new
  workspace of that display (`moveToNew`: last number in use + 1, lowest
  free once 10 is taken, a toast when all ten are in use). Hit-test the drop
  BEFORE flipping `dragActive` — the strip starts closing on it.
- **One logo (2026-12-30):** the sheep of five tiled windows everywhere. It is a
  character and its parts are traits, never features (owner, 2026-12-31): the
  windows are calm, the head has a mind of its own (it wears the accent), the
  earring is open to more, the lines underneath have nothing to hide. In QML it is `EweMark { size: … }` (drawn, so it follows
  the scheme live), never an image tinted by an effect; one drawing for every size,
  no bold cut. It stands for the system: an app's header shows the app's own icon.
  Under ~40 real pixels the coloured head stops reading as a sheep; use one ink
  (`mono: true`, `ewe-mark.svg`) or draw it larger (the dock does: 1.25 ×).
- **The boot screen (2026-12-30):** one square splits into the logo and folds back,
  looping until the system is up: `system/plymouth/loader.js` (the frames' maths) +
  `render.py` (writes `ewe/throbber-NNNN.png`, run it after a change; `--sheet`
  for a contact sheet). Plymouth's `two-step` module plays any
  theme's frames in TWO SECONDS a round (`THROBBER_DURATION`), so the loop is composed
  for that: 60 frames.
  `refresh.sh` copies the theme and rebuilds the initramfs only when a frame
  changed (a pacman hook runs it on upgrades, phase 35 and the ISO use
  `--files-only`). Its head is always gold: the initramfs cannot read the scheme.

### Versioning

Canonical version is the repo-root **`VERSION`** file (semver + `-alpha`/`-beta`).
The shell mirrors it in `Globals.version` (shown in the Settings sidebar) — **bump
both** and tag `vX.Y.Z` on release. (`VERSIONS`, plural, is unrelated — it documents
minimum tool versions.)
