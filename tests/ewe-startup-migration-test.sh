#!/usr/bin/env bash
# 0.55: the Electron ewe Browser's "Start with ewe" entry (exec
# `…/ewe-browser --background`, written by that browser into apps.startup)
# is retired once by packaging/ewe-setup and phase 60 — ewe Web replaced it,
# and it kept ~740 MB running at every login. 0.57.1 removed the browser
# itself, so the sweep runs once more under a new marker, also where 0.55's
# marker is there. Runs the real ewe-conf inside a
# throwaway XDG_CONFIG_HOME/XDG_STATE_HOME (never the live config, no sync).
set -u
cd "$(dirname "$0")/.."
S="$(mktemp -d)"; trap 'rm -rf "$S"' EXIT
export XDG_CONFIG_HOME="$S/config" XDG_STATE_HOME="$S/state" HOME="$S/home"
export EWE_CONF_SSH_CONFIG="$S/ssh-config"
mkdir -p "$XDG_CONFIG_HOME/ewe" "$XDG_CONFIG_HOME/quickshell" "$HOME"
PATH="$PWD/bin:$PATH"
fail=0
ok() { echo "ok    $*"; }
no() { echo "FAIL  $*"; fail=1; }
[ -r /usr/share/applications/ewe-web.desktop ] || { echo "skip  ewe Web is not installed here (the migration's gate)"; exit 0; }

cat > "$XDG_CONFIG_HOME/ewe/ewe.conf" <<'CONF'
[apps]
pinned = ["kitty.desktop"]

[[apps.startup]]
enabled = true
exec = "/usr/lib/ewe-browser/ewe-browser --background"
icon = "web-browser"
name = "ewe browser"

[[apps.startup]]
enabled = true
exec = "slack -u"
icon = "slack"
name = "Slack"
CONF

# the block exactly as each file has it
block() { sed -n "/$2/,/$3/p" "$1"; }
for src in packaging/ewe-setup phases/60-userconfig.sh; do
  cp "$XDG_CONFIG_HOME/ewe/ewe.conf" "$S/ewe.conf.orig"
  rm -f "$XDG_STATE_HOME/ewe/startup-ewe-browser-gone.done"
  # a machine that ran 0.55's sweep: its marker does not stop this one
  mkdir -p "$XDG_STATE_HOME/ewe" && touch "$XDG_STATE_HOME/ewe/startup-ewe-browser.done"
  if [ "$src" = packaging/ewe-setup ]; then
    code="$(block "$src" '_sa_stamp=' 'unset _sa_stamp _sa')"
    bash -c "$code" || no "$src: the block failed"
  else
    code="$(block "$src" 'local sa_stamp=' 'if \[ "\${DRY_RUN:-0}" != "1" \]; then mkdir -p "\${sa_stamp')"
    bash -c "run() { \"\$@\"; }; f() { $code
    fi; }; f" || no "$src: the block failed"
  fi
  got="$(ewe-conf get apps.startup)"
  echo "$got" | grep -q 'ewe-browser' && no "$src: the old browser's entry is still there: $got" \
    || ok "$src: the ewe-browser --background entry is gone"
  echo "$got" | grep -q '"slack -u"' && ok "$src: other startup entries stay" || no "$src: Slack's entry was lost: $got"
  grep -q 'ewe-browser' "$XDG_CONFIG_HOME/quickshell/startup-apps.json" 2>/dev/null \
    && no "$src: startup-apps.json (what autostart.sh reads) still has it" \
    || ok "$src: startup-apps.json regenerated without it"
  [ -e "$XDG_STATE_HOME/ewe/startup-ewe-browser-gone.done" ] && ok "$src: marker written" || no "$src: no marker"
  # once: an entry added back by hand after the migration is left alone
  ewe-conf set --no-hooks apps.startup '[{"enabled":true,"exec":"ewe-browser --background","name":"mine"}]' >/dev/null 2>&1
  if [ "$src" = packaging/ewe-setup ]; then bash -c "$code"; else bash -c "run() { \"\$@\"; }; f() { $code
    fi; }; f"; fi
  ewe-conf get apps.startup | grep -q '"mine"' && ok "$src: runs once (the marker holds)" || no "$src: ran twice"
  cp "$S/ewe.conf.orig" "$XDG_CONFIG_HOME/ewe/ewe.conf"
done
exit $fail
