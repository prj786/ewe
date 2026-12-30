#!/usr/bin/env bash
# ewe.dock checks — no compositor. 1) the manifest validates with ewe's own
# tool (a sibling ewe checkout, or EWE_PLUGIN_TOOL), in a throwaway HOME so
# nothing of the real account is read or written; 2) Rule 8: no raw colour,
# size or duration in the QML — every figure is a Theme token; 3) the compat
# contracts other parts of ewe match by name: the layer namespaces, the IPC
# targets, the inset id.
set -euo pipefail
cd "$(dirname "$0")"

TOOL="${EWE_PLUGIN_TOOL:-$(dirname "$PWD")/ewe/bin/ewe-plugin}"
fail=0
ok()   { echo "ok   $*"; }
bad()  { echo "FAIL $*"; fail=1; }

# 1 — manifest -----------------------------------------------------------------
if [ -x "$TOOL" ]; then
  SB="$(mktemp -d)"; trap 'rm -rf "$SB"' EXIT
  mkdir -p "$SB/cfg/ewe" "$SB/payload"
  if HOME="$SB" XDG_CONFIG_HOME="$SB/cfg" XDG_STATE_HOME="$SB/state" XDG_DATA_HOME="$SB/data" \
     XDG_CACHE_HOME="$SB/cache" EWE_PAYLOAD_PLUGINS="$SB/payload" \
     "$TOOL" validate . --first-party >/dev/null; then ok "manifest validates (--first-party)"; else bad "manifest does not validate"; fi
else
  echo "skip manifest validation: no ewe-plugin at $TOOL (set EWE_PLUGIN_TOOL)"
fi
python3 - <<'PY' || fail=1
import json
m = json.load(open("manifest.json"))
assert m["id"] == "ewe.dock" and m["apiVersion"] == 3 and m["kinds"] == ["panel"], m
assert m["ipcAliases"] == ["launcher"], m["ipcAliases"]
assert m["entryPoints"]["panel"] == "Dock.qml"
# the settings live here since 1.1.0, carried over from [desktop.dock]
s = {o["key"]: o for o in m["settings"]}
assert set(s) == {"autohide", "icon_size", "display"}, set(s)
assert s["autohide"]["legacy"] == "desktop.dock.autohide" and s["icon_size"]["legacy"] == "desktop.dock.icon_size"
assert s["icon_size"]["choices"] == ["small", "normal", "large"]
# 1.5.0: which displays have a dock — the default is the old behaviour, so
# nothing migrates (and no legacy key: there never was one)
d = s["display"]
assert d["type"] == "choice" and d["choices"] == ["primary", "all", "none"], d
assert d["default"] == "primary" and "legacy" not in d, d
print("ok   manifest fields + settings (display: primary · all · none, default primary)")
PY
grep -q 'property var settings' Dock.qml && grep -q 'root.settings.autohide' Dock.qml && grep -q 'root.settings.icon_size' Dock.qml \
  && grep -q 'root.settings.display' Dock.qml \
  && ok "Dock.qml reads its own settings" || bad "Dock.qml does not read its settings"
# display: primary → the primary only; all → every screen, the others
# reduced; none → no window and the inset withdrawn
grep -q 'showHere: root.shown && (root.showOn === "all" || win.isPrimary)' Dock.qml \
  && grep -q 'reduced: win.showHere && !win.isPrimary' Dock.qml && grep -q 'visible: win.showHere' Dock.qml \
  && ok "display: one window per screen, shown by the setting" || bad "display: window visibility"
grep -q 'publishedInset: (root.shown && !root.merged) ? root.clearance : 0' Dock.qml && grep -q 'shown: root.enabled && root.showOn !== "none"' Dock.qml \
  && ok "display none withdraws the inset" || bad "display none keeps the inset"
# a reduced dock: no sheep, Overview, Komble or Downloads — but the plugin
# items (1.5.1: the owner works on the second display and had no Phone button)
[ "$(grep -c 'visible: !win.reduced;' Dock.qml)" -ge 3 ] \
  && grep -q 'showDownloads: downloads.shown && !win.reduced' Dock.qml \
  && ok "reduced dock: no sheep, Overview, Komble or Downloads" || bad "reduced dock shows the full dock's own buttons"
