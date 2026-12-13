import QtQuick
import qs
import ".."

// Jobs — the commands Shaun watches (`state.jobs`, ewe-companion's
// daemon/jobs.rs): a Run that took longer than a few seconds, a command you
// opened in a terminal (watched through `script`), and the ones the
// Assistant ran with your OK. Each shows the exact command, how long it
// has run, and its last lines (cleaned by the daemon: no colours, no
// secrets, a password prompt said in words); Stop while it runs, and away
// once it ended. Shaun says in the chat how it went.
//
// The clock ticks only while a job runs and the panel shows it (idle costs
// nothing).
Column {
    id: jb
    spacing: Theme.spaceS

    readonly property var jobs: CompanionState.jobs || []
    readonly property bool running: {
        for (var i = 0; i < jb.jobs.length; i++) if (jb.jobs[i].status === "running") return true
        return false
    }
    property real now: Date.now()

    Timer {
        // a running clock, only while something runs and this shows
        interval: 1000
        repeat: true
        running: jb.running && jb.visible
        onTriggered: jb.now = Date.now()
        onRunningChanged: if (running) jb.now = Date.now()
    }

    function elapsed(ms) {
        var s = Math.max(0, Math.round(ms / 1000))
        var m = Math.floor(s / 60)
        var h = Math.floor(m / 60)
        var pad = function (n) { return n < 10 ? "0" + n : "" + n }
        return h > 0 ? h + ":" + pad(m % 60) + ":" + pad(s % 60) : m + ":" + pad(s % 60)
    }
    function state(j) {
        var t = j.status === "running" ? "Running · " + jb.elapsed(jb.now - j.started_ms)
              : j.status === "done" ? "Done"
              : j.status === "failed" ? "Did not work" + (j.code !== null && j.code !== undefined ? " (exit " + j.code + ")" : "")
              : j.status === "stopped" ? "Stopped"
              : j.status === "timed-out" ? "Stopped: it ran too long"
              : j.status === "lost" ? "The terminal closed first"
              : j.status
        return t + (j.mode === "terminal" ? " · in a terminal" : "") + (j.owner === "assistant" ? " · the assistant's" : "")
    }

    SectionLabel { text: "COMMANDS" }

    Repeater {
        model: jb.jobs
        Column {
            id: one
            required property var modelData
            readonly property bool live: one.modelData.status === "running"
            width: jb.width
            spacing: Theme.spaceXs

            ListWell {
                width: one.width
                ListRow {
                    width: parent.width
                    density: "dense"
                    glyph: one.modelData.status === "done" ? Theme.icCheck
                         : one.modelData.status === "running" ? Theme.icSsh
                         : Theme.icWarning
                    glyphColor: one.modelData.status === "done" ? Theme.success
                              : one.modelData.status === "running" ? Theme.accentText
                              : one.modelData.status === "stopped" ? Theme.textMuted : Theme.warning
                    // the command itself is in the box below
                    label: one.modelData.about || (one.modelData.owner === "assistant" ? "The assistant's command" : "Your command")
                    desc: jb.state(one.modelData)
                    busy: one.live
                    QsIconButton {
                        ic: Theme.icClose
                        tip: one.live ? "Stop" : "Take it off the list"
                        danger: one.live
                        onGo: CompanionState.jobAct(one.live ? "stop" : "dismiss", one.modelData.id)
                    }
                }
            }
            // the exact command, then its last lines
            Rectangle {
                width: one.width
                height: code.implicitHeight + 2 * Theme.spaceS
                radius: Theme.radiusPrimary
                color: Theme.surfaceSunken
                Text {
                    id: code
                    x: Theme.spaceS; y: Theme.spaceS
                    width: parent.width - 2 * Theme.spaceS
                    text: "$ " + (one.modelData.command || "") + (one.modelData.lines ? "\n" + one.modelData.lines : "")
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 10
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
