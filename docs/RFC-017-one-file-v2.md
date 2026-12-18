# RFC-017 — ewe.conf v2: one file for everything, synced like a Mac

**Status:** DIRECTION ACCEPTED 2026-12-18 (owner: "i want single file
managing everything … so everything the system has might be controlled from
there. i want mac level synchronization", then, to the direction below and
its write-up: "yes lets do that and release"). **Phase 0 released** in ewe
0.57.3-beta (the sync record, §6). Phases 1–6 are not started; each is a
release of its own and starts on the owner's word.
**Builds on:** RFC-001 (the machine as one file), RFC-005 (the account is
your Nextcloud), RFC-008 (Safe), RFC-016 §6 (one implementation of
`ewe-conf`, in Rust; the file stays TOML).
**Research:** 2026-12-18. Five reviews — the format, what the shell and ewe
Settings keep outside the file, what the apps keep, how the tool behaves when
things go wrong, how Apple, Microsoft, Google and VS Code sync — plus checks
on the owner's desktop. §10 says which findings were checked by hand.

---

## 1. What we want

Sign in on a computer and it becomes yours. Change something on one computer
and it is on the others. Reinstall a computer and it comes back as it was.
One file says all of it.

| a person does | what happens | today |
|---|---|---|
| signs in on a new computer | the look, the keys, the apps, the passwords, the Wi-Fi and the wallpaper arrive | the look and some settings arrive; apps are offered, not installed; no passwords, no Wi-Fi; the wallpaper is a path to a file that is not there |
| changes a setting | the other computers have it within a minute | yes, when sync runs — it stopped without a word for three days on the owner's desktop (§2) |
| adds a window rule on the laptop and another on the desktop | both rules are on both | one of the two is lost: a list is merged as one value |
| reinstalls this computer | it comes back with its own displays, apps and plugins | those are kept only on the computer, so they are gone |
| types a wrong key or a broken line into the file | the desktop keeps running and says what is wrong | every command fails, and the shell reads that as "offline" |

Not wanted: another format, a sync server of ewe's own, several config
files, or code in the file.

## 2. Where we stand (measured 2026-12-18, ewe 0.57.2-beta)

The file is `~/.config/ewe/ewe.conf`: TOML, `schema = 1`, 564 lines on
the owner's desktop, about 41 % of them the list of installed apps.

**What works, and stays.** One writer under a lock, with atomic writes. The
desktop reads generated files, so a bad write never takes it down. Secrets
are stripped from the file. The server itself guards a save (`If-Match`).
A save this computer made is recognised by its bytes. A computer that never
synced is refused until the person chooses. The merge is a real three-way
merge against the last copy both sides agreed on. The tests run in a
sandbox. In the review's sandbox, `ewe-conf apply` rebuilt all 14 generated
files from the file alone.

**What does not.**

1. **Sync stopped, and nothing said so.** Fixed in 0.57.3 (§6, Phase 0).
   `sync.log` held 298 refusals in a row; no surface showed one.
2. **A list is merged as one value.** Two computers that each add a window
   rule, a pin or an SSH host: one addition is lost.
3. **A conflict is decided by clocks.** The file's modified time is compared
   with the other computer's clock, for the whole file. The manual says no
   clocks take part.
4. **The shipped tool has no schema.** A key with a typo is saved. A value
   of the wrong type is saved and then breaks `apply`. A string in
   `desktop.layout.gaps_in` was written as it was into `user.lua`, which
   Hyprland runs. `set apps.pinned.0 x` replaced the list with a table.
5. **A syntax error stops everything.** Every verb exits 1 with a traceback
   (the house rule is JSON and exit 0). There is no last good copy.
6. **The writer rewrites the whole file.** Comments and the way a value was
   written are lost on the next `set`.
7. **`schema` is never read.** No tool checks or migrates it.
8. **Two settings are stored and not applied.** `desktop.power.saver` and
   `low_power`: no `generated/hypridle.conf` exists, so the shipped
   timeline (dim 280 s, lock 300 s, sleep 900 s) runs whatever the file says.
9. **A sync or restore started by the shell skips the theme step**
   (`--no-hooks`). GTK, Qt and the terminal keep the old look.
10. **Restore takes the whole file**, with the other computer's own values:
    its app list, its plugins, its `[system]`.
11. **What stays on a computer is a hand-kept list** (`LOCAL_ONLY`), once
    in Python and once in Rust.
12. **Cost.** One slider release in ewe Settings starts about seven
    processes and two syncs; a `set` takes 0.15–0.7 s.

**What is not in the file.**

