#!/usr/bin/env bash
# Agenda.qml against a stand-in Calendar — headless: quickshell under its own
# `cage` on the wlroots headless backend, no bus, no screen. The real
# singletons (Agenda, Cloud, Google) run under a shell.qml that draws nothing;
# the ewe tools, Calendar and notify-send are stand-ins that log what they were
# asked. (cage has no layer shell, so no panel is drawn; the Quick settings
# file is compiled, not shown.)
set -u
cd "$(dirname "$0")/.."
REPO="$PWD"
for need in qs cage; do
    command -v "$need" >/dev/null || { echo "skip: $need is not installed"; exit 0; }
done

SB="$(mktemp -d)"
QSPID=""
trap '[ -n "$QSPID" ] && kill "$QSPID" 2>/dev/null; rm -rf "$SB"' EXIT
export HOME="$SB/home" XDG_CONFIG_HOME="$SB/home/.config" XDG_DATA_HOME="$SB/data" \
    XDG_STATE_HOME="$SB/state" XDG_CACHE_HOME="$SB/cache" XDG_RUNTIME_DIR="$SB/run"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$SB/no-bus" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$SB/no-bus"
export QT_QPA_PLATFORM=wayland CALLS="$SB/calls.log" MODE="$SB/mode"
export WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
QS="$HOME/.config/quickshell"
# the helpers are found beside the config: ~/.config/quickshell/../../bin
mkdir -p "$QS" "$HOME/bin" "$SB/path" "$XDG_RUNTIME_DIR" "$HOME/.config/ewe"
chmod 700 "$XDG_RUNTIME_DIR"
cp -r "$REPO"/dotfiles/quickshell/. "$QS/"
cat > "$QS/shell.qml" <<'EOF'
import QtQuick
import Quickshell

// draws nothing: wake the calendar model and compile the panel that reads it
ShellRoot {
    Component.onCompleted: {
        console.log("harness: agenda " + Agenda.app)
        var c = Qt.createComponent(Qt.resolvedUrl("QuickSettings.qml"))
        console.log("harness: panel " + (c.status === Component.Ready ? "compiles" : c.errorString()))
    }
}
EOF
: > "$CALLS"; echo ok > "$MODE"
printf '{"client_id":"t"}' > "$HOME/.config/ewe/oauth-client.json"

standin() { cat > "$1"; chmod +x "$1"; }
standin "$HOME/bin/ewe-cloud" <<'EOF'
#!/usr/bin/env python3
import json, sys
print(json.dumps({"signed_in": True, "server": "https://cloud.example.org", "user": "sam"}
                 if sys.argv[1:] == ["status"] else {"ok": False, "error": "stand-in"}))
EOF
standin "$HOME/bin/ewe-caldav" <<'EOF'
#!/usr/bin/env python3
import datetime as dt, json, os, sys
open(os.environ["CALLS"], "a").write("ewe-caldav " + " ".join(sys.argv[1:]) + "\n")
now = dt.datetime.now().astimezone().replace(microsecond=0)
print(json.dumps({"ok": True, "events": [{"id": "dav-1", "summary": "Stand-up",
    "start": (now + dt.timedelta(hours=3)).isoformat(), "end": (now + dt.timedelta(hours=4)).isoformat(),
    "allDay": False, "location": "", "video": "", "color": "#0082c9", "calendar": "Work", "reminders": []}]}))
EOF
standin "$HOME/bin/ewe-auth" <<'EOF'
#!/usr/bin/env python3
import json, os, sys
open(os.environ["CALLS"], "a").write("ewe-auth " + " ".join(sys.argv[1:]) + "\n")
# signed in, but no token: the shell never reaches Google from here
print(json.dumps({"configured": True, "signed_in": True} if sys.argv[1:] == ["status"]
                 else {"ok": False, "error": "stand-in"}))
EOF
# the app: one event that is due for a reminder within the minute
standin "$SB/ewe-calendar" <<'EOF'
#!/usr/bin/env python3
import datetime as dt, json, os, sys
open(os.environ["CALLS"], "a").write("ewe-calendar " + " ".join(sys.argv[1:]) + "\n")
if "--agenda" not in sys.argv:
    sys.exit(0)
mode = open(os.environ["MODE"]).read().strip()
if mode == "garbage":
    print("thread 'main' panicked"); sys.exit(101)
if mode == "refused":
    print(json.dumps({"ok": False, "error": "store"})); sys.exit(0)
now = dt.datetime.now().astimezone().replace(microsecond=0)
# fixed by the test: the same event on every run
start = dt.datetime.fromtimestamp(int(os.environ["START"])).astimezone()
other = start + dt.timedelta(seconds=1)
day = now.date() + dt.timedelta(days=1)
print(json.dumps({"ok": True, "connected": True, "offline": mode == "offline", "fetched_at": 1798812000.0,
    "waiting": 0, "accounts": [], "events": [
    {"id": "nextcloud:work/a", "summary": "Design <b>review</b>", "start": start.isoformat(),
     "end": (start + dt.timedelta(minutes=45)).isoformat(), "allDay": False, "location": "Room <2> & hall",
     "video": "", "color": "#0082c9", "calendar": "Work", "calendarId": "nextcloud:work",
     "source": "nextcloud", "reminders": [15]},
    {"id": "google:c", "summary": "Reminded before the update", "start": other.isoformat(),
     "end": (other + dt.timedelta(minutes=45)).isoformat(), "allDay": False, "location": "",
     "video": "", "color": "", "calendar": "Google", "calendarId": "google:c",
     "source": "google", "reminders": [15]},
    {"id": "local:personal/b", "summary": "Release day", "start": str(day),
     "end": str(day + dt.timedelta(days=1)), "allDay": True, "location": "", "video": "",
     "color": "#e9a23b", "calendar": "Personal", "calendarId": "local:personal",
     "source": "local", "reminders": []}]}))
