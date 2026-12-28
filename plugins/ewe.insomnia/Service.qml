import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs

// ewe.insomnia — the service. While Insomnia is on, a wayland idle inhibitor
// is held on a tiny always-mapped surface on every display. Hyprland then
// stops reporting idle, so hypridle never fires (no auto-lock, no screen
// blank, no auto-suspend). Off releases it and normal idle behaviour resumes
// at once.
//
// One surface PER DISPLAY, made and dropped with it. There used to be one, on
// whichever display came first: when that display went (the lid shut on a
// dock, a monitor unplugged) Hyprland closed the surface for good. Insomnia
// then said "on" and held nothing, and turning it off and on again only
// flipped an inhibitor on a dead surface (2026-12-28).
//
// This only affects *idle* timers — the lid and a manual lock still work.
// The layer namespace stays `quickshell:caffeine`: hyprland.lua's layer
// rules and ewe-conf's blur list know the surface by that name.
Scope {
    id: root
    property string pluginId: ""
    property var settings: ({})

    // the `auto_off` setting (minutes, 0 = never) — pushed live by the host
    onSettingsChanged: Insomnia.autoOff = Math.max(0, parseInt(root.settings.auto_off) || 0)
    Component.onCompleted: Insomnia.autoOff = Math.max(0, parseInt(root.settings.auto_off) || 0)

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: w
            required property var modelData
            screen: modelData
            // a 1px transparent surface parked in a corner, behind everything, click-through
            implicitWidth: 1
            implicitHeight: 1
            color: "transparent"
            visible: true
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}                               // no input region → fully click-through
            WlrLayershell.namespace: "quickshell:caffeine"
            WlrLayershell.layer: WlrLayer.Background
            anchors { top: true; left: true }

            // Hyprland (0.57) counts an inhibitor only when its surface is
            // already mapped at the moment the inhibitor is made, and does not
            // look again when the surface maps later. Made together with the
            // window it held nothing after a wake, so it waits for the first
            // drawn frame and a second more (the frame's fence).
            property bool shown: false
            Connections {
                target: w.contentItem.Window.window
                enabled: !w.shown
                function onFrameSwapped() { if (!settle.running) settle.start() }
            }
            Timer { id: settle; interval: 1000; onTriggered: w.shown = true }

            IdleInhibitor {
                window: w
                enabled: w.shown && Insomnia.on
            }
        }
    }

    // qs ipc call ewe.insomnia toggle | on | off | status
    IpcHandler {
        target: "ewe.insomnia"
        function toggle(): void { Insomnia.toggle() }
        function on(): void { Insomnia.set(true) }
        function off(): void { Insomnia.set(false) }
        function status(): string { return Insomnia.status() }
    }
}
