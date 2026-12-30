import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// PointerClick — the pointer gives a little under a click (owner, 2026-12-30).
//
// hyprland.lua passes every mouse button on as the global "ewe:pointer-click"
// (the click itself goes to the app untouched). While it is down the pointer
// wears bin/ewe-cursor's "press" theme, where each shape shrinks towards its hot
// spot and stays small; after it, the "rest" one, which looks like the pointer
// that was chosen. cursor-theme.json names the two.
//
// The theme is asked for over Hyprland's own socket, no process per click. A
// client that draws its own pointer (X11 apps, most games) keeps it as it is.
//
// Off with Reduce motion, in game mode and over a fullscreen window: a theme
// change costs Hyprland a few milliseconds and full frames, which nobody wants
// in a game. [desktop.cursor] click_effect = false turns it off for good.
Scope {
    id: root

    property var themes: ({})
    readonly property bool ready: Globals.cursorClick && !Theme.reduceMotion && !GameMode.on
        && !!root.themes.press && !!root.themes.rest && root.themes.size > 0
    property bool missing: false    // cursor-theme.json was not there
    property bool small: false      // the pointer wears "press"
    property double since: 0

    function press() {
        // drawn after this shell started (the first login after an upgrade): a
        // file that was not there is not watched, so look again
        if (root.missing) { root.missing = false; drawn.reload() }
        if (!root.ready || root.overFullscreen()) return
        hold.stop()
        root.small = true
        root.since = Date.now()
        root.wear(root.themes.press)
    }
    // The focused window is fullscreen: 2 and up, 1 is only maximized. From the
    // IPC objects, which Screensaver.qml keeps fresh. (The Wayland toplevel's
    // `fullscreen` is true for a maximized one too, and HyprlandWorkspace's
    // hasFullscreen was true over two tiled windows — Quickshell 0.3.2.)
    function overFullscreen() {
        var tls = Hyprland.toplevels ? Hyprland.toplevels.values : []
        for (var i = 0; i < tls.length; i++)
            if (tls[i].activated) return !!(tls[i].lastIpcObject && tls[i].lastIpcObject.fullscreen >= 2)
        return false
    }
    // a quick tap is over before the eye has it: small for durFast at least
    function release() {
        if (!root.small) return
        hold.interval = Math.max(1, Theme.durFast - (Date.now() - root.since))
        hold.restart()
    }
    function rest() {
        hold.stop()
        if (!root.small) return
        root.small = false
        root.wear(root.themes.rest)
    }
    onReadyChanged: if (!root.ready && root.themes.rest) root.rest()

    Timer { id: hold; onTriggered: root.rest() }

    // one request at a time, the newest wins
    property string wanted: ""
    function wear(theme) {
        root.wanted = "setcursor " + theme + " " + root.themes.size
        if (!sock.connected) sock.connected = true
    }
    Socket {
        id: sock
        path: Hyprland.requestSocketPath
        // Hyprland hangs up after its one answer; hanging up first keeps the
        // "peer closed" warning out of the log, twice per click
        parser: SplitParser { splitMarker: ""; onRead: sock.connected = false }
        onConnectedChanged: {
            if (sock.connected) {
                var w = root.wanted
                root.wanted = ""
                if (w === "") { sock.connected = false; return }
                sock.write(w)
                sock.flush()
            } else if (root.wanted !== "") {
                Qt.callLater(function () { if (root.wanted !== "" && !sock.connected) sock.connected = true })
            }
        }
    }

    FileView {
        id: drawn
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/quickshell/cursor-theme.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: root.missing = true
        onLoaded: {
            var j = {}
            try { j = JSON.parse(text()) || {} } catch (e) { j = {} }
            // names that go into a request to the compositor: ewe-cursor's own only
            var ok = /^Ewe-pointer-[0-9a-f]{8}-(rest|press)$/
            root.themes = ok.test(j.rest) && ok.test(j.press) ? { rest: j.rest, press: j.press, size: Math.round(Number(j.size)) || 0 } : {}
        }
    }

    GlobalShortcut {
        appid: "ewe"; name: "pointer-click"
        description: "The pointer gives a little under a click"
        onPressed: root.press()
        onReleased: root.release()
    }
}
