# Settings app — config backend

How the Settings app writes through to Hyprland, what files it owns, and what
it can (and honestly cannot) fix.

Two implementations follow this contract: the standalone **ewe-settings**
(Tauri, its own repo — THE settings UI when installed) and the in-shell
Quickshell panel (the fallback while the binary is absent). Persistence goes
through **`ewe-conf`** (RFC-001): the panes send state objects, and ewe-conf
generates every artifact — since 0.9.7 that includes `input.lua` +
`input-devices.json` (`set desktop.input`) and `user.lua`
(`set desktop.layout`). The old "byte-identical twin generators" contract
survives only for the runtime-reactive files the shell still generates
itself (`hypridle.conf`, `monitors.lua`) and for the LIVE-apply `hyprctl
eval` strings, which each UI builds locally. The standalone app calls
`qs ipc call settings reload` after commits, which re-reads
user-theme.json/pinned lists **and display-profiles.json** (HyprMon must
never re-assert from a stale in-memory copy after an out-of-process commit).

## Two-layer apply model

Every control follows the same contract:

1. **Live** — the change is applied immediately via `hyprctl eval 'hl.…'`
   (this DE's Hyprland is Lua-configured; plain `hyprctl keyword` is rejected).
   Any non-`ok` reply is shown in the inline error banner — no silent failures.
2. **Persist** — the same value is rewritten into a generated file that
   `hyprland.lua` sources, so it survives reboot and `hyprctl reload`. Writes
   are atomic (temp file + rename) and idempotent (stable ordering, no churn).

For display changes that can black out a screen (mode, scale, rotation,
mirror, enable/disable) a **confirm-or-revert** dialog runs after the live
apply: unless "Keep" is clicked within 10 seconds, the previous known-good
configuration is restored automatically.

## Files the app owns (never edit by hand — they are rewritten wholesale)

| File | Written by | Contents |
|---|---|---|
| `~/.config/hypr/generated/monitors.lua` | Displays | per-monitor-set profiles, `desc:`-matched `hl.monitor{}` rules + boot-time profile matching |
| `~/.config/hypr/generated/input.lua` | Keyboard & Mouse | the full `input { … }` block + per-device `hl.device{}` overrides |
| `~/.config/hypr/generated/wallpapers.conf` | Wallpaper | `mode=…`, `mute=…`, optional `backend=…`, `*=<default file>`, `<output>=<file>` lines read by `scripts/wallpaper.sh` (files may be images, GIFs or videos) |
| `~/.config/hypr/generated/user.lua` | Layout / Theme | gaps, border, corner radius, accent border, window transparency, animation overrides |
| `~/.config/hypr/generated/hypridle.conf` | Screensaver | full hypridle config: saver/lock listeners + battery idle-suspend; `autostart.sh` prefers it over the shipped default and Settings restarts hypridle on change |
| `~/.config/hypr/generated/kb-per-window.disabled` | Keyboard & Mouse | flag file: presence tells `autostart.sh` not to start the per-window-layout daemon |
| `~/.config/hypr/generated/windowrules.lua` | Window Rules *(standalone app only — no in-shell fallback pane)* | per-app `hl.window_rule{}` lines: open on workspace N (a `+ewe-ws-N` tag — `workspaces.lua` opens it on N of the display you are on; never a raw `workspace` id), force float/tile; applied live via `hyprctl reload` (named rules, so reloads are idempotent) |
| `~/.config/hypr/generated/animations.lua` | Animations *(standalone app only — no in-shell fallback pane)* | per-animation `hl.animation{}` lines (enable, duration, curve, style) + the `hl.curve` definitions they reference; sourced after `user.lua` so it wins over the fallback speed-multiplier block; `prefs.animationSpeed` is baked in at write time and the file is regenerated on every speed change |
| `~/.config/quickshell/animations.json` | Animations | source of truth for the per-animation settings (preset + per-leaf enable/ms/curve/style); the SHELL reads it too — `Theme.dur*`/`Theme.ease` derive from the `layers` leaf (`global` fallback), re-read on the `settings reload` poke, so the pane drives Hyprland and Quickshell motion together |
| `~/.config/quickshell/window-rules.json` | Window Rules | source of truth for the rules list (app name, window class, workspace, float/tile) |
| `~/.config/quickshell/display-profiles.json` | Displays | source of truth for the display profiles (below) |
| `~/.config/quickshell/input-devices.json` | Keyboard & Mouse | per-device pointer overrides (mirrors the `hl.device{}` lines) |
| `~/.config/quickshell/google-*` | User (Google) | OAuth client config + non-secret caches (profile, events, sync meta, restore bundle/package lists) — all gitignored; the refresh token is in the keyring only. `google-mail.json` (the Gmail cursor/list) is the **Mail plugin's** |
| `~/.config/quickshell/kdeconnect-state.json` | Phone plugin | seen phone-notification ids (unread badge) + chosen device — pairing keys stay in kdeconnectd. Written by `ewe.phone`, not the shell |
| `~/.config/quickshell/startup-apps.json` | Startup | user startup applications; `autostart.sh` launches the enabled entries via `jq` at login. An entry another computer added carries `held: true` and `enabled: false` until it is allowed here (below) |

`hyprland.lua` sources `user.lua`, then `input.lua`, then `monitors.lua`, then
`windowrules.lua`, then `animations.lua` (missing files are a no-op), so the
dedicated files win over any stale lines an older `user.lua` may still carry. All of these are
gitignored user state.

## What comes from the account is data, never code

`ewe.conf` syncs, so whoever can write the account's copy writes yours. The rule:
that must never be enough to run something on this computer.

- **Every generator escapes and checks.** Numbers are finite numbers, colours are
  six hex digits, curves and styles come from a list, a string cannot leave its
  quotes or its line. A new generator does the same, and `tests/ewe-conf-untrusted-test.sh`
  gets a case for it.
- **Commands wait for a yes here.** A start-up command or a custom shortcut that
  another computer added is *held*: it stays in the document, is off on this
  computer, and one notification says so. Switching it on in Settings → Startup
  apps allows it, as does `ewe-conf allow "<command>"` (or `--all`);
  `ewe-conf held` lists what waits. Not held: what was here before, what you
  added here, and the plain start of an app that is installed here. The record is
  this computer's own, `~/.local/state/ewe/commands-allowed.json`, and never syncs.
  **A page that writes the list back passes `held` along untouched**: an entry
  still marked and still off is no answer, marked and on is the yes.
- **Some keys never come from the account:** secrets (keyring only), the ssh options
  that weaken the host check or run a command, Shaun's server address (your
  questions and the API key go there).
