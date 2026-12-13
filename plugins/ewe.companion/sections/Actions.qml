import QtQuick
import qs
import ".."

// Actions — one click across ewe. Each button runs a catalog command
// through the daemon (the same path as typing it), so its result and its
// Undo arrive in the chat like any other. The Assistant's switch is the
// one exception: it is not a catalog command (the chat's model must never
// reach it), so it sends the daemon's `assistant` message instead.
Column {
    id: qa
    spacing: Theme.spaceXxs
    property string hint: ""

    readonly property var asst: CompanionState.assistant
    readonly property bool assistantOn: !!(qa.asst && qa.asst.on)

    readonly property var buttons: [
        // shown only by a daemon that has the Assistant (state.assistant)
        { ic: Theme.icStar, label: "Assistant", on: qa.assistantOn, assistant: true, show: qa.asst !== null },
        // "What you can do": a look at this computer's setup (0.9; a daemon
        // with state.advice)
        { ic: Theme.icList, label: "What you can do", on: false, advice: true, show: CompanionState.advice !== null },
        { ic: Theme.icDnd, label: "Do not disturb", on: Shell.dnd, cmd: "dnd", args: { on: !Shell.dnd } },
        { ic: Theme.icGamepad, label: "Game mode", on: CompanionState.gameMode, cmd: "game_mode", args: { on: !CompanionState.gameMode } },
        { ic: Theme.icCamera, label: "Screenshot", on: false, cmd: "screenshot", args: { mode: "region" } },
        { ic: Theme.icCog, label: "ewe Settings", on: false, cmd: "open", args: { what: "settings" } },
        { ic: Theme.icStore, label: "Komble", on: false, cmd: "open", args: { what: "komble" } },
        { ic: Theme.icLock, label: "Lock", on: false, cmd: "lock", args: {} }
    ]

    Row {
        spacing: Theme.spaceXs
        Repeater {
            model: qa.buttons.filter(function (b) { return b.show !== false })
            QsIconButton {
                required property var modelData
                ic: modelData.ic
                size: "md"
                selected: modelData.on
                Accessible.name: modelData.label
                // moving from one icon to the next, the new one's enter can
                // come before the old one's leave: only clear our own hint
                readonly property string hintText: modelData.label + (modelData.on ? " (on)" : "")
                onHoveredChanged: {
                    if (hovered) qa.hint = hintText
                    else if (qa.hint === hintText) qa.hint = ""
                }
                onGo: {
                    if (modelData.assistant) CompanionState.assistantAct(modelData.on ? "off" : "on")
                    else if (modelData.advice) CompanionState.adviceAct("check")
                    else CompanionState.run(modelData.cmd, modelData.args)
                }
            }
        }
    }
    // a fixed slot: a Column skips a child of zero width, and an empty
    // caption is zero wide, so without the width the notch grew on hover
    // (owner, 2026-10-14)
    TextCaption { text: qa.hint; width: qa.width; height: Theme.lineHeightXs }
}