| missing | where it lives today |
|---|---|
| the apps to reinstall | `apps.installed` is kept per computer and never leaves it; Komble offers the pacman and AppImage apps, never installs them by itself; eep's cards are in no list |
| which plugins are on | per computer, never leaves it |
| default apps | `~/.config/mimeapps.list` |
| Wi-Fi networks | NetworkManager, with their passwords |
| your name and picture | the system account and `~/.face` |
| the built-in keys | `hyprland.lua` in the payload; `desktop.keybinds` only adds commands, and nothing edits it |
| language, formats, time zone | the system's locale |
| the wallpaper itself | a path; the picture stays where it was chosen |
| ewe Files, ewe Viewer, ewe Player, Komble preferences | each app's own state file |
| ewe Web's bookmarks and history | the profile; nothing syncs it |
| mail and Wi-Fi passwords, Shaun's memory | the keyring and local files |
| the terminal's shell, kitty and Zed overrides, autostart entries | files of their own |

ewe Settings' code says in four places that a value "travels in the sync
bundle". No such bundle exists.

**The replacement tool exists and is not shipped.** `libewe/crates/ewe-conf`
(about 7,300 lines of Rust, RFC-016 Phase 1c) has the schema as data, a
JSON Schema export, and a list merge that goes item by item. `/usr/bin/ewe-conf`
is still the Python program.

## 3. The format: TOML stays, one file stays

RFC-016 §6.2 decided it and this research agrees.

| format | verdict |
|---|---|
| **TOML** | stays. Typed, no indentation rules, edited by hand without surprises, comment-keeping writers exist in Rust (`toml_edit`) and Python (`tomlkit`), editors complete it from a JSON Schema |
| YAML | worse: it guesses types (`no` becomes false), indentation carries meaning, and there is no solid comment-keeping writer in Rust |
| JSON with comments | the only serious alternative (the VS Code model); worse to write by hand, and nothing here needs it |
| KDL | pleasant to read; weak schemas and tooling |
| Lua, Nix, CUE, Pkl, Dhall | code, or a language of its own. The file is data, never code |

Two rules go with it:

- **One file.** No `conf.d`, no include. The merge already works key by
  key, so splitting buys nothing and costs the one place to look.
- **Plain TOML 1.0.** Nothing a 1.0 parser cannot read.

What changes is the writer and the schema (§5.1), not the format.

## 4. What "Mac-level" means

Apple's own list of what iCloud syncs is short: the Keychain (passwords,
Wi-Fi networks, the settings of your accounts), Safari, Focus, files, and
each app's own data. The Dock, the wallpaper, keyboard shortcuts and display
arrangements are not on it. A Mac feels like yours on day one because of
three things:

1. **an encrypted keychain** that carries every secret;
2. **each app syncing its own data**;
3. **Migration Assistant**, which copies one Mac onto another.

| from | what ewe takes |
|---|---|
| Apple | secrets travel end-to-end encrypted, never in a settings file; a new computer can be made a copy of an old one |
| Windows Backup | the list of apps and pins comes back; you pick which computer to restore from |
| ChromeOS | every setting says in its definition whether it syncs; language, keyboard and accessibility arrive before anything else |
| VS Code Settings Sync | a three-way merge per key against the last synced copy; settings marked "this computer" never leave; edits are made in the text, so comments survive; conflicts are settled quietly and logged |

ewe can do more than a Mac here, because the desktop is one file: the Dock,
the keys, the look and the window rules follow you too.

## 5. The design

The same file, `schema = 2`.

### 5.1 One schema, one program

- **The Rust `ewe-conf` ships** (RFC-016 §6.1): a library the apps link and
  the same command for everything else.
- **The schema is data.** Every key has a type, a default, a scope (§5.2),
  how its lists merge, and one line of description. It is published as a
  JSON Schema, so an editor completes and checks the file.
- **Every write is checked.** A wrong type or an unknown key is refused with
  a sentence that names the key. A key the tool does not know but finds in
  the file is kept and reported by `ewe-conf check`, so a newer computer's
  key survives a visit to an older one.
- **Edits are made in the text.** A `set` changes one line. Comments and
  the order of the file survive.
- **Nothing reaches a generated file unescaped.** A value is written through
  its type, never pasted.

### 5.2 Every key says where it lives

| scope | meaning | examples |
|---|---|---|
| `account` | follows you to every computer | the look, the Dock, keys, window rules, SSH hosts, the folders you sync |
| `device` | belongs to one computer, is kept in the account, applies only there | its apps, its plugins, its displays, its mice and touchpads, where games open |
| `local` | never leaves the computer | whether this computer syncs, sharing this computer (`[remote]`) |