EOF
# a notification server that is clicked at once
standin "$SB/path/notify-send" <<'EOF'
#!/usr/bin/env bash
printf 'notify-send' >> "$CALLS"; printf ' [%s]' "$@" >> "$CALLS"; printf '\n' >> "$CALLS"
echo default
EOF
# the shell's own probes that would reach the network or the real machine
for tool in checkupdates paru nmcli brightnessctl hyprctl; do
    printf '#!/bin/sh\nexit 1\n' > "$SB/path/$tool"; chmod +x "$SB/path/$tool"
done
export PATH="$SB/path:$PATH"

pass=0; fail=0
check() { if eval "$2"; then echo "ok  $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }
start() { : > "$CALLS"; cage -- qs -p "$QS" --no-color > "$SB/qs.log" 2>&1 & QSPID=$!; }
stop() { kill "$QSPID" 2>/dev/null; wait "$QSPID" 2>/dev/null; QSPID=""; }
ipc() { timeout 10 qs -p "$QS" ipc --any-display call "$@" 2>/dev/null; }
field() { ipc agenda status | python3 -c "import json,sys;print(json.load(sys.stdin)['$1'])" 2>/dev/null; }
until_is() { for _ in $(seq 60); do [ "$(field "$1")" = "$2" ] && return 0; sleep 0.25; done; return 1; }
calls() { grep -c "^$1" "$CALLS"; }

# ── without Calendar: everything as it was ──────────────────────────────────
rm -f "$SB/path/ewe-calendar"
if command -v ewe-calendar >/dev/null; then
    echo "skip  without Calendar: this machine has it installed"
else
    start
    check "without Calendar the Nextcloud account is the source" "until_is source nextcloud"
    check "…read by ewe-caldav" "[ \$(calls ewe-caldav) -ge 1 ]"
    check "…and the panel still compiles" "grep -q 'harness: panel compiles' '$SB/qs.log'"
    stop
fi

# ── with Calendar ───────────────────────────────────────────────────────────
ln -sf "$SB/ewe-calendar" "$SB/path/ewe-calendar"
# due for a 15-minute reminder in under a minute
export START=$(($(date +%s) + 950))
# what the shell before Calendar left behind: one of them was already
# reminded of, under the old source's id
NOTIFIED="$QS/calendar-notified.json"
printf '{"old-id@%s":%s}' $(((START + 1 - 900) * 1000)) $(((START + 1) * 1000)) > "$NOTIFIED"
start
check "Calendar is the source" "until_is source ewe-calendar"
check "asked for 14 days" "grep -qx 'ewe-calendar --agenda --days 14' '$CALLS'"
check "the events mapped, connected, online" "[ \"\$(field count) \$(field connected) \$(field offline)\" = '3 True False' ]"
check "fetched_at is the app's" "[ \"\$(field fetched_at)\" = 1798812000 ]"
sleep 2
check "nothing else reads a calendar" "[ \$(calls ewe-caldav) = 0 ] && [ \$(calls 'ewe-auth refresh') = 0 ]"

for mode in garbage refused; do
    echo $mode > "$MODE"; ipc agenda refresh
    check "a $mode answer keeps the events and says offline" "until_is offline True && [ \"\$(field count)\" = 3 ]"
    echo ok > "$MODE"; ipc agenda refresh
    check "…and the next good one clears it" "until_is offline False"
done
echo offline > "$MODE"; ipc agenda refresh
check "offline is the app's own word" "until_is offline True"
echo ok > "$MODE"; ipc agenda refresh; until_is offline False

# the reminder timer runs once a minute
for _ in $(seq 150); do grep -q ' --open ' "$CALLS" && break; sleep 0.5; done
check "the reminder fired once, and not for what the old shell reminded of" "[ \$(calls notify-send) = 1 ]"
# Notifications.qml draws plain text (bodyMarkupSupported: false): escaping it
# would show the entities
check "…its words as they are, with an Open action" "grep -q 'default=Open' '$CALLS' && grep -q 'Design <b>review</b>' '$CALLS' && grep -q 'Room <2> & hall' '$CALLS'"
check "a click opens the event" "grep -qx 'ewe-calendar --open nextcloud:work/a' '$CALLS'"
check "remembered by id and by what it says" "grep -q 'nextcloud:work/a@' '$NOTIFIED' && grep -q '\"~[0-9]*~Design' '$NOTIFIED'"
# the same reminder under another id (another source) stays quiet
python3 - "$NOTIFIED" <<'EOF'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
json.dump({k: v for k, v in d.items() if k.startswith("~")}, open(p, "w"))
EOF
stop
start; until_is count 3; : > "$CALLS"; sleep 65
check "no second reminder when only the id differs" "[ \$(calls notify-send) = 0 ]"
stop

check "no QML error" "! grep -E 'TypeError|ReferenceError|Agenda.qml.*(rror|loop)|Binding loop' '$SB/qs.log'"

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
