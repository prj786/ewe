import QtQuick
import qs
import ".."

// AssistantCard — the Assistant wants to do something in one of your apps
// ("Send an email" in Gmail) and waits for your click.
//
// The words come from the daemon (companion-core's assistant::describe):
// what it would do, in which app, and exactly what would go out (to,
// subject, the text; an event and its guests; a channel and a message),
// shown as plain text, never styled by what a mail or a page said (C4).
// Allow once · Deny, and Always allow only for a private action nobody else
// sees (a draft, a label); sending, sharing, inviting and deleting are
// asked every time. A command (`payload.command`, 0.9) shows exactly what
// runs, where and why, with Allow once (or only Open in terminal when it
// needs a password) and Deny: never Always. Nothing here answers by itself (C1): the card waits
// for a click, the run's stop, or the daemon's 30 minutes (then Deny).
Column {
    id: ac
    property var card: ({})
    spacing: Theme.spaceS

    readonly property var p: ac.card.payload || {}
    readonly property var run: ac.p.run || {}
    readonly property var fields: ac.p.fields || []
    readonly property string kindWord: ac.run.kind === "task" ? "Task"
                                     : ac.run.kind === "routine" ? "Routine"
                                     : ac.run.kind === "brief" ? "Brief"
                                     : ac.run.kind === "checkin" ? "Check-in" : ""
    readonly property var always: {
        var a = ac.card.actions || []
        for (var i = 0; i < a.length; i++) if (a[i].id === "always") return a[i]
        return null
    }
    // the label column: as wide as the widest label, at most a third
    property real labelW: 0

    TextCaption {
        width: ac.width
        text: "Assistant" + (ac.kindWord !== "" ? " · " + ac.kindWord + (ac.run.title ? ": " + ac.run.title : "") : "")
    }
    TextStrong {
        width: ac.width
        text: (ac.p.action || ac.card.title || "") + (ac.p.app ? " · " + ac.p.app : "")
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }

    // exactly what would go out: label, then its value as is
    Rectangle {
        visible: ac.fields.length > 0
        width: ac.width
        height: rows.implicitHeight + 2 * Theme.spaceS
        radius: Theme.radiusPrimary
        color: Theme.surfaceSunken
        Column {
            id: rows
            x: Theme.spaceS; y: Theme.spaceS
            width: parent.width - 2 * Theme.spaceS
            spacing: Theme.spaceXs
            Repeater {
                // a handful of fields; a long text is cut at its own lines
                model: ac.fields.slice(0, 6)
                Item {
                    id: fr
                    required property var modelData
                    required property int index
                    width: rows.width
                    height: Math.max(lab.implicitHeight, val.implicitHeight)
                    TextCaption {
                        id: lab
                        anchors.baseline: val.baseline
                        text: fr.modelData.label || ""
                        width: ac.labelW
                        Component.onCompleted: ac.labelW = Math.min(Math.max(ac.labelW, implicitWidth), rows.width / 3)
                    }
                    Text {
                        id: val
                        x: ac.labelW + Theme.spaceS
                        width: rows.width - x
                        text: String(fr.modelData.value === undefined || fr.modelData.value === null ? "" : fr.modelData.value)
                        textFormat: Text.PlainText
                        // words whole; a long address or link breaks anywhere
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        // the message itself gets room; the rest stays short
                        maximumLineCount: ac.fields.length <= 2 || fr.index === ac.fields.length - 1 ? 8 : 3
                        elide: Text.ElideRight
                        color: Theme.textPrimary
                        font.family: Theme.type.mono.family
                        font.pixelSize: Theme.type.mono.size
                        font.weight: Theme.type.mono.weight
                    }
                }
            }
        }
    }
    TextCaption {
        visible: ac.fields.length > 6
        text: (ac.fields.length - 6) + " more not shown"
        width: ac.width
    }

    // who sees it: said in words, the danger in danger ink
    TextCaption {
        width: ac.width
        wrapMode: Text.Wrap
        elide: Text.ElideNone
        color: ac.p.danger ? Theme.danger : Theme.textMuted
        text: ac.p.command ? (ac.p.danger ? "It runs on this computer as you, and it can change things or reach the internet."
                                         : "It runs on this computer as you. The why is the assistant's words, not yours.")
            : ac.p.danger ? "This deletes or removes something, and may not be undone."
            : ac.p.private ? "Only you will see this."
            : "This goes out from your account: others will see it."
    }

    Flow {
        width: ac.width
        spacing: Theme.spaceXs
        Repeater {
            model: ac.card.actions || []
            QsButton {
                required property var modelData
                label: modelData.label
                variant: modelData.id === "allow" && ac.p.danger ? "danger" : (modelData.style || "secondary")
                onGo: CompanionState.answer(ac.card.id, modelData.id)
            }
        }
    }
    TextCaption {
        visible: ac.always !== null && !!ac.always.hint
        text: ac.always ? ac.always.label + " lets “" + ac.always.hint + "” run without asking. Take it back under Assistant → Apps and permissions." : ""
        width: ac.width
        wrapMode: Text.Wrap
        elide: Text.ElideNone
    }
}
