import QtQuick
import Quickshell

// Quickshell entry point. Built incrementally.
//   - Bar:           top bar (Search… · window · workspaces · status · clock).
//   - Launcher:      centered fuzzy app launcher (Super+D).
//   - Notifications: native notification server + top-right toasts.
//   - Toast:         bottom-centre confirmation of an action, with Undo.
//   - QuickSettings: clock → calendar + Do Not Disturb + notifications.
ShellRoot {
    // HyprMon is a lazy singleton: poke it at startup so its display guard —
    // hotplug/AC-transition re-assert of the saved monitor profiles — is armed
    // from login, not from the first time Settings → Displays is opened.
    // Logind owns the sleep delay inhibitor, so it must be up from login too —
    // a suspend that happens before anything touches it would not be locked.
    // Resume hangs off Logind's wake signal and must be armed before the first
    // suspend, not after it.
    // Lid likewise: the lid can be shut before anything else would have touched
    // the singleton, and a lid event nobody is listening for does nothing.
    // BtAgent is the bluez pairing agent: it must be registered from login,
    // or the first "confirm 123456?" from a phone has nobody to answer it.
    // GlobalShortcuts binds apps' portal shortcuts (1Password Quick Access…)
    // that Hyprland otherwise never fires; armed from login like the rest.
    // NetState owns the one `nmcli monitor` that bumps Globals.netEpoch —
    // Quick settings and the plugins re-read on it, so it must run even with
    // the bar's network glyph hidden (Top bar → Wi-Fi off).
    // PluginHost goes last: third-party entry points are instantiated once
    // every first-party singleton they may touch is already armed.
    Scope { Component.onCompleted: { HyprMon.start(); Logind.start(); Resume.start(); Lid.start(); Wallpaper.start(); BtAgent.start(); GlobalShortcuts.start(); NetState.start(); PluginHost.start() } }

    Notifications {}
    // Toast: one overlay window at the bottom of the screen, confirming an
    // action and offering one way back (Globals.toast / `qs ipc call toast`).
    Toast {}
    IpcHub {}
    // RSS diet (ewe#18): the fallback panels are the two biggest QML trees
    // and almost never render now that ewe-settings and Komble exist as
    // apps — load on first open, unload 30s after close (linger covers the
    // close animation and quick reopens). Their IPC verbs live in IpcHub.
    Scope {
        id: lazyPanels
        // Dynamic instantiation (not LazyLoader: these roots are Scopes, and
        // 0.3.1's LazyLoader only materialises window content). Created on
        // first open, destroyed 30 s after close — the linger covers the
        // close animation and quick reopens.
        property var settingsInst: null
        property var storeInst: null
        function ensure(which) {
            var name = which === "settings" ? "Settings.qml" : "AppStore.qml"
            if ((which === "settings" && settingsInst) || (which === "store" && storeInst)) return
            var c = Qt.createComponent(name)
            if (c.status === Component.Error) { console.warn("lazyPanels:", c.errorString()); return }
            var inst = c.createObject(lazyPanels)
            if (!inst) { console.warn("lazyPanels: createObject returned null for", name); return }
            if (which === "settings") settingsInst = inst; else storeInst = inst
        }
        property Timer settingsUnload: Timer {
            interval: 30000
            onTriggered: { if (!Globals.settingsOpen && lazyPanels.settingsInst) { lazyPanels.settingsInst.destroy(); lazyPanels.settingsInst = null } }
        }
        property Timer storeUnload: Timer {
            interval: 30000
            onTriggered: { if (!Globals.storeOpen && lazyPanels.storeInst) { lazyPanels.storeInst.destroy(); lazyPanels.storeInst = null } }
        }
        property Connections hooks: Connections {
            target: Globals
            function onSettingsOpenChanged() {
                if (Globals.settingsOpen) { lazyPanels.ensure("settings"); lazyPanels.settingsUnload.stop() }
                else lazyPanels.settingsUnload.restart()
            }
            function onStoreOpenChanged() {
                if (Globals.storeOpen) { lazyPanels.ensure("store"); lazyPanels.storeUnload.stop() }
                else lazyPanels.storeUnload.restart()
            }
        }
    }
    Bar {}
    TrayMenu {}
    Launcher {}
    QuickSettings {}
    Auth {}
    BtPairing {}
    DesktopWidgets {}
    Lock {}
    SharePicker {}
    // every app's Open / Save / Choose folder (RFC-011): ewe-portal asks over IPC
    FilePicker {}
    AppChooser {}                 // and "Open with"
    Screensaver {}
    Osd {}
    PointerClick {}               // the pointer shrinks a little while a button is down
    Overview {}
    Welcome {}
    Battery {}
}
