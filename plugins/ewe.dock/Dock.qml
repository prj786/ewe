import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs

// ewe.dock — the dock, as a plugin (ewe 0.25, plugin API 3). A small,
// centred bottom dock on the main screen:
//   [ apps ] [ overview ] [ komble ] [ plugin dock items … ] | [ workspace boxes … ] | [ minimized windows … ] [ downloads ]
// The sheep opens the pinned-apps popup (PinnedApps.qml, IPC `launcher`),
// the layers glyph opens the window Overview, the store glyph brings Komble
// forward; every other plugin with a `dock-item` (Music, Places, …) gets a
// button here that runs its action with this button as the anchor. Each
// workspace box shows its windows as little app tiles (click a tile to
// focus that window, click the box to switch to that workspace).
// After them: the minimized windows (1.2.1) — one tile per window Super+Z
// sent to special:minimized, its picture with the app's icon on the corner,
// the newest at the right end; a click brings it back (macOS's dock) — and
// Downloads (1.2.0) — Web's downloads, with a progress ring while
// one runs and the day's list on a click (Downloads.qml). Both show only
// when there is something in them. The Pen (special:pen) is gone: what was
// left in it counts as minimized.
//
// Which displays have one (1.5.0, setting `display`): `primary` (the
// default, as before) — the whole dock on the main screen; `all` — the
// whole dock on the main screen and, on every other display, a reduced one:
// the plugin items (1.5.1: Phone, Music, Places… — the display you work on
// needs them as much as the main one; each popup opens on the display it
// was clicked on), that display's own workspace boxes and the windows
// minimized from it — no sheep, Overview, Komble or Downloads;
// `none` — no dock anywhere, and the bottom inset withdrawn.
//
// Its settings are its own (manifest `settings`, Komble → Plugins → Dock →
// Options; ewe.conf [plugins.settings]."ewe.dock"): `autohide`,
// `icon_size` and `display`. Until they are set, ewe-plugin hands over the old
// [desktop.dock] values (the settings' `legacy` keys), so nobody's dock
// changed when Settings → Layout → Dock went away. On/off is the plugin's
// own switch in Komble. Shell.dockPrefs is only the fallback for a shell
// that hands no settings.
//
// The merged bar (1.6.0, ewe 0.52 — `desktop.bar.layout = merged`): the
// shell's bar sits at the bottom, full width, like a Windows taskbar, and
// hands each screen a slot (Shell.barSlot). This dock then parents its
// buttons into that slot — sheep, Overview, Komble, the plugin items, the
// workspace boxes, the minimized windows, Downloads — and shows no window
// of its own; its cells take the bar's size (Shell.barMergedSize), its
// popups open above the bar, auto-hide and icon size wait for the split
// layout, and its inset is the bar's. `display` still says which screens'
// bars carry it. On a shell without the API, or with the bar hidden, it is
// the floating dock as before.
//
// What the shell gives it: its settings, Shell.pinnedApps / Shell.setPinned,
// Shell.overviewOpen, Shell.activeCount, the dock-item registry
// (Shell.dockItems) and Theme's dock roles and sizes (Theme.dockCellFor).
//
// What it gives the shell: Shell.setBottomInset("ewe.dock", px, reserved) —
// the strip it takes from the bottom of every screen (dock + windowGap), and
// 0 again when this plugin is removed; Toast, OSD, AnchoredPopup and the
// other bottom panels read it.
// Rule 8: every colour, size and duration is a Theme token.
Scope {
    id: root
    property string pluginId: "ewe.dock"
    // injected by the host (PluginHost.inject / reload): {autohide, icon_size, display}
    property var settings: ({})
    // injected too: ~/.local/state/ewe/plugins/ewe.dock (made on first ask) —
    // where the minimized windows' displays are kept for `display` all
    property string stateDir: ""

    // ── prefs: the plugin's settings; Shell.dockPrefs / Globals before them ─
    readonly property var prefs: ("dockPrefs" in Shell && Shell.dockPrefs)
                                 ? Shell.dockPrefs
                                 : ({ autohide: Globals.dockAutohide === true,
                                      iconSize: Globals.dockIconSize || "normal" })
    readonly property bool enabled: true      // off = the plugin switched off in Komble
    readonly property bool autohide: (root.settings && typeof root.settings.autohide === "boolean")
                                     ? root.settings.autohide : root.prefs.autohide === true
    // the merged bar (1.6.0): the shell's bar is the taskbar and hosts us
    readonly property bool mergeable: ("barMerged" in Shell) && typeof Shell.barSlot === "function"
    readonly property bool merged: root.mergeable && Shell.barMerged === true
    // merged, the cells follow the bar ("small", "normal" with large bar icons)
    readonly property string iconSize: root.merged ? String(Shell.barMergedSize || "small")
                                     : String((root.settings && root.settings.icon_size) || root.prefs.iconSize || "normal")
    // where the dock shows (1.5.0): "primary" (default) · "all" · "none" —
    // anything else reads as the default, so nothing migrates
    readonly property string showOn: {
        var v = String((root.settings && root.settings.display) || "primary")
        return (v === "all" || v === "none") ? v : "primary"
    }
    // a dock on some display at all: `none` withdraws the inset too
    readonly property bool shown: root.enabled && root.showOn !== "none"

    // Icon size (Dock card, "Sizes"): the cell is the button/box edge —
    // small 40 · normal 48 · large 64 — the generator's `dock` block, which
    // Text size leaves alone.
    readonly property bool small: root.iconSize === "small"
    readonly property bool large: root.iconSize === "large"
    readonly property int cell: (typeof Theme.dockCellFor === "function") ? Theme.dockCellFor(root.iconSize)
                              : root.small ? Theme.controlXl : root.large ? Theme.icon4xl : Theme.control2xl
    // the container: spaceS of padding above and below the cells, windowGap
    // above the screen edge — the clearance is everything it takes
    readonly property int dockH: root.cell + 2 * Theme.spaceS
    readonly property int clearance: root.dockH + Theme.windowGap

    // ── the published inset (Shell.bottomInset): the strip plus windowGap
    //    while a dock shows, 0 when off or `display` is none — and whether
    //    the strip is a layer-shell exclusive zone (autohide off), which
    //    bottom-anchored surfaces read as Shell.bottomReserved. Withdrawn
    //    when this plugin goes. ─────────────────────────────────────────────
    // merged into the bar: the bar's strip is the inset, it publishes it
    readonly property int publishedInset: (root.shown && !root.merged) ? root.clearance : 0
    readonly property bool publishedReserved: root.shown && !root.autohide && !root.merged
    function publishInset() { Shell.setBottomInset(root.pluginId, root.publishedInset, root.publishedReserved) }
    onPublishedInsetChanged: root.publishInset()
    onPublishedReservedChanged: root.publishInset()
    Component.onCompleted: { root.publishInset(); root.minWins = root.minWinsNow; root.mergeHomes() }
    Component.onDestruction: Shell.setBottomInset(root.pluginId, 0, false)

    // ── the pinned-apps popup (PinnedApps.qml) ─────────────────────────────
    property bool launcherOpen: false
    property real launcherAnchorX: 200        // screen-local x of the sheep button (the popup centres on it)
    function toggleLauncher(btn) {
        if (btn) root.launcherAnchorX = btn.mapToItem(null, btn.width / 2, 0).x
        root.closeStoreFallback()
        if (!root.launcherOpen) Shell.closePopups(root.pluginId)   // one plugin popup at a time
        root.launcherOpen = !root.launcherOpen
    }
    // opening one dock panel closes the others: Shell.closePopups (every
    // AnchoredPopup and Places call it when they open) — and, belt and
    // braces, another plugin's popup reporting itself open through
    // Shell.setActive; the in-shell store fallback through its flag
    Connections {
        target: Shell
        function onPopupsClosing(exceptId) { if (exceptId !== root.pluginId) root.launcherOpen = false }
        function onActiveCountChanged() { if (Shell.activeCount > 0) root.launcherOpen = false }
        function onAboutToSleep() { root.launcherOpen = false }
        function onLockedChanged() { if (Shell.locked) root.launcherOpen = false }
    }
    onStoreOpenStateChanged: if (root.storeOpenState) root.launcherOpen = false

    // pinned apps: Shell.pinnedApps / Shell.setPinned (API 3.1), else Globals'
    // pinnedApps / togglePin — the implementation (ewe-conf apps.pinned) stays
    // in the shell either way
    readonly property var pinnedApps: ("pinnedApps" in Shell) ? (Shell.pinnedApps || []) : (Globals.pinnedApps || [])
    function isPinned(id) { return (root.pinnedApps || []).indexOf(id) >= 0 }
    function setPinned(id, on) {
        if (typeof Shell.setPinned === "function") Shell.setPinned(id, !!on)
        else if (root.isPinned(id) !== !!on) Globals.togglePin(id)
    }

    // ── IPC: the new target, and the legacy `launcher` alias (manifest
    //    ipcAliases) that keybinds and scripts already call ─────────────────
    IpcHandler {
        target: "ewe.dock"
        function launcher(): void { root.toggleLauncher(null) }
        function showLauncher(): void { root.launcherOpen = true }
        function hideLauncher(): void { root.launcherOpen = false }
        function isLauncherOpen(): bool { return root.launcherOpen }
    }
    IpcHandler {
        target: "launcher"
        function toggle(): void { root.toggleLauncher(null) }
        function show(): void { root.launcherOpen = true }
        function hide(): void { root.launcherOpen = false }
    }

    PinnedApps { host: root }

    // ── the Overview: Shell.overviewOpen says it is open; the slide follows
    //    the Overview's "cover" beat — out on the open frame (D8: one step,
    //    durBase), back a durFast beat after it closes, once the cards have
    //    gone (vault: Overview Takes the Screen). Shell.overviewCover, when
    //    the shell exposes it, is that same flag. ──────────────────────────
    property bool _cover: false
    readonly property bool cover: ("overviewCover" in Shell) ? (Shell.overviewCover === true) : root._cover
    Timer { id: coverBeat; interval: Math.max(1, Theme.durFast); onTriggered: if (!Shell.overviewOpen) root._cover = false }
    Connections {
        target: Shell
        function onOverviewOpenChanged() {
            if (Shell.overviewOpen) { coverBeat.stop(); root._cover = true }
            else coverBeat.restart()
        }
    }
    // in-shell: flip the flag (a `qs ipc call` spawn cost 50-70 ms per click)
    function toggleOverview() { Shell.toggleOverview() }

    // ── Komble: the software manager when installed; the shell's in-shell
    //    quick-installer panel is only the fallback, anchored on the button ─
    readonly property bool storeOpenState: ("storeOpen" in Globals) ? (Globals.storeOpen === true) : false
    function storeGo(btn) {
        if (Globals.kombleInstalled === false && ("storeOpen" in Globals)) {
            if (btn) Globals.storeAnchorX = btn.mapToItem(null, btn.width / 2, 0).x
            root.launcherOpen = false
            Globals.storeOpen = !Globals.storeOpen
            return
        }
        Shell.openStore()
    }
    function closeStoreFallback() { if ("storeOpen" in Globals && Globals.storeOpen) Globals.storeOpen = false }

    // ── the main screen: the shell's primary output (a shell concept —
    //    Wayland has none; Shell.primaryScreenName) ──────────────────────────
    readonly property string primaryName: String(Shell.primaryScreenName || "")

    // ── windows ─────────────────────────────────────────────────────────────
    function clsOf(t) { return (t && t.lastIpcObject && t.lastIpcObject.class) ? t.lastIpcObject.class : (t && t.wayland ? (t.wayland.appId || "") : "") }
    // the shell's one class → app answer (Komble AppImages, Steam games…);
    // the local lookup only on a shell older than 0.43
    function iconFor(t) {
        var c = root.clsOf(t)
        if ("iconForClass" in Shell) return Shell.iconForClass(c)
        var e = DesktopEntries.heuristicLookup(c)
        return Quickshell.iconPath(e && e.icon ? e.icon : c, "application-x-executable")
    }
    function goWorkspace(id) { Hyprland.dispatch("hl.dsp.focus({workspace=" + id + "})") }
    // Focus one window by ADDRESS, so Hyprland switches to its workspace; the
    // foreign-toplevel activate is only the fallback for a toplevel whose
    // IPC object has not arrived yet (the shell's own rule).
    function focusToplevel(t) {
        if (!t) return false
        var a = String(t.address || (t.lastIpcObject && t.lastIpcObject.address) || "")
        if (a === "") {
            if (t.wayland) { t.wayland.activate(); return true }
            return false
        }
        if (a.indexOf("0x") !== 0) a = "0x" + a   // Hyprland events sometimes omit the 0x
        Hyprland.dispatch('hl.dsp.focus({ window = "address:' + a + '" })')
        return true
    }

    function addrOf(t) {
        var a = String((t && (t.address || (t.lastIpcObject && t.lastIpcObject.address))) || "")
        if (a !== "" && a.indexOf("0x") !== 0) a = "0x" + a
        return a
    }
    function titleOf(t) { return (t && t.title) ? t.title : (root.clsOf(t) || "Window") }

    // ── a window tile's right-click menu (ContextMenu, Dock 1.4): the app's
    //    name, New window, Pin / Unpin, Move to workspace ▸ (this display's
    //    workspaces, a check on the window's own, then a new one), Minimize,
    //    and Close window last; a middle click on the tile closes the window ──
    ContextMenu { id: tileMenu; name: "dock-menu" }
    function entryOf(t) { var c = root.clsOf(t); return c ? DesktopEntries.heuristicLookup(c) : null }
    function dispatchWin(t, verb) { var a = root.addrOf(t); if (a !== "") Hyprland.dispatch(verb.replace("%a", a)) }
    function closeWin(t) { root.dispatchWin(t, 'hl.dsp.window.close({ window = "address:%a" })') }
    function putAwayNow(t) { root.dispatchWin(t, 'hl.dsp.window.move({ workspace = "special:minimized", window = "address:%a", follow = false })') }
    function moveWinTo(t, ws) { root.dispatchWin(t, 'hl.dsp.window.move({ workspace = ' + ws + ', window = "address:%a", follow = false })') }
    // a NEW workspace of this display: the number after the last one in use
    // in its block of ten, the lowest free once 10 is taken (the Overview's
    // rule). `list` and `block` are the workspaces of the dock the menu
    // opened from (each dock has its own display's since 1.5.0).
    function moveWinToNew(t, list, block) {
        var used = {}, last = 0
        for (var i = 0; i < list.length; i++) { var n = list[i].num; used[n] = true; last = Math.max(last, n) }
        var target = 0
        if (last < 10) target = last + 1
        else for (var k = 1; k <= 10; k++) if (!used[k]) { target = k; break }
        if (target === 0) { Shell.toast("Every workspace of this display is in use", "warning"); return }
        root.moveWinTo(t, block * 10 + target)
    }
    function tileMenu(t, list, block) {
        var e = root.entryOf(t), did = e ? String(e.id).replace(/\.desktop$/, "") + ".desktop" : ""
        var pinned = did !== "" && root.isPinned(did)
        var here = (t && t.workspace) ? t.workspace.id : -1, ws = []
        for (var i = 0; i < list.length; i++) (function (w) {
            ws.push({ label: "Workspace " + w.num, checked: w.id === here, action: function () { root.moveWinTo(t, w.id) } })
        })(list[i])
        ws.push({ separator: true })
        ws.push({ label: "New workspace", icon: Theme.icPlus, action: function () { root.moveWinToNew(t, list, block) } })
        return [
            { header: (e && e.name) ? e.name : (root.clsOf(t) || "Window") },
            { label: "New window", icon: Theme.icPlus, disabled: !e, action: function () { Globals.launchEntry(e, true) } },
            { label: pinned ? "Unpin from dock" : "Pin to dock", icon: pinned ? Theme.icPinOff : Theme.icPin,
              disabled: did === "", action: function () { root.setPinned(did, !pinned) } },
            { separator: true },
            { label: "Move to workspace", icon: Theme.icStack, submenu: ws },
            { label: "Minimize", icon: Theme.icMinimized, shortcut: "Super+Z", action: function () { root.minimizeWin(t) } },
            { separator: true },
            { label: "Close window", icon: Theme.icClose, danger: true, action: function () { root.closeWin(t) } }
        ]
    }

    // ── minimized: windows on special:minimized (Super+Z, hyprland.lua) —
    //    and the retired Pen's special:pen, so nothing left there is lost.
    //    Oldest first, the one minimized last at the end (macOS's order):
    //    the order is learnt from the move events while the shell runs. ──
    function isMinimizedWs(name) { return name === "special:minimized" || name === "special:pen" }
    property var minOrder: []                 // addresses, in the order they were minimized
    // The tiles' model changes only when the set or order does: a new array
    // on every window event would rebuild every tile (the Repeater has no
    // keys), so the fresh list replaces it only when its addresses differ.
    property var minWins: []
    onMinWinsNowChanged: {
        var a = root.minWinsNow, b = root.minWins, same = a.length === b.length
        for (var i = 0; same && i < a.length; i++) same = a[i] === b[i]
        if (!same) root.minWins = a
    }
    readonly property var minWinsNow: {
        var out = []
        var tls = Hyprland.toplevels ? Hyprland.toplevels.values : []
        for (var i = 0; i < tls.length; i++) {
            var t = tls[i]
            if (t.workspace && root.isMinimizedWs(String(t.workspace.name))) out.push(t)
        }
        var order = root.minOrder
        out.sort(function (a, b) { return order.indexOf(root.addrOf(a)) - order.indexOf(root.addrOf(b)) })
        return out
    }
    // back to the workspace the dock that was clicked stands for (the
    // focused one on the main dock in `primary`, else that display's own),
    // focused
    function restore(t, ws) {
        var a = root.addrOf(t)
        if (a === "") return
        if (!(ws >= 1)) ws = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1
        Hyprland.dispatch('hl.dsp.window.move({ workspace = ' + ws + ', window = "address:' + a + '", follow = false })')
        Hyprland.dispatch('hl.dsp.focus({ window = "address:' + a + '" })')
    }

    // ── which display a minimized window was put away from (1.5.0, for
    //    `display` = all: each dock lists its own display's). Hyprland can't
    //    say: special:minimized is ONE workspace living on one monitor, and
    //    a window moved there takes that monitor (`hyprctl clients` reports
    //    it, not the one the window left — seen in the nest). So the dock
    //    remembers every window's display while it sits on a normal
    //    workspace and keeps the last one while it is minimized. With `all`
    //    the minimized windows' records are kept in a local state file,
    //    minimized.json in the plugin's stateDir (~/.local/state/ewe/
    //    plugins/ewe.dock, never ewe.conf, never synced), for this
    //    compositor session only (addresses mean nothing in another), so a
    //    shell restart — a plugin install, an update — finds them again. A
    //    window with no record, and one whose display has gone, belongs to
    //    the main screen's dock. ───────────────────────────────────────────
    readonly property var homeNow: {
        var m = {}
        var tls = Hyprland.toplevels ? Hyprland.toplevels.values : []
        for (var i = 0; i < tls.length; i++) {
            var w = tls[i].workspace
            if (w && w.id >= 1 && w.monitor) m[root.addrOf(tls[i])] = String(w.monitor.name)
        }
        return m
    }
    property var homes: ({})                  // address -> display name
    property var savedHomes: ({})             // the state file's, this session's
    function mergeHomes() {
        var now = root.homeNow, old = root.homes, saved = root.savedHomes, live = {}, m = {}, changed = false
        var tls = Hyprland.toplevels ? Hyprland.toplevels.values : []
        for (var i = 0; i < tls.length; i++) live[root.addrOf(tls[i])] = true
        for (var k in old) { if (live[k]) m[k] = old[k]; else changed = true }   // closed: forgotten
        for (var s in saved) if (live[s] && m[s] === undefined) { m[s] = saved[s]; changed = true }
        for (var n in now) if (m[n] !== now[n]) { m[n] = now[n]; changed = true }
        if (changed) root.homes = m
    }
    onHomeNowChanged: root.mergeHomes()
    onSavedHomesChanged: root.mergeHomes()

    readonly property string session: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || ""
    property bool homesRead: false            // never write before the old file is read
    FileView {
        id: homesFile
        // empty until the host injects stateDir — no read, no write before
        path: root.stateDir !== "" ? root.stateDir + "/minimized.json" : ""
        printErrors: false
        onLoaded: {
            var o = null
            try { o = JSON.parse(homesFile.text()) } catch (e) { o = null }
            if (o && o.session === root.session && o.homes && typeof o.homes === "object") root.savedHomes = o.homes
            root.homesRead = true
        }
        onLoadFailed: root.homesRead = true
    }
    // what is written: the minimized windows' displays, only with `all`
    // (the one place they are used) and only when that set changes
    readonly property string homesText: {
        if (root.showOn !== "all" || root.session === "") return ""
        var o = {}
        for (var i = 0; i < root.minWins.length; i++) {
            var a = root.addrOf(root.minWins[i])
            if (root.homes[a]) o[a] = root.homes[a]
        }
        return JSON.stringify({ session: root.session, homes: o })
    }
    function saveHomes() { if (root.homesRead && root.homesText !== "") homesFile.setText(root.homesText + "\n") }
    onHomesTextChanged: root.saveHomes()
    onHomesReadChanged: root.saveHomes()
    function screenHere(name) {
        var ss = Quickshell.screens
        for (var i = 0; i < ss.length; i++) if (ss[i].name === name) return true
        return false
    }

    // One still picture per minimized window, taken as it arrives: the
    // capture is shrunk to the tile (grabToImage) and dropped at once, so
    // the dock holds no live capture and no window-sized buffer, and a
    // window that closes while minimized can never race a pending frame
    // (Hyprland 0.56 disconnects the whole shell — "invalid object N").
    // Keyed by address, so the picture survives the tiles being rebuilt;
    // forgotten when the window comes back, so the next minimize is fresh.
    // The picture's shape is kept with it: Hyprland tiles the hidden
    // workspace too, so a minimized window is resized as others join it.
    property var thumbs: ({})                 // address -> { grab: QQuickItemGrabResult, aspect }
    // windows already minimized when the shell starts just appear; the ones
    // minimized later grow in (a dimmed beat after start)
    property bool minArrivals: false
    Timer { interval: Math.max(1, Theme.durDim); running: true; onTriggered: root.minArrivals = true }
    // `fresh`: taken as the window was put away (minimizeWin) — its tile
    // still grows in, once
    function setThumb(a, g, aspect, fresh) { var m = Object.assign({}, root.thumbs); m[a] = { grab: g, aspect: aspect, fresh: !!fresh }; root.thumbs = m }
    onMinWinsChanged: {
        var here = {}, m = {}, dropped = false
        for (var i = 0; i < root.minWins.length; i++) here[root.addrOf(root.minWins[i])] = true
        if (here[root.arriving]) root.arriving = ""
        // the picture of a window on its way is kept until it arrives
        for (var k in root.thumbs) { if (here[k] || k === root.arriving) m[k] = root.thumbs[k]; else dropped = true }
        if (dropped) root.thumbs = m
    }

    // ── Minimize WITH its picture (1.8.0). Hyprland captures no window
    //    on the hidden special:minimized — the tile's own capture ended in
    //    "screencopy failure" and it showed the app's icon on black. So the
    //    picture is taken while the window is still on screen, and the
    //    window goes after it: Super+Z (hyprland.lua hands the key to
    //    ewe.dock:minimize) and the tile menu's Minimize both come here.
    //    The first dock on screen takes it (its `preShot`); with none on
    //    screen, or a window with no Wayland handle, the window goes at
    //    once. No picture within shotWait (not motion: a frame or two is
    //    the norm) → it goes anyway and its tile keeps the app's icon. ──
    property var putting: null                // { t, addr, dock } — the window being put away
    property string arriving: ""              // its address, until special:minimized lists it
    readonly property int shotWait: 250
    Timer { id: putTimer; interval: root.shotWait; onTriggered: root.putAway() }
    function minimizeWin(t) {
        var a = root.addrOf(t)
        if (a === "" || (t.workspace && root.isMinimizedWs(String(t.workspace.name)))) return
        if (root.putting) root.putAway()      // one at a time: the one before goes now
        var dock = null, ds = docks.instances
        for (var i = 0; i < ds.length; i++) if (ds[i].onScreen) { dock = ds[i]; break }
        if (!dock || !t.wayland) { root.putAwayNow(t); return }
        root.putting = { t: t, addr: a, dock: dock }
        putTimer.restart()
    }
    function putAway() {
        var p = root.putting
        putTimer.stop()
        root.putting = null
        if (!p) return
        root.arriving = p.addr
        root.putAwayNow(p.t)
    }
    // Super+Z: the compositor waits a moment for this claim, then puts the
    // window away itself (no dock, the shell down — hyprland.lua)
    GlobalShortcut {
        appid: "ewe.dock"; name: "minimize"
        description: "Minimize the focused window"
        onPressed: {
            var t = Hyprland.activeToplevel
            if (!t) return
            var a = root.addrOf(t).replace(/[^0-9a-fx]/gi, "")
            if (a !== "") Hyprland.dispatch('function() if ewe_minimize_claim then ewe_minimize_claim("' + a + '") end end')
            root.minimizeWin(t)
        }
    }
    Downloads { id: downloads }

    // ── workspaces on several displays (1.3.0, ewe 0.35): each display owns
    //    ten Hyprland ids (1–10, 11–20 …) and shows them as 1, 2, 3 …
    //    (Shell.workspaceNumber). Separate: the boxes are the FOCUSED
    //    display's own workspaces; shared: one box per number across every
    //    display. An older shell has neither — then every id is its own. ──
    readonly property bool wsKnowsDisplays: typeof Shell.workspaceNumber === "function"
    readonly property bool wsShared: root.wsKnowsDisplays && Shell.workspacesShared === true
    function wsNum(id) { return root.wsKnowsDisplays ? Shell.workspaceNumber(id) : id }
    function wsBlock(id) { return (root.wsKnowsDisplays && id >= 1) ? Math.floor((id - 1) / 10) : 0 }

    // the workspaces (id>0) of one display's block that have windows, plus
    // `fid`, the one that dock stands for — sorted by number, each with its
    // toplevels and the id a click goes to (in `block`, so in shared mode a
    // click switches that dock's own display). Each dock asks for its own
    // (1.5.0): the main dock in `primary` for the focused display's, as
    // before; every dock in `all` for its own display's.
    function wsListFor(fid) {
        var block = root.wsBlock(fid)
        var byNum = {}
        var tls = Hyprland.toplevels ? Hyprland.toplevels.values : []
        for (var i = 0; i < tls.length; i++) {
            var t = tls[i]
            var w = t.workspace ? t.workspace.id : -1
            if (w < 1) continue
            if (!root.wsShared && root.wsBlock(w) !== block) continue   // another display's
            var n = root.wsNum(w);
            (byNum[n] = byNum[n] || []).push(t)
        }
        if (fid > 0 && !byNum[root.wsNum(fid)]) byNum[root.wsNum(fid)] = []
        var nums = Object.keys(byNum).map(Number).sort(function (a, b) { return a - b })
        var out = []
        for (var k = 0; k < nums.length; k++)
            out.push({ id: root.wsKnowsDisplays ? block * 10 + nums[k] : nums[k], num: nums[k], wins: byNum[nums[k]] })
        return out
    }

    // Intelligent hide needs to know when floating/fullscreen state changes —
    // those live only in lastIpcObject, which Quickshell doesn't refetch on
    // its own for these events. Bump a revision so wsClaimed re-evaluates.
    property int claimRev: 0
    // Windows that want attention, by address — Hyprland's `urgent` event
    // (a token-less activation request, an X11 app's attention hint), gone
    // when the window is focused or closes. Quickshell 0.3.2 declares
    // HyprlandToplevel.urgent but never raises it (probed in the nest), so
    // the raw event is the source.
    property var urgentAddrs: ({})
    function setUrgent(addr, on) {
        var a = String(addr || ""); if (a === "") return
        if (a.indexOf("0x") !== 0) a = "0x" + a
        if (!!root.urgentAddrs[a] === on) return
        var m = Object.assign({}, root.urgentAddrs)
        if (on) m[a] = true; else delete m[a]
        root.urgentAddrs = m
    }
    function isUrgent(t) { return !!root.urgentAddrs[root.addrOf(t)] }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            var n = ev.name
            if (n === "urgent") root.setUrgent(ev.data, true)
            else if (n === "activewindowv2" || n === "closewindow") root.setUrgent(ev.data, false)
            if (n === "openwindow" || n === "closewindow" || n === "movewindow"
             || n === "changefloatingmode" || n === "fullscreen") {
                Hyprland.refreshToplevels()
                root.claimRev++
            }
            // movewindowv2 = ADDR,WORKSPACEID,WORKSPACENAME: learn the order
            // windows are minimized in (and forget the ones that come back)
            if (n === "movewindowv2") {
                var f = String(ev.data).split(",")
                var a = f[0].indexOf("0x") === 0 ? f[0] : "0x" + f[0]
                var keep = root.minOrder.filter(function (x) { return x !== a })
                if (root.isMinimizedWs(f.slice(2).join(","))) keep.push(a)
                root.minOrder = keep
            }
        }
    }

    // One window per screen, shown on the primary (`display` primary), on
    // every screen (all) or on none — NOT a single window with a screen:
    // binding. Rebinding screen mid-hotplug (the primary name going stale
    // while the output detaches) could resolve to null and destroy the
    // window for good; per-screen windows are created/destroyed by the
    // screen model itself, so the dock always lands on whatever remains.
    Variants {
        id: docks
        model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData
        screen: modelData
        // primary = the shell's primary flag; if no connected screen carries
        // that name (mid-hotplug, stale profile), fall back to the first screen
        readonly property bool isPrimary: {
            var ss = Quickshell.screens
            for (var i = 0; i < ss.length; i++)
                if (ss[i].name === root.primaryName) return win.modelData.name === root.primaryName
            return ss.length > 0 && win.modelData === ss[0]
        }
        // On the primary, or on every screen with `display` all, and only
        // while the dock is enabled — the dock is not a surface of the
        // Overview (the Overview owns the whole screen and the dock slides
        // out of view instead). A dock that is not the primary's is the
        // REDUCED one: this display's workspace boxes and the windows
        // minimized from it, nothing else.
        readonly property bool showHere: root.shown && (root.showOn === "all" || win.isPrimary)
        readonly property bool reduced: win.showHere && !win.isPrimary
        // the merged bar's slot on this screen (1.6.0): while there is one the
        // buttons live in the bar and this window stays unmapped
        readonly property Item slot: (root.merged && win.showHere) ? Shell.barSlot(win.modelData) : null
        readonly property bool mergedHere: win.slot !== null
        // the window our popups anchor to: the bar's while merged
        readonly property var hostWin: (win.mergedHere && win.slot.barWindow) ? win.slot.barWindow : win
        // on screen at all — here, or in the bar (captures need a scene)
        readonly property bool onScreen: win.mergedHere || win.visible
        // the ground the buttons sit on (a badge's ring takes it)
        readonly property color ground: win.mergedHere ? Theme.barGround : Theme.dockGround
        visible: win.showHere && !win.mergedHere
        color: "transparent"

        // the workspace this dock stands for: the focused one on the main
        // dock in `primary` (it serves every display, as since 1.3.0),
        // otherwise this display's own active workspace
        readonly property int curWs: {
            var f = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1
            if (root.showOn !== "all") return f
            return (win.hyMon && win.hyMon.activeWorkspace) ? win.hyMon.activeWorkspace.id : f
        }
        readonly property int wsBlockHere: root.wsBlock(win.curWs)
        readonly property var wsList: win.showHere ? root.wsListFor(win.curWs) : []

        // the minimized windows this dock lists: every one on the only dock
        // (`primary`); with `all`, the ones put away from this display — and
        // on the main screen's dock also those with no display left (or no
        // record, minimized before the shell started). A hidden dock lists
        // none, so it makes no tile and captures nothing. Replaced only when
        // the set or order changes (a new array rebuilds every tile).
        readonly property var minHereNow: {
            if (!win.showHere) return []
            if (root.showOn !== "all") return root.minWins
            var me = String(win.modelData.name), out = []
            for (var i = 0; i < root.minWins.length; i++) {
                var h = root.homes[root.addrOf(root.minWins[i])] || ""
                if (h === me || (win.isPrimary && !root.screenHere(h))) out.push(root.minWins[i])
            }
            return out
        }
        property var minHere: []
        onMinHereNowChanged: {
            var a = win.minHereNow, b = win.minHere, same = a.length === b.length
            for (var i = 0; same && i < a.length; i++) same = a[i] === b[i]
            if (!same) win.minHere = a
        }
        Component.onCompleted: win.minHere = win.minHereNow
        // Downloads belongs to the full dock only
        readonly property bool showDownloads: downloads.shown && !win.reduced
        // some plugin item is on this dock (a reduced dock draws its
        // separator only then — it has no buttons of its own before it)
        readonly property bool hasItems: {
            var l = Shell.dockItems || []
            for (var i = 0; i < l.length; i++) if (Shell.dockItemShown(l[i].id)) return true
            return false
        }
        // Always-visible dock reserves its strip so windows tile/maximize ABOVE it
        // instead of sliding underneath; intelligent-hide keeps zero reserve so
        // windows get the full height and the dock overlays only when revealed.
        // The reserve is expressed through the NUMERIC zone, never by flipping
        // exclusionMode at runtime — a live Normal→Ignore switch was not always
        // recommitted to the compositor, leaving a ghost strip that windows
        // refused to use until the dock was toggled off and on.
        // A reduced dock (another display, `display` all) reserves its strip
        // the same way.
        exclusiveZone: (win.showHere && !root.autohide && !win.mergedHere) ? win.dockH + Theme.windowGap : 0
        // Always Top. The dock used to hop to Overlay so it drew above the
        // Overview; the Overview now owns the whole screen and the dock slides
        // out of view instead.
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "quickshell:dock"
        anchors { bottom: true; left: true; right: true }

        // every other figure is its own token per size rather than a
        // multiplier — 40/20/32x28/16, 48/24/36x32/20, 64/32/48x40/24
        readonly property int cell:      root.cell
        readonly property int glyphPx:   root.small ? Theme.iconLg : root.large ? Theme.icon2xl : Theme.iconXl
        // A window tile sits tileInset inside its workspace box on every
        // side it meets — above, below and at the box's ends — so a lit
        // tile has the same ground all round (1.8.0). Taken from the cell,
        // never the control tokens: Text size grows those (130% made the
        // tiles 46x42 in the 48 box — 3px above and below, 8 at the end,
        // owner 2026-12-14: "right side is bigger") while the cell and the
        // icon stay. At 100% the sizes are the old ones.
        readonly property int tileInset: root.small ? Theme.spaceXs + Theme.spaceXxs : root.large ? Theme.spaceS + Theme.spaceXs : Theme.spaceS
        readonly property int tileH:     win.cell - 2 * win.tileInset
        readonly property int tileW:     win.tileH + (root.large ? Theme.spaceS : Theme.spaceXs)
        readonly property int appPx:     root.small ? Theme.iconLg : root.large ? Theme.icon2xl : Theme.iconXl
        // a button drawn in colour (ewe 0.58) fills its cell to spaceS: 24/32/48
        readonly property int iconPx:    win.cell - 2 * Theme.spaceS
        // the container: spaceS of padding all round, and a radius that stays
        // concentric with the radiusPrimary items inside it
        readonly property int dockH: root.dockH
        readonly property int dockR: Theme.r(Theme.radiusPrimary + Theme.spaceS)
        // the sliver left on screen while hidden (Dock card: auto-hide)
        readonly property int peek: Theme.spaceXs + Theme.spaceXxs
        implicitHeight: dockH + 2 * Theme.windowGap + Theme.spaceXxs

        // Intelligent hide, made intelligent: the dock ducks only when this
        // screen's active workspace has a window that actually claims the
        // screen (tiled, or fullscreened in any mode). An empty or
        // floating-only workspace keeps the dock out even with autohide on.
        // A toplevel whose IPC object hasn't arrived yet counts as claiming —
        // better a dock that ducks a beat early than one sitting over a tile.
        readonly property var hyMon: Hyprland.monitorFor(win.screen)
        readonly property bool wsClaimed: {
            var rev = root.claimRev
            var wid = win.hyMon && win.hyMon.activeWorkspace ? win.hyMon.activeWorkspace.id : -1
            var tls = Hyprland.toplevels ? Hyprland.toplevels.values : []
            for (var i = 0; i < tls.length; i++) {
                var t = tls[i]
                if (!t.workspace || t.workspace.id !== wid) continue
                var o = t.lastIpcObject
                if (!o || !o.floating || o.fullscreen) return true
            }
            return false
        }

        // Revealed when: autohide off · nothing on the workspace claims the screen ·
        // hovering the fixed bottom edge · hovering the dock itself · a popup is open
        // (ours, the store fallback, or any plugin's — Shell.activeCount) · within
        // the close grace period · the Overview is open. The bottom edge trigger
        // is FIXED (never moves), so revealing can't slide the dock out from under
        // the cursor → no flicker.
        property bool revealed: !root.autohide || !win.wsClaimed || edgeHov.hovered
                                 || dockHov.hovered
                                 || closeHold.running || root.launcherOpen || root.storeOpenState
                                 || Shell.overviewOpen || Shell.activeCount > 0
        // the grace period after the pointer leaves (the built-in had a raw
        // 280 ms; a token now — Rule 8)
        Timer { id: closeHold; interval: Math.max(1, Theme.durSlow) }
        function maybeHide() { if (!edgeHov.hovered && !dockHov.hovered && !root.launcherOpen && !root.storeOpenState && Shell.activeCount === 0 && !tileMenu.open) closeHold.restart() }
        Connections { target: tileMenu; function onClosed() { win.maybeHide() } }
        Connections { target: edgeHov; function onHoveredChanged() { win.maybeHide() } }
        Connections { target: dockHov; function onHoveredChanged() { win.maybeHide() } }

        // input region: a fixed bottom-edge trigger strip (always) ∪ the dock pill
        mask: Region {
            Region { x: edge.x; y: win.height - win.peek; width: edge.width; height: win.peek }
            Region { x: Math.max(0, dock.x - Theme.spaceS); y: dock.y; width: dock.width + 2 * Theme.spaceS; height: win.height - dock.y }
        }

        // fixed bottom-edge hover trigger (does not move when the dock slides)
        Item { id: edge; x: dock.x; width: dock.width; anchors.bottom: parent.bottom; height: win.peek; HoverHandler { id: edgeHov } }

        // ── the dock pill ──
        Rectangle {
            id: dock
            anchors.horizontalCenter: parent.horizontalCenter
            // windowGap above the bottom edge (Dock card, "Placement")
            y: win.revealed ? (parent.height - height - Theme.windowGap) : (parent.height - win.peek)
            Behavior on y { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.durBase; easing.type: Theme.ease } }
            // Entrance: slide up from below the screen edge once the shell is
            // up (mirrors the bar's slide-down; also plays on hotplug). Runs
            // on a Translate so it never fights the revealed/peek y binding.
            // Reduce motion drops the slide; the pill just fades in.
            transform: [
                Translate {   // entrance — unchanged
                    // Reduce motion can turn on (the tokens land late) while
                    // this is running: finish it, never stop it off-screen.
                    NumberAnimation on y {
                        readonly property bool rm: Theme.reduceMotion
                        onRmChanged: if (rm) complete()
                        from: win.implicitHeight; to: 0
                        duration: Theme.reduceMotion ? 0 : Theme.durSlow; easing.type: Theme.easeSlow
                    }
                },
                Translate {   // the Overview owns the screen: slide fully out of
                              // view (not to the autohide peek — nothing to grab
                              // at), back after the cards have gone. Reduce
                              // motion keeps y and fades instead (see opacity).
                    y: (root.cover && !Theme.reduceMotion) ? win.implicitHeight : 0
                    Behavior on y { NumberAnimation { duration: Theme.durBase; easing.type: Theme.ease } }
                }
            ]
            // Reduce motion: no slides. The pill fades in at start, and
            // auto-hide jumps to the peek and back while the pill fades out
            // and in at durFast, so it still says where it went.
            property bool entered: false
            Component.onCompleted: dock.entered = true
            opacity: !dock.entered ? 0 : (Theme.reduceMotion && (!win.revealed || root.cover)) ? 0 : 1
            Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
            height: win.dockH
            width: row.implicitWidth + 2 * Theme.spaceS
            radius: win.dockR
            // surfaceRaised, at the bar opacity once it drops below 100
            color: Theme.dockGround
            border.color: Theme.dockOutline
            border.width: Theme.borderWidth1
            HoverHandler { id: dockHov }
            // The float shadow only on a solid dock: under a translucent pill
            // it shows THROUGH the fill (a glass dock looked darker than the
            // glass bar at the same opacity) and its halo, above the blur
            // rule's ignore_alpha, came out as a frosted rim.
            layer.enabled: !Theme.glass
            layer.effect: Elevation {}

            // a square dock launcher (Dock card, "States"): radiusPrimary, no
            // fill by default, surfaceHover on hover, surfacePressed while
            // pressed, and accentSubtle with an accentText glyph while its
            // panel is open. Inside Glass those become the glass tints.
            component DockBtn: Rectangle {
                id: db
                property string glyph: ""
                property string image: ""          // an SVG instead of a glyph (ewe's logo in one ink), tinted like one
                // the button's icon in the scheme's colours (Shell.themedIcon,
                // ewe 0.58) — the glyph or the mark stands in when the shell
                // has none (an older one, or no papirus-icon-theme)
                property string iconName: ""
                readonly property string picture: (db.iconName !== "" && "themedIcon" in Shell) ? Shell.themedIcon(db.iconName) : ""
                property int picturePx: win.iconPx
                property bool activeState: false
                // a toolbar button named by what it opens (Dock card, Accessibility)
                property string a11yName: ""
                Accessible.role: Accessible.Button
                Accessible.name: db.a11yName
                signal go()
                width: win.cell; height: win.cell; radius: Theme.radiusPrimary
                color: db.activeState ? Theme.dockOpenFill
                     : dbMa.pressed ? Theme.barPressedFill
                     : dbMa.containsMouse ? Theme.barHoverFill : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                readonly property color tint: db.activeState ? Theme.barAccentText
                                            : dbMa.containsMouse ? Theme.textPrimary : Theme.textSecondary
                Text {
                    visible: db.image === "" && db.picture === ""
                    anchors.centerIn: parent
                    text: db.glyph
                    font.family: Theme.fontIcons; font.pixelSize: win.glyphPx
                    color: db.tint
                    Behavior on color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                }
                Image {
                    id: dbImg
                    visible: false
                    source: db.image
                    // the logo has parts (windows, head, earring), so it is drawn a step
                    // larger than the plain glyphs beside it, inside the same cell
                    width: Math.round(win.glyphPx * 1.35); height: width
                    sourceSize: Qt.size(width * 2, height * 2)
                    fillMode: Image.PreserveAspectFit
                }
                Image {
                    visible: db.picture !== ""
                    anchors.centerIn: parent
                    width: db.picturePx; height: db.picturePx
                    sourceSize.width: 2 * db.picturePx; sourceSize.height: 2 * db.picturePx; mipmap: true
                    source: db.picture
                    Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                }
                MultiEffect {
                    visible: db.image !== "" && db.picture === ""
                    anchors.centerIn: parent
                    width: dbImg.width; height: dbImg.height
                    source: dbImg
                    colorization: 1.0
                    colorizationColor: db.tint
                    Behavior on colorizationColor { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                }
                MouseArea { id: dbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: db.go() }
                // every dock button names what it opens (Tooltip card)
                Tooltip { text: db.a11yName }
            }

            // the buttons, in the pill — or, merged (1.6.0), in the bar's
            // slot: the slot sizes itself to this and centres it
            Item {
                id: content
                parent: win.mergedHere ? win.slot : dock
                implicitWidth: row.implicitWidth
                implicitHeight: row.implicitHeight
                width: implicitWidth; height: implicitHeight
                x: win.mergedHere ? 0 : Math.round((dock.width - width) / 2)
                y: win.mergedHere ? 0 : Math.round((dock.height - height) / 2)

            // the picture of the window being put away (root.minimizeWin),
            // taken while it is still on screen — never seen: the ground has
            // no opacity, the view inside it all of it, and the grab starts
            // at the view. Here, in the buttons' Item, so the merged bar's
            // scene takes it too. The tile shows it once the window arrives.
            Item {
                opacity: 0
                width: preShot.width; height: preShot.height
                ScreencopyView {
                    id: preShot
                    readonly property var p: (root.putting && root.putting.dock === win) ? root.putting : null
                    captureSource: (preShot.p && preShot.p.t.wayland) || null
                    live: false
                    readonly property real aspect: preShot.sourceSize.height > 0 ? preShot.sourceSize.width / preShot.sourceSize.height : 1
                    readonly property int box: win.cell - 2 * Theme.spaceXs
                    width: preShot.aspect >= 1 ? preShot.box : Math.max(1, Math.round(preShot.box * preShot.aspect))
                    height: preShot.aspect >= 1 ? Math.max(1, Math.round(preShot.box / preShot.aspect)) : preShot.box
                    onHasContentChanged: {
                        if (!preShot.hasContent || !preShot.p) return
                        var p = preShot.p, aspect = preShot.aspect
                        preShot.grabToImage(function (g) {
                            if (root.putting !== p) return    // went without it (shotWait)
                            root.setThumb(p.addr, g, aspect, true)
                            root.putAway()
                        }, Qt.size(2 * preShot.width, 2 * preShot.height))
                    }
                }
            }

            Row {
                id: row
                anchors.centerIn: parent
                spacing: Theme.spaceS

                // the full dock's own buttons — a reduced dock (another
                // display, `display` all) has none of them. ewe's logo is drawn a
                // step larger than an app's icon: at 32px its head is no sheep yet
                DockBtn { id: launchBtn; visible: !win.reduced; a11yName: "Apps"; iconName: "ewe.apps"; picturePx: Math.round(win.iconPx * 1.25); image: Qt.resolvedUrl("assets/ewe-mark.svg"); activeState: root.launcherOpen; anchors.verticalCenter: parent.verticalCenter; onGo: root.toggleLauncher(launchBtn) }
                DockBtn { visible: !win.reduced; a11yName: "Overview"; iconName: "ewe.overview"; glyph: Theme.icStack; activeState: Shell.overviewOpen; anchors.verticalCenter: parent.verticalCenter; onGo: root.toggleOverview() }
                DockBtn { id: storeBtn; visible: !win.reduced; a11yName: "Komble"; iconName: "ewe.store"; glyph: Theme.icStore; activeState: root.storeOpenState; anchors.verticalCenter: parent.verticalCenter; onGo: root.storeGo(storeBtn) }
                // ── plugin dock items (API 3 dock-item): after the built-in
                //    buttons, in manifest order — Music, Places and whatever
                //    else is installed. A click runs the manifest's action
                //    with this button as the anchor (an AnchoredPopup opens
                //    above it); without a registered action it falls back to
                //    `qs ipc call <id> toggle`. Lit while the action's popup
                //    reports itself open. A plugin hides its own item at
                //    runtime through Shell.setDockItemShown (Music with no
                //    player) — shown unless it says otherwise. On every dock
                //    (1.5.1): a reduced one too, so the phone is on the
                //    display you work on; the anchor carries this dock's
                //    screen, so the popup opens there. ──
                Repeater {
                    model: Shell.dockItems || []
                    delegate: DockBtn {
                        id: pluginBtn
                        required property var modelData
                        visible: Shell.dockItemShown(modelData.id)
                        a11yName: modelData.label
                        iconName: modelData.id
                        glyph: Theme[modelData.icon] || Theme.icPuzzle
                        activeState: modelData.action !== "" && Shell.isActive(modelData.action)
                        anchors.verticalCenter: parent.verticalCenter
                        onGo: {
                            root.launcherOpen = false; root.closeStoreFallback()
                            var a = Shell.anchorFor(pluginBtn, win.hostWin)
                            if (modelData.action === "" || !Shell.runAction(modelData.action, a))
                                Quickshell.execDetached(["qs", "ipc", "call", modelData.id, "toggle"])
                        }
                    }
                }

                // spaceS shorter than the items beside it (Dock card #3);
                // a reduced dock without plugin items starts at its workspace boxes
                Rectangle { visible: !win.reduced || win.hasItems; anchors.verticalCenter: parent.verticalCenter; width: Theme.borderWidth1; height: win.cell - Theme.spaceS; color: Theme.dockOutline }

                // ── workspace boxes — this dock's (win.wsList) ──
                Repeater {
                    model: win.wsList
                    delegate: Rectangle {
                        id: wsBox
                        required property var modelData
                        // the workspace the dock stands for: the focused one
                        // (`primary`), this display's active one (`all`)
                        readonly property bool focused: win.curWs === modelData.id
                        // a window here wants attention (Hyprland's urgent
                        // state — Quickshell clears it when the window is focused)
                        readonly property bool urgent: {
                            var ws = wsBox.modelData.wins
                            for (var i = 0; i < ws.length; i++) if (root.isUrgent(ws[i])) return true
                            return false
                        }
                        anchors.verticalCenter: parent.verticalCenter
                        height: win.cell; radius: Theme.radiusPrimary
                        // the ends match the tile's inset (the label's side too)
                        width: Math.max(win.cell, wsRow.implicitWidth + 2 * win.tileInset)
                        color: focused ? Theme.dockSelectedFill
                             : wsMa.containsMouse ? Theme.barHoverFill : "transparent"
                        border.color: focused ? Theme.accent : Theme.dockOutline
                        border.width: Theme.borderWidth1
                        Behavior on color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                        Accessible.role: Accessible.Button
                        Accessible.name: "Workspace " + wsBox.modelData.num + ", " + wsBox.modelData.wins.length + " windows"
                                         + (wsBox.urgent ? ", a window wants attention" : "")

                        // background click → switch workspace (window tiles sit on top)
                        MouseArea { id: wsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.goWorkspace(wsBox.modelData.id) }

                        // the Badge card's dot on the box's top-right corner
                        // (spaceXxs in from the edge, ringed in the dock's ground)
                        Badge {
                            visible: wsBox.urgent
                            dot: true; ring: true; ringColor: win.ground
                            z: 1
                            x: parent.width - width - Theme.spaceXxs
                            y: Theme.spaceXxs
                        }

                        Row {
                            id: wsRow
                            anchors.centerIn: parent
                            spacing: Theme.spaceXs
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: wsBox.modelData.num + ":"
                                color: wsBox.focused ? Theme.barAccentText : Theme.barTextMuted
                                font.family: Theme.type.label.family
                                font.pixelSize: Theme.type.label.size
                                font.weight: Theme.fontWeightSemibold
                                font.features: ({ "tnum": 1 })
                            }
                            // empty-workspace hint
                            Text {
                                visible: wsBox.modelData.wins.length === 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "empty"; color: Theme.textSecondary
                                font.family: Theme.type.label.family
                                font.pixelSize: Theme.type.label.size
                            }
                            // window tiles
                            Repeater {
                                model: wsBox.modelData.wins
                                delegate: Rectangle {
                                    required property var modelData
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: win.tileW; height: win.tileH; radius: Theme.radiusSecondary
                                    // the focused window: a lit ground and an accent bar
                                    // under the icon. Never a solid accent tile (until
                                    // 1.9.0): icons follow the scheme now, and a folder
                                    // in the accent vanished on it
                                    color: modelData.activated ? Theme.barPressedFill
                                         : tileMa.containsMouse ? Theme.barHoverFill : "transparent"
                                    Behavior on color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                                    Rectangle {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        width: modelData.activated ? Math.round(win.appPx / 2) : 0
                                        height: Theme.borderWidth2
                                        radius: Theme.radiusFull
                                        color: Theme.accent
                                        Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                                    }
                                    Image {
                                        id: tileIcon
                                        anchors.centerIn: parent
                                        width: win.appPx; height: win.appPx
                                        sourceSize.width: 2 * win.appPx; sourceSize.height: 2 * win.appPx; mipmap: true
                                        source: root.iconFor(modelData)
                                    }
                                    // this window wants attention: the dot over
                                    // the icon's corner, gone once it is focused
                                    Badge {
                                        visible: root.isUrgent(modelData)
                                        dot: true; ring: true; ringColor: win.ground
                                        x: tileIcon.x + tileIcon.width - width + Theme.spaceXxs
                                        y: tileIcon.y - Theme.spaceXxs
                                    }
                                    MouseArea {
                                        id: tileMa
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                        onClicked: function (m) {
                                            if (m.button === Qt.RightButton) { tileMenu.items = root.tileMenu(modelData, win.wsList, win.wsBlockHere); tileMenu.openAt(tileMa, m.x, m.y) }
                                            else if (m.button === Qt.MiddleButton) root.closeWin(modelData)
                                            else root.focusToplevel(modelData)
                                        }
                                    }
                                    // the window's title (Tooltip card)
                                    Tooltip { text: root.titleOf(modelData) }
                                }
                            }
                        }
                    }
                }

                // a second divider: what is put away comes after the workspaces
                Rectangle {
                    visible: win.minHere.length > 0 || win.showDownloads
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.borderWidth1; height: win.cell - Theme.spaceS
                    color: Theme.dockOutline
                }

                // ── Minimized — one tile per window Super+Z put away, oldest
                //    first and the newest at the right end (macOS's dock):
                //    the window's picture with the app's icon on its corner.
                //    A click brings it back to the workspace this dock
                //    stands for. This dock's own (win.minHere): with
                //    `display` all, the windows minimized from its display. ──
                Repeater {
                    model: win.minHere
                    delegate: Item {
                        id: mini
                        required property var modelData
                        readonly property string addr: root.addrOf(modelData)
                        readonly property var shot: root.thumbs[mini.addr] || null
                        // capture until the picture is taken, or the wait runs out
                        // (no frame — the tile keeps the app's icon instead)
                        property bool gaveUp: false
                        readonly property bool capturing: !mini.shot && !mini.gaveUp
                        Timer { interval: Math.max(1, Theme.durDim); running: mini.capturing; onTriggered: mini.gaveUp = true }
                        // only a dock that is on screen takes it: a hidden
                        // window (visible: showHere) has no scene for a grab
                        // ("item is not attached to a window") and the capture
                        // is a GPU copy for nothing. Since 1.5.0 a hidden dock
                        // lists no tile at all and each window is listed by
                        // one dock only; thumbs is shared, keyed by address
                        function take() {
                            if (!win.onScreen) return
                            var aspect = mini.aspect
                            sc.grabToImage(function (g) { root.setThumb(mini.addr, g, aspect) }, Qt.size(2 * mini.tw, 2 * mini.th))
                        }

                        anchors.verticalCenter: parent.verticalCenter
                        width: win.cell; height: win.cell
                        Tooltip { text: root.titleOf(mini.modelData) }

                        // the picture's shape, fitted inside the cell
                        readonly property real aspect: {
                            if (mini.shot) return mini.shot.aspect
                            if (sc.hasContent && sc.sourceSize.height > 0) return sc.sourceSize.width / sc.sourceSize.height
                            var o = mini.modelData.lastIpcObject
                            return (o && o.size && o.size[1] > 0) ? o.size[0] / o.size[1] : 1
                        }
                        readonly property int box: win.cell - 2 * Theme.spaceXs
                        readonly property int tw: mini.aspect >= 1 ? mini.box : Math.max(1, Math.round(mini.box * mini.aspect))
                        readonly property int th: mini.aspect >= 1 ? Math.max(1, Math.round(mini.box / mini.aspect)) : mini.box

                        // a launcher's ground: hover and pressed
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.radiusPrimary
                            color: miniMa.pressed ? Theme.barPressedFill : miniMa.containsMouse ? Theme.barHoverFill : "transparent"
                            Behavior on color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                        }
                        Item {
                            id: pic
                            anchors.centerIn: parent
                            width: mini.tw; height: mini.th
                            RectangularShadow {
                                anchors.fill: parent
                                radius: Theme.radiusSlight
                                offset.x: Theme.shadowFloat.x; offset.y: Theme.shadowFloat.y
                                blur: Theme.shadowFloat.blur
                                color: Theme.shadowFloat.color
                            }
                            ClippingRectangle {
                                anchors.fill: parent
                                radius: Theme.radiusSlight
                                color: Theme.surfaceSunken
                                ScreencopyView {
                                    id: sc
                                    anchors.fill: parent
                                    visible: !mini.shot && hasContent
                                    captureSource: (win.onScreen && mini.capturing && mini.modelData.wayland) || null
                                    live: false
                                    onHasContentChanged: if (hasContent && mini.capturing) mini.take()
                                }
                                Image {
                                    anchors.fill: parent
                                    visible: !!mini.shot
                                    source: mini.shot ? mini.shot.grab.url : ""
                                    smooth: true
                                }
                                // no picture (yet, or at all): the app's icon
                                Image {
                                    anchors.centerIn: parent
                                    visible: !mini.shot && !sc.hasContent
                                    width: Math.min(win.appPx, mini.th); height: width
                                    sourceSize.width: 2 * win.appPx; sourceSize.height: 2 * win.appPx; mipmap: true
                                    source: root.iconFor(mini.modelData)
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.radiusSlight
                                color: "transparent"
                                border.color: Theme.dockOutline
                                border.width: Theme.borderWidth1
                            }
                        }
                        // the app, on the picture's corner
                        Image {
                            visible: !!mini.shot || sc.hasContent
                            anchors.right: pic.right; anchors.bottom: pic.bottom
                            anchors.rightMargin: -Theme.spaceXs; anchors.bottomMargin: -Theme.spaceXs
                            width: Theme.iconMd; height: Theme.iconMd
                            sourceSize.width: 2 * Theme.iconMd; sourceSize.height: 2 * Theme.iconMd; mipmap: true
                            source: root.iconFor(mini.modelData)
                        }

                        // a window that just arrived grows in
                        scale: 1; opacity: 1
                        ParallelAnimation {
                            id: arrive
                            NumberAnimation { target: mini; property: "scale"; from: 0.6; to: 1; duration: Theme.durBase; easing.type: Theme.ease }
                            NumberAnimation { target: mini; property: "opacity"; from: 0; to: 1; duration: Theme.durBase; easing.type: Theme.ease }
                        }
                        // (a picture taken on the way — minimizeWin — is fresh:
                        // its tile grows in once; a rebuilt tile just appears)
                        Component.onCompleted: {
                            var fresh = !!(mini.shot && mini.shot.fresh)
                            if (mini.shot) mini.shot.fresh = false
                            if ((!mini.shot || fresh) && root.minArrivals && !Theme.reduceMotion) arrive.start()
                        }

                        MouseArea {
                            id: miniMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.restore(mini.modelData, win.curWs)
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: "Minimized: " + root.titleOf(mini.modelData)
                    }
                }

                // ── Downloads — Web's: a progress ring round the
                //    glyph while one runs, the day's list on a click. The
                //    full dock only ──
                DockBtn {
                    id: dlBtn
                    visible: win.showDownloads
                    a11yName: downloads.busy ? "Downloads, " + (downloads.progress >= 0 ? Math.round(downloads.progress * 100) + "%" : "in progress") : "Downloads"
                    // the icon steps down inside the ring while it runs
                    iconName: "ewe.downloads"
                    picturePx: downloads.busy ? Theme.iconMd * win.iconPx / Theme.icon2xl : win.iconPx
                    glyph: downloads.busy ? "" : Theme.icDownload
                    activeState: downloads.open || downloads.landed
                    anchors.verticalCenter: parent.verticalCenter
                    onGo: {
                        root.launcherOpen = false; root.closeStoreFallback()
                        downloads.toggleAt(Shell.anchorFor(dlBtn, win.hostWin))
                    }
                    Item {
                        id: ring
                        visible: downloads.busy
                        anchors.centerIn: parent
                        width: dlBtn.picture !== "" ? win.iconPx : win.glyphPx; height: width
                        readonly property real r: (ring.width - Theme.borderWidth2) / 2
                        Text {
                            visible: dlBtn.picture === ""
                            anchors.centerIn: parent
                            text: Theme.icDownload
                            font.family: Theme.fontIcons; font.pixelSize: Theme.iconXs
                            color: dlBtn.tint
                        }
                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            // the track (Progress ring card: surfaceHover)
                            ShapePath {
                                strokeColor: Theme.surfaceHover
                                strokeWidth: Theme.borderWidth2
                                fillColor: "transparent"
                                PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.r; radiusY: ring.r; startAngle: 0; sweepAngle: 360 }
                            }
                            // the fill: accent, round ends, from the top, clockwise
                            ShapePath {
                                strokeColor: Theme.accent
                                strokeWidth: Theme.borderWidth2
                                fillColor: "transparent"
                                capStyle: ShapePath.RoundCap
                                PathAngleArc {
                                    centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.r; radiusY: ring.r
                                    startAngle: -90
                                    // an unknown size spins a quarter arc instead
                                    sweepAngle: downloads.progress >= 0 ? Math.max(1, 360 * ring.shownProgress) : 90
                                }
                            }
                        }
                        property real shownProgress: Math.max(0, downloads.progress)
                        Behavior on shownProgress { NumberAnimation { duration: Theme.durSlow; easing.type: Theme.ease } }
                        RotationAnimation on rotation {
                            running: ring.visible && downloads.progress < 0 && !Theme.reduceMotion
                            from: 0; to: 360; loops: Animation.Infinite
                            duration: Theme.durDim
                            onRunningChanged: if (!running) ring.rotation = 0
                        }
                    }
                }
            }
            }
        }
    }
    }
}
