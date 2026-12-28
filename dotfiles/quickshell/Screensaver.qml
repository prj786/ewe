import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import Quickshell.Hyprland

// Screensaver — the quiet idle overlay across all outputs (design system:
// Screensaver). NOT a lock: any key/click/motion dismisses it (flip "Require
// password" on Settings → Screensaver to idle straight into the real session
// lock instead). Timing is owned by hypridle via the generated
// hypridle.conf, whose listeners call `qs ipc call saver show` / `hide`;
// on-resume also hides it, so even if the overlay misses an input the
// compositor's resume signal dismisses it.
//
//   ground  `black`, and EWE DARK whatever the scheme (the decision list) —
//           the neutral ramp is the same in every scheme, so the ink comes
//           from its Ewe Dark steps
//   clock   the display-xl style (fontSize6xl, weight 300) with tabular
//           figures, over the date in fontSizeXl
//   blank   nothing at all
//   dim     the pre-lock warning: black at 55% over durDim (1.5 s), cleared
//           at durBase the moment anything happens
Scope {
    id: root

    IpcHandler {
        target: "saver"
        // gate on the setting so a stale hypridle config can't flash the saver
        function show(): void { Globals.saverDimming = false; if (Globals.saverEnabled && !Globals.saverLock) Globals.saverActive = true }
        function hide(): void { Globals.saverActive = false; Globals.saverDimming = false }
        function toggle(): void { Globals.saverActive = !Globals.saverActive }
        // the grace period: hypridle fires this shortly before the first
        // irreversible stage, and fires undim the moment you touch anything
        function dim(): void { Globals.saverDimming = true }
        function undim(): void { Globals.saverDimming = false }
        // why idle is (not) held off right now — the test driver and
        // troubleshooting read it
        function inhibited(): string { return JSON.stringify({ media: root.mediaPlaying, fullscreen: root.fullscreenFocused, call: root.callActive }) }
    }

    // ── pre-lock dim ─────────────────────────────────────────────────────────
    // Click-through by design: this must never swallow the very input meant to
    // cancel it. hypridle's on-resume is what clears it — the overlay is purely
    // something to look at. Fades in slowly enough to read as a warning, out
    // quickly enough to feel like a wake.
    //
    // But that on-resume can be LOST: a Settings apply restarts hypridle
    // (pkill + relaunch) and the new instance knows nothing about a dim the old
    // one fired; the IPC can also land on a dying shell. A lost undim used to
    // leave this 55%-black overlay up permanently — at 100% backlight the panel
    // reads "dim and no brightness key fixes it" (observed live 2026-08-13).
    // Backstops, cheapest-first: unlocking proves presence → undim; waking from
    // sleep → undim (hypridle re-dims if idle genuinely continues); and a
    // watchdog — dim is a ~20 s grace before the lock stage, so if two minutes
    // pass with neither lock nor saver arriving, the idle pipeline stalled and
    // the warning no longer means anything → clear it.
    Connections {
        target: Globals
        function onLockedChanged() { if (!Globals.locked) Globals.saverDimming = false }
        function onSaverDimmingChanged() { Globals.saverDimming ? dimWatchdog.restart() : dimWatchdog.stop() }
    }
    Connections {
        target: Resume
        function onResyncPower() { Globals.saverDimming = false }
    }
    Timer {
        id: dimWatchdog
        interval: 120000
        onTriggered: {
            if (Globals.saverDimming && !Globals.locked && !Globals.saverActive) {
                Log.warn("saver", "dim overlay up 2 min with no lock/saver following — clearing (missed hypridle on-resume)")
                Globals.saverDimming = false
            }
        }
    }
    Variants {
        model: Quickshell.screens
        PanelWindow {
            required property var modelData
            screen: modelData
            visible: Globals.saverDimming || dimRect.opacity > 0.01
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}
            WlrLayershell.namespace: "quickshell:saver-dim"
            WlrLayershell.layer: WlrLayer.Overlay
            anchors { top: true; bottom: true; left: true; right: true }
            Rectangle {
                id: dimRect
                anchors.fill: parent
                color: Theme.black
                // 0.55 is the card's own figure; the token set has no
                // opacity step for it (reported as a gap)
                opacity: Globals.saverDimming ? 0.55 : 0
                Behavior on opacity {
                    NumberAnimation {
                        duration: Globals.saverDimming ? Theme.durDim : Theme.durBase
                        easing.type: Globals.saverDimming ? Theme.easeDim : Theme.ease
                    }
                }
            }
        }
    }

    // Auto idle-inhibit: playing media or a fullscreen focused window holds a
    // wayland idle inhibitor (same mechanism as the Insomnia add-on, own 1px surface), so
    // NO idle stage fires — saver, lock or suspend. Most video players inhibit
    // on their own; this covers the ones that don't and audio-only playback.
    // Mpris publishes isPlaying as a change signal, so a plain binding re-evaluates
    // on its own — the old 5 s poll was ~17k wakeups a day to usually learn nothing.
    // Note the loop deliberately does NOT break early: every player's isPlaying has
    // to be read for the binding to depend on it, or a later player starting would
    // go unnoticed.
    readonly property bool mediaPlaying: {
        var ps = Mpris.players.values, on = false
        for (var i = 0; i < ps.length; i++) if (ps[i].isPlaying) on = true
        return on
    }
    // An open capture stream (mic in use) is the one reliable "on a call" signal:
    // Slack/Discord/browser huddles publish no MPRIS player and aren't fullscreen,
    // which is how a huddle idle-dimmed and locked mid-call on 2026-08-13. Event-
    // driven via `pactl subscribe` — zero wakeups while nothing touches the mic.
    property bool callActive: false
    // pactl is a DIRECT child on purpose: the old `sh -c "pactl | grep"` form
    // meant quickshell only ever killed the sh, and every component reload
    // orphaned the pipeline — 64 immortal `pactl subscribe` processes later
    // (2026-08-30), pipewire-pulse hit its client cap and audio control died
    // session-wide. The filter lives here instead.
    // setpriv --pdeathsig: a direct child still outlives a shell that EXITS
    // rather than reloads — "Wayland connection broke" is exit(255), no
    // destructors — and KillMode=process (ewe.service) deliberately leaves the
    // cgroup alone, so every shell restart stacked another immortal pactl
    // ("Found left-over process 1444 (pactl) in control group", 2026-09-08).
    // The kernel now SIGTERMs it the moment its parent is gone, whatever way.
    Process {
        id: micEvents
        running: true
        command: ["setpriv", "--pdeathsig", "TERM", "--", "pactl", "subscribe"]
        stdout: SplitParser { onRead: line => { if (line.indexOf("source-output") !== -1) micProbeDebounce.restart() } }
        onExited: micEventsRespawn.restart()   // pipewire restarted under us
    }
    Timer { id: micEventsRespawn; interval: 3000; onTriggered: micEvents.running = true }
    Timer { id: micProbeDebounce; interval: 400; onTriggered: { micProbe.running = false; micProbe.running = true } }
    Process {
        id: micProbe
        command: ["sh", "-c", "pactl list short source-outputs 2>/dev/null | wc -l"]
        stdout: StdioCollector { onStreamFinished: root.callActive = parseInt(this.text.trim() || "0") > 0 }
    }
    Component.onCompleted: micProbe.running = true

    // The focused window is FULLSCREEN (clients -j `fullscreen` 2; 1 is
    // maximized, which used to count — a maximized editor kept the screen
    // from ever dimming). Read off Quickshell's toplevels: the old
    // `sh -c "hyprctl | grep"` spawned three processes after every focus
    // change and workspace switch (2026-10-26). `fullscreen` and the focus
    // live in the IPC objects, which a focus/fullscreen event re-fetches
    // over the socket; fsRev makes the binding look again when they land.
    property int fsRev: 0
    readonly property bool fullscreenFocused: {
        void root.fsRev
        var tls = Hyprland.toplevels ? Hyprland.toplevels.values : []
        for (var i = 0; i < tls.length; i++) {
            var t = tls[i]
            if (!t.activated) continue
            var o = t.lastIpcObject
            return !!(o && o.fullscreen >= 2)
        }
        return false
    }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name === "fullscreen" || ev.name === "activewindowv2" || ev.name === "workspacev2") fsProbe.restart()
        }
    }
    Timer { id: fsProbe; interval: 150; onTriggered: { Hyprland.refreshToplevels(); fsSettle.restart() } }
    Timer { id: fsSettle; interval: 250; onTriggered: root.fsRev++ }
    // One surface per output, made and dropped with it: Hyprland closes a layer
    // surface for good when its output goes, so a single one bound to the first
    // screen held nothing after the lid shut on a dock or a monitor left — a
    // call or a film then dimmed and locked (2026-12-28, with the Insomnia
    // add-on's own surface).
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: inhibitWin
            required property var modelData
            screen: modelData
            implicitWidth: 1
            implicitHeight: 1
            color: "transparent"
            visible: true
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}
            WlrLayershell.namespace: "quickshell:saver-inhibit"
            WlrLayershell.layer: WlrLayer.Background
            anchors { top: true; left: true }
            // Hyprland (0.57) counts an inhibitor only when its surface is
            // already mapped as the inhibitor is made, and never looks again:
            // wait for the first drawn frame and a second more.
            property bool shown: false
            Connections {
                target: inhibitWin.contentItem.Window.window
                enabled: !inhibitWin.shown
                function onFrameSwapped() { if (!settle.running) settle.start() }
            }
            Timer { id: settle; interval: 1000; onTriggered: inhibitWin.shown = true }

            IdleInhibitor {
                window: inhibitWin
                enabled: inhibitWin.shown && (root.mediaPlaying || root.fullscreenFocused || root.callActive)
            }
        }
    }

    // ── the saver itself — one fullscreen overlay per output ──────────────────
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: w
            required property var modelData
            screen: modelData
            visible: Globals.saverActive
            color: Theme.black
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:screensaver"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: Globals.saverActive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            anchors { top: true; bottom: true; left: true; right: true }

            // ignore pointer motion for a moment after mapping — the enter event
            // the surface receives on show must not instantly dismiss it
            Timer { id: dismissArm; interval: 700 }
            onVisibleChanged: if (visible) dismissArm.restart()
            function dismiss() { Globals.saverActive = false }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onPressed: w.dismiss()
                opacity: Globals.saverActive ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.durSlow; easing.type: Theme.easeSlow } }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: w.dismiss()
                    onPositionChanged: if (!dismissArm.running) w.dismiss()
                }
                Loader {
                    anchors.fill: parent
                    active: Globals.saverActive
                    sourceComponent: Globals.saverStyle === "blank" ? blankSaver : clockSaver
                }
            }

            // ── styles (pluggable — add a component + a Settings option) ──────
            Component { id: blankSaver; Item {} }
            Component {
                id: clockSaver
                Item {
                    id: clockRoot
                    property date now: new Date()
                    // minute-aligned: this is the idle screen, so a 1 s tick was
                    // re-evaluating bindings every second at exactly the moment the
                    // panel should be sitting in self-refresh doing nothing at all
                    Timer {
                        id: saverClock
                        interval: 1000; running: Globals.saverActive; repeat: true; triggeredOnStart: true
                        onTriggered: {
                            clockRoot.now = new Date()
                            saverClock.interval = 60000 - (Date.now() % 60000)
                        }
                    }
                    Column {
                        anchors.centerIn: parent
                        spacing: Theme.spaceS
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Qt.formatTime(clockRoot.now, Globals.clock24 ? "HH:mm" : "h:mm")
                            // Ewe Dark, whatever the scheme: the neutral ramp
                            // is scheme-independent, so its dark steps are the
                            // honest way to say "always dark" in tokens
                            color: Theme.neutral50
                            font.family: Theme.type.displayXl.family
                            font.pixelSize: Theme.type.displayXl.size
                            font.weight: Theme.type.displayXl.weight
                            font.letterSpacing: Theme.type.displayXl.letterSpacing
                            font.features: ({ "tnum": 1 })
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Qt.formatDate(clockRoot.now, "dddd, d MMMM")
                            color: Theme.neutral300
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontSizeXl
                        }
                    }
                }
            }
        }
    }
}
