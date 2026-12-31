import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications

// Notifications — Quickshell IS the notification server now (replaces swaync).
// Live banners appear top-right (unless Do not disturb), GROUPED by app
// (design system: Notification).
//
//   banner    panelSm wide, surfaceRaised with a borderWidth1 borderSubtle
//             outline, the radiusRounded corner and the shadowFloat
//             elevation; spaceS of padding on top, spaceS + spaceXs on the
//             sides and the bottom
//   header    controlSm tall: the app icon on an iconMd radiusSlight tile,
//             the app's name in caption medium textSecondary, a dot and the
//             time in textMuted, and a close button that appears on hover
//   title     the body-strong style · body at most three lines in
//             textSecondary
//   media     an icon3xl (48) picture on the right, radiusPrimary
//   critical  a danger outline, and the title in danger behind a
//             triangle-alert glyph
//   grouped   the newest card over two spaceXs layers, with "N more from App"
//
// Clicking a banner focuses the window it came from (via its default action,
// falling back to focusing the app's window in Hyprland) and dismisses the
// group; right-clicking just dismisses it. The full list lives in Quick
// settings. The server is shared via Globals.server.
Scope {
    id: root

    property var popups: []
    property var groups: []   // [{ app (key), name, items:[n…], latest:n }] derived from popups
    readonly property bool anyReply: {
        for (var i = 0; i < root.groups.length; i++) if (root.groups[i].latest.hasInlineReply) return true
        return false
    }
    // arrival times, keyed by notification id — the protocol carries none, and
    // the header's time needs one
    property var arrived: ({})
    property double now: Date.now()
    Timer { interval: 1000; repeat: true; running: root.groups.length > 0; onTriggered: root.now = Date.now() }
    // the Writing guide's relative times: "now", then "2 min ago"
    function ago(id) {
        var t = root.arrived[id]
        if (t === undefined) return "now"
        var mins = Math.floor((root.now - t) / 60000)
        return mins < 1 ? "now" : mins + " min ago"
    }

    // the card's 5 s, when the app states no preference
    readonly property int defaultTimeout: 5000
    // How long each banner has left, keyed by notification id, kept HERE: a
    // group leaving rebuilds `groups`, which recreates every remaining
    // banner's delegate — a countdown living in the delegate restarted from
    // the top each time (a 10 s banner outlived a 5 s neighbour by 15 s).
    property var leftMs: ({})
    function totalFor(n) { return n.expireTimeout > 0 ? Math.round(n.expireTimeout) : root.defaultTimeout }

    // The app's actions as buttons: everything but "default" (which the
    // card's click runs), the first two — the Notification card's limit. A
    // NotificationAction carries `identifier`, `text` and `invoke()`.
    function buttonActions(n) {
        var out = []
        try {
            var acts = n && n.actions ? n.actions : []
            for (var i = 0; i < acts.length && out.length < 2; i++)
                if (acts[i].identifier !== "default") out.push(acts[i])
        } catch (e) {}
        return out
    }
    // run one and dismiss the banner (invoke() closes the notification itself
    // unless the app asked for it to stay resident; the group leaves either way)
    function runAction(a, grp) {
        try { a.invoke() } catch (e) {}
        root.removeGroup(grp)
    }

    function pushPopup(n) {
        var a = root.popups.slice(); a.push(n); root.popups = a
        root.arrived[n.id] = Date.now()
        root.leftMs[n.id] = root.totalFor(n)
        root.rebuild()
    }
    function removePopup(n) { root.popups = root.popups.filter(function (x) { return x !== n }); root.rebuild() }
    function removeGroup(grp) { root.popups = root.popups.filter(function (x) { return grp.items.indexOf(x) < 0 }); root.rebuild() }

    function rebuild() {
        var by = {}, order = []
        for (var i = 0; i < root.popups.length; i++) {
            var n = root.popups[i], k = Globals.noteGroupKey(n)
            if (!by[k]) { by[k] = { app: k, name: Globals.noteAppName(n), items: [] }; order.push(k) }
            by[k].items.push(n)
        }
        var gs = []
        for (var j = 0; j < order.length; j++) { var grp = by[order[j]]; grp.latest = grp.items[grp.items.length - 1]; gs.push(grp) }
        root.groups = gs
    }

    // A click on a banner: go to the app's window (its workspace comes with
    // it), or open the app when it has none (Globals.openNotification).
    function focusFrom(n) { Globals.openNotification(n) }

    NotificationServer {
        id: server
        keepOnReload: false
        bodySupported: true
        // bodies are drawn as plain text, so say so: an app that is told "markup"
        // escapes its text and "Q&A" arrives as "Q&amp;A"
        bodyMarkupSupported: false
        // a phone's notification carries the sender as its title and the phone
        // app's name apart (kdeconnectd checks for this hint), and a reply is
        // typed in the card, never in KDE Connect's own dialog
        extraHints: ["x-kde-display-appname"]
        inlineReplySupported: true
        imageSupported: true
        actionsSupported: true
        Component.onCompleted: Globals.server = server
        onNotification: function (n) {
            n.tracked = true                 // keep in trackedNotifications (history)
            // The sender may close it itself — KDE Connect does at the end of a
            // call, a download bar does when it finishes. Without this the
            // toast outlived the notification and sat there until its own
            // timer, or forever when it was replaced in place every second.
            n.closed.connect(function () { root.removePopup(n) })
            // game mode keeps banners in the list too, without flipping DND
            if (!Globals.dnd && !GameMode.on) Globals.playSound("message-new-instant")
            if (!Globals.dnd && !GameMode.on) root.pushPopup(n)
        }
    }

    // ── the grouped banner stack, top-right, below the bar ────────────────
    PanelWindow {
        visible: root.groups.length > 0 && !Globals.dnd && !GameMode.on
        color: "transparent"
        exclusiveZone: 0
        WlrLayershell.namespace: "quickshell:notifications"
        WlrLayershell.layer: WlrLayer.Overlay
        anchors { top: true; right: true; left: true; bottom: true }
        // a reply field needs the keyboard: a click on it takes it, nothing else does
        WlrLayershell.keyboardFocus: root.anyReply ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        // Only the banner column grabs pointer input; the rest is click-through.
        mask: Region { item: toastColumn }

        Column {
            id: toastColumn
            anchors.top: parent.top
            anchors.right: parent.right
            // the layer already sits below the bar's exclusive zone
            anchors.topMargin: Theme.windowGap
            anchors.rightMargin: Theme.windowGap
            spacing: Theme.windowGap
            // fade plus a slideOffset slide from the right edge, at durBase
            add: Transition {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.durBase; easing.type: Theme.ease }
                NumberAnimation { property: "x"; from: Theme.reduceMotion ? 0 : Theme.slideOffset; to: 0
                                  duration: Theme.durBase; easing.type: Theme.ease }
            }
            move: Transition {
                NumberAnimation { properties: "x,y"; duration: Theme.durBase; easing.type: Theme.ease }
            }

            Repeater {
                model: root.groups
                delegate: Item {
                    id: groupItem
                    required property var modelData
                    readonly property var latest: modelData.latest
                    // from the phone (Mobile): the accent outline, the phone chip
                    readonly property var phone: Globals.phoneNote(latest)
                    readonly property int count: modelData.items.length
                    readonly property bool critical: latest.urgency === NotificationUrgency.Critical
                    width: Theme.panelSm
                    height: card.height + (count > 1 ? Theme.spaceS + Theme.spaceXs + more.height + Theme.spaceXs : 0)

                    // the actions the app offers, as buttons (the card: up to
                    // two, secondary then ghost); "default" is the click on
                    // the card itself, so it is not one of them
                    readonly property var actions: root.buttonActions(groupItem.latest)

                    // Expire the whole group together, on the latest
                    // notification's timeout. Quickshell 0.3.2 hands
                    // `expireTimeout` over in MILLISECONDS, as the protocol
                    // sends it (probed in the nest: notify-send -t 10000 → 10000;
                    // its docs say seconds — do not "fix" this to × 1000): -1
                    // = no preference → the card's 5 s, 0 = never → stays.
                    // A critical banner stays until dismissed (Notification
                    // card). Hovering the banner pauses the countdown, as the
                    // Toast's does — the old one-shot Timer ran on regardless.
                    readonly property bool stays: groupItem.critical || groupItem.latest.expireTimeout === 0
                    // ONE wake-up per banner, not a 20 Hz tick (a timer that
                    // wakes for nothing costs battery on panel-self-refresh
                    // hardware, Globals.lowPower): a single shot for what is
                    // left; hovering stops it and keeps the remainder in
                    // root.leftMs (by id — delegates are rebuilt when a group
                    // leaves, so a rebuild saves it too and the new delegate
                    // carries on from there).
                    Timer {
                        id: expire
                        property double startedAt: 0
                        readonly property bool live: !groupItem.stays && !cardHover.hovered && !replyField.focused
                        readonly property var nid: groupItem.latest ? groupItem.latest.id : -1
                        function left() {
                            return root.leftMs[expire.nid] !== undefined ? root.leftMs[expire.nid] : root.totalFor(groupItem.latest)
                        }
                        function arm() {
                            expire.stop()
                            if (!expire.live) return
                            expire.interval = Math.max(1, expire.left())
                            expire.startedAt = Date.now()
                            expire.start()
                        }
                        function pause() {
                            if (!expire.running) return
                            root.leftMs[expire.nid] = Math.max(1, expire.interval - (Date.now() - expire.startedAt))
                            expire.stop()
                        }
                        onLiveChanged: expire.live ? expire.arm() : expire.pause()
                        onNidChanged: expire.arm()
                        Component.onCompleted: expire.arm()
                        Component.onDestruction: expire.pause()
                        onTriggered: root.removeGroup(groupItem.modelData)
                    }

                    // the stack: two layers peeking out below the newest card
                    Rectangle {
                        visible: groupItem.count > 1
                        anchors.top: card.bottom; anchors.topMargin: -(Theme.spaceMd - Theme.spaceXs)
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - 2 * Theme.spaceS
                        height: Theme.spaceMd
                        radius: Theme.radiusRounded
                        color: Theme.surfaceRaised
                        border.color: Theme.borderSubtle; border.width: Theme.borderWidth1
                        z: -1
                    }
                    Rectangle {
                        visible: groupItem.count > 2
                        anchors.top: card.bottom; anchors.topMargin: -(Theme.spaceMd - 2 * Theme.spaceXs)
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - 2 * Theme.spaceMd
                        height: Theme.spaceMd
                        radius: Theme.radiusRounded
                        color: Theme.surfaceRaised
                        border.color: Theme.borderSubtle; border.width: Theme.borderWidth1
                        z: -2
                    }

                    Rectangle {
                        id: card
                        width: parent.width
                        height: col.implicitHeight + Theme.spaceS + Theme.spaceS + Theme.spaceXs
                        radius: Theme.radiusRounded
                        color: Theme.surfaceRaised
                        border.color: groupItem.critical ? Theme.danger : groupItem.phone ? Theme.accent : Theme.borderSubtle
                        border.width: Theme.borderWidth1
                        layer.enabled: true
                        layer.effect: Elevation {}
                        // hover over ANY part of the card (its buttons included)
                        // pauses the countdown
                        HoverHandler { id: cardHover }

                        Column {
                            id: col
                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                            anchors.leftMargin: Theme.spaceS + Theme.spaceXs
                            anchors.rightMargin: Theme.spaceS + Theme.spaceXs
                            anchors.topMargin: Theme.spaceS
                            spacing: Theme.spaceS

                            // ── header: app icon, name, time, count, close ──
                            Item {
                                width: parent.width
                                height: Theme.controlSm
                                Row {
                                    id: head
                                    anchors.left: parent.left
                                    anchors.right: closeBtn.left; anchors.rightMargin: Theme.spaceXs
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Theme.spaceXs
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Theme.iconMd; height: Theme.iconMd
                                        radius: Theme.radiusSlight
                                        color: Theme.surfaceHover
                                        clip: true
                                        Glyph {
                                            visible: !!groupItem.phone && groupItem.phone.icon === ""
                                            anchors.centerIn: parent
                                            text: Theme.icPhone; font.pixelSize: Theme.iconSm
                                        }
                                        Image {
                                            anchors.fill: parent
                                            sourceSize.width: 2 * Theme.iconMd; sourceSize.height: 2 * Theme.iconMd
                                            mipmap: true
                                            fillMode: groupItem.phone ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                                            source: {
                                                var n = groupItem.latest
                                                if (groupItem.phone) return groupItem.phone.icon
                                                if (n.appIcon && n.appIcon != "") return Globals.iconPath(n.appIcon, "dialog-information")
                                                return Globals.iconPath("dialog-information")
                                            }
                                        }
                                    }
                                    Text {
                                        textFormat: Text.PlainText
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: groupItem.modelData.name || "Notification"
                                        color: Theme.textSecondary
                                        font.family: Theme.type.caption.family
                                        font.pixelSize: Theme.type.caption.size
                                        font.weight: Theme.fontWeightMedium
                                        elide: Text.ElideRight
                                        width: Math.min(implicitWidth, head.width - Theme.icon3xl)
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "· " + root.ago(groupItem.latest.id)
                                        color: Theme.textMuted
                                        font.family: Theme.type.caption.family
                                        font.pixelSize: Theme.type.caption.size
                                    }
                                    PhoneChip {
                                        visible: !!groupItem.phone
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: groupItem.phone ? groupItem.phone.phone : ""
                                        maxWidth: head.width - Theme.iconMd - Theme.icon3xl - Theme.icon3xl
                                    }
                                    Badge {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: groupItem.count > 1
                                        count: groupItem.count
                                    }
                                }
                                // the close button only shows while the pointer is over the banner
                                Rectangle {
                                    id: closeBtn
                                    anchors.right: parent.right; anchors.rightMargin: -Theme.spaceXs
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.controlSm; height: Theme.controlSm
                                    radius: Theme.radiusPrimary
                                    visible: cardMa.containsMouse || closeMa.containsMouse
                                    color: closeMa.containsMouse ? Theme.surfaceHover : "transparent"
                                    Behavior on color { ColorAnimation { duration: Theme.durFast; easing.type: Theme.easeFast } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: Theme.icClose
                                        font.family: Theme.fontIcons; font.pixelSize: Theme.iconSm
                                        color: Theme.textSecondary
                                    }
                                    MouseArea {
                                        id: closeMa
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.removeGroup(groupItem.modelData)
                                    }
                                }
                            }

                            // ── title, body and the optional picture ──
                            Row {
                                width: parent.width
                                spacing: Theme.spaceS + Theme.spaceXs
                                Column {
                                    id: content
                                    width: parent.width - (media.visible ? media.width + parent.spacing : 0)
                                    spacing: Theme.spaceXxs
                                    Row {
                                        width: parent.width
                                        spacing: Theme.spaceXs
                                        Text {
                                            visible: groupItem.critical
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: Theme.icWarning
                                            font.family: Theme.fontIcons; font.pixelSize: Theme.iconMd
                                            color: Theme.danger
                                        }
                                        Text {
                                            textFormat: Text.PlainText
                                            width: parent.width - (groupItem.critical ? Theme.iconMd + parent.spacing : 0)
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: groupItem.latest.summary || ""
                                            color: groupItem.critical ? Theme.danger : Theme.textPrimary
                                            font.family: Theme.type.bodyStrong.family
                                            font.pixelSize: Theme.type.bodyStrong.size
                                            font.weight: Theme.type.bodyStrong.weight
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Text {
                                        width: parent.width
                                        visible: text.length > 0
                                        text: groupItem.latest.body || ""
                                        color: Theme.textSecondary
                                        font.family: Theme.type.body.family
                                        font.pixelSize: Theme.type.body.size
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 3
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                    }
                                }
                                Rectangle {
                                    id: media
                                    visible: !groupItem.phone && img.source != ""
                                    width: Theme.icon3xl; height: Theme.icon3xl
                                    radius: Theme.radiusPrimary
                                    color: Theme.surfaceHover
                                    clip: true
                                    Image {
                                        id: img
                                        anchors.fill: parent; fillMode: Image.PreserveAspectCrop
                                        sourceSize.width: 2 * Theme.icon3xl; sourceSize.height: 2 * Theme.icon3xl
                                        mipmap: true
                                        source: {
                                            var n = groupItem.latest
                                            return (n.image && n.image != "") ? n.image : ""
                                        }
                                    }
                                }
                            }

                            // ── the app's actions: up to two sm buttons sharing
                            //    the width, secondary first, then ghost ──
                            Row {
                                id: actRow
                                visible: groupItem.actions.length > 0
                                width: parent.width
                                spacing: Theme.spaceS
                                Repeater {
                                    model: groupItem.actions
                                    delegate: QsButton {
                                        required property var modelData
                                        required property int index
                                        width: (actRow.width - (groupItem.actions.length - 1) * actRow.spacing) / groupItem.actions.length
                                        variant: index === 0 ? "secondary" : "ghost"
                                        label: modelData.text || modelData.identifier || ""
                                        onGo: root.runAction(modelData, groupItem.modelData)
                                    }
                                }
                            }

                            // ── inline reply, for any notification that offers it ──
                            NoteReply {
                                id: replyField
                                visible: !!groupItem.latest.hasInlineReply
                                note: groupItem.latest
                                onSent: root.removeGroup(groupItem.modelData)
                            }
                        }
                        MouseArea {
                            id: cardMa
                            // under the column: the close button and the action
                            // buttons (its children) take their own clicks
                            z: -1
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: function (m) {
                                if (m.button === Qt.RightButton) { root.removeGroup(groupItem.modelData); return }
                                root.focusFrom(groupItem.latest)        // go to the window that notified
                                root.removeGroup(groupItem.modelData)   // dismiss the whole group
                            }
                        }
                    }

                    // "N more from App", below the stack
                    Text {
                        textFormat: Text.PlainText
                        id: more
                        visible: groupItem.count > 1
                        anchors.top: card.bottom; anchors.topMargin: Theme.spaceS + Theme.spaceXs
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: (groupItem.count - 1) + " more from " + (groupItem.modelData.name || "this app")
                        color: Theme.textMuted
                        font.family: Theme.type.caption.family
                        font.pixelSize: Theme.type.caption.size
                    }
                }
            }
        }
    }
}
