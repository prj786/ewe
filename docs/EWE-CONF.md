# `ewe.conf` — the manual

*The machine as one file. This is the human guide to `~/.config/ewe/ewe.conf`;
the architecture and its history live in [RFC-001](RFC-001-one-config.md).*

## The idea

Everything you can express about your desktop — theme, dock, animations,
displays, wallpapers, window rules, pinned apps, what Komble installed —
lives in **one declarative TOML document**. The Settings surfaces edit it,
one tool (`ewe-conf`) applies it, and every runtime file Hyprland and the
shell actually read is *generated from it*. Save this file, restore the
machine.

```
~/.config/ewe/ewe.conf          ← the document (this manual)
ewe-conf apply                  ← turns it into the runtime files
~/.config/hypr/generated/*      ← build artifacts (never edit)
~/.config/quickshell/*.json     ← build artifacts (never edit)
```

Three rules worth internalising:

1. **One writer.** Only `ewe-conf` writes the file. The shell, ewe-settings,
   Komble, and the installer all persist *through* it. You may edit it by
   hand — it round-trips — but every Settings change rewrites the file
   wholesale, and your hand-written comments do not survive. The `#` comments
   you see in the file are regenerated on every write, so it always explains
   itself.
2. **Everything else is generated.** Editing a `generated/` file works
   exactly until the next `apply`, then your change is gone. Change the
   source of truth instead.
3. **Secrets never enter this file.** `ewe.conf` is the thing that syncs to
   your Drive. It may name an account (an email address); it never carries a
   token, password, or private key — those live in the system keyring behind
   the `ewe-auth` broker. If a future feature would need a secret in here,
   the feature is designed differently instead (see *SSH & VPN* below).

## The tool

```
ewe-conf get <dotted.key>          value (JSON on stdout for structures)
ewe-conf set <dotted.key> <value>  value parsed as JSON, else string; then apply
ewe-conf dump                      whole file as JSON (one read for QML/Rust)
ewe-conf import                    build ewe.conf FROM the live runtime files
ewe-conf apply [--only <domain>]   regenerate artifacts + poke the shell + reload Hyprland
ewe-conf path                      print the canonical file path
ewe-conf push [--force]            upload the file to your account (see Sync)
ewe-conf pull [--out <path>]       download it — run `apply` afterwards
ewe-conf sync [--settle] [--join]  pull + merge key by key + push (see Sync)
ewe-conf sync-status               the remote copy, and this machine's sync record
```

Writes are atomic (tmp + rename) with `flock` around read-modify-write, and
key order is stable, so diffs of the file are honest. `import` exists for
migration and repair: it rebuilds the document from whatever the machine is
actually doing right now — and seeds what a fresh machine lacks: a
`[desktop.layout]` with the defaults, and an `[apps.installed]` baseline
from every explicitly installed pacman package.

`apply` regenerates every artifact — `user.lua` (gaps, rounding, the
accent-tinted border) is rewritten on every apply, so it can never lag
the theme — then, unless `--no-hooks`, re-themes the toolkits, pokes the
shell, and runs `hyprctl reload` when a Hyprland session is up. The shell
passes `--no-hooks` because it applies live itself; from a terminal the
full restore is simply:

```
ewe-conf pull && ewe-conf apply
```

## Sync

`push` uploads the file to the account named in `[sync]`; `pull` downloads
it, keeping the previous local file as `ewe.conf.<timestamp>.bak`. Two
providers speak the same contract ([RFC-005](RFC-005-nextcloud-account.md)):

| `[sync].provider` | where the file lives | the guard |
|---|---|---|
| `nextcloud` | WebDAV: `<server>/remote.php/dav/files/<user>/<folder>/ewe.conf` + `ewe.conf.meta.json` `{machine, machine_id, saved_at, schema}` | the server's own `If-Match` on the ETag recorded at the last sync (412 ⇒ refused) — no race window |
| `google` | Drive app data (RFC-002; only with a personal OAuth client) | the file id + `modifiedTime` recorded at the last sync |

Both record what they saw — in `~/.local/state/ewe/sync.json` — and that
record is the whole conflict rule:

- a push is refused (`remote-newer`) when the remote is not the copy
  recorded here: another machine saved since this one last synced. `pull`
  to adopt theirs, or `push --force` to overwrite;
- a machine that has **never** synced may push only into an empty remote.
  If a backup already exists it gets `remote-exists`: restore first (the
  Welcome flow offers exactly that), or `--force`. This is what keeps a
  fresh install from erasing the backup it was about to restore. `sync`
  answers the same, including the sync that follows a write: up to
  0.50.1-beta, signing in (which sets `[sync].enabled`) was followed 2 s later by
  a sync that merged the account into the new machine and uploaded the new
  machine's app list over the backup's, before the restore question was on
  screen.

