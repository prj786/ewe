# Dock — an ewe plugin

`ewe.dock` — first-party, shipped inside the ewe payload, not installed on a
fresh machine (ewe 0.25: plugins are opt-in). Upgraders who had the dock keep it:
`ewe-plugin migrate` installs it unless `[desktop.dock] enabled = false`.

A small, centred dock at the bottom of the main screen (or of every screen,
or of none — see *Which screens*), or — with ewe's merged bar — the left
half of one full-width taskbar (see *In the merged bar*):

    [ apps ] [ overview ] [ komble ] [ music ] [ places ] … | [ 1: ▢ ▢ ] [ 2: empty ] | [▣] [▣] [ ◔ ]

- **the sheep** — the pinned-apps popup: your pinned apps, or type to search
  every installed app; click to launch (middle-click for a fresh instance),
  the pin badge pins and unpins (`ewe-conf apps.pinned`, synced).
- **layers** — the window Overview.
- **store** — Komble (the shell's quick installer when Komble is missing).
- **dock items** other plugins declare (`dock-item` in their manifest: Music,
  Places, …), in their manifest order; a click opens their popup above the
  button, and the button lights while it is open.
- **workspace boxes** — one per workspace with windows plus the current one;
  click a tile to focus that window, click the box to switch. With several
  displays (1.3.0, ewe 0.35) they are numbered 1, 2, 3 … on every display
  (`Shell.workspaceNumber`); separate workspaces show the focused display's
  own, shared workspaces one box per number across every display. A
  window tile sits the same distance inside its box above, below and at
  the box's ends (1.8.0): the tiles follow the dock's cell, not the text
  size — at 130 % they had grown to almost fill the box's height while
  the ends kept their old gap.
- **minimized windows** (1.2.1, as in macOS's dock) — one tile per window
  Super+Z minimized (`special:minimized`, bound in ewe's hyprland.lua),
  oldest first and the newest at the right end: the window's picture with
  the app's icon on its corner. Click one to bring it back to the workspace
  you are on. The picture is one captured frame, shrunk to the tile and
  kept as a small image — the capture itself is dropped at once. They
  replaced the Pen: windows left in `special:pen` count as minimized.
  (1.2.0 had a Minimized box with a thumbnail panel instead.) Only the
  dock on screen captures the picture (1.3.1): the other displays' docks
  are hidden windows, where a grab has no scene and the capture was a GPU
  copy for nothing.
  **The picture is taken before the window goes (1.8.0).** Hyprland
  captures no window on a hidden special workspace, so a tile made after
  the move showed the app's icon on black. Super+Z now goes to the dock
  first (ewe's hyprland.lua dispatches the global shortcut
  `ewe.dock:minimize`): the dock claims the window
  (`ewe_minimize_claim(<address>)` in the compositor's Lua), takes its
  picture while it is still on screen, then moves it to
  `special:minimized`. When nobody claims it within a moment (no dock,
  the shell down), hyprland.lua moves it itself. The tile menu's Minimize
  takes the same path. No picture within a quarter second → the window
  goes anyway and its tile keeps the app's icon.
- **Downloads** (1.2.0) — Web's downloads: a progress ring round
  the glyph while one runs; a click lists the running ones and the day's
  finished ones (open the file, show it in its folder, Clear; a running one
  brings Web forward). Shown only while there is something to list. It
  reads the browser's own record through a file watch — no polling, no
  process: `$XDG_CONFIG_HOME/ewe-web/downloads.json` (1.7.0). Until 1.7.2 it
  read the Electron ewe Browser's `$XDG_CONFIG_HOME/ewe-browser/downloads.json`
  too; ewe 0.57.1 retired that browser, and its record, left in the home
  folder, would have shown old rows. "Clear" is a local mark in
  `~/.local/state/ewe/dock-downloads.json`, never ewe.conf.
- **Icons in the scheme's colours** (1.9.0, ewe 0.58) — the buttons are
  drawn, not line glyphs: the sheep on a tile, Overview, Komble's shop, a
  folder for Places and one for Downloads, and whatever icon a plugin's
  button has. ewe's `ewe-icons` paints them, and every app's icon, in the
  colours of the scheme and the accent; another scheme repaints the dock
  while it runs. The dock asks `Shell.themedIcon(<name or plugin id>)`: no
  answer (an older shell, no `papirus-icon-theme`, a plugin ewe has no
  drawing for) and the line glyph stands in, as before. Window icons are one
  step larger (20 / 24 / 32px), and the focused window has a lit ground with
  an accent bar under its icon: on the solid accent tile it had, a folder in
  the accent could not be seen.
- **Icons that answer the pointer** (1.11.0, ewe 0.60) — something in the
  icon moves while the pointer is on it and goes back when it leaves: the
  logo's windows part and the sheep tilts its head, Overview's windows trade
  places, a sheet comes out of Places, Komble's arrow drops. The window tiles
  do the same (Files' drawer opens, Mail's letter rises, Settings' spanner
  turns, Safe's key, the cat of kitty …). The icon never grows. The layers come
  from the shell (`Shell.iconParts`), drawn by `LiveIcon.qml`; an app without
  any, an older ewe, or Reduce motion: the plain icon, still.
- **App icons** (1.7.1) — the pinned-apps popup asks the shell for an
  app's icon (`Shell.appIconPath`, ewe 0.55), so an app installed while the
  shell runs shows its own icon, not a generic one: Qt reads the icon
  theme's cache once per process and never sees a newer icon. On an older
  shell it falls back to `Quickshell.iconPath` as before.

## Which screens (1.5.0)

The `display` setting — **Show the dock on**, three buttons in Komble:

- **Primary** (the default, and how it always was) — the whole dock on the
  main screen only. With several displays its workspace boxes are the ones
  of the display you are working on, and it lists every minimized window.
- **All** — the whole dock on the main screen, and a small dock on every
  other screen: the plugin buttons (Phone, Music, Places… — since 1.5.1;
  their popups open on the screen you clicked), that screen's own workspace
  boxes (with their windows) and the windows minimized from that screen —
  no sheep, Overview, Komble or Downloads. Each dock then shows its
  own screen's workspaces, and a click on a minimized window brings it back
  to that dock's screen. A window minimized on a screen that has since been
  unplugged shows on the main screen's dock.
- **None** — no dock on any screen. Nothing keeps space for it at the
  bottom, so windows and popups use the whole height. The app launcher
  (Super+D) is the shell's and stays; the dock's pinned-apps popup still
  opens with `qs ipc call launcher toggle`.

The main screen is the one ewe calls primary (`Shell.primaryScreenName`:
your display profile's primary, else the first screen).

All screens share one `special:minimized` workspace in Hyprland, so it
cannot say which screen a window was minimized from; the dock remembers it.
With **All** that record is kept in
`~/.local/state/ewe/plugins/ewe.dock/minimized.json` (this machine only,
never ewe.conf, never synced; good for the current session only), so a
shell restart keeps every minimized window on its own screen's dock.

It slides out of view while the Overview is open and comes back when the
cards have gone; with auto-hide on it ducks when the current workspace has a
tiled or fullscreen window and returns when the pointer reaches the bottom
edge, while any dock popup is open, and for a moment after the pointer leaves.

## In the merged bar (1.6.0, ewe 0.52)

Settings → Layout → Top bar → **Bar and dock: Merged**
(`[desktop.bar] layout = "merged"`) makes the shell's bar ONE full-width bar
at the bottom of every screen, like a Windows taskbar. The dock then lives
inside it: the same buttons, in the same order, on the bar's left — the bar's
status row and clock stay on its right.

    [ apps ] [ overview ] [ komble ] [ music ] … | [ 1: ▢ ▢ ] [ 2: empty ] | [▣] [ ◔ ]        ⋯ tray · updates · US | ⚡ 🔊 Sat 28 Nov 17:50

- It is one surface: the dock parents its buttons into the slot the bar
  gives each screen (`Shell.barSlot(screen)`) and keeps its own window
  unmapped — no second layer over the bar.
- The cells take the bar's size, not **Icon size**: the small cell (40px,
  a 48px bar), or the normal one (48px, a 56px bar) when the bar's icons
  are large. **Auto-hide** waits for the separate layout too — the bar is
  always there.
- **Show the dock on** still decides which screens' bars carry it; a bar
  without it keeps the workspace chip and the focused app.
- Popups (the apps popup, Music, Places, Downloads, a tile's menu) open
  above the bar. The bar publishes the bottom inset itself (`"ewe.bar"`),
  so the dock publishes 0.
- Hide the bar (Super+Shift+B) and the dock is back on its own until the
  bar shows again. A shell without the API (before 0.52) never merges.

## Install

Komble → Plugins → Dock, or

    ewe-plugin install ewe.dock
    ewe-plugin remove ewe.dock          # gone until you install it again

## Settings

Its own, since 1.1.0 — Komble → Plugins → Dock → Options, or

    ewe-plugin set ewe.dock autohide true
    ewe-plugin set ewe.dock icon_size small      # small · normal · large
    ewe-plugin set ewe.dock display all          # primary · all · none

stored in ewe.conf `[plugins.settings]."ewe.dock"`. Until one is set, the old
`[desktop.dock]` value stands (the settings' `legacy` keys), so an upgrade
changes nobody's dock; `display` is new in 1.5.0 and starts at `primary`,
which is the old behaviour. Turning the dock off is the plugin's own switch in
Komble (`ewe-plugin disable ewe.dock`); Settings no longer has a Dock section.

## What it tells the shell

`Shell.setBottomInset("ewe.dock", px, reserved)` — the strip the dock takes
from the bottom of the screen (dock + `windowGap`), reserved as an exclusive
zone when auto-hide is off (on every screen that has a dock). Toasts, the OSD
and every popup that opens above the dock read `Shell.bottomInset`; it is 0
with `display` = none and again the moment this plugin is removed, so nothing
leaves a gap without a dock.

## IPC

    qs ipc call launcher toggle|show|hide            # the pinned-apps popup (legacy target, kept)
    qs ipc call ewe.dock launcher|showLauncher|hideLauncher|isLauncherOpen

Global shortcut (1.8.0): `ewe.dock:minimize` — minimize the focused window
with its picture. ewe's hyprland.lua binds Super+Z to it and waits for the
dock's claim (`ewe_minimize_claim`), so keep both names.

Layer namespaces: `quickshell:dock` (the dock), `quickshell:launcher` (the
popup), `quickshell:downloads` (the Downloads panel) — the Hyprland layer rules and the Glass blur rule match them by name.

## Development

    ewe-plugin dev . --first-party       # link it in, replacing the bundled copy
    ./test.sh                            # manifest validation + a Rule 8 sweep

Plugin API 3 (`docs/PLUGINS.md` in the ewe repo). MIT.
