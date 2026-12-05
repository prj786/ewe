#!/usr/bin/env python3
"""fake-logind.py — a stand-in for dotfiles/quickshell/scripts/logind-bridge.py
in the nested harness (driver.sh HS_FAKE_LOGIND=1). No system bus, no real
sleep: the shell's commands (one JSON line each, after the epoch time) are
appended to $HS_WORK/logind.log, and every line written to the FIFO $HS_WORK/logind.ctl is
handed to the shell as an event, e.g.

    echo '{"event":"sleep","starting":true}'  > "$HS_WORK/logind.ctl"
    echo '{"event":"sleep","starting":false}' > "$HS_WORK/logind.ctl"

HS_FAKE_LOCKED_HINT=1 makes the hello say the session is locked (a shell that
starts under its own dead lock)."""
import json
import os
import sys
import threading
import time

WORK = os.environ["HS_WORK"]
print(json.dumps({"event": "hello", "session": "/org/freedesktop/login1/session/fake",
                  "inhibited": True, "delayMs": 5000,
                  "lockedHint": os.environ.get("HS_FAKE_LOCKED_HINT") == "1",
                  "idleHint": False}), flush=True)


def control():
    fifo = os.path.join(WORK, "logind.ctl")
    while True:
        with open(fifo) as f:
            for line in f:
                line = line.strip()
                if line:
                    print(line, flush=True)


threading.Thread(target=control, daemon=True).start()
with open(os.path.join(WORK, "logind.log"), "a") as log:
    for line in sys.stdin:
        log.write("%.6f %s" % (time.time(), line))   # the time: tests check ORDER
        log.flush()