The record also keeps the `sha256` of the bytes last pushed or pulled, and
`pending` — the hashes of uploads in flight. A remote that moved but holds
bytes this machine itself sent is **adopted** (its ETag recorded, the
verdict cleared) instead of reported as *"another machine saved newer
settings"*: an upload whose reply was lost (a lid closed mid-push), or the
Nextcloud desktop client re-uploading the same bytes under a new ETag.
Since 0.25.1 a push whose file landed but whose meta stamp was refused is a
success with `"warning": "stamp-missing"` (the next push rewrites the stamp)
— before, that left the record on the old ETag for good.

Since 0.57.3 the ETag of a save is read from the reply whatever case its
header name arrives in: a Nextcloud behind a proxy (Cloudflare) answers
`etag`, not `ETag`. When a reply carries none, the tool asks the server,
and takes the ETag only while the server still holds the bytes it sent —
another machine may have saved in between. When the question gets no answer
either, the push is a success with `"warning": "etag-unknown"` and the
record keeps the `sha256` with an empty `id`. **A record with a hash is a
machine that has synced**, with or without an id: it is never
`remote-exists`, and the next `sync`, `push` or `sync-status` adopts the
ETag by the bytes. Before, such a record read as "never synced": every sync
after it was refused, and only the log said so.

No clocks and no hostnames take part — two machines both called `ewe`, or
a fresh install with a wrong clock, sync fine. The machine name is still
stamped next to the file, purely so the UI can say *"backup saved by
<name>"*, and beside it `machine_id`: the first 16 hex digits of a salted
sha256 of `/etc/machine-id` (never the raw id), which tells two machines
that share a hostname apart. `sync-status` reports who saved the remote copy
(`remote_machine`, `remote_modified`, and `remote_is_this_machine` — true or
false from the machine id, `null` for a stamp older than machine ids)
separately from *when this machine last synced* (`local_synced_at`), plus
`conflict` — what a push would answer right now (`"remote-newer"`,
`"remote-exists"` or `null`; `error` stays the transport error only) —
`provider`, `server`, `folder`, `enabled` and `in_sync`. Credentials come
from the brokers — `ewe-cloud token` / `ewe-auth token` — never from this
file. `[sync].enabled` is THE auto-sync switch: every `set`, `unset` and
`absorb` schedules a `sync --settle` when it is on — it waits out the 30 s
push throttle and then syncs whatever the file holds, so the last change of
a burst always goes up.

### `sync` — two machines, one file (0.33)

`push` and `pull` move the whole file; `sync` is what keeps two machines
together. It downloads the account's copy and merges it **key by key**
against the copy this machine and the account last agreed on
(`~/.local/state/ewe/sync-base.conf`, written by every push, pull and
sync):