- **The account's password goes to the account's server only:** a redirect or a
  calendar address on another server is refused.

## Wallpaper backends (per file type)

`wallpaper.sh` picks the backend automatically from the file:

| Content | Backend | Notes |
|---|---|---|
| video (mp4/webm/mkv/mov/avi/m4v) | **mpvpaper** | one instance per output, looped, muted by default (`mute=` / UI toggle) |
| image / animated GIF | **swww** (Arch packages it as **`awww`**) | GIFs animate; transitions |
| image, no swww installed | **swaybg** | static only — GIFs show a warning |

Each connected output resolves its own file (per-output line or the `*`
default), so a video on one monitor and an image on the other coexist.
`backend=swaybg` in wallpapers.conf force-picks the static image backend.
The script prints `error:`/`note:` lines and exits non-zero on failure;
Settings surfaces them in the inline banner. Restore-on-login (autostart)
and hotplug re-apply (HyprMon) call `wallpaper.sh --reapply`.
(hyprpaper support was dropped in 0.3 in favour of this mapping.)

## Settings window

The Settings app is a real **xdg-toplevel** (`FloatingWindow`), not a layer
surface — required for the XDG portal file chooser to have a valid parent and
for file drag-and-drop to route to it. A `hyprland.lua` windowrule floats and
centres it (match: title `Settings`, or `ewe settings` from an app older than 0.39). All image/video input goes
through the shared `FileDropTarget` component (portal chooser + drop zone).

## Google account (User tab) — native OAuth

`Google.qml` is THE account service; sync and calendar are consumers:

- **Auth**: `scripts/google-auth.py` (stdlib Python) runs the OAuth 2.0
  installed-app flow — PKCE + a random-port `127.0.0.1` loopback redirect,
  browser via `xdg-open`. The **refresh token goes into the Secret Service
  keyring** (`secret-tool`, gnome-keyring); the client id/secret sit in the
  gitignored `google-oauth.json`; `google-profile.json` caches only
  name/email/avatar-URL. Access tokens live in shell memory, single-flight
  refreshed with queued waiters; `api()` injects the Bearer header and
  retries exactly once on 401. Sign-out revokes at Google and clears
  everything. Scopes: `openid email profile calendar.readonly drive.appdata`;
  a personal client adds `gmail.modify` and `calendar.events`
  (`ewe-auth status`: `mail` and `calendar` are `none | read | full`).
- **Settings sync**: `scripts/settings-bundle.py collect|apply` serializes /
  re-applies the files in the table above plus the avatar (`~/.face`,
  base64 in the bundle; apply also refreshes the AccountsService icon so the
  greeter picture survives a reinstall), `~/.ssh/config` (hosts only —
  **never keys**), the `ssh-browse/` tunnel scripts, VPN connection
  **names/types only** (the profiles are root-owned and can embed secrets —
  those never enter the bundle; restore lists them for manual re-import),
  and `pacman -Qqe`/`-Qqm` package lists; Google.qml stores the bundle as
  `ewe-settings.json` in Drive's hidden `appDataFolder`. Restore is
  explicit (confirmation card, last-write-wins by `updatedAt`); after apply
  the shell re-reads its JSON state and reloads Hyprland/wallpaper/hypridle
  live. Auto-sync (off by default) pushes ~20 s after Settings closes when
  the content hash changed. Packages are never auto-installed: the
  "Packages from backup…" card diffs the bundle against `pacman -Qq` and
  installs the checked selection visibly in a kitty terminal
  (`sudo pacman -S --needed`, AUR via `paru`).
- **Calendar**: with Calendar (`ewe-calendar`) installed, `Agenda.qml` asks
  `ewe-calendar --agenda --days 14` instead and neither this nor the Nextcloud
  fetch runs. IPC target `agenda`: `refresh` (the app calls it after a change)
  and `status` (one JSON line: `source`, `connected`, `offline`, `count`,
  `fetched_at`). Test: `tests/ewe-agenda-test.sh` (needs `qs` and `cage`).
  Without the app: 14-day window over every selected calendar
  (`calendarList` → `events.list`, `singleEvents`, per-calendar colours),
  polled every 15 min + on sign-in + when Quick Settings opens stale;
  cached to `google-events.json` so offline shows the last sync. Boot-race
  safe: the signed-in probe retries with backoff (gnome-keyring may come up
  after the shell), a failed fetch retries every minute (Wi-Fi may connect
  after the shell), and Quick Settings renders the cached events without
  waiting for the probe — sign-out clears the cache so nothing stale leaks. Reminders
  honour per-event/calendar popup overrides (else 10 min lead), fire through
  the shell's own notification server via `notify-send`, and are de-duped
  across restarts in `google-notified.json`.
- **Gmail** (read-only) is the **Mail plugin's** (`ewe.mail`) since 0.25,
  using the same `ewe-auth token` path: `labels.get(INBOX)` feeds the unread
  badge (bar envelope + Mail page); `users.history.list` with a persisted
  `historyId` cursor detects genuinely new arrivals (404 → silent
  re-baseline; first sync marks existing unread as seen so sign-in never
  floods notifications); rows are metadata-only fetches (From/Subject/Date +
  snippet, never bodies) that deep-link to Gmail in the browser. Poll: 2 min
  + on QS open when stale. State in `google-mail.json`. Tokens minted before
  the `gmail.readonly` scope get a "Reconnect Google" button that re-runs
  consent. `Google.qml` itself keeps OAuth, Calendar, Drive and the `google`
  IPC verbs (`syncSoon` is how ewe-settings pokes settings sync).
