pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Agenda — THE calendar model the widgets read, whatever feeds it. With
// Calendar installed (ewe-calendar) that app is the ONE source: it already
// reads Nextcloud, Google and the calendars on this computer, so the shell
// asks it and nothing else polls a calendar. Without it: the Nextcloud account
// (CalDAV, Cloud.qml) first, the optional Google client (Google.qml) second,
// the GOA/EDS bridge (Accounts.qml) last. Also owns the reminder
// notifications, which used to live inside Google.qml and now fire for every
// source alike — once per (event, reminder-time), surviving restarts.
QtObject {
    id: ag

    // -1 until the first look, 0 = no Calendar (the old sources), 1 = Calendar.
    // Cloud and Google fetch a calendar only at 0, so a machine with the app
    // never asks a server twice.
    property int app: -1

    readonly property string source: app === 1 ? "ewe-calendar"
                                   : app !== 0 ? ""
                                   : Cloud.signedIn && Cloud.events.length > 0 ? "nextcloud"
                                   : Google.signedIn && Google.events.length > 0 ? "google"
                                   : (Accounts.events || []).length > 0 ? "eds" : ""
    // keyed on the events themselves, not on signedIn: right after boot the
    // sign-in probe can lag while cached events are already loaded
    readonly property var events: source === "ewe-calendar" ? appEvents
                                : source === "nextcloud" ? Cloud.events
                                : source === "google" ? Google.events
                                : source === "eds" ? Accounts.events : []
    readonly property string state: source === "ewe-calendar" ? appState
                                  : source === "nextcloud" ? Cloud.calState
                                  : source === "google" ? Google.calState : ""
    readonly property bool connected: app === 1 ? appConnected
                                    : Cloud.signedIn || Google.signedIn || (Accounts.events || []).length > 0
    // the card's empty states (design system: Agenda), for any reader that
    // shows one line; Quick settings shows the title and the description
    readonly property string hintTitle: connected ? "No upcoming events" : "No calendar connected"
    readonly property string hintBody: connected ? "Your week is clear." : "Sign in to Nextcloud or Google to see events here."
    readonly property string hint: hintTitle + ". " + hintBody

    // The app can arrive or leave while the shell runs, so the routine looks
    // (every poll, retry and wake) ask whether it is there first. A refresh
    // with the app known goes straight to it: Calendar asks after a change.
    property bool _asked: false
    function refresh() {
        if (ag.app === 1) { ag._fetch(); return }
        ag._asked = true
        ag._look()
    }
    function _look() { if (!_probe.running) _probe.running = true }
    function refreshAfterResume() { ag._look() }

    property Process _probe: Process {
        running: true
        command: ["sh", "-c", "command -v ewe-calendar >/dev/null 2>&1 && echo y || echo n"]
        stdout: StdioCollector { onStreamFinished: ag._found(this.text.trim() === "y") }
    }
    function _found(there) {
        var was = ag.app, asked = ag._asked
        ag._asked = false
        ag.app = there ? 1 : 0
        if (there) { ag._fetch(); return }
        // no app (any more): the old sources, which waited for this answer.
        // Their own timers do the rest, so a routine look fetches nothing.
        if (was === 0 && !asked) return
        if (Cloud.signedIn) Cloud.fetchCalendar(true)
        if (Google.signedIn) Google.fetchCalendar()
    }

    // ── Calendar: `ewe-calendar --agenda` ─────────────────────────────────────
    property var appEvents: []           // the shell's event shape + calendarId, source
    property bool appConnected: true     // until the first answer says otherwise
    property string appState: ""         // "" | "offline"
    property double appFetched: 0        // the answer's own time, seconds
    property double _looked: 0           // when a good answer last arrived, ms
    property bool _again: false          // asked while a run was under way
    function _fetch() {
        // a run that is under way may have read the store before the change
        // that asks now: run once more when it ends
        if (_agendaProc.running) { ag._again = true; return }
        _agendaProc.running = true
    }
    property Process _agendaProc: Process {
        // the app gives up after 50 s; the timeout is for a wedged one
        command: ["timeout", "70", "ewe-calendar", "--agenda", "--days", "14"]
        stdout: StdioCollector { onStreamFinished: ag._took(this.text) }
        onExited: if (ag._again) { ag._again = false; Qt.callLater(ag._fetch) }
    }
    // a failed or unreadable answer keeps the last events and is retried
    function _took(text) {
        var j = null
        try { j = JSON.parse(text) } catch (e) {}
        if (!j || !j.ok || !Array.isArray(j.events)) {
            ag.appState = "offline"
            Log.warn("agenda", "ewe-calendar --agenda did not answer:", j && j.error ? String(j.error) : "no JSON")
            return
        }
        ag.appEvents = j.events.filter(function (e) { return e && e.id && e.start }).map(function (e) {
            return {
                id: String(e.id), summary: String(e.summary || "(untitled)"),
                start: String(e.start), end: String(e.end || ""), allDay: !!e.allDay,
                location: String(e.location || ""), video: String(e.video || ""),
                color: String(e.color || ""), calendar: String(e.calendar || ""),
                calendarId: String(e.calendarId || ""), source: String(e.source || ""),
                reminders: Array.isArray(e.reminders) ? e.reminders : []
            }
        })
        ag.appConnected = !!j.connected
        ag.appState = j.offline ? "offline" : ""
        ag.appFetched = Number(j.fetched_at || 0)
        ag._looked = Date.now()
    }
    property Timer _poll: Timer {
        interval: 15 * 60 * 1000; running: true; repeat: true
        onTriggered: ag._look()
    }
    // offline (the network is not back yet): every minute, as Cloud and Google
    property Timer _retry: Timer {
        interval: 60 * 1000; running: ag.app === 1 && ag.appState === "offline"; repeat: true
        onTriggered: ag._look()
    }
    // signing in or out (Sync's doing) changes what the app can show
    property Connections _cloudHook: Connections {
        target: Cloud
        function onSessionReady() { if (ag.app === 1) ag._fetch() }
        function onSessionClosed() { if (ag.app === 1) ag._fetch() }
    }
    property Connections _googleHook: Connections {
        target: Google
        function onSessionReady() { if (ag.app === 1) ag._fetch() }
        function onSessionClosed() { if (ag.app === 1) ag._fetch() }
    }
    property Connections _qsHook: Connections {
        target: Globals
        function onQuickSettingsOpenChanged() {
            if (Globals.quickSettingsOpen && ag.app === 1 && Date.now() - ag._looked > 5 * 60 * 1000) ag._fetch()
        }
    }

    // Open Calendar: `--date YYYY-MM-DD`, `--open <event id>`, `--new`. A
    // running window takes the arguments over, so bring it forward too.
    function openApp(args) {
        Globals.quickSettingsOpen = false
        Globals.focusWindowByClass("ewe-calendar")
        Globals.markLaunch("ewe-calendar")
        Quickshell.execDetached(["ewe-calendar"].concat(args || []))
    }

    // ── IPC: `agenda` (public API) ────────────────────────────────────────────
    // Calendar calls `refresh` after a change; `status` is for scripts.
    property IpcHandler _ipc: IpcHandler {
        target: "agenda"
        function refresh(): void { ag.refresh() }
        function status(): string {
            var src = ag.source
            return JSON.stringify({
                source: src, connected: ag.connected, offline: ag.state === "offline",
                count: ag.events.length,
                fetched_at: src === "ewe-calendar" ? ag.appFetched
                          : src === "nextcloud" ? Math.floor(Cloud.lastFetch / 1000)
                          : src === "google" ? Math.floor(Google.lastFetch / 1000) : 0
            })
        }
    }

    // ── reminders ─────────────────────────────────────────────────────────────
    readonly property string notifiedPath: Quickshell.env("HOME") + "/.config/quickshell/calendar-notified.json"
    property var _notified: ({})
    property var _legacy: ({})          // what a shell before Calendar reminded of
    property bool _notifiedLoaded: false
    property Process _notifLoad: Process {
        running: true
        // the file moved with the engine; the old Google-era file seeds it once
        command: ["sh", "-c", 'cat "$HOME/.config/quickshell/calendar-notified.json" 2>/dev/null || cat "$HOME/.config/quickshell/google-notified.json" 2>/dev/null']
        stdout: StdioCollector {
            onStreamFinished: {
                try { var j = JSON.parse(this.text); if (j && typeof j === "object") ag._notified = j } catch (e) {}
                // a file with no "~" keys knows events by id only, and the
                // app's ids differ: remember those reminders by their times
                var keys = Object.keys(ag._notified)
                if (!keys.some(function (k) { return k.charAt(0) === "~" }))
                    for (var i = 0; i < keys.length; i++)
                        ag._legacy[keys[i].slice(keys[i].lastIndexOf("@")) + "/" + ag._notified[keys[i]]] = true
                ag._notifiedLoaded = true
            }
        }
    }
    property Process _notifWriter: Process {}
    property Timer _remTimer: Timer {
        interval: 60000; repeat: true
        running: ag.events.length > 0 && ag._notifiedLoaded
        onTriggered: ag._checkReminders()
    }
    function _evStartMs(e) {
        if (e.allDay && /^\d{4}-\d{2}-\d{2}$/.test(String(e.start))) {
            var p = String(e.start).split("-")
            return new Date(+p[0], +p[1] - 1, +p[2]).getTime()   // local midnight, not UTC
        }
        var d = new Date(e.start)
        return isNaN(d.getTime()) ? 0 : d.getTime()
    }
    function _checkReminders() {
        var now = Date.now(), dirty = false
        for (var i = 0; i < ag.events.length; i++) {
            var ev = ag.events[i]
            var start = ag._evStartMs(ev)
            if (start === 0 || start < now - 60000) continue     // started already — too late to remind
            for (var r = 0; r < (ev.reminders || []).length; r++) {
                var t = start - ev.reminders[r] * 60000
                if (now < t || now >= t + 120000) continue
                // two keys: the id, and what the event says. The sources name
                // the same event differently, and a change of source must not
                // remind twice.
                var key = ev.id + "@" + t
                var same = "~" + start + "~" + ev.summary + "@" + t
                if (ag._notified[key] || ag._notified[same]) continue
                ag._notified[key] = start
                ag._notified[same] = start
                dirty = true
                // the old shell said this one: noted, not said again
                if (!ag._legacy["@" + t + "/" + start]) ag._remind(ev, start, ev.reminders[r])
            }
        }
        for (var k in ag._notified) if (ag._notified[k] < now - 7 * 86400000) { delete ag._notified[k]; dirty = true }
        if (dirty) HyprMon.atomicWrite(ag._notifWriter, ag.notifiedPath, JSON.stringify(ag._notified))
    }
    // somebody else's text: the notification server reads markup, so escape it
    function _plain(t) { return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function _remind(ev, start, lead) {
        var body = ag._plain((lead <= 0 ? "Now" : "In " + lead + " min") + " · " + Globals.formatTime(new Date(start), true)
                 + (ev.location ? "\n" + ev.location : "")
                 + (ev.video ? "\n" + ev.video : ""))
        if (ag.app !== 1) {
            Quickshell.execDetached(["notify-send", "-a", "Calendar", "-i", "x-office-calendar", "--", ev.summary, body])
            return
        }
        // a click opens the event in Calendar (notify-send waits for it; an
        // hour later it lets go). The event's words go as arguments, never
        // into the script.
        Quickshell.execDetached(["sh", "-c",
            'a=$(timeout 3600 notify-send -a Calendar -i io.github.prj786.ewe-calendar -h string:desktop-entry:io.github.prj786.ewe-calendar -A default=Open -- "$1" "$2" 2>/dev/null); '
            + '[ "$a" = default ] && exec ewe-calendar --open "$3"',
            "ewe-calendar-notify", String(ev.summary), body, String(ev.id)])
    }
}