grep -q 'model: Shell.dockItems || \[\]' Dock.qml && ! grep -q 'model: win.reduced ? \[\] : (Shell.dockItems' Dock.qml \
  && grep -q 'visible: !win.reduced || win.hasItems' Dock.qml \
  && ok "plugin items on every dock, the separator only when a reduced dock has some" || bad "plugin items missing from the reduced dock"
# each dock its own workspaces and minimized windows
grep -q 'model: win.wsList' Dock.qml && grep -q 'model: win.minHere' Dock.qml && grep -q 'function wsListFor(' Dock.qml \
  && ok "per-display workspace boxes and minimized tiles" || bad "docks share one workspace/minimized list"
# the minimized windows' displays survive a shell restart: kept in the
# host-injected stateDir. Injected properties must stay WRITABLE — a readonly
# one makes PluginHost.inject() throw before it hands over the settings
grep -q '^    property string stateDir: ""' Dock.qml && grep -q 'root.stateDir + "/minimized.json"' Dock.qml \
  && ok "minimized displays kept in the plugin's stateDir" || bad "minimized displays not kept in stateDir"
if grep -nE 'readonly property [a-z]+ (pluginId|pluginDir|stateDir|settings)\b' Dock.qml; then bad "an injected property is readonly"; else ok "injected properties writable"; fi
# Rule: the reserve is the numeric zone only — never exclusionMode at runtime
if grep -nE '^[^/]*exclusionMode *:' Dock.qml; then bad "exclusionMode set (flip the numeric zone instead)"; else ok "no exclusionMode flips"; fi

# 2 — Rule 8 -------------------------------------------------------------------
# a hex colour, a named colour other than "transparent", a duration or a pixel
# figure that is not a Theme token (bare integers are allowed only where they
# are counts, indices, factors or the 0/1 of a flag)
if grep -nE '"#[0-9a-fA-F]{3,8}"|Qt\.rgba\(|"(white|black|red|grey|gray)"' Dock.qml PinnedApps.qml Downloads.qml LiveIcon.qml; then bad "raw colour"; else ok "no raw colour"; fi
if grep -nE 'duration: *[0-9]|interval: *[0-9]|pixelSize: *[0-9]|(width|height|radius|margin[A-Za-z]*|spacing|x|y): *[0-9]{2,}' Dock.qml PinnedApps.qml Downloads.qml LiveIcon.qml; then bad "raw size/duration"; else ok "no raw size or duration"; fi

# 3 — compat contracts ---------------------------------------------------------
grep -q 'WlrLayershell.namespace: "quickshell:dock"' Dock.qml        && ok "namespace quickshell:dock"     || bad "namespace quickshell:dock"
grep -q 'WlrLayershell.namespace: "quickshell:launcher"' PinnedApps.qml && ok "namespace quickshell:launcher" || bad "namespace quickshell:launcher"
grep -q 'name: "downloads"' Downloads.qml && ok "namespace quickshell:downloads" || bad "namespace quickshell:downloads"
# Minimize: hyprland.lua sends windows to special:minimized; the Pen's are kept
grep -q '"special:minimized"' Dock.qml && grep -q '"special:pen"' Dock.qml && ok "minimized = special:minimized + the Pen" || bad "minimized workspaces"
# Downloads: Web's own record (a cross-repo contract, 1.7.0); a running
# row brings it forward. 1.7.2: the retired Electron ewe Browser's record
# (left in the home folder) is not read any more
grep -q '/ewe-web/downloads.json' Downloads.qml && grep -q 'add(dl.webEntries, "ewe-web")' Downloads.qml \
  && grep -q 'Shell.focusApp(\[(e && e.app) || "ewe-web"\])' Downloads.qml \
  && ok "reads ewe-web/downloads.json, focuses Web" || bad "Web's downloads"