- a key only one side changed takes that change — added, edited or deleted;
- a key both sides changed takes the value from the newer file (this file's
  mtime against the remote's `saved_at`);
- a machine with no sync record — a fresh install, or one that synced
  with another provider before — is refused (`remote-exists`) while the
  account holds a file: whose settings win is your answer, not a sync's.
  `pull` brings everything back, `push --force` keeps this computer's, and
  `sync --join` merges the two: the account's value on a conflict, every
  key only this machine has kept;
- **this machine's own** paths never come from the account: `[sync]`'s
  `enabled` / `provider` / `server` / `user` / `folder` / `browser` (but
  `sync.folders` — the folders you sync — is shared, so every computer you
  sign in to gets them; 2026-10-31), `[system]`, `apps.installed`, `desktop.displays.lastKey`,
  `desktop.input.devices`, `desktop.wallpapers.outputs`, and
  `plugins.enabled` / `sources` / `removed` / `widgets` (plugin code is
  installed per machine). Differences there alone never cause an upload.

A merge that changed the file keeps the previous one as
`ewe.conf.<timestamp>.merge.bak` (the last five), applies it, and pushes
the result under the same guard as `push`; a push that loses a race to
another machine (412) starts over from the new remote. The shell runs
`sync` at login, after resume, 20 s after the file changes, and every five
minutes while auto-sync is on. Each `sync`, `push` and `pull` appends a
JSON line to `~/.local/state/ewe/sync.log` (the last 300).

With no `[sync].provider` in the file, a machine signed in to the ewe
account (`~/.config/ewe/cloud.json` names a server and a login) syncs to
Nextcloud and records `provider = "nextcloud"` at its first push — before
0.33 it fell back to Google Drive, and two machines could each sync to a
different cloud.

## Reference

### `schema = 1`

Version of this document's shape. Bumped only when a key changes meaning.

### `[desktop.theme]` — the whole look, from one scheme and one accent

ewe's look is the **Ewe design system** (version 3, `design/system/`), and it
is *derived*, not declared. There is no theme file to edit: `ewe-theme` reads
this section and computes the entire token set — the accent ramp, every
colour role (`surface-*`, `text-*`, `border-*`, `accent-*`, status, `glass-*`),
type, spacing, radii, sizes, shadows and motion — under the design system's
own names. The keys below are the whole user-facing surface; everything else
lives in the repo, in `bin/ewe-theme`, because it is a derivation rather than
a preference.

| key | type | default | meaning |
|---|---|---|---|
| `scheme` | slug | `"ewe-dark"` | `ewe-dark`, `ewe-light`, or the slug of a scheme in `[[desktop.theme.schemes]]`. The pre-v3 value `"accent"` reads as `ewe-dark` |
| `accent` | hex string | `"#eeb407"` | any colour; the accent roles and the ramp follow it (a scheme with its own `accent` wins) |
| `corner` | `none` \| `small` \| `medium` \| `large` | `"medium"` | the radius ramp (Look presets). `round` (pre-v3) reads as `large`; `none` squares the desktop |
| `density` | `compact` \| `comfortable` \| `roomy` | `"comfortable"` | control heights: `control-md` 24 / 28 / 32 |
| `stroke` | `none` \| `thin` \| `thick` | `"thin"` | components' own outlines (`border-width-1` 0 / 1 / 2). Fields, checkboxes and switches keep theirs (`field-border-width`) |
| `bar_opacity` | int 0-100 | `100` | Glass on the bar, the dock, the lock card and every panel, menu and notification (those never below 50); the preset is 80 and Settings warns below it. Dialogs, Welcome and the Overview stay solid |
| `app_blur` | bool | `false` | every window at `opacity-app`, blurred behind (off on VMs and NVIDIA by policy) |
| `window_transparency` | bool | `false` | unfocused windows at `opacity-inactive` |
| `neutral_tint` | int 0-40 | `8` | kept for older synced files; the v3 derivation does not read it |
| `color_scheme` | `"dark"` | `"dark"` | kept because Komble reads it from user-theme.json; the scheme's `variant` decides light or dark |
| `tint_borders` | bool | `true` | accent-tinted window borders |
| `avatar_shape` | `"circle"` \| `"rounded"` | `"circle"` | greeter/bar avatar mask |
| `theme_name` | string | `"flock"` | **vestigial.** ewe has one look; kept so a synced `ewe.conf` from an older machine still round-trips |

`[desktop.accessibility]` holds the four modes the generator applies as
remaps: `reduce_motion`, `reduce_transparency`, `increase_contrast` (bools)
and `text_scale` (`100` · `115` · `130` — type grows, and so do the
controls, rows and badges it sits in).

Applying this section rebuilds `~/.config/quickshell/theme-tokens.json` — an
artifact, so it happens even under `--no-hooks`, because the shell cannot
derive the tokens itself. To see a change before committing to it:

```
ewe-theme preview && xdg-open design/specimen.html
```

The values the engine derives are held to the design system's
`design/system/tokens.json` by `design/check-spec.sh`, and to the contrast
rules by `design/check-contrast.sh` — run both after any change to
`bin/ewe-theme`.

Applying this section re-runs `colorscheme.sh`, which writes every toolkit's
config (GTK, Qt, cursor, icon hue) in one pass.

#### Colour schemes — `scheme` and `[[desktop.theme.schemes]]`

`ewe-dark` (the default) and `ewe-light` are built in. Any other value is
the slug of a palette in `[[desktop.theme.schemes]]`:
a Base24 palette (`base00`…`base0F` required, `base10`…`base17` optional),
a `name`, `variant = "dark" | "light"`, an optional explicit `accent`, and
`semantic = true` (status colours from the palette's red / yellow / green;
`false` keeps ewe's fixed status hues). Schemes live in the conf so they
sync. Nobody edits this table by hand — `ewe-theme scheme` does:

```sh
ewe-theme scheme list                          # what you have, which is on
ewe-theme scheme import ~/dl/kanagawa.yaml --apply   # base16/base24 YAML,
        # Omarchy colors.toml, Catppuccin palette.json (--flavour), Gogh yml; file or URL
ewe-theme scheme apply gruvbox-dark-medium     # or `apply ewe-dark` to go back
ewe-theme scheme set accent '#fe8019'          # this scheme, a different accent
ewe-theme scheme set base00 '#1d2021'          # edit one palette entry
ewe-theme scheme export > mine.yaml            # share it (Base24)
ewe-theme scheme from-wallpaper --apply        # a palette from the wallpaper;
        # with scheme = "wallpaper" it follows every wallpaper change
ewe-theme scheme remove kanagawa
```

ewe is dark by default and a scheme that says `variant = "light"` is
honoured: the surfaces run the other way, GTK switches to `adw-gtk3` and
`prefer-light`, the icon theme to its light variant. The token roles
never change — the shell, both apps, Hyprland's borders, GTK, Qt, kitty (its
sixteen colours come from the palette), Zathura and mpv all follow.

### `[desktop.dock]` — legacy

`enabled` (bool) · `autohide` (bool — "intelligent hide") ·
`icon_size` (`"small"`/`"medium"`/`"large"`). Since Dock 1.1.0 the dock's
settings are its own — `[plugins.settings]."ewe.dock"` `autohide` and
`icon_size` (`small`/`normal`/`large`), set in Komble → Plugins → Dock →
Options or with `ewe-plugin set ewe.dock autohide true`. Until the user sets
one there, the old key here stands (the manifest's `legacy`, resolved by
`ewe-plugin`; `"medium"` reads as `normal`), and `Shell.dockPrefs` still
hands these to the Dock as its fallback — the Dock is their only reader.
`enabled = false` only keeps an upgrader's one-time migration from
installing the Dock.

### `[desktop.bar]`

`enabled` (bool) · `icon_size` (`"small"`/`"normal"`/`"large"`, relative to
the theme's icon size) · `show` (table of indicator → bool: `sound mic wifi
bluetooth battery power keyboard tray tiling`; a missing key means shown;
`"plugin:<id>"` is a plugin's **Show in bar** — its bar widget and its Quick
settings glyph — written by `ewe-plugin bar <id> on|off` and Komble's
Options dialog, missing = the plugin's own default). `[desktop.theme].bar_opacity` (0–100) sets how solid the
bar, the dock and the panels are; below 100 the compositor blurs behind them.
`[desktop.theme].app_blur` (bool) draws every window at 85 % with blur
behind it (fullscreen stays opaque) — one material for terminal, browser,
file manager and the ewe apps; a fixed level on purpose.

### `[desktop.place]` — ewe-shell (RFC-016)

ewe-shell's module placement, a table keyed by module id (quoted: the ids
have dots): `{ slot = "<slot>", order = N }` moves a module within its host
(`[desktop.place."ewe.bar.keyboard"] slot = "bar.start"`); absent = its
default place. Written by `ewe-shell modules place|reset` (Show/Hide stays
`[desktop.bar] show`); store-only — nothing is generated, the shell watches
the file. The QML shell ignores it.

### `[desktop.animations]`

`speed` — one multiplier over every animation: `0` (off), `0.6` (brisk),
`1` (default), `2` (showy). `detail` holds per-leaf overrides (enable,
duration, curve per animation) exactly as the Animations pane writes them.

### `[desktop.tiling]`

`enabled` (bool) — the DE's tiling behaviour as one switch.

### `[desktop.power]`

`low_power` (bool — battery-aware timers) · `lid_docked_suspend` (bool —
`false` keeps working on external monitors when the lid closes) · `saver`
(the screensaver stage: `enabled`, `lock`, `lockAfterMin`, `min`, `style`).

### `[desktop.cursor]`

`theme` (`mocu`, the default, or ewe's own `delta-sight` and `facet-spine`; a computer
without the `ewe-cursor-theme` package shows Mocu) ·
`size` (px, default `24`; one of 24 36 48 60 72 96) · `color` (`auto` —
white on a dark scheme, black on a light one — `white` or `black`) ·
`click_effect` (bool, default `true` — the pointer shrinks a little while a
mouse button is down; not with Reduce motion, in game mode, over a fullscreen
window, or where an app draws its own pointer, as X11 apps do). Settings
→ Keyboard & Mouse → Cursor. `colorscheme.sh` writes theme, size and color to every toolkit and
moves the live pointer (`hyprctl setcursor`); X11 and Qt apps started before
the change keep the old one until they restart.

### `[desktop.game]`

Games (`ewe-game`, 0.42; display, fullscreen and the frame cap 2026-12):
`level` (`auto`, default — Balanced on a laptop, Ultra otherwise — or
`balanced` or `ultra`) · `auto` (bool, default `true` — game mode while a
Steam game, gamescope, or anything that asks GameMode runs) · `close_apps`
(bool, default `true` — Ultra closes ewe's own background apps and opens
them again afterwards) · `display` (`auto`, default — the largest external
display, else the built-in one — or a connector such as `DP-1`) — where a
game opens; it names one of this computer's connectors, so it stays on this
computer and never syncs · `fullscreen` (bool, default `true` — a game opens
fullscreen; take one out of fullscreen and that game stays windowed) · `fps_cap` (`off`,
default, `auto` — half the refresh rate on a display without VRR, 99.95 Hz
→ 50 — or a number 30–360) — the frame rate of games Steam starts, through
MangoHud. ewe-game reads these on every call, so a change needs no reload;
a `set` of one of them touches nothing but the shell's copy (no theme
rebuild, no Hyprland reload in the middle of a game). What each level does
and the `status` answer are in `ewe-game --help`.

### `[desktop.displays]`

Per-monitor-set profiles, verbatim from Settings → Displays. Keyed by the
identity of every connected monitor, so docking at a desk restores that
desk's layout. Owned entirely by the Displays UI — hand-editing this section
is possible but the UI is the better editor.

### `[[desktop.window_rules]]`

One block per app: `name`, `class` (matched case-insensitively), `workspace`
(0 = any), `mode` (`"float"` or `""`).

### `[desktop.wallpapers]`

`mode` (`fill`/…) · `mute` (video sound) · `default` (path for every output)
· `[desktop.wallpapers.outputs]` per-output overrides. Images, GIFs, and
videos are all valid paths.

The file carries the **path**; the picture stays on the computer it was
chosen on. `default` is shared, so another computer's choice arrives here by
sync or a restore — and when that path does not exist on this computer,
`apply` leaves it out of what this computer shows: the slot in
`generated/wallpapers.conf` keeps the picture it has. The document itself
still takes the account's value (written back, this computer's picture would
replace the other one's over there). With no picture to keep, the path is
generated as it is and shows once the file is there.

### `[desktop.input]`

Keyboard and pointer, whole: `kb_layout`/`kb_variant` (comma-joined parallel
lists), `kb_options`, repeat rate/delay, numlock, sensitivity, acceleration
profile, natural scroll, scroll factors, the eight touchpad switches, and
`[desktop.input.devices]` — per-device overrides keyed by device name.
`apply` generates both `hypr/generated/input.lua` and
`quickshell/input-devices.json` from this.

### `[desktop.ime]` — typing in other languages

`enabled` (bool) · `engines` (fcitx5 input method names, in order:
`"pinyin"`, `"mozc"`, `"hangul"`, `"unikey"`, `"m17n_hi_inscript2"` …; the
catalogue is `ewe-ime catalog`). Settings → Keyboard and mouse → Typing in
other languages writes it through `ewe-ime` (one write of the whole table);
`set` refuses anything but a boolean and a list of plain names. Its own
table on purpose: `[desktop.input]` is written whole by the Keyboard pane
and rebuilt by `import`, which would drop keys kept inside it.

`apply` hands it to `bin/ewe-ime apply` — after a `[desktop.input]` change
too, because fcitx5's one group follows the FIRST keyboard layout (never for
a machine that never had `[desktop.ime]`). It syncs like any other key. On a
computer without fcitx5 nothing happens: no session environment, no fcitx5,
and `ewe-ime status` lists the packages to install.

### `[desktop.language]` — spell checking

`spellcheck` (list of hunspell dictionary names, e.g. `["en_US", "ka_GE"]`;
unset = the display language's dictionary when it is installed, plus
`en_US` — each reader decides) · `check_spelling` (bool, default `true`;
`get` answers it while unset). Settings → Language → Spell checking
writes both. Their reader was the Electron ewe Browser (retired in 0.57.1);
Web checks with every hunspell dictionary on the machine
(`spellchecker.dictionary_path`) and does not follow these keys yet. A name
with no dictionary on a machine is skipped there (the file syncs).
Their own `_domain`: a `set` here applies nothing else — no theme rebuild,
no `hyprctl reload`. The display language (`LANG`) and the regional formats
(`LC_TIME`, `LC_NUMERIC`, `LC_MONETARY`, `LC_MEASUREMENT`, `LC_PAPER`) are
the machine's locale (`localectl`, Settings → Language and Time and place →
Formats), never ewe.conf.

### `[desktop.layout]`

Four numbers — `gaps_in`, `gaps_out`, `border_size`, `rounding` — and the
tiling style: `mode` = `dwindle` (the default, hyprland.lua's own, emits
nothing) · `master` · `scrolling` (Hyprland ≥ 0.55's PaperWM-style tape,
with `column_width`, 0.2–1) · `monocle` (Hyprland ≥ 0.54: one window at a
time, filling the screen; Super+Tab turns the stack). Everything
else in `generated/user.lua` (border tint + accent, window transparency,
animation speed fallback, the tiling float rule) is derived from the other
domains, so changing any of them regenerates the file.

### `[[desktop.keybinds]]`

Your own launch bindings: one `{combo, exec}` record each, e.g.
`{combo = "SUPER + T", exec = "kitty"}` → `generated/keybinds.lua`. Exec
binds only — a bind that launches something is data and syncs; rebinding
the DE's own dispatchers stays in Lua territory.

### `[passwords]`

The fill picker (`Super+P`, the bundled `ewe.passwords` plugin — see the
manual's **Passwords** section). Its `provider` and `press_enter` are plugin
settings (`[plugins.settings]."ewe.passwords"`, `ewe-plugin set`); this
table is the fallback the plugin's `ewe-pass` reads when they are unset:
`provider` — `auto` (default: Safe once a safe is set up, else the
first installed of 1Password's `op`, `rbw`, `pass`), `ewe`, `1password`,
`bitwarden` or `pass`; `press_enter` (default
`false`); `type_delay_ms` — pause between typed keys (default 8; raise it
for an app that drops characters). Per-app pins live in
`passwords-apps.json` next to `ewe.conf`, not in it.

### `[safe]` — Safe, the password manager (RFC-008)

Read by `ewe-safed` (the `ewe-safe` package); a `set safe.*` is stored and
applies nothing, like `[companion]`. Non-secret settings only, so a restored
machine knows where its safe lives and only asks for the master password:
`place` — `local` | `nextcloud` | `webdav` | `folder` | `sftp` | `dropbox`
| `gdrive` (anything else is refused); `location` — the file's path in that
place (default `ewe/safe/passwords.kdbx`); `webdav_url`, `webdav_user` for
`place = "webdav"`; `lock_after_minutes` (default 0: never), `lock_on_screen_lock`,
`lock_on_sleep` (bools, default `false`: the safe stays open until the computer
turns off or you press Lock); `clipboard_clear_seconds` (default
30); `generator_length` (default 20), `generator_words` (default 5);
`unlock_at_login` (bool, default `true`) — unlock the safe at login when
unlock-with-my-login-password is on; `confirm_cards` (bool, default `true`)
— ask for the password again before Safe fills a card; `ssh_agent` (bool,
default `false`) — Safe is the SSH gate: its agent answers every `ssh` on
each computer that has Safe (it adds two lines on top of `~/.ssh/config`;
`ewe-safe ssh enable` / `disable`, ewe-safe `docs/GATE.md`); this key is
shared, so turning it on once turns it on for every computer of the
account; `ssh_confirm` — `once` (default: one question per power-on, for every
app and key) | `first-use` | `every-time` | `never`, when the agent asks before
a key is used; `git_sign` — the fingerprint
(`SHA256:…`) of the SSH key that signs Git commits (`ewe-safe ssh
sign-commits`), empty for none; each computer sets its own git config from
it. The safe is an encrypted KeePass file in the place; the WebDAV password
and the login-unlock key live in the keyring (service `ewe-safe`), the
Nextcloud app password behind `ewe-cloud` — never in this file.

### `[apps]`

`pinned` — the dock's pinned launcher list, in order.
`[[apps.startup]]` — login autostart entries (`name`, `exec`, `icon`,
`enabled`).
`[[apps.places]]` — the Places panel's folder shortcuts.
`[apps.installed]` — **Komble's manifest**: every repo package, AUR package,
and AppImage Komble manages on this machine. This is the restore loop: a
fresh install that pulls your synced `ewe.conf` can offer to reinstall all
of it. Komble maintains this section; nothing else touches it.

### `[plugins]` — shell plugins, first-party and from a git URL

```toml
[plugins]
enabled = ["acme.weather"]

[plugins.sources]
"acme.weather" = "https://github.com/acme/ewe-weather.git"
"ewe.clipboard" = "bundled"
```

Written by `ewe-plugin` (through `ewe-conf`, like everything else). `enabled`
is the list of plugin ids the shell instantiates at startup; `sources` is the
installed set — every plugin `ewe-plugin add` fetched, on or off, until
`remove` forgets it — so on a fresh machine `ewe-plugin restore` can clone
them back (`"local"` marks one that came from a plain directory and cannot be). The
plugins themselves live in `~/.config/ewe/plugins/<id>/`, outside the payload —
they are code, not configuration, and never sync. Toggling a plugin restarts
the shell and rewrites `generated/plugin-keybinds.lua` from the enabled
plugins' manifest keybinds; nothing else is regenerated.

`"bundled"` marks a first-party plugin copied out of the ewe payload
(`ewe-plugin install`, Komble → Plugins, Welcome, or an upgrader's one-time
migration). `removed = ["ewe.clipboard"]` lists the bundled ones you took
away with `ewe-plugin remove`, so a later ewe update does not bring them
back (`ewe-plugin install <id>` or `seed --restore <id>` clears the entry).

A source URL never keeps a credential: `https://user:token@host/…` is
written as `https://host/…` (an `ssh://` URL keeps its user and loses the
password), on every write — the file goes to the account. The clone on this
computer keeps its own remote; another computer has to be given the
credential again. The same holds for a colour scheme's `source`.

After a restore from the account the file lists another computer's plugins.
`ewe-plugin restore --bundled` copies the first-party ones back out of the
payload (the desktop's restore and the installer's plugins step do this for
you), on or off as the file says. It never clones: git-sourced plugins wait
for `ewe-plugin restore` or Komble → Plugins. A first-party plugin whose
declared packages are not installed is left out too and reported under
`needs` — Komble's Install puts the packages in first. `ewe-plugin list
--json` names the first-party ones still absent as `missingBundled`
(`missing` is the git-sourced ones).

### `[plugins.widgets]` and `[plugins.settings]`

Per plugin, keyed by id (quoted — ids carry a dot). `widgets."acme.clock" =
{x, y, output, layer, visible, pin_level, locked}` is where a desktop
widget sits and how it behaves: `layer` is `"desktop"` (under the windows),
`"top"` (pinned above them) or `"overlay"` (pinned above everything,
fullscreen too); `pin_level` (`"top"` | `"overlay"`) is where pinning puts
it, remembered while unpinned; `locked` (bool) stops dragging.
`settings."acme.clock" = {key = value}` are the values of the options the
plugin declared — e.g. the Mail plugin's new-mail notifications are its
`notify` (`ewe-plugin set ewe.mail notify false`). `ewe-plugin place` / `set`
write them and the shell re-reads live (`qs ipc call plugins reload`);
dragging a widget, its pin and arrange mode write the same keys.

### `[system]` — what this machine is

Read by the installer and ewe-os tooling only; the desktop never reads it.
`gaming` (Steam + multilib + lib32 drivers) and `development` (dev CLI
stack) record which install profiles this machine carries. Flags only ever
raise on import — a box with Steam installed is a gaming box, whatever the
file said.

`[system.power] limits` = `"auto"` | `"off"` — the person's saved choice;
unset = no opinion, and the machine's own default stands (decided by the
system side: on for a new install, off for one that updated to this
feature; `ewe-power status` reports the mode in effect). Quiet laptop power
(`ewe-power`, docs/POWER-LIMITS.md): on auto an
Intel laptop's sustained power follows the power profile (Power saver 0.7 ×
the processor's base power, Balanced the base power, Performance the
firmware's own). A write hands off to `ewe-power sync`, which makes the
system side follow through the polkit-allowed `ewe-power-set@auto|off`
unit; a full apply never does. Like all of `[system]`, never synced.

### `[sync]`

`provider` (`"nextcloud"` | `"google"`) · `server` · `user` · `folder`
(default `ewe`) · `enabled` (bool, the auto-sync switch) · `browser` (bool,
default true: this computer's browser syncs with the account — the Electron
ewe Browser did until 0.57.1; Web has no account sync yet) — this
machine's own. Identity only, so a restored machine knows where its backup
lives. `[[sync.folders]]` (`remote`, `local`, `mode` two-way | upload |
download, `trigger` change | interval | login, `interval`, `exclude`,
`hidden`) are Sync's folder pairs, **shared** by every machine; each
machine keeps its own local path override and pause in Sync's state. The app password (or
the Google refresh token) lives in the keyring behind `ewe-cloud` /
`ewe-auth`, never in this file.

### `[[accounts.mail]]` — mail accounts

One record per IMAP/SMTP mailbox, any number of them. Sync's Mail page
(through `ewe-mail login` / `logout`) is the only writer; Mail and the
`ewe.mail` plugin read it with `ewe-mail accounts`. A single
`[accounts.mail]` table, as ewe wrote before Mail, still reads as a list of
one and becomes a list at the next write.

```toml
[[accounts.mail]]
email = "me@example.org"        # the account id is "imap:" + this, lowercase
name = "Me Myself"              # the From name (may be "")
host = "imap.example.org"       # incoming
port = 993
starttls = false
user = "me@example.org"
smtp_host = "smtp.example.org"  # outgoing
smtp_port = 465
smtp_security = "tls"           # tls (implicit) | starttls
smtp_user = "me@example.org"    # omitted = user
```

Passwords are never here: the keyring holds them (`service ewe-mail host
<host> user <user>`; a separate SMTP password under the SMTP host and user).
Gmail is not an account here — it is the Google sign-in in Sync.
`accounts` is a store-only domain: writing it applies nothing.

### `[mail]` — Mail's settings

`remote_images` (`"ask"` | `"always"`, default `ask`) — whether HTML mail may
load pictures from the web · `mark_read` (`"open"` | `"manual"`, default
`open`) · `[mail.signatures]` — the signature text per sender address
(`"me@example.org" = "—\nMe"`). Nothing secret. Store-only, like `accounts`:
a mail setting never rebuilds the theme.

## SSH & VPN — the `[network]` domain

"My SSH hosts and VPN setup are part of my machine — why don't they restore
too?" They do, with a firm line through the middle:

**Config syncs. Credentials never do.**

- `[[network.ssh.hosts]]` carries your `~/.ssh/config` *host definitions* —
  aliases, hostnames, users, ports, per-host options (an `IdentityFile` line
  is a path, not a key). `import` adopts every single-name host; every push
  re-adopts, so hand edits ride along. On restore, `apply` writes them into
  a marker-bounded **managed block** at the end of `~/.ssh/config` — your
  own lines are never touched, and hosts you already define yourself are
  skipped (first match wins in ssh config). What travels is **data, never
  code**: a host name is one plain word (no pattern, no space, no leading
  `-`), a value is one line, and options that run something or pull in
  more config — `ProxyCommand`, `LocalCommand`, `PermitLocalCommand`,
  `RemoteCommand`, `KnownHostsCommand`, `PKCS11Provider`,
  `SecurityKeyProvider`, `Match`, `Include` — are never adopted, stored or
  written (your own lines keep them on the computer where you wrote them).
  A synced file is the account's, so a value arriving from another
  computer must never become a command here. The keys are not here: with
  **Safe** they live in the safe (synced through the account), a host
  points at one with `IdentityFile ~/.ssh/ewe-safe/key-<tag>.pub` (a
  public key file Safe writes on every computer), and Safe's agent
  signs — so the aliases just work again, keys included. Without Safe,
  keys are yours to bring. Safe's own two lines sit at the **top** of the
  file (`Include ~/.ssh/ewe-safe/config`, its agent for every host); ewe-conf
  never touches them, and Safe changes hosts only through ewe-conf.
- `[[network.vpn]]` carries NetworkManager VPN *profile definitions* — name,
  type, service, and the non-secret `vpn.data` property string (OpenVPN's
  remote/port, L2TP/IPsec's gateway/user/ipsec-enabled; the `*-flags`
  entries that say where THIS machine stores a secret are dropped). On
  restore, missing profiles are recreated as skeletons; the first connect
  from the Control Center or Settings → Network opens an inline credentials
  form (username, password, and the IPsec pre-shared key for L2TP) and
  stores them in the profile — the toggle just works from then on.
  WireGuard is recorded by name only — its peer config holds key material,
  so re-importing your `.conf` is the honest path there.
- Deletions go through `ewe-conf unset` (adoption is a union — removing a
  host locally doesn't remove it from the file, because it may belong to
  another machine).

Why not sync the secrets too, encrypted? Because the synced file then
becomes a vault, and a vault needs key management, passphrase UX, rotation,
and a threat model — a different product. Dedicated secret managers do this
well; `ewe.conf` stays a document you can `cat`, diff, and email to yourself
without a second thought. That is rule 3, and it is load-bearing.

## Editing by hand

Entirely supported, with the caveats above:

```sh
$EDITOR "$(ewe-conf path)"    # edit
ewe-conf apply                # make it real
```

A syntax error fails `apply` loudly and changes nothing — the generated
files are only replaced by a successful run. If the file and reality ever
disagree (a fresh machine, a repair), `ewe-conf import` rebuilds the
document from the live system.

## desktop.browser — Helium (only while installed)

ewe's browser is Web, which reads `theme-tokens.json` (colours,
radius, fonts, motion) itself and has no key here. This key only matters on a
machine that still has Helium, the browser ewe shipped before.

| key | default | meaning |
|---|---|---|
| `desktop.browser.layout` | `"vertical"` | Helium tab layout: `"vertical"` (ewe's default) or `"horizontal"`. Applied by `helium-theme.sh` (run by every theme change) the next time the browser starts while closed; the browser chrome itself always follows `desktop.theme` (the derived surface ladder + accent). |

