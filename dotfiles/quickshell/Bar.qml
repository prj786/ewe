import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.SystemTray
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Bluetooth

// Bar — the topbar. One bar per monitor. All colours and fonts are
// pulled from Theme.qml (the single source of truth), solid (no glass).
//
// The merged layout (0.52, `desktop.bar.layout = merged`, Settings → Layout
// → Top bar): the same bar at the BOTTOM of the screen, full width, like a
// Windows taskbar — the dock's buttons in a slot on its left (the dock
// plugin parents them there, Shell.barSlot), the status row and the clock
// on its right, Quick settings and the tray menus opening above it. Without
// a dock (none installed, its `display` none, or not this screen) the left
// keeps the workspace chip and the focused app. The bar reserves its strip
// and publishes it as the bottom inset ("ewe.bar") like a dock does.
Scope {
    id: bar

    // the merged bar's strip, for the panels that open above it (Shell.bottomInset)
    readonly property int mergedInset: Globals.barMerged ? Theme.barHeight + Theme.borderWidth1 : 0
    onMergedInsetChanged: Shell.setBottomInset("ewe.bar", bar.mergedInset, true)
    Component.onCompleted: Shell.setBottomInset("ewe.bar", bar.mergedInset, true)

    // bar visibility lives in Globals.barVisible so full-screen surfaces
    // (Overview) can reserve space for the bar only while it is shown

    // Colours & fonts come entirely from Theme.qml (single source of truth).
    function g(code) { return String.fromCodePoint(code) }   // Nerd Font glyph (handles MDI > U+FFFF)

    // Inside Glass the bar's modules read Theme.bar* (barAccentText,
    // barTextMuted, barHoverFill, barPressedFill): the Glass card's role
    // remap, made once in Theme.
    // ── tray left-click: activate, then bring the app's window forward ─────
    // SNI Activate alone reaches the app, which then asks the compositor to
    // raise its window — and Hyprland ignores that request for a window on
    // another workspace (focus_on_activate is off), so clicking Komble's tray
    // icon from workspace 2 while Komble sat on workspace 4 did nothing
    // visible. activate() stays (it is what re-opens a window an app hid to
    // its tray); when the app already has a Hyprland window, that window is
    // then focused by address, which switches to its workspace.
    function trayActivate(item) {
        item.activate()
        Globals.focusAppWindow([item.id, item.title])
    }
    // Updates: Komble on its Updates page. An open Komble window is brought
    // forward first — `komble --updates` alone only pings the running
    // instance, whose raise request Hyprland ignores on another workspace.
    function openUpdates() {
        if (!Globals.kombleInstalled) { Globals.openStore(); return }
        if (!Globals.focusAppWindow(["komble"])) Globals.markLaunch("komble")
        Quickshell.execDetached(["komble", "--updates"])
    }

    function appClass() {
        var t = Hyprland.activeToplevel
        // lastIpcObject.class is the richest source but can lag a focus change /
        // be momentarily empty — fall back to the Wayland appId so the label
        // doesn't blank out. Empty only on the true bare desktop.
        var c = (t && t.lastIpcObject && t.lastIpcObject.class) ? t.lastIpcObject.class : ""
        if (!c && t && t.wayland && t.wayland.appId) c = t.wayland.appId
        return c
    }
    // The focused app's name: its desktop entry's own Name ("Settings",
    // "Sync", "Komble", "Firefox") — looked up by the app's id, never the
    // window title. Only an app without an entry gets the class's first word,
    // capitalised (that rule alone read "Ewe" for every ewe-* app).
    function appName() {
        var c = bar.appClass()
        if (!c) return ""
        // the shell's one class → app answer (Komble AppImages, Steam games…)
        var e = Globals.entryForClass(c)
        if (e && e.name) return e.name
        var s = c.split('.').pop().split('-')[0]
        return s.charAt(0).toUpperCase() + s.slice(1)
    }
    // Icon of the focused app's desktop entry — "" when there is none, so the
    // bar can fall back to the bold name text (icon-instead-of-name design).
    function appIcon() {
        var e = Globals.entryForClass(bar.appClass())
        return (e && e.icon) ? Globals.appIconPath(e.icon, true) : ""
    }
    // ── calendar "something is near": a timed event starts within the hour
    //    (or is running right now). Re-checked on every clock tick — a binding
    //    with `new Date()` inside would never re-evaluate on its own. ────────
    readonly property var calSrc: Agenda.events
    onCalSrcChanged: bar.updateCalSoon()
    property bool calSoon: false
    function updateCalSoon() {
        var now = Date.now(), soon = false
        for (var i = 0; i < bar.calSrc.length; i++) {
            var ev = bar.calSrc[i]
            if (!ev || ev.allDay) continue
            var st = new Date(ev.start).getTime()
            // no end at all: treat it as running for an hour (the old `end ||
            // start` fallback plus the one-minute floor for zero-length events
            // read an end-less event as over a minute after it began)
            var en = ev.end ? new Date(ev.end).getTime() : st + 3600000
            if (isNaN(st)) continue
            if (st - now <= 3600000 && now < Math.max(en, st + 60000)) { soon = true; break }
        }
        bar.calSoon = soon
    }

    // ── IPC: Super+Shift+B → qs ipc call bar toggle ───────────────────────
    IpcHandler {
        target: "bar"
        function toggle(): void { Globals.barVisible = !Globals.barVisible }
        function show(): void { Globals.barVisible = true }
        function hide(): void { Globals.barVisible = false }
        // the fold (0.45, additive): show / hide the folded extras
        function extras(): void { Globals.barExtrasOpen = !Globals.barExtrasOpen }
    }
    // Super+Shift+B — `hl.dsp.global("ewe:bar")` in hyprland.lua: delivered
    // over the global-shortcuts protocol, no process per press (Launcher.qml)
    GlobalShortcut {
        appid: "ewe"; name: "bar"
        description: "Toggle the bar"
        onPressed: Globals.barVisible = !Globals.barVisible
    }

    // ── clock: date and time as two fields spaceS apart, shown inside the
    //    Quick settings button (Bar card #10) ──────────────────────────────
    //    12- or 24-hour as the region's formats say (Globals.clock24) ───────
    property string clockDate: ""
    property string clockTime: ""
    readonly property string clockText: bar.clockDate + "  " + bar.clockTime
    function updateClock() {
        var now = new Date()
        bar.clockDate = Qt.formatDateTime(now, "ddd dd MMM")
        bar.clockTime = Globals.formatTime(now, true)
        bar.updateCalSoon()
    }
    // Tick on the minute, not every second — the format only shows minutes, so a
    // 1 s timer was 86,400 wakeups a day for the 1,440 that change anything. Each
    // tick re-aims at the next minute boundary, so it stays in step with the
    // wall clock instead of drifting.
    Timer {
        id: clockTimer
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            bar.updateClock()
            clockTimer.interval = 60000 - (Date.now() % 60000)
        }
    }

    // ── network: NetState.qml is the one reading (devices, connectivity, the
    //    link that carries traffic, the cable's state) — it owns the `nmcli
    //    monitor` that used to live here and still bumps Globals.netEpoch,
    //    which Quick settings and the VPN plugin (ewe.vpn) re-read on.

    // Driven by the wake sequence in Resume.qml — see the ordering rationale
    // there. The timer is re-aimed by assigning `interval` (which restarts a
    // running Timer's countdown) rather than restart(), which would assign
    // `running` imperatively and break its declarative binding. (The network
    // half of the wake — resyncNetwork — is NetState's now.)
    Connections {
        target: Resume
        function onResyncTime() {
            bar.updateClock()
            clockTimer.interval = 60000 - (Date.now() % 60000)
        }
    }

    // ── keyboard layout indicator (US ↔ GE) ───────────────────────────────
    property string kbLayout: "US"
    property string kbDevice: ""
    // xkb's long names ("English (US)", "Georgian", "Russian") → a two-letter
    // label. By language, never by substring: `indexOf("us")` labelled
    // Russian, Belarusian and Austrian as US (2026-09-20).
    readonly property var layoutCodes: ({
        english: "US", georgian: "GE", russian: "RU", german: "DE", french: "FR", spanish: "ES",
        italian: "IT", ukrainian: "UA", turkish: "TR", polish: "PL", portuguese: "PT", arabic: "AR",
        hebrew: "IL", greek: "GR", dutch: "NL", swedish: "SE", norwegian: "NO", danish: "DK",
        finnish: "FI", czech: "CZ", hungarian: "HU", romanian: "RO", armenian: "AM", azerbaijani: "AZ",
        japanese: "JP", korean: "KR", chinese: "CN", persian: "IR", hindi: "IN", thai: "TH",
        vietnamese: "VN", serbian: "RS", croatian: "HR", slovak: "SK", slovenian: "SI", bulgarian: "BG",
        lithuanian: "LT", latvian: "LV", estonian: "EE", belarusian: "BY", kazakh: "KZ", uzbek: "UZ"
    })
    function shortLayout(name) {
        var n = (name || "").toLowerCase().trim()
        var m = n.match(/^([a-z]+)(?:[^(]*\(([^)]*)\))?/)     // "english (uk, extd.)" → english, "uk, extd."
        var base = m ? m[1] : "", variant = (m && m[2]) ? m[2] : ""
        if (base === "english" && /^(uk|us)\b/.test(variant)) return variant.slice(0, 2).toUpperCase()
        if (bar.layoutCodes[base]) return bar.layoutCodes[base]
        return (n.slice(0, 2) || "??").toUpperCase()
    }
    Process {
        id: kbProc
        running: true          // one read at startup — `activelayout` below is the live source
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(this.text), kbs = d.keyboards || []
                    for (var i = 0; i < kbs.length; i++) {
                        if (!kbs[i].main) continue
                        bar.kbDevice = kbs[i].name
                        var km = kbs[i].active_keymap || ""
                        if (km !== "" && km.toLowerCase() !== "error") bar.kbLayout = bar.shortLayout(km)
                        break
                    }
                } catch (e) {}
            }
        }
    }
    // Windows that want attention, by address — Hyprland's `urgent` event
    // (a token-less activation request, an X11 app's attention hint; cleared
    // when the window is focused or closes). Quickshell 0.3.2 declares
    // HyprlandToplevel.urgent but never raises it (probed in the nest), so
    // the raw event is the source. The dock keeps its own copy of this.
    property var urgentAddrs: ({})
    function setUrgent(addr, on) {
        var a = String(addr || ""); if (a === "") return
        if (!!bar.urgentAddrs[a] === on) return
        var m = Object.assign({}, bar.urgentAddrs)
        if (on) m[a] = true; else delete m[a]
        bar.urgentAddrs = m
    }
    // live update: Hyprland emits `activelayout>>keyboard,LayoutName` on every switch
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "urgent") bar.setUrgent(event.data, true)
            else if (event.name === "activewindowv2" || event.name === "closewindow") bar.setUrgent(event.data, false)
            if (event.name === "activelayout") {
                // data = "keyboard,Layout name" — the name may hold commas
                // ("English (US, intl.)"), the keyboard never does
                var cut = event.data.indexOf(",")
                var name = cut >= 0 ? event.data.slice(cut + 1) : event.data
                // a virtual keyboard (wtype: password fill, emoji) has no
                // keymap name and reports "error" — that showed as "ER".
                // It says nothing about the real layout: ask the main keyboard.
                if (name === "" || name.toLowerCase() === "error") kbProc.running = true
                else bar.kbLayout = bar.shortLayout(name)
            }
        }
    }

    // BarModule and BarSep — the bar's module and divider — are their own
    // files since API 3 (public to plugins, docs/PLUGINS.md).

    // ── one bar per monitor ───────────────────────────────────────────────
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            visible: Globals.barVisible
            color: "transparent"
            // the strip plus its rule; nothing floats, so nothing needs room
            // for a shadow (the Bar card gives the bar a line, not one). The
            // strip is its content plus barPadding above and below: the rows
            // report their height through Globals, and Theme.barHeight adds
            // the padding (owner's bar model — the bar follows its icons).
            implicitHeight: Theme.barHeight + Theme.borderWidth1
            // the merged layout: at the bottom edge, full width (Globals.barLayout,
            // not barMerged — a hidden bar keeps its edge)
            readonly property bool atBottom: Globals.barLayout === "merged"
            // which way is "out of view": up for the top bar, down for the merged one
            readonly property int awaySign: win.atBottom ? 1 : -1
            // the merged bar is never shorter than the dock's cells it holds,
            // on EVERY screen (one height whether a dock is on this one or not)
            readonly property int mergedCell: Globals.barMerged ? Theme.dockCellFor(Shell.barMergedSize) : 0
            Binding {
                target: Globals; property: "barContentHeight"
                value: Math.max(leftRow.implicitHeight, centerSlots.implicitHeight, rightRow.implicitHeight, win.mergedCell)
                when: win.modelData === Quickshell.screens[0]
            }
            exclusiveZone: Globals.barVisible ? Theme.barHeight : 0
            mask: Region { x: 0; y: barStrip.y; width: win.width; height: Theme.barHeight }
            WlrLayershell.namespace: "quickshell:bar"
            anchors { top: !win.atBottom; bottom: win.atBottom; left: true; right: true }

            Rectangle {
                id: barStrip
                anchors { left: parent.left; right: parent.right }
                // the rule sits on the strip's inner edge: below the top bar,
                // above the merged one
                y: win.atBottom ? Theme.borderWidth1 : 0
                height: Theme.barHeight
                // Entrance fade + the Reduce-motion Overview fade. A BINDING,
                // not a `NumberAnimation on opacity`: a value source owns the
                // property and would leave no way to fade for the Overview.
                property bool entered: false
                Component.onCompleted: barStrip.entered = true
                opacity: !barStrip.entered ? 0
                       : (Theme.reduceMotion && Globals.overviewCover) ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                // The Overview takes the whole screen: the bar slides UP out of
                // view while it is open and comes back after the cards have gone.
                // exclusiveZone is NOT touched (windows must not relayout) —
                // only the visuals move, on a Translate so this never fights the
                // entrance animation above. Reduce motion keeps the target at 0
                // and the fade above does the work, so a reduceMotion flip
                // mid-slide glides the bar home instead of parking it off-screen.
                transform: [
                    // Entrance: slide in from behind the bar's edge once the
                    // shell is up (also plays for a bar spawned on hotplug).
                    // Reduce motion turns the slide into a plain fade at
                    // durFast. The tokens land a beat after the bar is built,
                    // so Reduce motion can turn on while the slide is already
                    // running: never STOP it (that parks the bar off-screen)
                    // — finish it.
                    Translate {
                        NumberAnimation on y {
                            readonly property bool rm: Theme.reduceMotion
                            onRmChanged: if (rm) complete()
                            from: win.awaySign * win.implicitHeight; to: 0
                            duration: Theme.reduceMotion ? 0 : Theme.durSlow; easing.type: Theme.easeSlow
                        }
                    },
                    Translate {
                        y: (Globals.overviewCover && !Theme.reduceMotion) ? win.awaySign * win.implicitHeight : 0
                        Behavior on y { NumberAnimation { duration: Theme.durBase; easing.type: Theme.ease } }
                    }
                ]
                // surfaceBase, or surfaceBase at the bar opacity once it drops below 100
                color: Theme.barGround
                // the bar's edge: a borderWidth1 rule below it (Bar card #1) —
                // above it on the merged bar —, glassBorder inside Glass so it
                // reads over any wallpaper
                Rectangle {
                    anchors { left: parent.left; right: parent.right }
                    y: win.atBottom ? -height : parent.height
                    height: Theme.borderWidth1
                    color: Theme.barOutline
                }

                // ── LEFT: workspace chip, then the focused app's icon + name —
                //    just identity, no window actions (those live on the window
                //    itself / keybinds now). ──
                Row {
                    id: leftRow
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.barLarge ? Theme.spaceS + Theme.spaceXs : Theme.spaceS
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spaceS

                    // ── the merged bar's dock slot (Shell.barSlot): the dock
                    //    plugin parents its buttons here — the bar never
                    //    builds them. As wide and tall as what it holds;
                    //    while it holds something the chip and the focused
                    //    app give way (the dock's workspace boxes say both). ──
                    Item {
                        id: dockSlot
                        anchors.verticalCenter: parent.verticalCenter
                        // the window the dock's popups anchor to (Shell.anchorFor)
                        readonly property var barWindow: win
                        readonly property Item held: dockSlot.children.length > 0 ? dockSlot.children[0] : null
                        // never the held item's `visible`: that reads back the
                        // EFFECTIVE visibility, which this slot's own decides
                        readonly property bool filled: Globals.barMerged && dockSlot.held !== null
                        visible: dockSlot.filled
                        width: dockSlot.held ? dockSlot.held.implicitWidth : 0
                        height: dockSlot.held ? dockSlot.held.implicitHeight : 0
                        readonly property string screenName: String(win.modelData.name)
                        Component.onCompleted: Shell._setBarSlot(dockSlot.screenName, dockSlot)
                        Component.onDestruction: if (Shell._barSlots[dockSlot.screenName] === dockSlot) Shell._setBarSlot(dockSlot.screenName, null)
                    }

                    // ── the workspace chip (design system: Workspace indicator)
                    // A barModule chip carrying the focused workspace's number
                    // with a spaceMd × borderWidth2 accent underline spaceXs
                    // above its bottom edge. The underline is ALWAYS there: it
                    // is what says "this is where you are". Click toggles the
                    // Overview; the full workspace list lives in the dock add-on.
                    BarModule {
                        id: wsChip
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !dockSlot.filled
                        active: Globals.overviewOpen
                        underline: true
                        // THIS screen's workspace, as its number on the screen
                        // (each display owns ten Hyprland ids: 11 shows as 1)
                        readonly property var hyMon: Hyprland.monitorFor(win.screen)
                        readonly property int wsNum: Globals.wsNumber(hyMon && hyMon.activeWorkspace ? hyMon.activeWorkspace.id
                                                                      : Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1)
                        // a window somewhere wants attention (Hyprland's urgent
                        // state: a token-less activation request, an X11 app
                        // such as Steam raising a toast) — the chip carries the
                        // Badge card's dot until that window is focused
                        readonly property bool anyUrgent: Object.keys(bar.urgentAddrs).length > 0
                        a11yName: "Workspace " + wsChip.wsNum + (wsChip.anyUrgent ? ", a window wants attention" : "") + ", open Overview"
                        onActivated: Globals.overviewOpen = !Globals.overviewOpen
                        // one Row member: the number, with the dot over its corner
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: wsNumText.implicitWidth; height: wsNumText.implicitHeight
                            Text {
                                id: wsNumText
                                text: wsChip.wsNum
                                color: Theme.textPrimary
                                font.family: Theme.type.bodyStrong.family
                                font.pixelSize: Theme.barLarge ? Theme.fontSizeLg : Theme.fontSizeMd
                                font.weight: Theme.fontWeightSemibold
                                font.features: ({ "tnum": 1 })
                            }
                            Badge {
                                visible: wsChip.anyUrgent
                                dot: true; ring: true; ringColor: Theme.barGround
                                // spaceXxs past the number's top-right corner (Badge card)
                                x: wsNumText.width - width + Theme.spaceXxs
                                y: -Theme.spaceXxs
                            }
                        }
                    }

                    // focused app — its icon and the app's name (from its id,
                    // not the window title), in accentText. Hidden on a bare
                    // desktop.
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spaceS
                        visible: bar.appName() !== "" && !dockSlot.filled
                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: bar.appIcon() !== ""
                            width: Theme.barIcon; height: Theme.barIcon
                            source: bar.appIcon()
                            sourceSize.width: 2 * Theme.barIcon; sourceSize.height: 2 * Theme.barIcon
                            mipmap: true
                        }
                        Text {
                            textFormat: Text.PlainText
                            anchors.verticalCenter: parent.verticalCenter
                            // a long entry name ("GNU Image Manipulation
                            // Program") elides at half a panel, Text size included
                            width: Math.min(implicitWidth, Theme.grow(Theme.panelSm) / 2)
                            elide: Text.ElideRight
                            text: bar.appName()
                            color: Theme.barAccentText
                            font.family: Theme.type.bodyStrong.family
                            font.pixelSize: Theme.barLarge ? Theme.fontSizeLg : Theme.fontSizeMd
                            font.weight: Theme.fontWeightSemibold
                        }
                    }

                    // third-party bar widgets whose manifest says defaultSection = left
                    BarPluginSlots { section: "left"; screen: win.screen; barWindow: win; anchors.verticalCenter: parent.verticalCenter }
                }

                // ── CENTRE: no first-party module (workspace switching is the
                //    Overview's and the dock add-on's) — only plugin widgets that ask
                //    for the middle. ──
                BarPluginSlots {
                    id: centerSlots
                    section: "center"
                    screen: win.screen; barWindow: win
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                    // yield on a narrow output instead of overlapping the clusters
                    fits: x >= leftRow.x + leftRow.width + Theme.spaceMd
                       && x + width <= rightRow.x - Theme.spaceMd
                }

                // ── RIGHT: status cluster ──
                Row {
                    id: rightRow
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.barLarge ? Theme.spaceS + Theme.spaceXs : Theme.spaceS
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spaceXs

                    // ── the fold (0.45, Settings → Layout → Top bar → Fold the
                    //    extras; `desktop.bar.collapse`, off by default). The
                    //    tray, the plugins' right-section widgets (manifest
                    //    barWidget.collapsible not false) and the tiling switch
                    //    sit behind a chevron; a click slides them out to its
                    //    right and back. Off: the group is simply always out and
                    //    the bar is what it always was (a widget that opts out,
                    //    collapsible: false, sits after the tiling switch —
                    //    no first-party plugin does). Never folded: the
                    //    workspace chip, the app, updates, the keyboard layout
                    //    and the Quick settings pill.
                    BarModule {
                        id: foldBtn
                        anchors.verticalCenter: parent.verticalCenter
                        visible: Globals.barCollapse && foldInner.implicitWidth > 0
                        glyph: Globals.barExtrasOpen ? Theme.icChevronRight : Theme.icChevronLeft
                        a11yName: Globals.barExtrasOpen ? "Hide the extra icons" : "Show the hidden icons"
                        active: Globals.barExtrasOpen
                        onActivated: Globals.barExtrasOpen = !Globals.barExtrasOpen
                    }
                    Item {
                        id: foldGroup
                        readonly property bool out: !Globals.barCollapse || Globals.barExtrasOpen
                        anchors.verticalCenter: parent.verticalCenter
                        height: foldInner.implicitHeight
                        // the content keeps its own width; only the window onto
                        // it narrows, from the chevron's side (Reduce motion:
                        // no slide, the fade alone)
                        width: out ? foldInner.implicitWidth : 0
                        // an empty group must not cost the Row a spacing
                        visible: width > 0
                        clip: true
                        opacity: out ? 1 : 0
                        Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.durBase; easing.type: Theme.ease } }
                        Behavior on opacity { NumberAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                        Row {
                            id: foldInner
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.spaceXs
                            // system tray, then the plugins' bar widgets (defaultSection =
                            // right, the default) — one row, so a widget sits in the
                            // tray's rhythm: barIcon glyphs, spaceXs apart, the same
                            // gap as every other module in the cluster (Bar card #5)
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.spaceXs
                                Row {
                                // fcitx5's own icon never shows: the keyboard
                                // layout module is its indicator (ImeState)
                                visible: Globals.barShows("tray")
                                         && SystemTray.items.values.some(function (it) { return !ImeState.isImeItem(it) })
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.spaceXs
                                Repeater {
                                    model: SystemTray.items
                                    delegate: Item {
                                        id: trayDelegate
                                        required property var modelData
                                        visible: !ImeState.isImeItem(modelData)
                                        // a module-sized cell, like the plugins' widgets
                                        // beside it: barModule cells spaceXs apart is the
                                        // one rhythm of the whole cluster
                                        width: Theme.barModule; height: Theme.barModule
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: Theme.radiusPrimary
                                            color: trayMa.containsMouse ? Theme.barHoverFill : "transparent"
                                            Behavior on color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                                        }
                                        // fcitx5's hidden item loads NO image: its icon
                                        // changes with every input method, and a name the
                                        // theme lacks ("fcitx-rime") sent Quickshell 0.3.2's
                                        // tray image path off its thread — the shell
                                        // crashed (nest, 2026-11-21)
                                        Loader {
                                            anchors.centerIn: parent
                                            active: !ImeState.isImeItem(trayDelegate.modelData)
                                            sourceComponent: TrayIcon {
                                                px: Theme.barIcon
                                                source: trayDelegate.modelData.icon
                                            }
                                        }
                                        // the app's own tooltip title, else its name (Tooltip card)
                                        Tooltip { text: trayDelegate.modelData.tooltipTitle || trayDelegate.modelData.title || "" }
                                        // Open the app's context menu (SNI DBusMenu) in our own
                                        // themed popup (TrayMenu.qml), anchored under the icon.
                                        function openMenu() {
                                            Globals.trayMenuHandle = trayDelegate.modelData.menu
                                            Globals.trayMenuAnchorX = trayDelegate.mapToItem(null, trayDelegate.width / 2, 0).x
                                            Globals.trayMenuOpen = true
                                        }
                                        MouseArea {
                                            id: trayMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                            onClicked: function (m) {
                                                var it = trayDelegate.modelData
                                                if (m.button === Qt.RightButton) {
                                                    if (it.hasMenu) trayDelegate.openMenu()
                                                } else if (m.button === Qt.MiddleButton) {
                                                    it.secondaryActivate()   // SNI SecondaryActivate — the item's own middle-click (menu-on-left apps: their window)
                                                } else {
                                                    // left-click: primary activate; menu-only items
                                                    // (Steam, 1Password) have no activate → show menu.
                                                    // Some Qt apps answer Activate by opening their OWN
                                                    // menu as a stray toplevel, which lands centred and
                                                    // dead under a layer-shell tray (Nextcloud client,
                                                    // metal 2026-09-02) — for those the themed menu is
                                                    // the left-click too; middle-click still activates.
                                                    var key = String(it.id || it.title || "").toLowerCase()
                                                    var menuOnLeft = ["nextcloud"].some(function (k) { return key.indexOf(k) >= 0 })
                                                    if (it.hasMenu && (it.onlyMenu || menuOnLeft)) trayDelegate.openMenu()
                                                    else bar.trayActivate(it)
                                                }
                                            }
                                            onWheel: function (w) { trayDelegate.modelData.scroll(w.angleDelta.y, false) }
                                        }
                                    }
                                }
                                }
                                BarPluginSlots { section: "right"; fold: "foldable"; screen: win.screen; barWindow: win; anchors.verticalCenter: parent.verticalCenter }
                            }

                            // tiling ⇄ floating — the icon IS the state (grid = tiling,
                            // stacked windows = floating). Globals.setTiling goes
                            // through ewe-conf, which regenerates user.lua and reloads
                            // Hyprland; the icon follows when the reload poke lands.
                            // Assigning Globals.tilingEnabled here instead only worked
                            // while the Settings panel happened to be loaded.
                            BarModule {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: Globals.barShows("tiling")
                                glyph: Globals.tilingEnabled ? Theme.icTiling : Theme.icFloating
                                a11yName: Globals.tilingEnabled ? "Tiling, on" : "Tiling, off"
                                onActivated: Globals.setTiling(!Globals.tilingEnabled)
                            }
                        }
                    }
                    // the right-section widgets that never fold (manifest
                    // barWidget.collapsible: false) — beside the chevron
                    BarPluginSlots { section: "right"; fold: "pinned"; screen: win.screen; barWindow: win; anchors.verticalCenter: parent.verticalCenter }

                    // ── Komble — shown while there is something to say, whether
                    // or not the app has ever run: accent arrow-up-circle + count
                    // = updates pending, spinning arrows-clockwise = an upgrade
                    // is running (db.lck held, or Komble asserting `updates
                    // working` through its AUR builds). Up to date = nothing
                    // (the old permanent ✓ read as a status nobody asked for,
                    // and the download arrow was the dock's Downloads glyph).
                    // Click opens Komble on its Updates page; middle-click
                    // re-checks.
                    BarModule {
                        id: updItem
                        padH: 0            // an icon module (.ewe-barmod--icon)
                        a11yName: updItem.updating ? "Updates, updating"
                                : Globals.updatesTotal > 0 ? "Updates, " + Globals.updatesTotal + " available" : "Updates, up to date"
                        readonly property bool updating: Globals.updatesBusy || Globals.updatesWorking
                        visible: updItem.updating || Globals.updatesTotal > 0
                        anchors.verticalCenter: parent.verticalCenter
                        onActivated: bar.openUpdates()
                        onTertiary: Globals.checkUpdates()
                        Text {
                            visible: updItem.updating
                            anchors.verticalCenter: parent.verticalCenter
                            text: Theme.icRefresh
                            font.family: Theme.fontIcons
                            font.pixelSize: Theme.barIcon
                            color: Theme.barAccentText
                            RotationAnimation on rotation {
                                running: updItem.updating
                                loops: Animation.Infinite
                                from: 0; to: 360
                                duration: 1400
                            }
                        }
                        BarIcon {
                            visible: !updItem.updating
                            anchors.verticalCenter: parent.verticalCenter
                            // `arrow-up-circle` + a count while updates wait
                            glyph: Theme.icUpgrade
                            color: Theme.barAccentText
                            count: Globals.updatesTotal
                            centered: true
                        }
                    }

                    // keyboard layout — two capitals (US / GE); click cycles it.
                    // Typing in other languages (ImeState): while an engine is
                    // on it shows the engine's mark instead ("拼", "あ", "한") —
                    // one indicator, fcitx5's tray icon is hidden. A click then
                    // goes back to the plain layout; right-click turns the
                    // engine on and off (Ctrl+Space).
                    BarModule {
                        id: kbMod
                        a11yName: ImeState.active ? "Typing " + ImeState.label + ", " + ImeState.glyph
                                                  : "Keyboard layout, " + bar.kbLayout
                        tip: ImeState.active ? ImeState.label + " · Ctrl+Space switches back"
                           : ImeState.running ? "Keyboard layout, " + bar.kbLayout + " · Ctrl+Space types another language"
                           : kbMod.a11yName
                        anchors.verticalCenter: parent.verticalCenter
                        visible: Globals.barShows("keyboard")
                        onActivated: {
                            if (ImeState.active) ImeState.off()
                            else Quickshell.execDetached(["hyprctl", "switchxkblayout", bar.kbDevice || "current", "next"])
                        }
                        onSecondary: if (ImeState.running) ImeState.toggle()
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: ImeState.active && ImeState.glyph !== "" ? ImeState.glyph : bar.kbLayout
                            color: kbMod.hovered ? Theme.textPrimary : Theme.textSecondary
                            font.family: Theme.type.label.family
                            font.pixelSize: Theme.barLarge ? Theme.fontSizeMd : Theme.fontSizeS
                            font.weight: Theme.fontWeightSemibold
                            font.letterSpacing: Theme.trackingWide * Theme.fontSizeS
                        }
                    }

                    // divider between the action modules and Quick settings —
                    // only while at least one of them is shown
                    BarSep {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: Globals.barShows("tiling") || Globals.barShows("keyboard")
                    }

                    // ── the QUICK SETTINGS button (design system: Bar #10).
                    // ONE pill holding every status indicator that applies,
                    // spaceS apart, with spaceS + spaceXs of side padding.
                    // Click opens Quick settings; scrolling changes the volume.
                    BarModule {
                        id: ctlGroup
                        // Module states: textSecondary, textPrimary on hover
                        // or while Quick settings is open
                        a11yName: "Quick settings"
                        readonly property color ink: ctlGroup.hovered || ctlGroup.active ? Theme.textPrimary : Theme.textSecondary
                        anchors.verticalCenter: parent.verticalCenter
                        padH: Theme.spaceS + Theme.spaceXs
                        active: Globals.quickSettingsOpen
                        onActivated: Globals.quickSettingsOpen = !Globals.quickSettingsOpen
                        // wheel = volume by 3%, mirroring the XF86 keys; the OSD
                        // pops by itself (it observes the default sink)
                        onScrolled: function (dy) {
                            Quickshell.execDetached(["wpctl", "set-volume", "-l", "1.0",
                                                     "@DEFAULT_AUDIO_SINK@", dy > 0 ? "3%+" : "3%-"])
                        }

                        Row {
                            id: ctlRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.spaceS

                            // ORDER is the Bar card's, each shown only while it
                            // applies: network busy → sync → notifications ·
                            // calendar → wired/Wi-Fi · sound · mic ·
                            // Bluetooth → power profile · battery.
                            // Metrics are uniform on purpose: every glyph is
                            // Theme.barIcon, every count a Badge, every figure
                            // the caption size — the group reads as one calm
                            // instrument row.

                            // connecting… — spins while a Wi-Fi/VPN attempt
                            // is in flight (Quick Settings drives Globals.netBusy)
                            Spinner {
                                visible: Globals.netBusy !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                size: Theme.barIcon
                            }

                            // (the add-ons' glyphs — Insomnia's eye, Cast, SSH, VPN,
                            // phone, mail — are bar-status slots, after the built-ins)

                            // ewe-sync — the account app's state, so "is my
                            // stuff safe" is answerable from the bar. Hidden
                            // while idle: a green tick that is always there
                            // teaches people to stop reading it, so the bar
                            // only speaks up when syncing or when something
                            // actually needs the user. Click opens ewe-sync.
                            Item {
                                readonly property string st: Globals.syncState
                                readonly property bool busy: st === "syncing"
                                id: syncItem
                                visible: st === "syncing" || st === "conflict" || st === "offline"
                                anchors.verticalCenter: parent.verticalCenter
                                width: visible ? Theme.barIcon : 0
                                height: Theme.barIcon
                                Text {
                                    anchors.centerIn: parent
                                    text: syncItem.busy ? Theme.icRefresh
                                        : syncItem.st === "conflict" ? Theme.icCloudAlert
                                        : Theme.icCloudOff
                                    font.family: Theme.fontIcons; font.pixelSize: Theme.barIcon
                                    color: syncItem.st === "conflict" ? Theme.danger
                                         : syncItem.busy ? Theme.barAccentText : Theme.barTextMuted
                                    RotationAnimation on rotation {
                                        running: syncItem.busy
                                        loops: Animation.Infinite
                                        from: 0; to: 360
                                        duration: 1400
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Globals.openSync()
                                }
                            }

                            // ── comms ──
                            // Notifications — bell + count while the history holds anything
                            BarIcon {
                                visible: count > 0
                                anchors.verticalCenter: parent.verticalCenter
                                glyph: Theme.icBell
                                color: Theme.barAccentText
                                count: Globals.server ? Globals.server.trackedNotifications.values.length : 0
                            }
                            // Calendar — an event is running or starts within the hour
                            Text {
                                visible: bar.calSoon
                                anchors.verticalCenter: parent.verticalCenter
                                text: Theme.icCalendar
                                font.family: Theme.fontIcons; font.pixelSize: Theme.barIcon
                                color: ctlGroup.ink
                            }
                            // Remote (RFC-009): this computer is shared. A security
                            // indicator, not a bar preference — it shows whenever
                            // sharing is on; the accent + a count while someone
                            // is connected. Click → its Control Centre page.
                            BarIcon {
                                visible: RemoteState.sharing
                                anchors.verticalCenter: parent.verticalCenter
                                glyph: Theme.icShare
                                color: RemoteState.connectedCount > 0 ? Theme.barAccentText : ctlGroup.ink
                                count: RemoteState.connectedCount
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Shell.openQuickSettings("remote")
                                }
                            }
                            // The network — the glyph of the link that carries
                            // traffic (a cable that is the default route beats
                            // Wi-Fi). Muted while there is no internet yet: a
                            // cable still waiting for an address, Wi-Fi still
                            // joining; muted with a warning dot when the link is
                            // up but NetworkManager finds no internet behind it
                            // (or a sign-in page). Nothing when offline.
                            BarIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: NetState.barGlyph !== "" && Globals.barShows("wifi")
                                glyph: NetState.barGlyph
                                color: NetState.barMuted ? Theme.barTextMuted : ctlGroup.ink
                                dotOnly: true
                                tone: "warning"
                                count: NetState.barWarn ? 1 : 0
                            }
                            // Sound — always there, between the radios: the level as
                            // volume waves on the built-in speakers, and the DEVICE when
                            // output is somewhere else (headset · headphones · a speaker
                            // box). AudioState reads the sink's own PipeWire properties;
                            // nothing polls.
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: AudioState.outputGlyph
                                font.family: Theme.fontIcons; font.pixelSize: Theme.barIcon
                                color: AudioState.muted && AudioState.outputKind === "internal" ? Theme.barTextMuted : ctlGroup.ink
                                visible: AudioState.sink !== null && Globals.barShows("sound")
                            }
                            // Microphone open — an app has it (a link from the default
                            // source to a stream), in the accent so it reads as "live",
                            // the way a camera light does.
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Theme.icMic
                                font.family: Theme.fontIcons; font.pixelSize: Theme.barIcon
                                color: Theme.barAccentText
                                visible: AudioState.micInUse && Globals.barShows("mic")
                            }
                            // Bluetooth (only when adapter on); filled glyph when a device is connected
                            Text {
                                property var adapter: Bluetooth.defaultAdapter
                                property int conn: {
                                    if (!Bluetooth.devices) return 0
                                    var d = Bluetooth.devices.values, n = 0
                                    for (var i = 0; i < d.length; i++) if (d[i].connected) n++
                                    return n
                                }
                                anchors.verticalCenter: parent.verticalCenter
                                text: conn > 0 ? Theme.icBluetoothOn : Theme.icBluetooth
                                font.family: Theme.fontIcons; font.pixelSize: Theme.barIcon
                                color: ctlGroup.ink
                                visible: adapter && adapter.enabled && Globals.barShows("bluetooth")
                            }
                            // Power profile (leaf · balance · speedometer) — reflects tuned profile
                            Text {
                                visible: Globals.barShows("power")
                                anchors.verticalCenter: parent.verticalCenter
                                text: PowerProfiles.profile === PowerProfile.PowerSaver ? Theme.icLeaf
                                    : PowerProfiles.profile === PowerProfile.Performance ? Theme.icSpeed
                                    : Theme.icBalance
                                font.family: Theme.fontIcons; font.pixelSize: Theme.barIcon
                                color: ctlGroup.ink
                            }
                            // Battery — icon + always-on percentage
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.spaceXs
                                property var dev: UPower.displayDevice
                                property real pct: dev ? (dev.percentage <= 1 ? dev.percentage * 100 : dev.percentage) : 0
                                property bool charging: dev && (dev.state === UPowerDeviceState.Charging || dev.state === UPowerDeviceState.FullyCharged)
                                visible: dev && dev.isLaptopBattery && Globals.barShows("battery")
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: parent.charging ? Theme.icBolt
                                        : parent.pct >= 80 ? Theme.icBattFull
                                        : parent.pct >= 60 ? Theme.icBatt80
                                        : parent.pct >= 40 ? Theme.icBatt50
                                        : parent.pct >= 20 ? Theme.icBatt20
                                        : Theme.icBattEmpty
                                    font.family: Theme.fontIcons; font.pixelSize: Theme.barIcon
                                    // low battery keeps its alert colours; the bolt glyph
                                    // alone signals charging
                                    color: parent.pct <= 10 && !parent.charging ? Theme.danger
                                         : parent.pct <= 20 && !parent.charging ? Theme.warning
                                         : ctlGroup.ink
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Math.round(parent.pct) + "%"
                                    font.family: Theme.type.label.family
                                    font.pixelSize: Theme.barLarge ? Theme.fontSizeMd : Theme.fontSizeS
                                    font.features: ({ "tnum": 1 })
                                    color: ctlGroup.ink
                                }
                            }
                            // ── plugin bar-status glyphs (API 3) — after every
                            //    built-in, before the clock, in manifest order.
                            //    Hidden under the same Top bar key as the
                            //    plugin's bar widget (plugin:<id>); a glyph the
                            //    plugin hides takes no space. ──
                            Repeater {
                                model: PluginHost.barStatus
                                delegate: Loader {
                                    id: statusSlot
                                    required property var modelData
                                    anchors.verticalCenter: parent.verticalCenter
                                    active: PluginHost.barShown(modelData.id)
                                    // `shown` (a plain property), never item.visible — that reads back
                                    // the EFFECTIVE visibility and would lock the slot hidden
                                    visible: active && status === Loader.Ready && item && (item.shown === undefined || item.shown)
                                    source: "file://" + modelData.entry
                                    function feed() { PluginHost.inject(item, modelData.id, { screen: win.screen, barWindow: win, ink: ctlGroup.ink }) }
                                    Component.onCompleted: Log.debug("plugins", "bar-status slot for", modelData.id)
                                    onStatusChanged: {
                                        if (status === Loader.Error) Log.warn("plugins", modelData.id + "/bar-status failed to load (see the qml error above)")
                                        else if (status === Loader.Ready) { statusSlot.feed(); Log.debug("plugins", "bar-status", modelData.id, "ready", item.width + "x" + item.height, "shown", item.shown) }
                                    }
                                    Connections { target: ctlGroup; function onInkChanged() { if (statusSlot.status === Loader.Ready && statusSlot.item && ("ink" in statusSlot.item)) statusSlot.item.ink = ctlGroup.ink } }
                                    Connections { target: PluginHost; function onSettingsChanged() { if (statusSlot.status === Loader.Ready) PluginHost._giveSettings(statusSlot.item, statusSlot.modelData.id) } }
                                }
                            }

                            // the clock — date and time inside the pill, so the
                            // one button holds every status indicator plus the
                            // time (Bar card #10). Tabular figures keep the
                            // digits still; clicking the button opens Quick
                            // settings and the wheel changes the volume, as
                            // they did while the clock sat on its own.
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: bar.clockDate
                                color: Theme.textPrimary
                                font.family: Theme.type.bodyStrong.family
                                font.pixelSize: Theme.barLarge ? Theme.fontSizeLg : Theme.fontSizeMd
                                font.weight: Theme.fontWeightSemibold
                                font.features: ({ "tnum": 1 })
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: bar.clockTime
                                color: Theme.textPrimary
                                font.family: Theme.type.bodyStrong.family
                                font.pixelSize: Theme.barLarge ? Theme.fontSizeLg : Theme.fontSizeMd
                                font.weight: Theme.fontWeightSemibold
                                font.features: ({ "tnum": 1 })
                            }
                        }
                    }
                }
            }
        }
    }
}
