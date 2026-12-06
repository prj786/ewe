# RFC-014 — libewe: ewe's own toolkit, on iced

**Status:** ACCEPTED 2026-12-05 · PUBLIC at github.com/prj786/libewe, GPL-3.0-or-later · (owner: "now i want you to work on toolkit like
libewe which will be based on iced rust framework … follow [System76's]
steps. but everything must be ewe specific. we need everything that toolkit
can do. so will rebuild apps on it. later."). Phase 0 (the foundation) and
Phase 1 (every app-side component, focus, motion, desktop integration) are
BUILT and merged in `libewe` (local, not pushed yet; 187 tests). A review
pass is running. No app is ported yet.
**Repos touched:** a new repo `libewe` (two crates and a gallery). Nothing
in `ewe` changes until an app is ported; this RFC and the vault are the only
edits there.
**Number:** 013 is ewe Web. This is 014.

---

## 1. The problem

ewe has nine windowed apps of its own — Settings, Komble, Sync, Safe, Mail,
Mobile and Files/Player/Viewer — and each one is a Tauri app: a Rust core
behind a WebKitGTK web view, with Svelte or Solid on top. That served us
well, but it costs us every day:

- **Memory and start-up.** Each app is a web engine. The resource-diet wave
  (2026-11-08) and the apps' start-up work (2026-11-23) fought WebKit's
  floor, not our code.
- **One look, copied nine times.** `design/tokens.css` and
  `design/components.css` are copied into every repo and kept in step by
  `check-tokens.sh`; each app wraps them in its own components.
- **Web-view quirks** that are not ours to fix: the dialog blink
  (Komble 0.20.1), the picker that opened under the window (RFC-011's
  `tauri-plugin-dialog` switch), focus and keyboard behaviour that is the
  browser's, not the design system's.
- **Two frameworks** (Svelte in Settings/Komble/Sync/Safe/Mail/Mobile, Solid
  in ewe-apps) for one design system.

The shell (Quickshell/QML) and the plugins stay as they are — layer-shell
surfaces live in the shell (house rule 3). This is about the **windows**.

## 2. What System76 did (libcosmic), and what we take from it

COSMIC hit the same wall and built **libcosmic** on **iced** (Rust, Elm-style:
state → `view` → messages → `update`). Its shape, read from the source on
2026-12-05 (master 93eb5d71):

| libcosmic | what it is | libewe's version |
|---|---|---|
| a fork of iced (`pop-os/iced`, 292 commits ahead, 790 behind upstream) | layer-shell, accessibility, drag-and-drop, COSMIC protocols | **upstream iced 0.14** from crates.io — we need none of the fork's reasons (§3) |
| `cosmic-theme` | palette → Container/Component tokens, light/dark, accent | **`ewe-tokens`**: the token file `ewe-theme` already writes for the shell |
| `cosmic-config` | versioned RON files per key + a watcher; D-Bus settings daemon | **`ewe-desktop::conf`**: read `ewe.conf`, write only through `ewe-conf` (rule 1), watch it |
| `cosmic::Application` + `Core` | header bar, nav bar, context drawer, dialogs, single instance | **`ewe::app::App` + `Core`**: app shell, single instance, live theme, `--version` JSON |
| `cosmic::widget::*` (~60 widgets) | settings sections, segmented button, toggler, dropdown, popover, menu bar, toaster, calendar … | **`ewe::widget::*`**: one module per card of ewe's design system v3 (~55) |
| `cosmic::dialog` (ashpd), `desktop`, `process`, i18n (fluent) | portals, desktop entries, launching, translations | **`ewe-desktop`** + glue: portal (→ ewe-portal, RFC-011), entries, mime, notifications, i18n |
| `cosmic::applet` | panel applets as Wayland clients | **none** — our panel is the QML shell and its plugins |

## 3. The decision: our own toolkit on upstream iced, not a libcosmic dependency

- **libcosmic is not on crates.io** and has no usable version tags; apps
  depend on its git master. A minimal app pulled 659 crates, **55 of them
  from 12 git repositories** (a forked winit, window_clipboard, accesskit …),
  needs Rust 1.93, and builds two zbus majors.
- **Its iced is a fork 790 commits behind upstream.** We would inherit its
  merge schedule.
- **Its theme and config are COSMIC's**: `~/.config/cosmic`, the
  cosmic-settings-daemon, Open Sans, COSMIC-only Wayland protocols. ewe
  already has one source of looks (`theme-tokens.json`) and one config file
  (`ewe.conf`); a second would break the house rules.
- **The fork's reasons don't apply to us.** Layer-shell stays in the QML
  shell; accessibility is the one real loss (§8).
- Upstream iced 0.14 (2025-12-07, MIT, Rust 1.88) has what an app needs:
  wgpu with a tiny-skia software fallback, IME, multi-window, an animation
  API, `table`/`grid`/`float`/`pin`/`sensor`, and **`iced_test`**, a
  headless simulator that renders to PNG — our screenshot loop needs no
  compositor.

We follow libcosmic's **steps** (theme crate, config crate, app trait with a
Core, a widget set mapped to a design system, desktop integration) and keep
everything **ewe-specific**.

## 4. How it is built

```
libewe/
  crates/ewe-tokens/   the v3 tokens, typed; reads + watches theme-tokens.json   (no UI toolkit)
  crates/ewe-desktop/  ewe.conf (read; writes via ewe-conf), app state, XDG,       (no UI toolkit)
                       desktop entries, mime, portal, notifications, i18n
  crates/libewe/       lib `ewe`: theme, font, icon, typography, widget/*, app, focus, motion
  examples/gallery/    ewe-gallery (every component, a real app) + ewe-shot (headless PNGs)
```

### 4.1 The look comes from the same file as the shell's

`ewe-theme` already derives every token — scheme, accent, look presets,
Text size, Increase contrast, Reduce motion — into
`~/.config/quickshell/theme-tokens.json`. `ewe-tokens` reads that file into
typed structs (`t.color.surface_raised`, `t.size.control_md`,
`t.typography.styles.body`, `t.motion.base()`), falling back key by key to
**Ewe Dark / Ewe Light generated by the real `ewe-theme`**
(`tools/gen-defaults.sh`), and watches the directory (atomic renames;
inotify access events dropped — the ewe-app-core lesson). A libewe window
repaints within ~200 ms of a change, like the shell. Nothing is copied into
app repos any more.

### 4.2 Roles, not values

`ewe::Theme` implements every iced widget's `Catalog` with **ewe classes**:
`Button::{Primary, Secondary, Ghost, Danger, Icon{..}, Nav{..}, Row{..},
MenuItem{..}, Segment{..}, Tab{..}, Card, Link{..}, Tag{..}}`,
`Container::{Window, Pane, List, Card, Menu, Popover, Dialog, Tooltip, Toast,
Scrim, Alert(Tone), Badge{..}, Kbd, Tile{..}, Disc(Tone), …}`,
`Text::{Primary, Secondary, Muted, Accent, Tone(..)}`, `TextField`,
`Progress`, `Divider`, `Svg` … every value from the tokens. A component asks
for a role; the theme decides. Sizes are read from the tokens when the view
is built, so Text size and Density reach every control.

### 4.3 Fonts and icons

Geist and Geist Mono are embedded as static instances cut from the design
system's variable fonts (iced's font database cannot read WOFF2), Lucide is
the shell's own `Lucide.ttf` with a name table generated from it (old and
new Lucide names both resolve). cosmic-text maps "sans-serif" to Open Sans,
so the runtime sets Geist as the default face explicitly. Georgian, Arabic,
Hebrew and CJK fall back to the system's Noto faces.