- **EDS** (`evolution-data-server`) remains an optional secondary source:
  `scripts/eds-query.py` still feeds the contacts list, and the Quick
  Settings calendar falls back to `Accounts.events` when no Google account
  is signed in. A native QtWebEngine OAuth webview (no browser round-trip)
  stays a later phase.

Everything degrades cleanly: not configured → actionable message (no
spinners), signed out/offline → cached or empty states, keyring missing →
explicit install hint.

## Mobile (KDE Connect) — the D-Bus bridge (the `ewe.phone` plugin)

The whole feature is the **Phone plugin** since 0.25 (repo
`prj786/ewe-plugin-phone`); the design is unchanged. Quickshell has no
generic QML D-Bus client (its D-Bus features are compiled C++ types), so the
plugin's `kdeconnect-bridge.py` (dbus-python + GLib) owns every
KDE Connect D-Bus call and speaks newline-delimited JSON over stdio to its
`KdeConnect.qml` singleton — events out (devices, pair state, battery,
notifications, messages), commands in (pair/accept/cancel/unpair, dismiss,
reply, request/send SMS, ring, share). Signals are subscribed globally with
the device id parsed from the object path, so device add/remove needs no
re-subscription. The bridge D-Bus-activates `kdeconnectd` (or spawns the
binary) and survives daemon restarts via a name-owner watch; the QML side
restarts the bridge if it dies. The Quick Settings Mobile page, the bar's
phone glyph and the SMS panel are pure consumers of the singleton —
nothing in the shell knows a D-Bus path; the shell starts no `kdeconnectd`
(autostart.sh used to) and re-probes nothing on wake — the plugin does both
on `Shell.resumed()`. Interface signatures pinned
against kdeconnect 26.04 (conversations arrive as single message events;
the conversation list is "latest message per thread"; sends are echoed
optimistically and reconciled on the real signal).

## Top bar (Settings → Layout → Top bar)

Three keys in `user-theme.json`, read by `Globals`:
`barEnabled` (false hides the bar at login; Super+Shift+B still toggles it
live), `barIconSize` (`small` | `normal` | `large` — the theme's icon size
−4 / +0 / +2, so density still scales it) and `barShow`, an object of booleans
keyed `tray screenshot clipboard tiling keyboard sound mic wifi bluetooth
power battery`; a missing key means shown. `barShow` also carries
`"plugin:<id>"` — a plugin's **Show in bar** — but Settings has no rows for
those: Komble's Options dialog and `ewe-plugin bar <id> on|off` write it
(through `ewe-conf`, then `settings reload`). Identity (workspace, window
title) and Komble's update state are not optional.

## Bluetooth — the shell's pairing agent + `ewe-bt`

Pairing is a conversation: bluez asks "does 123456 match?", "type the PIN",
"may this phone pair?" and needs an `org.bluez.Agent1` in the session to
answer. Quickshell ships none, so the shell runs one — `BtAgent.qml` owns
`scripts/bt-agent.py` (dbus-python, NDJSON over stdio like the KDE Connect
bridge), registered as the **default** agent with capability KeyboardDisplay.
`BtPairing.qml` renders the question (big code, PIN field, Allow/Deny). Any
`Pair()` from a client without its own agent — Quickshell, `ewe-bt`, a GTK
app — lands in that one dialog.

The Settings app has no D-Bus client; its Bluetooth pane shells out to
**`bin/ewe-bt`** (one JSON object per call, like ewe-mail):

| verb | does |
|---|---|
| `status` | adapter {powered, discoverable, discovering, alias} + devices [{address, name, icon, paired, trusted, connected, battery, rssi}] |
| `power on\|off` · `discoverable on\|off` | adapter properties (discoverable times out after 3 min) |
| `scan [s]` | discovery for N s — **blocks**: bluez stops discovery when the caller disconnects, so the app runs it detached and polls `status` |
| `pair <addr> [--auto]` | Pair → Trusted → Connect; `--auto` brings a Just-Works-only agent for when the shell is not running |
| `connect` · `disconnect` · `trust <addr> on\|off` · `forget <addr>` | the obvious |

Why not `bluetoothctl`: it registers its **own** agent on every call, so a
`bluetoothctl pair` never reaches the desktop's dialog — the question goes to
a process with no terminal, and the pairing hangs. That was the "works in the
terminal, not in the GUI" of 0.12.4–0.12.5.

