import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs

// ewe.dock — PinnedApps: the pinned-apps / launcher box that pops up above
// the dock's sheep button. Empty search → your pinned apps; type → filter
// all installed apps. Click a tile to launch; click its pin badge to
// pin/unpin (persisted by the shell: Shell.setPinned → ewe-conf apps.pinned).
// `host` is the Dock root: its launcherOpen / launcherAnchorX flags and its
// isPinned / setPinned. Layer namespace quickshell:launcher (the Hyprland
// layer rules and the blur rule match it by name). Themed from Theme.
Scope {
    id: root
    required property var host
    property string query: ""

    function entryForId(id) {
        var want = String(id || "").replace(/\.desktop$/, "")
        var a = DesktopEntries.applications ? DesktopEntries.applications.values : []
        for (var i = 0; i < a.length; i++) if (a[i] && a[i].id === want) return a[i]
        return null
    }
    readonly property var allApps: {
        var a = DesktopEntries.applications ? DesktopEntries.applications.values.slice() : []
        a = a.filter(function (x) { return x && !x.noDisplay })
        a.sort(function (x, y) { return (x.name || "").localeCompare(y.name || "") })
        return a
    }
    function shownApps() {
        var q = root.query.trim().toLowerCase()
        if (q === "") {
            var out = []
            var p = root.host.pinnedApps || []
            for (var i = 0; i < p.length; i++) { var e = root.entryForId(p[i]); if (e) out.push(e) }
            return out
        }
        return root.allApps.filter(function (e) { return (e.name || "").toLowerCase().indexOf(q) >= 0 }).slice(0, 24)
    }
    // focus-or-launch: a running app's window is jumped to; `fresh` (middle
    // click) forces a new instance anyway
    function launch(e, fresh) { Globals.launchEntry(e, fresh); root.host.launcherOpen = false }

    // ── a tile's right-click menu (ContextMenu, Dock 1.4): Open, New
    //    window, the entry's desktop actions, Pin / Unpin, Show in Komble
    //    (`komble --search=<name>`). The search field keeps the keyboard and
    //    forwards keys while the menu is open ──
    ContextMenu { id: tileMenu; name: "dock-apps-menu"; takesKeyboard: false }
    Connections { target: root.host; function onLauncherOpenChanged() { if (!root.host.launcherOpen) tileMenu.close() } }
    function tileMenu(e, did) {
        var pinned = root.host.isPinned(did)
        var out = [{ header: e.name || "" },
                   { label: "Open", action: function () { root.launch(e, false) } },
                   { label: "New window", icon: Theme.icPlus, action: function () { root.launch(e, true) } }]
        var acts = e.actions || []
        if (acts.length > 0) {
            out.push({ separator: true })
            for (var i = 0; i < acts.length; i++) (function (a) {
                out.push({ label: a.name || "", action: function () { a.execute(); root.host.launcherOpen = false } })
            })(acts[i])
        }
        out.push({ separator: true })
        out.push({ label: pinned ? "Unpin from dock" : "Pin to dock", icon: pinned ? Theme.icPinOff : Theme.icPin,
                   action: function () { root.host.setPinned(did, !pinned) } })
        out.push({ label: "Show in Komble", icon: Theme.icStore,
                   action: function () { root.host.launcherOpen = false; Shell.openStore("search=" + (e.name || "")) } })
        return out
    }

    // Latch the monitor when opening — binding `screen` to focusedMonitor makes it
    // churn under focus-follows-mouse (surface remaps → visible blink).
    property var openScreen: null
    function focusedScreen() {
        var fm = Hyprland.focusedMonitor, ss = Quickshell.screens
        if (fm) for (var i = 0; i < ss.length; i++) if (ss[i].name === fm.name) return ss[i]
        return ss.length > 0 ? ss[0] : null
    }
    Component.onCompleted: root.openScreen = root.focusedScreen()

    PanelWindow {
        id: win
        visible: root.host.launcherOpen || win.held
        screen: root.openScreen
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        WlrLayershell.namespace: "quickshell:launcher"
        anchors { top: true; bottom: true; left: true; right: true }

        // `held` keeps the window mapped through the close animation; set on
        // OPEN so no signal-order race can unmap it early (see Overview.qml)
        property bool held: false
        Timer { id: closeTimer; interval: Math.max(1, Theme.durSlow + Theme.durFast); onTriggered: win.held = false }
        Connections { target: root.host; function onLauncherOpenChanged() {
            if (root.host.launcherOpen) { closeTimer.stop(); win.held = true; root.openScreen = root.focusedScreen(); root.query = ""; searchIn.text = ""; searchIn.forceActiveFocus() }
            else closeTimer.restart()
        } }

        MouseArea { anchors.fill: parent; onClicked: root.host.launcherOpen = false }

        Rectangle {
            id: box
            // kept spaceS + spaceXs from the screen edges, centred over the
            // dock's sheep button (Launcher panel card, "Placement")
            readonly property int edgeGap: Theme.spaceS + Theme.spaceXs
            x: Math.max(edgeGap, Math.min(parent.width - width - edgeGap, root.host.launcherAnchorX - width / 2))
            // the dock's own strip (its items + spaceS padding each side,
            // windowGap above the edge) plus the card's spaceS + spaceXs gap
            // above it — follows the dock's size (Shell.bottomInset)
            readonly property int dockGap: Shell.bottomInset + edgeGap
            // one grid tile, and a panel five rows tall, so the search field
            // stays put while results come and go (the grid scrolls past it)
            readonly property int tileH: Theme.controlXl + Theme.lineHeightXs + 2 * Theme.spaceS + Theme.spaceXs
            readonly property int fullH: 2 * edgeGap + Theme.controlMd + 2 * edgeGap
                                         + sectionTitle.implicitHeight + 5 * tileH + 4 * Theme.spaceXxs
            width: Theme.panelSm
            height: Math.min(fullH, parent.height - dockGap - 2 * edgeGap)
            radius: Theme.radiusRounded
            color: Theme.surfaceRaised
            border.color: Theme.borderSubtle; border.width: Theme.borderWidth1
            opacity: root.host.launcherOpen ? 1 : 0
            // a dock panel opens and closes with a plain fade — no slide
            y: Math.max(edgeGap, parent.height - height - dockGap)
            Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Theme.ease } }
            layer.enabled: true
            layer.effect: Elevation {}

            MouseArea { anchors.fill: parent }   // swallow
            Keys.onEscapePressed: root.host.launcherOpen = false

            Column {
                anchors.fill: parent
                anchors.margins: Theme.spaceS + Theme.spaceXs
                spacing: Theme.spaceS + Theme.spaceXs

                // ── Search field (design system: Search field, md) ──
                Rectangle {
                    width: parent.width; height: Theme.controlMd
                    radius: Theme.radiusPrimary
                    color: Theme.surfaceSunken
                    border.width: Theme.fieldBorderWidth
                    border.color: searchIn.activeFocus ? Theme.focusRing
                                : fieldHov.hovered ? Theme.textMuted : Theme.borderStrong
                    Behavior on border.color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                    HoverHandler { id: fieldHov }
                    Text {
                        id: searchGlyph
                        anchors.left: parent.left; anchors.leftMargin: Theme.spaceS
                        anchors.verticalCenter: parent.verticalCenter
                        text: Theme.icSearch
                        font.family: Theme.fontIcons; font.pixelSize: Theme.iconMd
                        color: Theme.textMuted
                    }
                    TextInput {
                        id: searchIn
                        anchors.fill: parent
                        anchors.leftMargin: Theme.spaceS + Theme.iconMd + Theme.spaceXs
                        anchors.rightMargin: Theme.spaceS
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.textPrimary
                        font.family: Theme.type.body.family
                        font.pixelSize: Theme.type.body.size
                        clip: true
                        selectionColor: Theme.accent
                        onTextChanged: root.query = text
                        // Esc clears the query, a second Esc closes the panel
                        Keys.onPressed: function (ev) {
                            if (tileMenu.handleKey(ev)) { ev.accepted = true; return }      // an open tile menu takes the keys first
                            if (ev.key === Qt.Key_Escape) { if (searchIn.text !== "") searchIn.text = ""; else root.host.launcherOpen = false; ev.accepted = true }
                        }
                        onAccepted: { var a = root.shownApps(); if (a.length > 0) root.launch(a[0]) }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: searchIn.text.length === 0
                            text: "Search apps"
                            color: Theme.textMuted; font: searchIn.font
                        }
                    }
                }

                // the card's own 12px gap, so the heading keeps no extra lead-in
                SectionTitle { id: sectionTitle; width: parent.width; first: true; text: root.query.trim() === "" ? "Pinned" : "Results" }

                // ── empty states (design system: Empty state, compact) ──
                Column {
                    width: parent.width
                    visible: root.shownApps().length === 0
                    spacing: Theme.spaceXs
                    topPadding: Theme.spaceMd
                    readonly property bool searching: root.query.trim() !== ""
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Theme.controlLg; height: Theme.controlLg
                        radius: Theme.radiusFull
                        color: Theme.surfaceHover
                        Text {
                            anchors.centerIn: parent
                            text: parent.parent.searching ? Theme.icSearchOff : Theme.icPin
                            font.family: Theme.fontIcons; font.pixelSize: Theme.iconMd
                            color: Theme.textSecondary
                        }
                    }
                    Text {
                        textFormat: Text.PlainText
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        text: parent.searching ? "No apps match “" + root.query.trim() + "”" : "No pinned apps yet"
                        color: Theme.textPrimary
                        font.family: Theme.type.bodyStrong.family
                        font.pixelSize: Theme.type.bodyStrong.size
                        font.weight: Theme.fontWeightSemibold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: parent.searching ? "Check the spelling, or find more apps in Komble."
                                               : "Search for an app and use its pin to keep it here."
                        color: Theme.textSecondary
                        font.family: Theme.type.body.family
                        font.pixelSize: Theme.type.body.size
                    }
                    // secondary button — the one way on from a dead end
                    Rectangle {
                        visible: parent.searching
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: kombleLbl.implicitWidth + 2 * (Theme.spaceS + Theme.spaceXs)
                        height: Theme.controlMd
                        radius: Theme.radiusPrimary
                        color: kombleMa.pressed ? Theme.surfacePressed
                             : kombleMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised
                        border.color: Theme.borderStrong; border.width: Theme.borderWidth1
                        Behavior on color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                        Text {
                            id: kombleLbl
                            anchors.centerIn: parent
                            text: "Open Komble"
                            color: Theme.textPrimary
                            font.family: Theme.type.body.family
                            font.pixelSize: Theme.type.body.size
                            font.weight: Theme.fontWeightMedium
                        }
                        MouseArea {
                            id: kombleMa
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.host.launcherOpen = false; Shell.openStore() }
                        }
                    }
                }

                // ── app grid: 4 columns of grid app tiles ──
                Flickable {
                    width: parent.width
                    height: parent.height - y
                    contentHeight: grid.implicitHeight
                    clip: true; boundsBehavior: Flickable.StopAtBounds
                    Grid {
                        id: grid
                        width: parent.width; columns: 4
                        rowSpacing: Theme.spaceXxs; columnSpacing: 0
                        Repeater {
                            model: root.shownApps()
                            delegate: Item {
                                id: tile
                                required property var modelData
                                width: grid.width / 4
                                height: box.tileH
                                readonly property string did: (modelData.id || "") + (String(modelData.id).match(/\.desktop$/) ? "" : ".desktop")
                                readonly property bool pinned: root.host.isPinned(tile.did)
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: Theme.spaceXxs
                                    radius: Theme.radiusPrimary
                                    color: tMa.containsMouse ? Theme.surfaceHover : "transparent"
                                    Behavior on color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                                }
                                Column {
                                    anchors.centerIn: parent; spacing: Theme.spaceXs
                                    Image {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: Theme.controlXl; height: Theme.controlXl
                                        sourceSize.width: 2 * Theme.controlXl; sourceSize.height: 2 * Theme.controlXl
                                        mipmap: true
                                        source: ("appIconPath" in Shell) ? Shell.appIconPath(modelData.icon, "application-x-executable")   // ewe 0.55: sees icons installed after the shell started
                                                : Quickshell.iconPath(modelData.icon || "application-x-executable", "application-x-executable")   // a generic app icon when the entry names none
                                    }
                                    Text {
                                        textFormat: Text.PlainText
                                        width: tile.width - 2 * Theme.spaceS
                                        horizontalAlignment: Text.AlignHCenter
                                        text: modelData.name || ""
                                        color: Theme.textSecondary
                                        font.family: Theme.type.caption.family
                                        font.pixelSize: Theme.type.caption.size
                                        elide: Text.ElideRight; maximumLineCount: 1
                                    }
                                }
                                MouseArea {
                                    id: tMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                    onClicked: function (mouse) {
                                        if (mouse.button === Qt.RightButton) { tileMenu.items = root.tileMenu(tile.modelData, tile.did); tileMenu.openAt(tMa, mouse.x, mouse.y) }
                                        else root.launch(tile.modelData, mouse.button === Qt.MiddleButton)
                                    }
                                }
                                // pin badge — top right, on hover; always on (and
                                // accent) for a pinned app only while searching,
                                // since every tile of the Pinned view is pinned
                                Rectangle {
                                    anchors.right: parent.right; anchors.rightMargin: Theme.spaceS
                                    anchors.top: parent.top; anchors.topMargin: Theme.spaceXxs
                                    width: Theme.iconLg + Theme.spaceXxs; height: width
                                    radius: Theme.radiusFull
                                    visible: tMa.containsMouse || pMa.containsMouse
                                             || (tile.pinned && root.query.trim() !== "")
                                    color: tile.pinned ? Theme.accent : Theme.surfaceOverlay
                                    border.width: Theme.borderWidth1
                                    border.color: tile.pinned ? Theme.accent
                                                : pMa.containsMouse ? Theme.borderStrong : Theme.borderSubtle
                                    Behavior on color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: Theme.icPin
                                        font.family: Theme.fontIcons; font.pixelSize: Theme.iconXs
                                        color: tile.pinned ? Theme.onAccent
                                             : pMa.containsMouse ? Theme.textPrimary : Theme.textSecondary
                                    }
                                    MouseArea { id: pMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.host.setPinned(tile.did, !tile.pinned) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
