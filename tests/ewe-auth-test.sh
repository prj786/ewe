#!/usr/bin/env bash
# ewe-auth plumbing tests — no Google, no real keyring, no browser.
# A mock token endpoint + a fake keyring file exercise: client-config
# precedence, token caching + refresh, client-swap detection, logout cleanup.
set -euo pipefail
cd "$(dirname "$0")/.."

SB="$(mktemp -d)"
trap 'rm -rf "$SB"; kill $MOCK_PID 2>/dev/null || true' EXIT
export XDG_CONFIG_HOME="$SB/cfg" XDG_RUNTIME_DIR="$SB/run"
export EWE_AUTH_FAKE_KEYRING="$SB/keyring"
mkdir -p "$SB/cfg/ewe" "$SB/cfg/quickshell" "$SB/run"

# mock token endpoint: returns a counter-stamped access token
python3 - "$SB" <<'PY' &
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
sb = sys.argv[1]
n = 0
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        global n
        n += 1
        form = self.rfile.read(int(self.headers.get("Content-Length", "0"))).decode()
        # a deleted/disabled OAuth client: Google answers 401 {"error":"deleted_client"}
        if "client_id=dead-id" in form:
            body = json.dumps({"error": "deleted_client"}).encode()
            self.send_response(401)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        resp = {"access_token": f"AT-{n}", "expires_in": 3600}
        try:  # the test sets the scope the "server" reports back
            resp["scope"] = open(sb + "/scope").read().strip()
        except OSError:
            pass
        body = json.dumps(resp).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
srv = HTTPServer(("127.0.0.1", 0), H)
open(sb + "/mockport", "w").write(str(srv.server_address[1]))
srv.serve_forever()
PY
MOCK_PID=$!
until [ -s "$SB/mockport" ]; do sleep 0.1; done
export EWE_AUTH_TOKEN_URL="http://127.0.0.1:$(cat "$SB/mockport")/token"

fail() { echo "FAIL: $1"; exit 1; }

# 1 · unconfigured
[ "$(./bin/ewe-auth token --json | python3 -c 'import json,sys;print(json.load(sys.stdin)["error"])')" = "not-configured" ] \
    && echo "ok  unconfigured → not-configured" || fail unconfigured

# 2 · legacy client is found when the ewe client is absent
printf '{"installed":{"client_id":"legacy-id","client_secret":"s"}}' > "$SB/cfg/quickshell/google-oauth.json"
[ "$(./bin/ewe-auth status | python3 -c 'import json,sys;print(json.load(sys.stdin)["client"])')" = "legacy" ] \
    && echo "ok  legacy client discovered" || fail legacy

# 3 · the ewe client wins over legacy
printf '{"client_id":"ewe-id","client_secret":"s"}' > "$SB/cfg/ewe/oauth-client.json"
[ "$(./bin/ewe-auth status | python3 -c 'import json,sys;print(json.load(sys.stdin)["client"])')" = "ewe" ] \
    && echo "ok  ewe client wins" || fail precedence

# 4 · token: refreshes once, then serves the cache
printf 'fake-refresh-token' > "$SB/keyring"
printf '{"client_id":"ewe-id","email":"t@t"}' > "$SB/cfg/ewe/auth.json"
t1="$(./bin/ewe-auth token)"; t2="$(./bin/ewe-auth token)"
[ "$t1" = "AT-1" ] && [ "$t2" = "AT-1" ] && echo "ok  token refresh + runtime cache" || fail "token ($t1/$t2)"

# 4b · status: scopes + mail level. Old auth.json (no scopes) → read.
st() { ./bin/ewe-auth status | python3 -c "import json,sys;d=json.load(sys.stdin);print($1)"; }
[ "$(st 'd["mail"], d["scopes"]')" = "read []" ] \
    && echo "ok  status: signed in, scopes unknown → mail read" || fail "status unknown scopes ($(st 'd["mail"], d["scopes"]'))"
# a token response that carries a scope is recorded in auth.json
echo "openid email https://www.googleapis.com/auth/gmail.readonly" > "$SB/scope"
rm -f "$SB/run/ewe-auth-token.json"; ./bin/ewe-auth refresh >/dev/null
[ "$(st 'd["mail"]')" = "read" ] && [ "$(st '"gmail.readonly" in " ".join(d["scopes"])')" = "True" ] \
    && echo "ok  refresh records scopes; readonly → mail read" || fail "readonly scope"
