import QtQuick
import qs
import ".."

// Assistant — Shaun's Assistant on the home panel: Claude Duet's powers
// (a morning brief, check-ins, routines, background tasks) run by your own
// Claude Code with your own claude.ai connectors (ewe-companion's
// docs/ASSISTANT.md). The switch is in Actions; this shows what it is doing
// and what it found, all of it drawn from `state.assistant`:
//
//   head      ASSISTANT, then Brief now · Check in now · Pause/Resume ·
//             Apps and permissions
//   status    what runs now (Stop each), else paused, else not ready (why),
//             else what comes next
//   brief     today's brief: its summary and items (urgent ones in warning
//             ink, with the word, so colour is never the only signal)
//   check-in  the latest check-in that found something
//   suggested what a brief or a check-in would do for you, never done by
//             itself: Do it starts a task (whose actions still ask), or Dismiss
//   results   the last tasks and routines, their answers
//   routines  in your words; Pause/Resume, Delete
//   setup     folded: the apps it may read (each a switch), what is always
//             allowed (Forget), the schedule, Forget its history
//
// Everything here stays on the island. Text from mail, chats and pages is
// plain text (C4). The section takes no keyboard and runs no timer.
Column {
    id: sec
    spacing: Theme.spaceS

    readonly property var a: CompanionState.assistant
    readonly property bool on: !!(sec.a && sec.a.on)
    readonly property bool paused: !!(sec.a && sec.a.paused)
    readonly property bool ready: !!(sec.a && sec.a.ready)
    readonly property var running: sec.list("running")
    readonly property var brief: sec.a && sec.a.brief ? sec.a.brief : null
    readonly property var checkin: sec.a && sec.a.checkin && (sec.a.checkin.items || []).length > 0 ? sec.a.checkin : null
    readonly property var suggestions: sec.list("suggestions")
    readonly property var recent: sec.list("recent")
    readonly property var routines: sec.list("routines")
    readonly property var connectors: sec.list("connectors")
    readonly property var rules: sec.list("rules")
    // on, or off with something it found still worth a look
    readonly property bool wanted: sec.a !== null && sec.a !== undefined
                                   && (sec.on || sec.brief !== null || sec.suggestions.length > 0)
    property bool setup: false

    function list(k) { return sec.a && sec.a[k] ? sec.a[k] : [] }
    function clock(ms) { return ms ? Qt.formatTime(new Date(ms), "HH:mm") : "" }
    function act(name, fields) { CompanionState.assistantAct(name, fields) }

    // ── head ──
    Item {
        width: sec.width
        height: Math.max(label.implicitHeight, tools.implicitHeight)
        SectionLabel { id: label; text: "ASSISTANT"; anchors.verticalCenter: parent.verticalCenter }
        Row {
            id: tools
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spaceXxs
            QsIconButton {
                visible: sec.on && sec.ready
                ic: Theme.icSun
                tip: "Brief me now"
                onGo: sec.act("brief")
            }
            QsIconButton {
                visible: sec.on && sec.ready
                ic: Theme.icRefresh
                tip: "Check in now"
                onGo: sec.act("checkin")
            }
            QsIconButton {
                visible: sec.on
                ic: sec.paused ? Theme.icPlay : Theme.icPause
                tip: sec.paused ? "Resume briefs and check-ins" : "Pause briefs and check-ins"
                selected: sec.paused
                onGo: sec.act(sec.paused ? "resume" : "pause")
            }
            QsIconButton {
                ic: Theme.icCog
                tip: "Apps and permissions"
                selected: sec.setup
                onGo: sec.setup = !sec.setup
            }
        }
    }

    // ── status: one line, the most useful thing first ──
    TextCaption {
        width: sec.width
        wrapMode: Text.Wrap
        elide: Text.ElideNone
        visible: text !== ""
        color: sec.on && !sec.ready ? Theme.warning : Theme.textMuted
        text: !sec.on ? "Off: nothing runs. Today's brief stays here."
            : !sec.ready ? (sec.a.reason || "Not ready.")
            : sec.running.length > 0 ? ""
            : sec.paused ? "Paused: briefs, check-ins and routines wait. Tasks you ask for still run."
            : sec.a.next && sec.a.next.label ? "Next: " + sec.a.next.label
            : ""
    }
    // first steps, until it has something to show
    TextCaption {
        width: sec.width
        wrapMode: Text.Wrap
        elide: Text.ElideNone
        visible: sec.on && sec.ready && sec.running.length === 0 && sec.brief === null && sec.checkin === null
                 && sec.suggestions.length === 0 && sec.recent.length === 0 && sec.routines.length === 0
        text: "Ask “brief me” for a brief now, “every friday at 3 pm, list what I committed to” for a routine, or “assistant, …” for a task. Anything that sends, shares or deletes asks you first."
    }

    // ── what runs now ──
    ListWell {
        visible: sec.running.length > 0
        width: sec.width
        Repeater {
            model: sec.running
            ListRow {
                required property var modelData
                width: parent.width
                density: "dense"
                glyph: Theme.icStar
                glyphColor: Theme.accentText
                label: modelData.title || ""
                desc: modelData.step || "Working"
                busy: true
                QsIconButton {
                    ic: Theme.icClose
                    tip: "Stop"
                    danger: true
                    onGo: sec.act("stop", { id: modelData.id })
                }
            }
        }
    }

    // ── today's brief, and the latest check-in that found something ──
    AssistantFound { width: sec.width; run: sec.brief; title: "Today's brief" }
    AssistantFound { width: sec.width; run: sec.checkin; title: "Check-in" }

    // ── suggested: never done by itself ──
    TextCaption { width: sec.width; visible: sec.suggestions.length > 0; text: "Suggested" }
    ListWell {
        visible: sec.suggestions.length > 0
        width: sec.width
        Repeater {
            model: sec.suggestions
            ListRow {
                id: sg
                required property var modelData
                width: parent.width
                glyph: modelData.command ? Theme.icSsh : Theme.icPencil
                label: modelData.title || ""
                // a command is shown as it would run; Run shows it again first
                desc: modelData.command ? "$ " + modelData.command : (modelData.detail || modelData.prompt || "")
                QsButton {
                    // a task needs the Assistant on and ready; a command is
                    // the user's own Run, with or without it
                    visible: !!sg.modelData.command || (sec.on && sec.ready)
                    label: sg.modelData.command ? "Run…" : "Do it"
                    variant: "secondary"
                    // what Do it asks the Assistant, said before the click
                    Tooltip {
                        text: sg.modelData.command ? "Shows the command with Run in the chat" : "Starts a task; anything it sends asks you first"
                        description: sg.modelData.command || sg.modelData.prompt || ""
                    }
                    onGo: sec.act("item", { id: sg.modelData.id, "do": "run" })
                }
                QsIconButton {
                    ic: Theme.icClose
                    tip: "Dismiss"
                    onGo: sec.act("item", { id: sg.modelData.id, "do": "dismiss" })
                }
            }
        }
    }

    // ── results: the answer is the point, so it shows, three lines, all on a click ──
    TextCaption { width: sec.width; visible: sec.recent.length > 0; text: "Results" }
    Repeater {
        model: sec.recent.slice(0, 4)
        Column {
            id: rs
            required property var modelData
            property bool full: false
            readonly property string status: modelData.status || ""
            width: sec.width
            spacing: Theme.spaceXxs
            Item {
                width: rs.width
                height: Math.max(sg2.implicitHeight, ttl.implicitHeight)
                Glyph {
                    id: sg2
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: Theme.iconSm
                    text: rs.status === "done" ? Theme.icCheck : rs.status === "failed" ? Theme.icWarning
                        : rs.status === "running" ? Theme.icStar : Theme.icClose
                    color: rs.status === "done" ? Theme.success : rs.status === "failed" ? Theme.danger : Theme.textMuted
                }
                TextBody {
                    id: ttl
                    x: sg2.width + Theme.spaceS
                    width: parent.width - x - stamp.implicitWidth - Theme.spaceS
                    anchors.verticalCenter: parent.verticalCenter
                    text: rs.modelData.title || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                }
                TextCaption {
                    id: stamp
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: (rs.status === "failed" ? "Failed · " : rs.status === "stopped" ? "Stopped · " : "")
                          + sec.clock(rs.modelData.ended_ms)
                }
            }
            TextCaption {
                id: sum
                x: sg2.width + Theme.spaceS
                width: rs.width - x
                visible: text !== ""
                text: rs.modelData.summary || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                maximumLineCount: rs.full ? 40 : 3
                color: Theme.textSecondary
                MouseArea {
                    anchors.fill: parent
                    enabled: sum.truncated || rs.full
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: rs.full = !rs.full
                }
            }
        }
    }

    // ── routines, in your words ──
    TextCaption { width: sec.width; visible: sec.routines.length > 0; text: "Routines" }
    ListWell {
        visible: sec.routines.length > 0
        width: sec.width
        Repeater {
            model: sec.routines
            ListRow {
                id: rt
                required property var modelData
                width: parent.width
                density: "dense"
                glyph: Theme.icTimer
                label: modelData.title || ""
                desc: (modelData.when || "") + (modelData.enabled === false ? " · paused" : "")
                disabled: false
                QsIconButton {
                    ic: rt.modelData.enabled === false ? Theme.icPlay : Theme.icPause
                    tip: rt.modelData.enabled === false ? "Resume" : "Pause"
                    onGo: sec.act("routine", { id: rt.modelData.id, "do": rt.modelData.enabled === false ? "resume" : "pause" })
                }
                QsIconButton {
                    ic: Theme.icTrash
                    tip: "Delete"
                    danger: true
                    onGo: sec.act("routine", { id: rt.modelData.id, "do": "delete" })
                }
            }
        }
    }

    // ── setup: folded until the cog ──
    Column {
        id: setupCol
        visible: sec.setup
        width: sec.width
        spacing: Theme.spaceS

        TextCaption {
            width: setupCol.width
            wrapMode: Text.Wrap
            elide: Text.ElideNone
            visible: !!sec.a
            text: sec.a ? "Brief at " + (sec.a.brief_at || "08:00") + " · check-ins every " + (sec.a.checkin_hours || 3)
                          + " h until " + (sec.a.day_end || "20:00") + (sec.a.model ? " · " + sec.a.model : "")
                          + ". To change it, ask “brief at 7:30” or “check in every 2 hours”." : ""
        }

        Item {
            width: setupCol.width
            height: Math.max(appsT.implicitHeight, look.implicitHeight)
            TextCaption {
                id: appsT
                anchors.verticalCenter: parent.verticalCenter
                text: "Apps it may read (your claude.ai connectors)"
            }
            QsIconButton {
                id: look
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                ic: Theme.icRefresh
                tip: "Look again for apps"
                onGo: sec.act("discover")
            }
        }
        TextCaption {
            width: setupCol.width
            visible: sec.connectors.length === 0
            wrapMode: Text.Wrap
            elide: Text.ElideNone
            text: "No connectors found yet. Connect apps on claude.ai, then look again."
        }
        Flow {
            width: setupCol.width
            spacing: Theme.spaceXs
            visible: sec.connectors.length > 0
            Repeater {
                model: sec.connectors
                QsButton {
                    required property var modelData
                    label: modelData.name || ""
                    ic: modelData.on ? Theme.icCheck : ""
                    variant: modelData.on ? "secondary" : "ghost"
                    onGo: sec.act("connector", { name: modelData.name, on: !modelData.on })
                }
            }
        }

        TextCaption {
            width: setupCol.width
            wrapMode: Text.Wrap
            elide: Text.ElideNone
            text: sec.rules.length === 0
                  ? "Nothing is always allowed. Sending, sharing, inviting and deleting ask every time."
                  : "Always allowed (private actions only; sending, sharing and deleting ask every time)"
        }
        ListWell {
            visible: sec.rules.length > 0
            width: setupCol.width
            Repeater {
                model: sec.rules
                ListRow {
                    id: rl
                    required property var modelData
                    width: parent.width
                    density: "dense"
                    glyph: Theme.icCheck
                    label: modelData.label || modelData.tool || ""
                    QsButton {
                        label: "Forget"
                        variant: "ghost"
                        onGo: sec.act("rule", { tool: rl.modelData.tool, "do": "forget" })
                    }
                }
            }
        }
        QsButton {
            label: "Forget its history"
            variant: "ghost"
            onGo: sec.act("forget")
        }
    }
}