### 4.4 The runtime (`ewe::app::run::<App>()`)

- `--version` → `{"ok":true,"name","product","version","toolkit"}`, exit 0.
- **One instance per app:** the first launch owns `org.ewe.<id>` on the
  session bus and serves `org.ewe.App1.Activate(argv, cwd)` at `/org/ewe/App`;
  a second launch hands over its arguments and exits; the app gets them in
  `App::activate` (open these files, show this page) and is raised.
- The Wayland app id = the binary name = `StartupWMClass` (window rules,
  the dock, `Globals.entryForClass`).
- No client decorations: Hyprland answers "server side" and draws borders,
  no title bar — the app draws its own header (`header_bar`), as the cards
  say.
- The live theme subscription; the window width for the compact rail
  (`Core::compact()` below 720px); Tab/Shift+Tab focus traversal (Phase 1).

### 4.5 The components

One module per card in `design/system/components/`. **All built on
2026-12-05** (Phase 0 by hand, Phase 1 by five parallel agents — Fable for
the focus layer, Opus for the rest — then merged and reviewed). Phase 0:
Button, Icon button (+ tooltip), List well, List row, Section header,
Side navigation, Header bar, Page, App shell, the type scale, icons. Phase 1: form controls (TextField, SearchField, Textarea, Select,
Combobox, NumberStepper, Switch, Checkbox, Radio, Slider, SegmentedControl,
ButtonGroup, ShortcutRecorder, AccentPicker), display (Badge, Tag, Kbd,
Divider, InlineAlert, Card, EmptyState, Link, KeyValue, Avatar, Breadcrumb,
Spinner, ProgressBar, ProgressRing, Meter, Skeleton, StepIndicator,
Accordion, Tabs, Table), overlays (Menu, MenuButton, ContextMenu, Popover,
rich Tooltip, Dialog + modal, Sheet, Toast + Toaster, Calendar, date and
time pickers, FileDropZone — real anchored iced overlays that flip and
clamp, escape scrollables, and block what is under a modal), keyboard focus (rings, Tab, arrows, Enter/Space) and text
ellipsis — iced 0.14 has neither — and motion (a frame clock that only ticks
while something animates; OutCubic/InOutCubic; Reduce motion = no motion).
Shell-only cards (Bar, Dock, Lock, OSD, Overview, Quick settings …) are not
libewe's.

