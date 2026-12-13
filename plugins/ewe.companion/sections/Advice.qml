import QtQuick
import qs
import ".."

// Advice — "What you can do": Shaun's ideas for this computer, from
// `state.advice` (ewe-companion's daemon/advisor.rs). They come a couple of
// minutes after ewe is installed or updated, or when you ask ("check my
// setup", the quick action). Each says why in one sentence about this
// machine and offers one thing:
//
//   its action   a setting through ewe-conf (Undo in the chat), a Settings
//                page, or a command shown with Run first
//   Not now      gone until the next check
//   the eye      "Don't suggest again", kept per idea
//
// An idea the Assistant added, or one of Shaun's it said in its own words
// (`reworded`), carries a star. Nothing here
// acts by itself (C1); the section takes no keyboard and runs no timer.
Column {
    id: adv
    spacing: Theme.spaceS

    readonly property var a: CompanionState.advice
    readonly property var items: adv.a && adv.a.items ? adv.a.items : []
    readonly property bool checking: !!(adv.a && adv.a.checking)
    readonly property bool wanted: adv.items.length > 0 || adv.checking

    Item {
        width: adv.width
        height: Math.max(label.implicitHeight, again.implicitHeight)
        SectionLabel { id: label; text: "WHAT YOU CAN DO"; anchors.verticalCenter: parent.verticalCenter }
        QsIconButton {
            id: again
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            ic: Theme.icRefresh
            tip: "Look again"
            onGo: CompanionState.adviceAct("check")
        }
    }

    TextCaption {
        width: adv.width
        visible: adv.checking && adv.items.length === 0
        text: "Looking at this computer…"
    }

    // one idea: what, why, then its buttons; the words get the width
    Repeater {
        model: adv.items
        Column {
            id: idea
            required property var modelData
            readonly property var act: idea.modelData.action || ({})
            width: adv.width
            spacing: Theme.spaceXxs

            Item {
                width: idea.width
                height: Math.max(mark.implicitHeight, ttl.implicitHeight)
                Glyph {
                    id: mark
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: Theme.iconSm
                    // the Assistant's own idea, or Shaun's said in its words
                    readonly property bool its: idea.modelData.source === "assistant" || !!idea.modelData.reworded
                    text: its ? Theme.icStar : Theme.icChevronRight
                    color: its ? Theme.accentText : Theme.textMuted
                }
                TextBody {
                    id: ttl
                    x: mark.width + Theme.spaceS
                    width: parent.width - x
                    anchors.verticalCenter: parent.verticalCenter
                    text: idea.modelData.title || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                }
            }
            TextCaption {
                x: ttl.x
                width: idea.width - x
                visible: text !== ""
                text: idea.modelData.why || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                maximumLineCount: 3
                color: Theme.textSecondary
            }
            Row {
                x: ttl.x
                spacing: Theme.spaceXs
                QsButton {
                    label: idea.act.label || "Do it"
                    variant: "secondary"
                    // a command is shown with Run before anything runs
                    Tooltip {
                        enabled: idea.act.kind === "command"
                        text: "Shows the command first; it runs only when you press Run"
                        description: idea.act.command || ""
                    }
                    onGo: CompanionState.adviceAct("do", idea.modelData.id)
                }
                QsButton {
                    label: "Not now"
                    variant: "ghost"
                    onGo: CompanionState.adviceAct("later", idea.modelData.id)
                }
                QsIconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    ic: Theme.icEyeOff
                    tip: "Don't suggest again"
                    onGo: CompanionState.adviceAct("never", idea.modelData.id)
                }
            }
        }
    }
}