Phase 30 also tunes `/etc/bluetooth/main.conf`: `JustWorksRepairing = always`
(a device paired elsewhere re-pairs instead of failing), `Experimental = true`
(battery levels), `AutoEnable = true` (adapter on at boot).

## Typing in other languages — fcitx5 on demand, `ewe-ime`

Chinese (Pinyin), Japanese (Mozc), Korean (Hangul), Vietnamese (Unikey) and
the m17n scripts (Hindi, Bengali, Tamil, Thai, Amharic …) through **fcitx5**,
installed only when someone adds a language — never a dependency of `ewe`
(RAM, ISO size). Every package is in the official repos.

The Keyboard and mouse pane's **Typing in other languages** group talks to
**`bin/ewe-ime`** (one JSON object per call, exit 0) and to the app's
`install_packages` command:

| verb | does |
|---|---|
| `status` | `enabled`, `installed` (fcitx5), `on`, `running`, `engines` [{id, language, native, method, label, glyph, package, installed}], `missing` (packages this computer lacks for them), `current`, `active`, `layout`, `needs_signout`, `catalog` |
| `add <id>` · `remove <id>` | the list in `[desktop.ime]` (through ewe-conf); adding turns it on, removing the last turns it off — the packages stay |
| `enable` · `disable` | the switch, keeping the list |
| `apply [--login]` | make the session match the file (below) |
| `sizes` | `{id: bytes}` each language downloads on THIS computer — `pacman -Sp --needed` per engine package (no root, ~0.2 s, run in parallel), cached in `~/.cache/ewe/ime-sizes.json` until the pacman databases change; the Add sheet shows "About 170 MB to download" |
| `current` · `toggle` | the bar's reading / Ctrl+Space |
| `configure` | opens `fcitx5-configtool` (engine options) |

Adding a language that is not installed: the pane calls
`install_packages(["fcitx5", "fcitx5-gtk", "fcitx5-qt", "fcitx5-configtool",
"<engine package>"])` — `pkexec pacman -S --needed --noconfirm` behind ONE
polkit prompt, names checked against the allow-list — then `ewe-ime add`.

What `apply` makes true (everything regenerated whole; ewe.conf is the truth):