echo "openid email https://www.googleapis.com/auth/gmail.modify" > "$SB/scope"
rm -f "$SB/run/ewe-auth-token.json"; ./bin/ewe-auth refresh >/dev/null
[ "$(st 'd["mail"]')" = "full" ] && echo "ok  gmail.modify → mail full" || fail "modify scope ($(st 'd["mail"]'))"
echo "openid email" > "$SB/scope"
rm -f "$SB/run/ewe-auth-token.json"; ./bin/ewe-auth refresh >/dev/null
[ "$(st 'd["mail"]')" = "none" ] && echo "ok  no mail scope granted → mail none" || fail "no mail scope"
grep -q refresh "$SB/cfg/ewe/auth.json" && fail "auth.json must hold no token"
# calendar: none | read | full, as mail
[ "$(st 'd["calendar"]')" = "none" ] && echo "ok  no calendar scope granted → calendar none" || fail "no calendar scope"
cal() {
    echo "openid email $1" > "$SB/scope"
    rm -f "$SB/run/ewe-auth-token.json"; ./bin/ewe-auth refresh >/dev/null
    [ "$(st 'd["calendar"]')" = "$2" ] && echo "ok  $3 → calendar $2" || fail "$3 ($(st 'd["calendar"]'))"
}
G=https://www.googleapis.com/auth
cal "$G/calendar.readonly" read calendar.readonly
cal "$G/calendar.readonly $G/calendar.events" full calendar.events
cal "$G/calendar" full "the whole calendar scope"
cal "$G/calendar.events.readonly" read calendar.events.readonly
# an auth.json from before scopes were recorded: every sign-in asked for read
printf '{"client_id":"ewe-id","email":"t@t"}' > "$SB/cfg/ewe/auth.json"
[ "$(st 'd["calendar"]')" = "read" ] && echo "ok  scopes unknown → calendar read" || fail "calendar unknown scopes"
rm -f "$SB/scope"
# the scopes a login asks for per client kind: the real login, with no browser,
# and the consent URL it prints (killed before anyone answers it)
asked() {   # asked <login args…> → the scope list of the consent URL
    : > "$SB/consent"
    EWE_AUTH_NO_BROWSER=1 ./bin/ewe-auth login "$@" >/dev/null 2> "$SB/consent" &
    local pid=$!
    for _ in $(seq 100); do grep -q '^consent-url: ' "$SB/consent" && break; sleep 0.1; done
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null || true
    python3 -c 'import sys,urllib.parse as u
url=open(sys.argv[1]).read().split("consent-url: ")[1].split()[0]
print(" ".join(s.rsplit("/",1)[-1] for s in dict(u.parse_qsl(u.urlsplit(url).query))["scope"].split()))' "$SB/consent"
}
s=" $(asked) "
[[ $s == *" calendar.readonly "* && $s == *" calendar.events "* && $s == *" gmail.modify "* ]] \
    && echo "ok  a personal client asks for calendar.events beside calendar.readonly" || fail "personal scopes ($s)"
s=" $(asked --base-only) "
[[ $s == *" calendar.readonly "* && $s != *" calendar.events "* ]] \
    && echo "ok  --base-only asks for neither write scope" || fail "base-only scopes ($s)"
mv "$SB/cfg/ewe/oauth-client.json" "$SB/personal.json"; mv "$SB/cfg/quickshell/google-oauth.json" "$SB/legacy.json"
if [ -r /usr/share/ewe/system/oauth-client.json ]; then
    s=" $(asked) "
    [[ $s == *" calendar.readonly "* && $s != *" calendar.events "* ]] \
        && echo "ok  the shipped client keeps read-only" || fail "shipped scopes ($s)"
else
    echo "skip  no shipped client on this machine"
fi
mv "$SB/personal.json" "$SB/cfg/ewe/oauth-client.json"; mv "$SB/legacy.json" "$SB/cfg/quickshell/google-oauth.json"
# and the names those scopes are kept under
grep -q '^MAIL_SCOPE_FULL = ".*gmail.modify"' bin/ewe-auth && grep -q '^MAIL_SCOPE = ".*gmail.readonly"' bin/ewe-auth \
    && echo "ok  personal clients ask gmail.modify, the shipped client keeps readonly" || fail scope-constants

# 5 · client swap → signed-out with reason
printf '{"client_id":"other-id","client_secret":"s"}' > "$SB/cfg/ewe/oauth-client.json"
r="$(./bin/ewe-auth refresh | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d.get("reason",""))')"
[ "$r" = "client-changed" ] && echo "ok  client swap detected → clean signed-out" || fail "swap ($r)"
[ ! -e "$SB/keyring" ] && echo "ok  swap cleared the stale refresh token" || fail swap-clear

# 5b · deleted OAuth client → terminal signed-out (not retried every poll)
printf '{"client_id":"dead-id","client_secret":"s"}' > "$SB/cfg/ewe/oauth-client.json"
printf 'fake-refresh-token' > "$SB/keyring"
printf '{"client_id":"dead-id","email":"t@t"}' > "$SB/cfg/ewe/auth.json"
r="$(./bin/ewe-auth refresh | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d.get("error",""), d.get("reason",""))')"
[ "$r" = "signed-out deleted_client" ] && echo "ok  deleted client → signed-out with reason" || fail "deleted client ($r)"
[ ! -e "$SB/keyring" ] && echo "ok  deleted client cleared the refresh token" || fail dead-clear

# 5c · signed out → mail none, no scopes
[ "$(st 'd["signed_in"], d["mail"], d["scopes"]')" = "False none []" ] \
    && echo "ok  signed out → mail none" || fail "signed-out status ($(st 'd["signed_in"], d["mail"], d["scopes"]'))"

# 6 · logout is quiet and clean when already signed out
[ "$(./bin/ewe-auth logout | python3 -c 'import json,sys;print(json.load(sys.stdin)["ok"])')" = "True" ] \
    && echo "ok  logout idempotent" || fail logout

# 7 · keyring-reset is JSON, ok, and leaves the fake keyring empty
[ "$(./bin/ewe-auth keyring-reset | python3 -c 'import json,sys;print(json.load(sys.stdin)["ok"])')" = "True" ] \
    && [ ! -s "$EWE_AUTH_FAKE_KEYRING" ] \
    && echo "ok  keyring-reset" || fail keyring-reset

echo "ALL PASS"
