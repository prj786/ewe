pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Cloud — THE ewe account: the user's own Nextcloud (RFC-005). Identity,
// settings sync of the one file, the restore offer, the calendar and the
// account-as-a-folder all hang off this singleton; Google.qml is now only
// the optional Gmail + Drive extra. The broker is bin/ewe-cloud (login flow
// v2, app password in the keyring); the sync engine is bin/ewe-conf
// (WebDAV with the server's own If-Match guard); the folder is bin/ewe-files.
// This file never sees the app password — only what the tools print.
QtObject {
    id: cl

    // ── account state ──────────────────────────────────────────────────────────
    property bool probed: false          // first status probe finished
    property bool signedIn: false
    property bool offline: false         // signed in, but the server did not answer the last probe
    property string server: ""
    property string user: ""
    property string loginName: ""        // what the server calls the account (login flow's loginName)
    property string displayName: ""
    property string email: ""
    property var quota: null             // { used, total, relative } bytes / percent
    property string avatarPath: ""       // ~/.cache/ewe/cloud-avatar.png once fetched
    property string busy: ""             // "" | "signin" | "keyring-reset"
    property string error: ""            // last account-level error, human-readable
    property string errorCode: ""        // the helper's machine code behind `error`
    property string reason: ""           // signed-out reason from status (revoked, keyring-locked, …)
    property string loginUrl: ""         // the sign-in page of the login in flight / that just failed
    property string lastServer: ""       // remembered between attempts (cloud-sync.json)
    readonly property string serverHost: server.replace(/^https?:\/\//, "").replace(/\/.*$/, "")
    readonly property string helper: Quickshell.env("HOME") + "/.config/quickshell/../../bin/ewe-cloud"
    readonly property string eweConf: Quickshell.env("HOME") + "/.config/quickshell/../../bin/ewe-conf"
    readonly property string eweFiles: Quickshell.env("HOME") + "/.config/quickshell/../../bin/ewe-files"
    readonly property string eweCaldav: Quickshell.env("HOME") + "/.config/quickshell/../../bin/ewe-caldav"
    readonly property string authHelper: Quickshell.env("HOME") + "/.config/quickshell/../../bin/ewe-auth"

    // ── keyring (the same playbook Google.qml learnt on the first metal install)
    property bool keyringOk: true
    property string keyringState: "ok"   // ok | missing | locked | unavailable
    property bool keyringResetDone: false
    readonly property bool keyringTrouble: keyringState === "locked" || errorCode.indexOf("keyring-") === 0
    readonly property bool keyringPromptExpected: keyringState === "missing" || keyringState === "locked"
    function resetKeyring() { if (cl.busy === "") { cl.busy = "keyring-reset"; _resetProc.running = false; _resetProc.running = true } }
    function logOut() { Quickshell.execDetached(["sh", "-c", "exec \"$HOME/.config/hypr/scripts/power.sh\" logout"]) }
    property Process _resetProc: Process {
        command: ["python3", cl.authHelper, "keyring-reset"]
        stdout: StdioCollector {
            onStreamFinished: {
                cl.busy = ""
                try {
                    var j = JSON.parse(this.text)
                    if (j.ok) {
                        cl.signedIn = false; cl.keyringState = "missing"; cl.errorCode = ""
                        cl.keyringResetDone = !!j.relogin
                        cl.error = j.relogin ? String(j.message) : ""
                    } else cl.error = j.message ? String(j.message) : ("Keyring reset failed: " + j.error)
                } catch (e) { cl.error = "Keyring reset failed — could not parse the helper output." }
            }
        }
    }
    function openLoginUrl() { if (cl.loginUrl !== "") Quickshell.execDetached(["xdg-open", cl.loginUrl]) }
    function copyLoginUrl() { if (cl.loginUrl !== "") Quickshell.execDetached(["sh", "-c", 'printf %s "$1" | wl-copy', "sh", cl.loginUrl]) }

    signal sessionReady()                // sign-in landed, or already signed in at startup
    signal sessionClosed()               // sign-out / server-side revocation

    function refresh() { _statusProc.running = false; _statusProc.running = true }

    // ── IPC for the standalone Settings app ───────────────────────────────────
    // ewe-settings drives the account from out of process: verbs in, a JSON
    // snapshot out. Public API — a shipped binary depends on these names.
    property IpcHandler _ipc: IpcHandler {
        target: "cloud"
        function signIn(server: string): void { cl.signIn(server) }
        function cancelSignIn(): void { cl.cancelSignIn() }
        function signOut(): void { cl.signOut() }
        function keyringReset(): void { cl.resetKeyring() }
        function openLoginUrl(): void { cl.openLoginUrl() }
        function copyLoginUrl(): void { cl.copyLoginUrl() }
        function logOut(): void { cl.logOut() }
        function syncNow(): void { cl.syncNow() }
        function backUpNow(): void { cl.backUpNow() }
        function pushForce(): void { cl.pushForce() }
        function requestRestore(): void { cl.requestRestore() }
        function applyRestore(): void { cl.applyRestore() }
        function cancelRestore(): void { cl.cancelRestore() }
        function syncSoon(): void { cl.syncSoon() }
        function refresh(): void { cl.refresh() }
        function setAutoSync(on: bool): void { cl.setAutoSync(on) }
        function status(): string {
            return JSON.stringify({
                probed: cl.probed, signedIn: cl.signedIn, offline: cl.offline,
                server: cl.server, serverHost: cl.serverHost, user: cl.user,
                displayName: cl.displayName, email: cl.email, quota: cl.quota, avatarPath: cl.avatarPath,
                busy: cl.busy, error: cl.error, errorCode: cl.errorCode, reason: cl.reason,
                loginUrl: cl.loginUrl, lastServer: cl.lastServer,
                keyringOk: cl.keyringOk, keyringState: cl.keyringState, keyringTrouble: cl.keyringTrouble,
                keyringResetDone: cl.keyringResetDone,
                syncState: cl.syncState, syncError: cl.syncError, syncConflict: cl.syncConflict, inSync: cl.inSync,
                lastSync: cl.lastSync, localSyncedAt: cl.localSyncedAt, autoSync: cl.autoSync,
                remoteMachine: cl.cloudInfo ? String(cl.cloudInfo.device || "") : "",
                remoteModified: cl.cloudInfo ? String(cl.cloudInfo.updatedAt || "") : "",
                restoreSummary: cl.restoreSummary, restoreApps: cl.restoreApps, pendingRestore: cl.pendingRestore,
                restorePlugins: cl.restorePlugins, restoredPlugins: cl.restoredPlugins,
                filesMounted: cl.filesMounted, filesPath: cl.filesPath, loginName: cl.loginName,
                calState: Agenda.app === 1 ? Agenda.state : cl.calState,
                eventCount: Agenda.app === 1 ? Agenda.events.length : cl.events.length
            })
        }
    }

    // ── status probe ───────────────────────────────────────────────────────────
    property Process _statusProc: Process {
        running: true
        command: ["python3", cl.helper, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(this.text)
                    cl.keyringOk = j.keyring !== false
                    if (j.keyring_state) cl.keyringState = String(j.keyring_state)
                    var was = cl.signedIn
                    cl.signedIn = !!j.signed_in
                    cl.offline = !!j.offline
                    cl.reason = j.reason ? String(j.reason) : ""
                    if (cl.signedIn) {
                        cl.server = String(j.server || ""); cl.user = String(j.user || ""); cl.loginName = String(j.login_name || j.user || "")
                        cl.displayName = String(j.display_name || j.user || ""); cl.email = String(j.email || "")
                        cl.quota = j.quota || null
                        if (cl.server !== "") cl.lastServer = cl.server
                    }
                    if (cl.signedIn && !was) cl.sessionReady()
                    else if (!cl.signedIn && was) cl.sessionClosed()
                } catch (e) { /* the helper always prints JSON; garbage = signed out */ }
                cl.probed = true
                // right after boot the probe can race gnome-keyring coming up
                if (!cl.signedIn && cl.reason === "keyring-locked" && cl._probeRetries < 3) {
                    cl._probeRetries++
                    cl._probeRetry.interval = 5000 * cl._probeRetries
                    cl._probeRetry.restart()
                }
            }
        }
    }
    property int _probeRetries: 0
    property Timer _probeRetry: Timer { onTriggered: { if (!cl.signedIn) cl.refresh() } }

    function refreshAfterResume() {
        if (!cl.signedIn) { cl._probeRetries = 0; cl.refresh(); return }
        cl.refresh(); cl.fetchCalendar(); cl.checkCloud(); cl.syncSoon()
    }

    // ── sign in / out ──────────────────────────────────────────────────────────
    function signIn(server) {
        if (cl.busy === "signin") return
        var s = String(server || cl.lastServer || "").trim()
        if (s === "") { cl.error = "Enter the address of your Nextcloud, e.g. cloud.example.org."; cl.errorCode = "no-server"; return }
        cl.error = ""; cl.errorCode = ""; cl.loginUrl = ""; cl.reason = ""
        cl.lastServer = s; cl._saveSyncMeta()
        cl.busy = "signin"
        _loginProc.command = ["python3", cl.helper, "login", s]
        _loginProc.running = false; _loginProc.running = true
    }
    function cancelSignIn() {
        if (cl.busy !== "signin") return
        _loginProc.running = false
        cl.busy = ""
    }
    property Process _loginProc: Process {
        // the login link rides on stderr the moment it exists — long before
        // the JSON result — so "open / copy the link" works while waiting
        stderr: StdioCollector {
            onStreamFinished: {
                var ls = this.text.split("\n")
                for (var i = 0; i < ls.length; i++)
                    if (ls[i].indexOf("login-url: ") === 0) cl.loginUrl = ls[i].slice(11).trim()
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (cl.busy === "signin") cl.busy = ""
                if (this.text.trim() === "") return   // cancelled
                try {
                    var j = JSON.parse(this.text)
                    if (j.login_url) cl.loginUrl = String(j.login_url)
                    if (j.keyring) cl.keyringState = String(j.keyring)
                    if (j.ok) {
                        cl.server = String(j.server || ""); cl.user = String(j.user || ""); cl.loginName = String(j.login_name || j.user || "")
                        cl.displayName = String(j.display_name || j.user || ""); cl.email = String(j.email || "")
                        cl.quota = j.quota || null
                        cl.lastServer = cl.server
                        cl.error = ""; cl.errorCode = ""; cl.loginUrl = ""; cl.reason = ""
                        cl.signedIn = true
                        // the one file learns where its backup lives (identity,
                        // never a secret), and sync is back on — sign-out
                        // turned it off, and nothing ever turned it on again
                        Quickshell.execDetached(["sh", "-c",
                            '"$0" set --no-hooks sync.provider nextcloud >/dev/null 2>&1; "$0" set --no-hooks sync.server "$1" >/dev/null 2>&1; '
                            + '"$0" set --no-hooks sync.user "$2" >/dev/null 2>&1; "$0" set --no-hooks sync.folder ewe >/dev/null 2>&1; '
                            + '"$0" set --no-hooks sync.enabled true >/dev/null 2>&1',
                            cl.eweConf, cl.server, cl.user])
                        cl.autoSync = true
                        cl.setUpFiles()
                        cl.sessionReady()
                    } else {
                        cl.errorCode = String(j.error || "")
                        cl.error = cl._loginErrMsg(j.error, j.message)
                        Log.warn("cloud", "sign-in failed:", j.error, j.message || "")
                    }
                } catch (e) { cl.error = "Sign-in failed — could not parse the helper output." }
            }
        }
    }
    function _loginErrMsg(e, detail) {
        if (e === "no-server") return "Enter the address of your Nextcloud, e.g. cloud.example.org."
        if (e === "insecure-server") return "Only https:// servers are accepted."
        if (e === "not-nextcloud") return "That address did not answer like a Nextcloud — use the one you open in the browser, without /index.php/…"
        if (e === "timeout") return "Sign-in timed out — no answer from the browser within 5 minutes. Use “Open the sign-in page” if no tab appeared."
        if (e === "network") return detail ? String(detail) : "The server could not be reached."
        if (e === "keyring-unavailable") return "No Secret Service keyring is running — gnome-keyring must be installed and started for this session."
        if (e === "keyring-cancelled") return "The keyring prompt was dismissed — sign in again and unlock the keyring with your login password. If it keeps rejecting that password, reset the keyring."
        if (e === "keyring-timeout") return "The keyring did not answer — if a keyring password prompt is open, answer it with your login password, then sign in again. If it keeps rejecting that password, reset the keyring."
        if (e === "keyring-store-failed") return detail ? String(detail) : "The keyring refused to store the app password — see Troubleshooting → keyring."
        if (detail) return String(detail)
        return "Sign-in failed: " + e
    }

    function signOut() {
        _logoutProc.running = false; _logoutProc.running = true
        cl.signedIn = false; cl.displayName = ""; cl.email = ""; cl.quota = null; cl.avatarPath = ""
        cl.error = ""; cl.errorCode = ""; cl.reason = ""
        cl.sessionClosed()
    }
    property Process _logoutProc: Process {
        // revoke server-side + keyring, unmount + forget the folder, and the
        // one file stops syncing (its [sync] identity stays for a re-login)
        command: ["sh", "-c",
            'python3 "$0" logout >/dev/null 2>&1; "$1" unmount >/dev/null 2>&1; "$1" forget >/dev/null 2>&1; "$2" set --no-hooks sync.enabled false >/dev/null 2>&1',
            cl.helper, cl.eweFiles, cl.eweConf]
    }

    // ── avatar + the account as a folder ─────────────────────────────────────
    // Files: bin/ewe-files (rclone WebDAV mount at ~/Nextcloud) is the interim
    // path. Owner decision (2026-09-02, RFC-006): folder sync and its tray
    // belong to a first-party account app (ewe-sync) built on nextcloudcmd;
    // the official client's GUI is NOT handed the account and never
    // autostarts. Cloud only records [sync] in the one file and mounts.
    function setUpFiles() { Quickshell.execDetached(["sh", "-c", '"$0" setup >/dev/null 2>&1', cl.eweFiles]); cl._filesStatusLater.restart() }
    property Timer _filesStatusLater: Timer { interval: 4000; onTriggered: cl.checkFiles() }
    function mountFiles() { cl._filesMount.running = false; cl._filesMount.running = true }
    property Process _avatarProc: Process {
        command: ["python3", cl.helper, "avatar"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { var j = JSON.parse(this.text); cl.avatarPath = j.ok && j.path ? String(j.path) + "?" + Date.now() : "" } catch (e) { cl.avatarPath = "" }
            }
        }
    }
    property bool filesMounted: false
    property string filesPath: Quickshell.env("HOME") + "/Nextcloud"
    property Process _filesStatus: Process {
        command: [cl.eweFiles, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { var j = JSON.parse(this.text); cl.filesMounted = !!j.mounted; if (j.path) cl.filesPath = String(j.path) } catch (e) { cl.filesMounted = false }
            }
        }
    }
    function checkFiles() { _filesStatus.running = false; _filesStatus.running = true }
    property Process _filesMount: Process {
        command: [cl.eweFiles, "mount"]
        onExited: cl.checkFiles()
    }

    property Connections _sessionHooks: Connections {
        target: cl
        function onSessionReady() {
            cl.checkCloud(); cl.fetchCalendar()
            cl._avatarProc.running = false; cl._avatarProc.running = true
            cl._filesMount.running = false; cl._filesMount.running = true
            // login-time sync catches changes made outside the apps since the
            // last session; the content hash makes it a no-op when nothing moved
            cl.syncSoon()
        }
        function onSessionClosed() {
            cl.cloudInfo = null; cl.pendingRestore = null
            cl.syncState = "idle"; cl.syncError = ""; cl.restoreSummary = ""; cl.syncConflict = false
            cl.events = []; cl.calState = ""; cl.filesMounted = false
        }
    }

    // ══════════════════════════════════════════════════════════════════════════
    // Settings sync — the one file (ewe.conf) in <account>/ewe/, engine: ewe-conf
    // (RFC-002 → RFC-005). The shell keeps the same UI contract (syncState,
    // cloudInfo, lastSync, pendingRestore, restore summary); every verb
    // delegates: push/pull/apply/sync-status. Restore is always explicit.
    // ══════════════════════════════════════════════════════════════════════════
    property string syncState: "idle"    // idle | syncing | error
    property string syncError: ""
    property bool syncConflict: false    // the push was refused (remote-newer / remote-exists)
    property bool inSync: false          // ewe-conf's verdict: the recorded remote version is current
    property string restoreSummary: ""
    property string lastSync: ""         // ISO — last successful push/restore from THIS machine
    property string lastHash: ""         // content hash of the last pushed file (skip no-op pushes)
    property bool autoSync: true         // [sync].enabled — THE switch
    property var cloudInfo: null         // { device, updatedAt } of the copy in the account
    property string localSyncedAt: ""    // ewe-conf's own record: when THIS machine last synced
    property int restoreApps: 0          // apps the last restore left waiting in Komble
    property int restorePlugins: 0       // the backup's plugins still waiting there: git ones, and first-party ones that need packages
    property int restoredPlugins: 0      // first-party plugins the last restore copied in from the payload
    // "3 apps and 2 plugins are waiting" — one phrase for the toast and the Welcome card
    function restorePhrase() {
        var a = cl.restoreApps, p = cl.restorePlugins, parts = []
        if (a > 0) parts.push(a + (a === 1 ? " app" : " apps"))
        if (p > 0) parts.push(p + (p === 1 ? " plugin" : " plugins"))
        return parts.join(" and ") + (a + p === 1 ? " is" : " are") + " waiting in Komble"
    }
    readonly property string ewePlugin: Quickshell.env("EWE_PLUGIN_TOOL") || (Quickshell.env("HOME") + "/.config/quickshell/../../bin/ewe-plugin")
    property var pendingRestore: null    // marker awaiting explicit confirmation
    readonly property string syncMetaPath: Quickshell.env("HOME") + "/.config/quickshell/cloud-sync.json"

    property Process _metaLoad: Process {
        running: true
        command: ["sh", "-c", "cat \"$HOME/.config/quickshell/cloud-sync.json\" 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(this.text)
                    if (j.lastSync) cl.lastSync = j.lastSync
                    if (j.lastHash) cl.lastHash = j.lastHash
                    if (j.lastServer && cl.lastServer === "") cl.lastServer = j.lastServer
                } catch (e) {}
            }
        }
    }
    property Process _metaWriter: Process {}
    function _saveSyncMeta() {
        HyprMon.atomicWrite(cl._metaWriter, cl.syncMetaPath,
            JSON.stringify({ lastSync: cl.lastSync, lastHash: cl.lastHash, lastServer: cl.lastServer }))
    }
    // [sync].enabled is the one auto-sync switch; absent = on (the product
    // promise is "everything I change is synced" — the toggle is the opt-out)
    property Process _enabledLoad: Process {
        running: true
        command: [cl.eweConf, "get", "sync.enabled"]
        stdout: StdioCollector {
            onStreamFinished: { var t = this.text.trim(); if (t === "true" || t === "false") cl.autoSync = (t === "true") }
        }
    }
    function setAutoSync(v) {
        cl.autoSync = v
        Quickshell.execDetached([cl.eweConf, "set", "--no-hooks", "sync.enabled", v ? "true" : "false"])
    }

    property bool _autoPushing: false
    // `ewe-conf sync` (0.33): pull the account's copy, merge it key by key,
    // push the result — the sync itself knows when nothing moved, so there is
    // no content-hash short cut any more (it skipped the PULL as well)
    function syncNow() {
        if (!cl.signedIn || cl.syncState === "syncing") return
        cl.syncState = "syncing"; cl.syncError = ""; cl.restoreSummary = ""; cl.syncConflict = false
        _pushProc.running = false; _pushProc.running = true
    }
    // after a pull the file IS the remote: record its hash so the watcher
    // does not push it straight back as "a change"
    property Process _recordHash: Process {
        command: ["sh", "-c", 'sha256sum "$HOME/.config/ewe/ewe.conf" 2>/dev/null | cut -d" " -f1']
        stdout: StdioCollector { onStreamFinished: { var h = this.text.trim(); if (h !== "") { cl.lastHash = h; cl._saveSyncMeta() } } }
    }
    property Process _pushProc: Process {
        command: [cl.eweConf, "sync", "--no-hooks"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null
                try { j = JSON.parse(this.text) } catch (e) {}
                var wasAuto = cl._autoPushing
                cl._autoPushing = false
                if (j && j.ok) {
                    cl.lastSync = new Date().toISOString(); cl._saveSyncMeta()
                    cl.localSyncedAt = j.local_synced_at ? String(j.local_synced_at) : cl.lastSync
                    cl.syncState = "idle"
                    // the account brought changes from the other machine: the
                    // file is already applied (--no-hooks), the live shell and
                    // Hyprland pick it up here, as after a restore
                    if (j.changed && j.changed.length > 0) {
                        Log.info("cloud", "sync merged", j.changed.length, "change(s) from", j.machine || "the account")
                        cl._reloadAfterPull()
                    }
                    cl.checkCloud()
                } else if (j && (j.error === "remote-newer" || j.error === "remote-exists")) {
                    // the server (If-Match) refused: another machine saved a newer
                    // file, or this never-synced machine found a backup it has not
                    // restored — never clobber either silently
                    cl._setConflict(j.error, j.remote, j.remote_is_this_machine)
                    cl.checkCloud()
                } else if (j && (j.error === "unauthorized" || j.error === "not-signed-in")) {
                    cl.syncState = "error"; cl.syncError = "The account no longer accepts this computer. Sign in again in Sync (the app password may have been revoked on the server)."
                    cl.refresh()
                } else if (wasAuto && (!j || String(j.error || "").indexOf("network") === 0)) {
                    cl.syncState = "idle"            // offline is normal; the next tick retries
                    Log.info("cloud", "auto-sync: offline —", j ? j.error : "no answer")
                } else {
                    Log.warn("cloud", "sync failed:", j && j.error ? j.error : "no answer")
                    cl._syncFail(j && j.error ? j.error : "sync failed")
                }
            }
        }
    }
    function pushForce() {
        if (!cl.signedIn || cl.syncState === "syncing") return
        cl.syncState = "syncing"; cl.syncError = ""; cl.syncConflict = false
        _pushForceProc.running = false; _pushForceProc.running = true
    }
    property Process _pushForceProc: Process {
        command: [cl.eweConf, "push", "--force"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null
                try { j = JSON.parse(this.text) } catch (e) {}
                if (j && j.ok) {
                    cl.lastSync = new Date().toISOString(); cl._saveSyncMeta()
                    cl.localSyncedAt = j.local_synced_at ? String(j.local_synced_at) : cl.lastSync
                    cl.syncState = "idle"; cl.checkCloud()
                    cl._recordHash.running = false; cl._recordHash.running = true
                } else cl._syncFail(j && j.error ? j.error : "push failed")
            }
        }
    }
    function _syncFail(msg) { cl.syncState = "error"; cl.syncError = "Sync failed: " + msg }
    // One wording for a refused push and for a conflict sync-status reports.
    // `mine` is ewe-conf's machine-id verdict (true/false, or null for a stamp
    // older than machine ids): a hostname alone cannot tell two machines that
    // share one apart, and "another machine (“emoh”)" on emoh reads as a bug.
    function _setConflict(kind, remote, mine) {
        var who = (remote && remote.appProperties && remote.appProperties.machine) || (cl.cloudInfo && cl.cloudInfo.device) || ""
        cl.syncState = "error"
        cl.syncConflict = true
        if (kind === "remote-exists")
            cl.syncError = "Your account already has settings" + (who ? " from “" + who + "”" : "") + ". Open Sync to use them or keep this computer’s."
        else if (mine === true)
            cl.syncError = "The settings in your account were saved by this computer, but not the copy it last synced. Open Sync to use the account’s copy or keep this computer’s."
        else
            cl.syncError = (who ? "“" + who + "”" : "Another computer") + " saved newer settings. Open Sync to use them or keep this computer’s."
    }

    property var _statusCb: null
    function checkCloud(cb) {
        cl._statusCb = cb || null
        _cloudStatusProc.running = false; _cloudStatusProc.running = true
    }
    property Process _cloudStatusProc: Process {
        command: [cl.eweConf, "sync-status"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null
                try { j = JSON.parse(this.text) } catch (e) {}
                var ok = !!(j && j.ok && j.remote)
                cl.cloudInfo = ok ? {
                    device: j.remote_machine || (j.remote.appProperties && j.remote.appProperties.machine) || "your account",
                    updatedAt: j.remote_modified || j.remote.modifiedTime || ""
                } : null
                if (j && j.local_synced_at) cl.localSyncedAt = String(j.local_synced_at)
                if (j && j.in_sync !== undefined) cl.inSync = !!j.in_sync
                // `conflict`: what a push would answer now. A
                // newer save elsewhere shows without waiting for a refused
                // push; one ewe-conf has since recognised as this machine's
                // own (a lost upload reply) clears. "remote-exists" on a
                // never-synced machine stays the restore offer's business.
                if (j && j.ok && j.conflict !== undefined && cl.syncState !== "syncing") {
                    // with auto-sync on, another machine's save is not a
                    // conflict any more — the next sync merges it in
                    if (j.conflict === "remote-newer" && cl.autoPushAllowed())
                        cl.syncSoon()
                    else if (j.conflict === "remote-newer" && cl.lastSync !== "")
                        cl._setConflict(j.conflict, j.remote, j.remote_is_this_machine)
                    else if (!j.conflict && cl.syncConflict) {
                        cl.syncConflict = false; cl.syncState = "idle"; cl.syncError = ""
                    }
                }
                var cb = cl._statusCb; cl._statusCb = null
                if (cb) cb(ok)
                if (ok) cl._maybeOfferRestore()
            }
        }
    }

    // ── first-login restore offer — "log in, get your machine back" ─────────
    property bool _restoreOffered: false
    function _maybeOfferRestore() {
        // localSyncedAt: ewe-conf's own record — ewe-sync's "Bring everything
        // back" restored without this file's lastSync, so never offer twice
        if (cl._restoreOffered || cl.lastSync !== "" || cl.localSyncedAt !== "" || !cl.cloudInfo) return
        cl._restoreOffered = true
        cl.pendingRestore = { updatedAt: cl.cloudInfo.updatedAt, device: cl.cloudInfo.device }
        if (!Globals.welcomeOpen)
            Quickshell.execDetached(["notify-send", "-a", "ewe", "-i", "cloud",
                "Restore this computer?",
                "A backup from “" + cl.cloudInfo.device + "” is in your account. Open Sync to bring everything back."])
    }

    // ── auto-sync: NEVER from a never-synced machine, nor while a restore is
    // on offer or the Welcome flow is up (the first metal install: a fresh
    // near-empty file went up and the restore pulled it back down). "Synced"
    // is either record: the shell's cloud-sync.json, or ewe-conf's own — a
    // machine that lost the first never auto-synced again (0.33).
    function autoPushAllowed() {
        return cl.autoSync && cl.signedIn && (cl.lastSync !== "" || cl.localSyncedAt !== "")
            && cl.pendingRestore === null && !Globals.welcomeOpen
    }
    // the other machine's changes arrive without anyone touching this one:
    // a sync every five minutes (and after resume, refreshAfterResume)
    property Timer _pullTimer: Timer {
        interval: 5 * 60 * 1000; repeat: true
        running: cl.signedIn && cl.autoSync
        onTriggered: { if (cl.autoPushAllowed() && cl.syncState !== "syncing") { cl._autoPushing = true; cl.syncNow() } }
    }
    property Connections _autoHook: Connections {
        target: Globals
        function onSettingsOpenChanged() { if (!Globals.settingsOpen && cl.autoPushAllowed()) cl._autoPushTimer.restart() }
        function onWelcomeOpenChanged() { cl._pluginsRestart() }
    }
    // Komble and ewe-settings no longer poke the shell after a write: the one
    // file itself is the signal. Every change to ewe.conf — an install, a
    // Settings write, ewe-conf from a terminal — lands here, debounced.
    property FileView _confWatch: FileView {
        path: Quickshell.env("HOME") + "/.config/ewe/ewe.conf"
        watchChanges: true
        printErrors: false
        onFileChanged: cl.syncSoon()
    }
    function syncSoon() {
        if (!cl.autoPushAllowed()) return
        cl._autoPushTimer.restart()
    }
    property Timer _autoPushTimer: Timer {
        interval: 20000
        onTriggered: { if (cl.autoPushAllowed() && cl.syncState !== "syncing") { cl._autoPushing = true; cl.syncNow() } }
    }
    function backUpNow() { cl.syncNow() }

    // ── restore (explicit, confirmed): pull the file, apply, reload ──────────
    function requestRestore() {
        cl.restoreSummary = ""; cl.syncError = ""
        cl.checkCloud(function (ok) {
            if (ok) cl.pendingRestore = { updatedAt: cl.cloudInfo.updatedAt, device: cl.cloudInfo.device }
            else { cl.syncState = "error"; cl.syncError = "No backup found in this account." }
        })
    }
    function cancelRestore() { cl.pendingRestore = null }
    function applyRestore() {
        if (!cl.pendingRestore) return
        cl.pendingRestore = null
        cl.syncState = "syncing"
        cl._restoreInWelcome = Globals.welcomeOpen
        _restoreProc.running = false; _restoreProc.running = true
    }
    property Process _restoreProc: Process {
        // pull writes ewe.conf (timestamped backup of the old one); apply WITH
        // hooks re-themes, pokes the shell and reloads Hyprland
        command: ["sh", "-c", '"$0" pull && "$0" apply --no-hooks', cl.eweConf]
        stdout: StdioCollector {
            onStreamFinished: {
                // two JSON lines: pull's (machine, backup), then apply's — the
                // verdict is the LAST one (an apply that refused the pulled file
                // read as success while only pull's line was checked, 2026-09-20)
                var ls = this.text.trim().split("\n"), j = null, a = null
                try { j = JSON.parse(ls[0]) } catch (e) {}
                try { a = JSON.parse(ls[ls.length - 1]) } catch (e) {}
                if (!j || !j.ok) { cl._syncFail("restore: " + (j && j.error ? j.error : "pull failed")); return }
                if (!a || !a.ok) { cl._syncFail("restore: " + (a && a.error ? a.error : "apply failed")); return }
                cl._reloadAfterPull()
                cl.lastSync = new Date().toISOString(); cl._saveSyncMeta()
                cl.localSyncedAt = cl.lastSync
                cl._recordHash.running = false; cl._recordHash.running = true
                cl.syncState = "idle"; cl.syncConflict = false
                cl.restoreSummary = "Restored the machine file" + (j.machine ? " saved by “" + j.machine + "”" : "") + " from your account"
                    + (j.backup ? " (previous kept as " + String(j.backup).split("/").pop() + ")" : "") + "."
                cl._afterRestore.running = false; cl._afterRestore.running = true
                cl.checkCloud()
            }
        }
    }
    // the file changed under the live session (a restore, or a sync that
    // merged another machine's changes): shell state, displays, Hyprland,
    // wallpaper and idle all re-read it
    function _reloadAfterPull() {
        Globals.reloadUserState()
        HyprMon.reloadProfiles()
        if (!HyprMon.virtualSession) {
            Globals.saverDimming = false
            Quickshell.execDetached(["sh", "-c",
                'hyprctl reload >/dev/null 2>&1; "$HOME/.config/hypr/scripts/wallpaper.sh" --reapply >/dev/null 2>&1; pkill -x hypridle; sleep 0.6; hypridle -c "$HOME/.config/hypr/generated/hypridle.conf" >/dev/null 2>&1'])
            Wallpaper.reapplied()
        }
    }
    // After a restore, in this order (one process, so the notification below
    // knows both): the backup's first-party plugins are copied in from the
    // payload — what the installer's plugins step does —, then the apps the
    // pulled file wants back are counted. ewe installs no package and clones
    // nothing; Komble does, when asked.
    //   Up to 0.50.1-beta a restored desktop came back without its dock: `missing`
    //   (all that was counted) is the git-sourced plugins only, and nothing
    //   was installed. Still waiting in Komble afterwards: git plugins
    //   (cloning is a question) and first-party ones whose packages are not
    //   installed here (Komble's Install puts those in first).
    property Process _afterRestore: Process {
        command: ["sh", "-c", '"$0" restore --bundled --no-restart 2>/dev/null; echo; "$1" get apps.installed 2>/dev/null',
                  cl.ewePlugin, cl.eweConf]
        stdout: StdioCollector {
            onStreamFinished: {
                var got = 0, wait = 0, first = "", n = 0
                var ls = this.text.split("\n")
                for (var i = 0; i < ls.length; i++) {
                    var j = null
                    try { j = JSON.parse(ls[i]) } catch (e) { continue }
                    if (!j || typeof j !== "object") continue
                    if (j.ok === true && Array.isArray(j.installed)) {          // ewe-plugin restore --bundled
                        got = j.installed.length
                        wait = (j.missing || []).length + (j.needs || []).length + (j.failed || []).length
                        if (j.restart && Array.isArray(j.enabled) && j.enabled.length > 0) first = String(j.enabled[0])
                    } else {                                                      // apps.installed
                        if (Array.isArray(j.packages)) n += j.packages.length
                        if (Array.isArray(j.appimages)) n += j.appimages.length
                    }
                }
                cl.restoreApps = n; cl.restorePlugins = wait; cl.restoredPlugins = got
                cl._pluginsRestartId = first
                cl._restoreNotify()
                cl._pluginsRestart()
            }
        }
    }
    // Restored plugins load when the shell starts. Under the Welcome screen a
    // restart would bring that screen back from its first step (its stamp is
    // written at Finish), so there the restart waits for it to close;
    // anywhere else the notification offers it — a restart drops that
    // notification and an open Settings panel, so it is the user's click.
    property string _pluginsRestartId: ""    // an enabled plugin the restore installed, "" = nothing to load
    property bool _restoreInWelcome: false
    function _pluginsRestart() {
        if (cl._pluginsRestartId !== "" && cl._restoreInWelcome && !Globals.welcomeOpen) cl._pluginsRestartTimer.restart()
    }
    function _pluginsRestartNow() {
        var id = cl._pluginsRestartId
        cl._pluginsRestartId = ""
        // the tool's own restart, as Welcome's Finish does it: `install` of an
        // installed plugin is a no-op refresh plus the restart the crash guard expects
        if (id !== "") Quickshell.execDetached([cl.ewePlugin, "install", id])
    }
    property Timer _pluginsRestartTimer: Timer { interval: 1500; onTriggered: cl._pluginsRestartNow() }   // Finish has written Welcome's stamp by then
    function _restoreNotify() {
        var waiting = cl.restoreApps + cl.restorePlugins > 0, got = cl.restoredPlugins
        if (!waiting && got === 0) { Log.info("cloud", "restore: the backup carries no app manifest and no plugins — nothing for Komble"); return }
        var plugs = got + (got === 1 ? " plugin" : " plugins")
        var later = cl._pluginsRestartId !== "" && !cl._restoreInWelcome
        var body = []
        if (waiting) body.push("Your backup lists them under For you and Plugins — reinstalling is one click, never automatic.")
        if (got > 0) body.push(plugs + " from your backup " + (got === 1 ? "is" : "are") + " installed"
                               + (later ? " and " + (got === 1 ? "shows" : "show") + " after the desktop restarts." : "."))
        var cmd = ["notify-send", "-a", waiting ? "Komble" : "ewe", "-i", waiting ? "system-software-install" : "cloud"]
        if (waiting) cmd.push("-A", "open=Open Komble")
        if (later) cmd.push("-A", "restart=Restart the desktop")
        cmd.push(waiting ? cl.restorePhrase() : plugs + " restored", body.join(" "))
        cl._appsNotify.command = cmd
        cl._appsNotify.running = false; cl._appsNotify.running = true
    }
    property Process _appsNotify: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                var a = this.text.trim()
                if (a === "open") Globals.openStore()
                else if (a === "restart") cl._pluginsRestartNow()
            }
        }
    }

    // ══════════════════════════════════════════════════════════════════════════
    // Calendar — CalDAV through bin/ewe-caldav (14-day window, five-minute
    // helper cache, offline fallback). Agenda.qml picks this source first.
    // ══════════════════════════════════════════════════════════════════════════
    property var events: []              // the shell's event shape (see ewe-caldav)
    property string calState: ""         // "" | "offline"
    property double lastFetch: 0
    property bool _calBusy: false
    function fetchCalendar(force) {
        // Calendar, when installed, is the one that reads calendars (Agenda.qml)
        if (!cl.signedIn || cl._calBusy || Agenda.app !== 0) return
        cl._calBusy = true
        _calProc.command = force ? ["python3", cl.eweCaldav, "events", "--days", "14", "--no-cache"]
                                 : ["python3", cl.eweCaldav, "events", "--days", "14"]
        _calProc.running = false; _calProc.running = true
    }
    property Process _calProc: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                cl._calBusy = false
                try {
                    var j = JSON.parse(this.text)
                    if (Array.isArray(j.events)) cl.events = j.events
                    if (j.ok && !j.offline) { cl.calState = ""; cl.lastFetch = Date.now() }
                    else if (j.error === "unauthorized" || j.error === "not-signed-in") { cl.calState = ""; cl.refresh() }
                    else cl.calState = "offline"
                } catch (e) { cl.calState = "offline" }
            }
        }
    }
    property Timer _calPoll: Timer {
        interval: 15 * 60 * 1000; running: cl.signedIn && Agenda.app === 0; repeat: true
        onTriggered: cl.fetchCalendar(true)
    }
    property Timer _calRetry: Timer {
        interval: 60 * 1000; running: cl.signedIn && Agenda.app === 0 && cl.calState === "offline"; repeat: true
        onTriggered: cl.fetchCalendar(true)
    }
    property Connections _qsHook: Connections {
        target: Globals
        function onQuickSettingsOpenChanged() {
            if (!Globals.quickSettingsOpen) return
            if (cl.signedIn && Date.now() - cl.lastFetch > 5 * 60 * 1000) cl.fetchCalendar(true)
            else if (!cl.signedIn && cl.probed && cl.busy === "" && cl.reason === "keyring-locked") cl.refresh()
        }
    }
}