### 4.6 Desktop integration (house rules kept)

- `ewe.conf` is read directly (TOML) and **written only through
  `ewe-conf set`** (rule 1). What must not sync (window size, last page)
  goes to `$XDG_STATE_HOME/<app>/` as app state. Secrets go to the keyring,
  never either file (rule 2).
- Open/Save/Open with go through the XDG portal, which ewe routes to
  `ewe-portal` and the shell's own picker (RFC-011): **no libewe app draws a
  file dialog.**
- Notifications over `org.freedesktop.Notifications`; desktop entries and
  default apps read from the one `mimeapps.list`; recent files in
  `recently-used.xbel`; panics written to the journal.

## 5. Contracts this adds

| contract | value | who relies on it |
|---|---|---|
| single-instance bus name | `org.ewe.<app id, '-' → '_'>`, object `/org/ewe/App`, `org.ewe.App1.Activate(as argv, s cwd)` | second launches; later the shell could open a page through it |
| `--version` JSON | ewe-app-core's shape + `"toolkit": "libewe <ver>"` | Komble, ewe-diag |
| `LIBEWE_SCHEME=ewe-dark\|ewe-light` | pins a built-in scheme and stops the watch | screenshots, tests |
| app id | the binary name (`ewe-settings`, `ewe-files-app` …), unchanged from today | Hyprland rules, the dock, `.desktop` files |

Unchanged: `theme-tokens.json` (read only), `ewe.conf` and `ewe-conf`, the
portal path, every IPC verb.

## 6. Phases

| phase | what | check |
|---|---|---|
| **0 — foundation** (BUILT 2026-12-05) | tokens crate, Theme + every Catalog, fonts, icons, type scale, Button/IconButton/List/SideNav/HeaderBar/Page/AppShell, runtime, gallery, `ewe-shot` | 16 tests; the gallery in Ewe Dark and Light matches the cards |
| **1 — every component** (BUILT 2026-12-05; review pass running) | §4.5's list, focus + ellipsis, motion, desktop integration | each card's states in both schemes (shots), keyboard-only walk of the gallery, `iced_test` tests |
| **1b — complete before porting** (BUILT 2026-12-05: 342 tests, 32 golden shots, `cargo ewe new` end to end) | the app-side cards still missing (AppCard, media player + cover, install wizard, settings page, scheme card, wallpaper picker, look presets, accessibility modes, Wi-Fi picker, Bluetooth pairing, date-time picker), the capabilities real apps need (virtual lists/grids, multiple windows, window state, a shortcut map, scroll-into-view, images and app icons, split view, toolbar, tree, icon grid, drag and drop, about page), and the developer kit (`cargo ewe new`, examples, `ewe::test`, golden screenshots in CI, the guide, packaging templates) | gallery + tests per item; a new app generated by the tool builds, runs and passes its own CI |
| **2 — on a real desktop** (started 2026-12-05: §7) | run the gallery nested and on the dev box: idle RAM, start-up time, wgpu vs tiny-skia, fractional scale, a hidden-workspace Vulkan stall check, theme change live | numbers recorded in §7; owner looks at it |
| **3 — the first app** | port **ewe Sync** first: smallest Svelte app, an App shell with a rail, no web content | feature parity list signed off; RAM/start-up before vs after |
| **4 — the rest, one by one** | Settings, Komble, Safe, Mobile, then Files/Viewer; Mail and Player last (§8) | per app, same as 3 |
| **5 — clean-up** | when no Tauri app is left: drop the tokens.css copies and `check-tokens.sh`'s app half | — |