The scope is part of the schema. `LOCAL_ONLY` goes: one list, in one place,
read by the merge and by restore.

### 5.3 Each computer has its section

```toml
schema = 2

[desktop.theme]
scheme = "ewe-dark"

[apps]
pinned = ["ewe-web.desktop", "ewe-files-app.desktop"]

[device."3f9a1c0b5d2e7a48"]                # the id sync already stamps a save with
name = "desk"

[device."3f9a1c0b5d2e7a48".apps.installed]
packages = [{ package = "blender", source = "repo" }]

[device."3f9a1c0b5d2e7a48".desktop.displays]
lastKey = "DP-1+eDP-1"
```

- **Callers do not change.** `ewe-conf get apps.installed` answers this
  computer's value; `set` writes it into this computer's section.
- **A reinstall brings the computer back.** Its section is in the account.
- **A new computer can start as a copy.** "Set up like desk" copies that
  section and installs its apps.
- **Two computers never trade these values.** Each writes only its own
  section, so they cannot conflict.

The cost is a longer file: every computer's app list is in it. A computer not
seen for a year is offered for removal in ewe Sync.

### 5.4 Everything has a key and something that applies it

| new | what it holds | scope |
|---|---|---|
| `[apps.defaults]` | the app for links, mail, images, video, PDFs, folders | account |
| `[desktop.keybinds]` | every key, the built-in ones as defaults a person can change, with an editor in ewe Settings | account |
| `[account]` | your name, your picture (an asset, §5.5) | account |
| `[desktop.language]`, `[system.locale]` | the language you read; formats and time zone | open question 2 |
| `[apps.settings."<app id>"]` | what ewe Files, ewe Viewer, ewe Player and Komble remember that is a preference (not a window size) | account |
| `[[network.wifi]]` | the networks you joined, by name; the password is in Safe | account |
| `apps.cards` | eep's apps, so they come back | device |
| `[terminal]` | bash or zsh, and the overrides kitty reads | account |

Keys that are stored and not applied get their generator
(`desktop.power.saver`, `low_power`), and the tests hold it: **a key with
no test that proves it applies is not in the schema.**

### 5.5 Three things the file points at and never holds

**Secrets go through Safe.** Rule 2 stands: no secret is ever in the file.
The file names an entry, Safe holds it, and Safe already syncs an encrypted
vault through the account.

```toml
[[network.wifi]]
ssid = "home"
secret = "safe:wifi/home"
```

On a computer without Safe set up, the name arrives and the password is
asked for once, as today. This is the Keychain model, and it answers the
parked "sync the Wi-Fi password" idea without breaking the rule.

**Pictures go to the account as files.** A wallpaper or an avatar is stored
once under its hash (`ewe/assets/<sha256>.jpg`), and the file says
`default = "asset:<sha256>"`. Each computer keeps a local copy. A path still
works for a picture that should stay on one computer.

**App data goes in its own files in the account.** Bookmarks, history and
Shaun's memory are too big and change too often for a settings file. The
file lists them under `[data]`, so restore knows what to fetch and can say
how far it is. ewe Web's sync is a project of its own; this RFC only gives it
the place.

### 5.6 How two computers agree

- **Lists merge by item.** A list of things with names (window rules, pins,
  SSH hosts, VPNs, schemes, folders, keys) is merged by that name: two
  additions both stay, a removal on one side removes it on the other.
- **The newer edit of a key wins, per key.** Each change is stamped when it
  is made, and the stamps travel beside the file (in `ewe.conf.meta.json`,
  which already exists), not in it. The file's modified time stops deciding
  anything. A computer with a wrong clock can lose a tie on one key; it can
  no longer lose the whole file.
- **Conflicts are settled quietly and written down.** The log says which key,
  which two values, and which won. ewe Sync can show it.
- **History.** The account keeps the last 30 saves. "Go back to yesterday" is
  one button in ewe Sync.

### 5.7 When something is wrong

- **A last good copy.** Every successful `apply` keeps the file it applied.
  A file that cannot be read does not stop the desktop: it runs on the last
  good copy, and one notification names the line.
- **JSON and exit 0, always** (rule 5), a broken file included.
- **Sync says when it is not working.** Three refusals in a row, or a day
  without a successful sync while signed in, show in ewe Sync and on the
  bar's glyph. The 298 silent refusals of December cannot happen again.

### 5.8 Bringing a computer back

The first sign-in on a computer asks one question:

- **Restore from** *desk* (saved 2 hours ago) — pick the computer;
- **Start fresh** and keep the account's settings that follow you;
- **Keep this computer's** settings and join them to the account.

Then, in this order, with a line of progress for each:

1. language, keyboard, accessibility, Wi-Fi — so the rest can be read, typed
   and downloaded;
2. the look and the desktop, applied in full (the theme step included);
3. apps: one list to confirm, then installed (pacman, AppImages, eep cards);
4. passwords, through Safe;
5. app data.

## 6. Phases

Each is a release that stands on its own.

| phase | what | state |
|---|---|---|
| 0 | **The sync record.** A save whose ETag never came back no longer ends syncing; a stuck computer heals itself | **released**, ewe 0.57.3-beta |
| 1 | **The Rust `ewe-conf` ships**, held to the Python tool's tests: the schema checked at every write, text edits, the last good copy, JSON and exit 0, the JSON Schema; lists merge by item; a file with a newer `schema` is refused, not mangled | not started |
| 2 | **Scopes and `[device]` sections** (`schema = 2`); apps, plugins and eep's cards come back on restore | not started |
| 3 | **Secrets through Safe; pictures as assets** (wallpaper, avatar, Wi-Fi) | not started |
| 4 | **The missing keys**: default apps, the keys and their editor, identity, app preferences, the terminal; the two unapplied power settings | not started |
| 5 | **Stamps per key, the conflict log, history** | not started |
| 6 | **Restore** in ewe Sync and the installer: pick a computer, priorities, progress | not started |

Phase 1 comes first because every later phase is a schema change, and the
tool that ships today cannot check one.

## 7. Moving from v1 to v2

- **A v1 tool must refuse a v2 file before any v2 file exists.** Today
  `schema` is not read, so an old computer would rewrite a new file and drop
  what it does not know. Phase 1 ships the refusal; Phase 2 ships the first
  v2 file one release later.
- **The move is made by the tool**, once, with the v1 file kept beside it.
  `apps.installed` and the other per-computer values move into this
  computer's section.
- **Public names stay** (rule 4): every `get`/`set` path that works today
  keeps working.

## 8. What this keeps, and what it reopens

Kept: `ewe-conf` is the only writer (rule 1). No secret in the file (rule
2). Tools print JSON and exit 0 (rule 5). Only ewe Sync has a sync button
(rule 6). Generated files are never edited (rule 9).

Reopened, each for the owner:

- **"Wi-Fi password sync — dropped"** (Parked and Rejected Ideas). The reason
  stands; §5.5 meets it another way.
- **"Language lives in two places."** §5.4 asks whether the language should
  follow you.
- **`hypridle.conf` and `monitors.lua` are written by the shell.** They
  stay generated; Phase 4 moves the power timeline's generator behind the
  file.

## 9. Open questions for the owner

1. **Every computer's section in the one file** (recommended: one file, one
   place to look), or a file per computer in the account?
2. **Does the language follow you?** Recommended: the language you read
   follows you; formats and the time zone belong to the computer.
3. **Secrets need Safe.** Without Safe set up, passwords stay on the computer
   as today. Is that the right default, or should sign-in set Safe up?
4. **Apps on restore:** installed after one confirmation of the list
   (recommended), or without asking?
5. **History:** 30 saves (recommended)?

## 10. Evidence

Checked by hand on 2026-12-18:

- The stuck sync: `sync.json` with an empty `id`, 298 `remote-exists`
  lines in `sync.log`, `sync-status` answering `remote-exists` beside
  `remote_is_this_machine: true`; the server's header names arrive in lower
  case; reproduced in `tests/ewe-conf-sync-test.sh` (15–19) and
  `tests/ewe-conf-merge-test.sh` (8e), which fail on 0.57.2.
- Lists merge as one value: `merge3` in `bin/ewe-conf` treats every
  non-table value as a whole.
- The clock rule: `_sync_once` compares `os.path.getmtime` of the file
  with the remote's `modifiedTime`.
- `--no-hooks`: `Cloud.qml` runs `sync --no-hooks` and
  `pull && apply --no-hooks`.
- No `generated/hypridle.conf`; the shipped `hypridle.conf` holds
  280 / 300 / 900 s.
- "travels in the sync bundle": four comments in ewe Settings'
  `settings-core/src/backend.rs`.
- ewe Web has no sync: `docs/FEATURES.md` says "once sync is built for this
  browser", and its code names no WebDAV or Nextcloud.
- `/usr/bin/ewe-conf` is the Python program; `libewe/crates/ewe-conf`
  exists with `KEYS`, `LOCAL_ONLY`, `LIST_KEYS` and `json_schema()`.

From the reviews, not re-run by hand: the sandbox `apply` of 14 generated
files; the wrong-type and injection cases of §2 item 4; the syntax-error
behaviour; the process and timing counts; the per-app state files.