| File / state | Contents |
|---|---|
| `~/.config/fcitx5/profile` | ONE group: layout = ewe's first keyboard layout (`us`, `de-nodeadkeys`), items `keyboard-<that layout>` then the engines (an engine gets `Layout=us` under a non-Latin first layout). fcitx5 rewrites this file when it exits, so a running fcitx5 is stopped BEFORE it is written, then started again. |
| `~/.config/fcitx5/config` | Ctrl+Space (+ Zenkaku_Hankaku, Hangul) toggles the engine; the group keys (fcitx5's default Super+Space) are cleared — Super+Space is Hyprland's layout switch; `ShareInputState=All` |
| `~/.config/fcitx5/conf/classicui.conf` + `~/.local/share/fcitx5/themes/ewe/` | the candidate window, from the design tokens (`scripts/fcitx5-theme.sh`; `colorscheme.sh` re-runs it on every scheme change while fcitx5 is installed) |
| `~/.config/hypr/generated/ime.env` | `XMODIFIERS=@im=fcitx`, `QT_IM_MODULE=fcitx`, `QT_IM_MODULES=wayland;fcitx`, `SDL_IM_MODULE=fcitx` — only while on. `start-hyprland.sh` exports them at sign-in (whitelisted names, only with fcitx5 installed). No `GTK_IM_MODULE`: GTK, kitty and Qt ≥ 6.7 speak the compositor's text-input protocol. |
| systemd / D-Bus activation env | the same four, pushed (`dbus-update-activation-environment --systemd`) or unset on change |
| `~/.config/{electron,electronNN,chromium,chrome,code,brave,helium-browser}-flags.conf` | a marked block `--enable-wayland-ime --wayland-text-input-version=3` (files that exist or whose program is installed; removed when off, a file that only held it is deleted) |
| fcitx5 | started (`fcitx5 -d` in its own scope) or stopped; `autostart.sh` runs `ewe-ime apply --login` when fcitx5 is installed |
| `~/.config/fcitx5/conf/pinyin.conf` | **privacy**: `CloudPinyinEnabled=False` + `FirstRun=False` (the Pinyin engine's "Enable Cloudpinyin?" question never shows; what you type is not sent to an online service). Added only where the keys are ABSENT, before fcitx5 starts; a later choice of the user's (Language options, Ctrl+Alt+Shift+C) is never undone. `status.cloud_pinyin` reports it; the pane says "Online suggestions are off". |

What follows at once and what needs a sign-out: GTK, Qt 6, kitty, ewe's own
apps and the shell's fields use the Wayland text-input protocol, so they type
the new language as soon as fcitx5 runs; Chromium/Electron apps at their next
start (flags files). X11 and Qt 5 apps read the environment when they start,
and the shell hands its own environment to what it launches — those follow
after the next sign-in (`needs_signout` in `status`, said in the pane).

The bar: ONE indicator. `ImeState.qml` watches fcitx5's tray item (id
`Fcitx`, hidden from the tray) and asks `ewe-ime current` on every icon
change; the keyboard layout module shows the engine's mark (拼 あ 한) while
one is on.

## Network state + Tailscale — `NetState.qml`, `ewe-tailscale`

The bar and Quick settings read ONE network state, `NetState.qml`: on every
NetworkManager event (the one `nmcli monitor`, debounced 400 ms — it also
bumps `Globals.netEpoch`, which Quick settings' Wi-Fi list and the `ewe.vpn`
plugin re-read on) it runs `scripts/net-state.py`, which prints the devices
and their states, NetworkManager's connectivity verdict, the device traffic
leaves by (`ip route get`) and the physical link under it, each ethernet
port's carrier / speed (`/sys/class/net/<dev>/speed`) / fastest supported
and partner-advertised mode (`ethtool <dev>`, unprivileged), and the active
VPNs. Test: `tests/ewe-netstate-test.sh`. The Settings app may use the same
script (read-only, JSON, exit 0).

**`bin/ewe-tailscale`** (one JSON object per call, exit 0 — like ewe-bt).
`tailscale` is in `packages/common.list`; no phase enables `tailscaled`.

| verb | does |
|---|---|
| `status` | `{ok, installed, enabled, running, state, self:{ip4, ip6, dns, name}, operator_ok, needs_setup, health:[…], exit_node: null\|{name, ip, online}, peers:{total, online}, login_server, accept_routes, accept_dns, relay_only, login_url}` — `state` is tailscaled's BackendState (`NeedsLogin` · `Running` · `Stopped` · `Starting` · `NoState`) or `NotRunning`; no binary → `{ok: true, installed: false}` |
| `setup` | ONE `pkexec`: `systemctl enable --now tailscaled` + `tailscale set --operator=<you>`; a no-op (no prompt) when already done |
| `up [--login-server URL] [--no-open]` | `tailscale up --accept-routes=false --accept-dns=true --json`, ≤ 25 s: `login_url` (opened with xdg-open unless `--no-open`) when sign-in is needed, else the status. On "requires mentioning all non-default flags" it runs the command tailscale prints (keeps every setting, never `--reset`), once |
| `down` · `logout` · `reconnect` (down + up) · `exit-node off` | the obvious |

Errors are `{ok: false, error: "<plain words>", code}` — `needs-setup`,
`not-running`, `cancelled` (password dialog dismissed), `timeout`, `usage`….
Test: `tests/ewe-tailscale-test.sh` (fake tailscale/systemctl/pkexec/xdg-open).

## Quiet laptop power — `ewe-power` (Settings → Power)

**`bin/ewe-power`** (one JSON object per call, exit 0) — the processor's
sustained power limit follows the power profile on an Intel laptop (Power
saver 0.7 × base power, Balanced the base power, Performance the firmware's
own); the root half is `ewe-power.service`. docs/POWER-LIMITS.md.

| verb | does |
|---|---|
| `status` | `{ok, supported, reason, on, mode, mechanism, profile, base_w, pl1_w, pl2_w, firmware_pl1_w, firmware_pl2_w, laptop, zones:[{name, locked, pl1_w}], errors:[…]}` — `mode` `auto`\|`off` = the choice in effect (bind the switch to it; a new install starts on, an updated one off), `on` = ewe HOLDS a lower limit right now (false on Performance, all zones locked, service stopped, thermald…), `mechanism` `ewe`\|`thermald`\|`throttled`\|`firmware`, `reason` one plain sentence whenever `on` is false or something is off — show it; watts with one decimal |
| `set auto\|off` | saves through ewe-conf, then starts `ewe-power-set@<mode>.service` (polkit: no password for the person at the computer); answers the status |
| `sync` | the system side follows ewe.conf (ewe-conf runs it after a `system.power` write) |

Errors are `{ok: false, error: "<plain words>", code}` — `bad-arg`, `conf`,
`not-applied` (saved, the system side did not follow). Show the switch only
when `supported`; otherwise `reason` says why (AMD, a desktop, no RAPL).
Test: `tests/ewe-power-test.sh`.

## Screensaver (hypridle-driven)

Quickshell 0.3.0 has no `IdleMonitor`, so idle timing stays with **hypridle**:
the Screensaver pane writes `generated/hypridle.conf` (saver listener →
`qs ipc call saver show`/`hide`, optional straight-to-lock, delayed auto-lock,
battery idle-suspend always kept) and restarts hypridle. `Screensaver.qml`
renders a per-output overlay (clock/blank, pluggable), dismissed by any
key/click/motion — hypridle's `on-resume` is the backstop. Playing media or a
fullscreen focused window hold a wayland `IdleInhibitor` (same mechanism as
the Insomnia plugin's toggle), which keeps saver, lock *and* suspend away.

## Runtime dependencies added in 0.3

Installed by `packages/common.list`: `awww` (swww), `mpvpaper`, `libsecret`
(secret-tool; gnome-keyring was already shipped), `kdeconnect` +
`python-dbus` + `python-gobject` (the Phone plugin's daemon and bridge; the
Bluetooth agent and the logind bridge need the Python ones too).
Optional (contacts/EDS fallback): `evolution-data-server`.

## Display profiles

- One profile per **unique set of connected outputs**, keyed by the sorted
  monitor **descriptions** (e.g. `Samsung Display Corp. 0x419D || Samsung
  Electric Company LS27D60xU HNBXC00938`), falling back to the connector name
  when a description is missing. Matching by description means the config
  survives connector renames (`DP-1` → `DP-3`) across reboots and docks.
- A profile stores a complete, explicit line per monitor — resolution, refresh,
  position, scale, plus transform/VRR/bit-depth/mirror/disabled where set.
  `preferred`/`auto` are never used for a configured monitor.
- `monitors.lua` first asserts the **last-committed** profile unconditionally
  (at boot the monitor list may not be populated yet; `desc:` rules only bind
  to outputs that are actually present), then — when `hl.get_monitors()` shows
  a different connected set with its own profile — that profile's rules are
  emitted after and win.
- The `HyprMon` singleton (Quickshell) re-asserts the matching profile at shell
  startup, on `monitoradded`/`monitorremoved`/`configreloaded` events
  (debounced), and on UPower AC↔battery transitions. Wallpapers are re-applied
  on hotplug too. "Reset displays" on the Displays page forces a re-apply plus
  `dpms on` — the escape hatch when a screen goes black.
- "Primary" is a shell-level marker (Wayland has no primary display); it
  anchors auto-arrange at 0,0 and is stored in the profile.

## The honest caveat: charger plug/unplug blanking the built-in panel

On Lunar Lake (`xe` driver) the panel can blank on AC↔battery transitions —
the driver re-probes the panel and its self-refresh (PSR) path is flaky
kernel-side. The applet **mitigates** this: on every power transition it forces
`dpms on` and re-asserts the saved profile a couple of seconds later, which
recovers the common case. It cannot fix the driver: if the panel still stays
black, use "Reset displays" (or re-plug), and consider booting with
`xe.enable_psr=0`. That part is a kernel issue, not a shell issue.