## 7. What it costs (measured 2026-12-05, this box)

- A clean debug build of iced 0.14: ~1 m 50 s, ~2.9 GB `target/`; an
  incremental rebuild of libewe + the gallery: ~40 s.
- Embedded fonts: 1.9 MB (Geist ×7, Geist Mono ×4, Lucide). The release
  gallery binary: 21 MB, stripped.
- **On a real Wayland window** (the gallery, release build, in the nested
  Hyprland harness, wgpu on Intel Vulkan): the window maps **0.18–0.22 s**
  after launch; **24 MB anonymous memory, 86 MB PSS** (the rest is the GPU
  driver's shared libraries); idle CPU ~0 after drawing.
- For comparison, **Komble** (Tauri) running on the same box: **340 MB PSS**
  across its three processes (komble 52 MB, WebKitNetworkProcess 14 MB,
  WebKitWebProcess 274 MB).
- Verified live: the app id (`ewe-gallery`), the compact rail below 720px,
  one instance (a second launch hands over `--page=` and exits), and a
  theme change (Dark → Light by atomic rename) repainting in under 2 s.
  The first single-instance try failed: **zbus's default name flags include
  `AllowReplacement | ReplaceExisting`**, so each launch stole the name;
  libewe now clears both.

## 8. Risks and what cannot move (yet)

- **Screen readers.** Upstream iced 0.14 has no accessibility tree (the
  accesskit pull requests #3111/#1849 are open); libcosmic's fork has one.
  Our web views have one today. Until upstream lands it, a libewe app is
  keyboard-complete but silent to Orca. We track upstream; we do not fork.
- **iced 0.15** is coming (vello-cpu replaces tiny-skia, wgpu 30, new
  popover/transition widgets). One migration, done in libewe for every app.
- **Web content.** Mail's HTML message bodies need an HTML engine; Player's
  video and Viewer's PDFs need a media/PDF backend (WebKit does both today).
  Candidates: GStreamer for video (`iced_video_player`), pdfium or mupdf for
  PDFs, and Mail may keep a web view for the message body only. Those apps
  move last, after a spike each.
- **Hidden-workspace stalls.** A Vulkan FIFO present can block while a
  window sits on a hidden Hyprland workspace (reported for GLFW, not seen
  for iced yet). `ICED_PRESENT_MODE=mailbox` is the escape hatch; Phase 2
  checks.

## 9. Open questions (for the owner)

1. **Licence — DECIDED 2026-12-05:** GPL-3.0-or-later (owner: "use gpl. it
   must be opensource").
2. **The repo — DECIDED 2026-12-05:** public from day one,
   `github.com/prj786/libewe` (open source, like ewe Web).
3. **The first app.** ewe Sync (proposed) — after the toolkit is complete
   (owner: "before we start make sure we have everything for good well
   developed build tool. like components and staff"): Phase 1b below.

## 10. Research notes

- iced 0.14.0 (2025-12-07); iced_winit 0.14.1, iced_widget 0.14.2 point
  releases; master is 0.15.0-dev.
- libcosmic master 93eb5d71 (2026-12-03): crates `cosmic-config`,
  `cosmic-theme`, `cosmic-launch`; the iced submodule is pop-os/iced, wgpu 28,
  cosmic-text 0.19, accesskit 0.22 fork.
- Layer-shell on upstream iced exists (`iced_exwlshell` 0.21.4) — not needed.
- Hyprland 0.57's xdg-decoration always answers `MODE_SERVER_SIDE`.

## 11. What Phase 1 decided on the way (for the record)

- **Keyboard focus is libewe's own layer** (`ewe::focus`): a `focusable`
  wrapper that speaks iced's focus operations, a `scope` the runtime wraps
  every view in (Tab/Shift+Tab/Escape run synchronously in the widget tree,
  so `iced_test` can test them), and `group`s for arrow keys. Rings only for
  keyboard focus.
- **Text ellipsis** is a widget that measures with the renderer's paragraph
  and cuts on a grapheme boundary (Georgian, CJK, emoji safe).
- **Motion** (`ewe::motion`): a `Tween` on the token durations/easings and
  self-animating canvases that ask for frames only while visible and moving;
  Reduce motion stops what the cards say stops (shimmer) and slows what they
  say slows (spinners).
- **Translations are Fluent** (`ewe::tr!`), catalogues embedded with an
  override folder `<data dir>/ewe/i18n/<lang>/<domain>.ftl`; libewe's own
  strings ship in English and a Georgian draft (needs a native read). The
  display language is the machine's locale, never `ewe.conf` (as the shell).
- **Portals over zbus directly** (no `ashpd`: it would pull `url` + ICU).
- **App state** (window size, last page) in `$XDG_STATE_HOME/<app id>/`;
  what you want back after a restore goes in `ewe.conf` (through `ewe-conf`).
- New dependencies: `jiff` (dates), `unicode-segmentation`, `toml`,
  `fluent-bundle`, `roxmltree`, `percent-encoding`, `futures-lite`.

## 12. What Phase 1b added (2026-12-05)

- **Runtime core** (Fable): virtual list and grid (100 000 rows: layout
  66 ms, a jump 1.7 ms), the selection model (Ctrl/Shift/Ctrl+A in one
  place), keyboard focus scrolls into view, several windows per app on
  iced's daemon with remembered sizes, an app shortcut map (Super keys are
  the desktop's).
- **The app-side cards**: App card, Media player + Cover, Install wizard,
  Settings page + revert countdown, Scheme card, Wallpaper picker, Look
  presets, Accessibility modes, Wi-Fi picker, Bluetooth pairing,
  Date-time picker; month, weekday and key names translated.
- **Content**: image + freedesktop thumbnails (64 MB cache, 4 decoders), app
  icons, split view, toolbar with overflow, tree, icon grid, drag and drop
  inside an app, About, status pages, Markdown.
- **The developer kit**: `cargo ewe new | check | shot | lint` (a generated
  app builds, tests, lints the tokens and screenshots itself), `ewe::test`,
  golden screenshot hashes in CI, `examples/hello` + `examples/notes`,
  `docs/GUIDE.md` with a Tauri porting checklist.
- **Fixed on the way**: iced 0.14.2 drops zero-size spacers (rows were 26px,
  not 32); desktop tasks ran when built instead of when run; the motion
  table was divided by the speed twice, and Reduce motion zeroed fades —
  durations are now read as written and movement goes through
  `Motion::travel`.

## 13. The first app: ewe Files (2026-12-06)

ewe Files (`ewe-files-app`, in `prj786/ewe-apps`) is the first ewe app rebuilt
on libewe, released as ewe-apps 0.8.0-beta: the same design, binary, flags,
`FileManager1` name and files on disk as the Tauri 0.7.0, with the Rust back
end kept as `ewe-files-core`. Measured back to back on one machine (release,
headless cage): a painted folder in 250 ms instead of 872 ms, 28 MB PSS
instead of 316 MB, 60 fps while scrolling 10 000 entries. The plan, the
architecture and every measurement are in `ewe-apps/docs/FILES-LIBEWE.md`.

What the port added to libewe: `transfer` (Wayland drag and drop in and out
and the files clipboard, on a worker that joins the app's `wl_display` —
winit 0.30 has no Wayland data device), `menu_at` (a menu opened by the app
at the pointer), `bounded` (min/max sizes), borderless fields, `vector_icon`
(Lucide as paths with a stroke and a fill), `Images::state`, a stretching
`virtual_grid`, and `third_party/iced_tiny_skia`: iced's software renderer
with its shadow damage fixed, which apps patch in until iced ships it.

Learned on the way: the software renderer (tiny-skia) is the right default
for a window of text, icons and thumbnails — 134 ms to the first painted
folder and 29 MB, against 332 ms and 69 MB for wgpu on the Intel GPU — but it
wants `opt-level = 3`, and
video through it costs about half a core at 1080p (a GStreamer `waylandsink`
subsurface is the way out, for ewe Player too).