! grep -q '"/ewe-browser/downloads.json"' Downloads.qml && ok "the Electron browser's record is not read" || bad "still reads ewe-browser/downloads.json"
# a minimized window's tile captures ONE frame, shrinks it (grabToImage)
# and drops the capture — no live capture sits in the dock
grep -q 'captureSource: (win.onScreen && mini.capturing && mini.modelData.wayland)' Dock.qml && grep -q 'sc.grabToImage' Dock.qml \
  && ok "minimized tiles: one frame, then the capture goes" || bad "minimized tiles keep a capture"
# 1.8.0: the picture is taken BEFORE the window goes — Hyprland captures no
# window on the hidden special:minimized. Super+Z is hyprland.lua's bind to
# the global ewe.dock:minimize; the dock claims the window in the
# compositor (ewe_minimize_claim), or hyprland.lua moves it itself
grep -q 'appid: "ewe.dock"; name: "minimize"' Dock.qml && grep -q 'ewe_minimize_claim(' Dock.qml \
  && grep -q 'root.setThumb(p.addr, g, aspect, true)' Dock.qml && grep -q 'interval: root.shotWait' Dock.qml \
  && ok "minimize: picture first (global ewe.dock:minimize + claim), then the move" || bad "minimize takes no picture first"
# 1.8.0: tiles from the cell, the box's ends at the same inset — never the
# control tokens, which Text size grows
grep -q 'tileH:     win.cell - 2 \* win.tileInset' Dock.qml && grep -q 'wsRow.implicitWidth + 2 \* win.tileInset' Dock.qml \
  && ! grep -qE 'tile[WH]: .*Theme\.control' Dock.qml \
  && ok "window tiles: one inset all round, from the cell" || bad "window tiles follow the text size"
# 1.3.1: only the dock on screen captures — a hidden (non-primary) dock's
# grab has no scene and its capture was a GPU copy for nothing. 1.6.0: on
# screen = its window, or the merged bar its buttons live in (onScreen)
grep -q 'readonly property bool onScreen: win.mergedHere || win.visible' Dock.qml && grep -q 'if (!win.onScreen) return' Dock.qml && ok "minimized tiles: only the dock on screen captures" || bad "hidden docks still capture"
# 1.6.0: the merged bar — the buttons' parent is the bar's slot while the
# shell has one (Shell.barSlot), the window stays unmapped, the inset is 0
grep -q 'parent: win.mergedHere ? win.slot : dock' Dock.qml && grep -q 'Shell.barSlot(win.modelData)' Dock.qml \
  && grep -q 'visible: win.showHere && !win.mergedHere' Dock.qml \
  && grep -q '(root.shown && !root.merged) ? root.clearance : 0' Dock.qml \
  && ok "merged bar: buttons in the bar's slot, no window, no inset" || bad "merged bar contract"
# 1.11.0: the icons move inside, never as a whole — no scale, and nothing at
# all without the shell's iconParts or with Reduce motion
grep -q '!Theme.reduceMotion && li.source !== "" && "iconParts" in Shell' LiveIcon.qml && ! grep -qE '^[^/]*(scale|Scale)\b' LiveIcon.qml \
  && [ "$(grep -c 'LiveIcon {' Dock.qml)" = 2 ] \
  && ok "icons that move: buttons and window tiles, guarded, never scaled" || bad "LiveIcon contract"
grep -q 'target: "launcher"' Dock.qml  && ok "IPC alias launcher"  || bad "IPC alias launcher"
grep -q 'target: "ewe.dock"' Dock.qml  && ok "IPC target ewe.dock" || bad "IPC target ewe.dock"
grep -q 'Shell.setBottomInset(root.pluginId, 0, false)' Dock.qml && ok "inset withdrawn on destruction" || bad "inset withdrawn on destruction"
grep -q 'overviewCover\|Shell.overviewOpen' Dock.qml && ok "Overview slide from Shell" || bad "Overview slide from Shell"
[ -f assets/ewe-mark.svg ] && ok "the ewe mark" || bad "assets/ewe-mark.svg missing"

[ "$fail" = 0 ] && echo "all good" || { echo "problems"; exit 1; }
