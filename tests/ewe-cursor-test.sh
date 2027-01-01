#!/usr/bin/env bash
# bin/ewe-cursor: the two small pointer themes of the click effect, drawn from a
# made-up Xcursor theme in a sandbox (Mocu need not be installed, no compositor,
# nothing of the user's is read or written).
set -u
cd "$(dirname "$0")/.."
SB="$(mktemp -d)"; trap 'rm -rf "$SB"' EXIT
export HOME="$SB/home" XDG_DATA_HOME="$SB/data" XDG_CONFIG_HOME="$SB/cfg" EWE_CURSOR_BASE="$SB/base"
export PYTHONDONTWRITEBYTECODE=1
mkdir -p "$HOME" "$SB/base/Test-Pointer/cursors"
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

cat > "$SB/x.py" <<'PY'
import importlib.machinery, importlib.util, os, sys
l = importlib.machinery.SourceFileLoader("ec", "bin/ewe-cursor")
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("ec", l)); l.exec_module(m)
def frames(theme, name, size): return [p for p in m.read(os.path.join(m.ICONS, theme, "cursors", name)) if p[0] == size]
def area(p): return sum(1 for v in p[6] if v >> 24 > 127)
PY
python3 - "$SB" <<'PY'
import sys; sys.path.insert(0, sys.argv[1])
from x import m
d = sys.argv[1] + "/base/Test-Pointer/cursors/"
def square(s, frames=1, delay=0):          # a filled square with an empty border, hot spot in its corner
    b = s // 8
    px = tuple(0xffff8000 if b <= x < s // 2 and b <= y < s // 2 else 0 for y in range(s) for x in range(s))
    return [(s, s, s, b, b, delay, px)] * frames
m.write(d + "left_ptr", [i for s in (24, 48, 96) for i in square(s)])
m.write(d + "pointer", [i for s in (24, 48, 96) for i in square(s)])
m.write(d + "zoom-in", [i for s in (24, 48, 96) for i in square(s)])
m.write(d + "wait", [i for s in (24, 48, 96) for i in square(s, 40, 25)])
m.write(d + "progress", [i for s in (24, 48, 96) for i in square(s, 24, 30)])   # as ewe's own themes turn
PY
ln -s left_ptr "$SB/base/Test-Pointer/cursors/default"

r="$(bin/ewe-cursor build --theme Test-Pointer --size 24)"; code=$?
key() { echo "$r" | python3 -c "import json,sys; print(json.load(sys.stdin).get('$1',''))"; }
REST="$(key rest)"; PRESS="$(key press)"
check "build: ok, exit 0, two themes" "[ $code = 0 ] && [ \"$(key ok)\" = True ] && [ -d '$SB/data/icons/$REST/cursors' ] && [ -d '$SB/data/icons/$PRESS/cursors' ]"
check "the names are the ones the shell accepts" "echo '$REST $PRESS' | grep -Eq '^Ewe-pointer-[0-9a-f]{8}-rest Ewe-pointer-[0-9a-f]{8}-press$'"
check "cursor-theme.json says theme, size and both names" "python3 -c 'import json; d=json.load(open(\"$SB/cfg/quickshell/cursor-theme.json\")); assert d==dict(theme=\"Test-Pointer\", size=24, rest=\"$REST\", press=\"$PRESS\")'"
py() { python3 -c "import sys; sys.path.insert(0, '$SB')
from x import *
$1"; }
check "rest: the pointer as it was drawn, cut to the drawing, hot spot kept on it" "py 'p, = frames(\"$REST\", \"left_ptr\", 24); assert p[1:6] == (9, 9, 0, 0, 0), p[1:6]; assert set(p[6]) == {0xffff8000}'"
check "press: four frames, each smaller, the last one stays (no delay)" "py 'f = frames(\"$PRESS\", \"left_ptr\", 24); a = [area(p) for p in f]; assert len(f) == 4 and a == sorted(a, reverse=True) and a[0] < 81 and f[-1][5] == 0 and all(p[5] > 0 for p in f[:-1]), (a, [p[5] for p in f])'"
check "press: the hot spot stays inside the picture" "py 'assert all(p[3] < p[1] and p[4] < p[2] for s in (24, 48) for p in frames(\"$PRESS\", \"left_ptr\", s))'"
check "premultiplied: no channel above its alpha" "py 'assert all(max(v & 255, v >> 8 & 255, v >> 16 & 255) <= v >> 24 for p in frames(\"$PRESS\", \"left_ptr\", 48) for v in p[6])'"
check "a shape nobody clicks with is small at once (one frame)" "py 'assert len(frames(\"$PRESS\", \"zoom-in\", 24)) == 1'"
check "a spinner turns at rest at its own speed, with a quarter of the frames, and holds still under a click" "py 'r = frames(\"$REST\", \"wait\", 24); assert len(r) == 10 and sum(p[5] for p in r) == 1000; assert len(frames(\"$PRESS\", \"wait\", 24)) == 1'"
check "a spinner of 24 frames keeps 12, never so few that it jumps" "py 'r = frames(\"$REST\", \"progress\", 24); assert len(r) == 12 and sum(p[5] for p in r) == 720, len(r)'"
check "a name Hyprland maps to the same picture itself is left out" "[ ! -e '$SB/data/icons/$REST/cursors/default' ] && [ -e '$SB/data/icons/$REST/cursors/left_ptr' ]"
check "the sizes the display scales can ask for: 24, 48 and the nearest to 72" "py 'assert sorted({p[0] for p in m.read(m.ICONS + \"/$REST/cursors/left_ptr\")}) == [24, 48]'"
r="$(bin/ewe-cursor build --theme Test-Pointer --size 24)"
check "again: nothing is written, the same names" "[ \"$(key shapes) $(key rest)\" = '0 $REST' ]"
bin/ewe-cursor build --theme Test-Pointer --size 48 >/dev/null; bin/ewe-cursor build --theme Test-Pointer --size 96 >/dev/null
check "older pairs go, the last one stays" "[ $(ls -d "$SB"/data/icons/Ewe-pointer-*-rest | wc -l) = 2 ] && [ ! -d '$SB/data/icons/$REST' ]"
mkdir -p "$SB/data/icons/Ewe-pointer-00000000-rest"
bin/ewe-cursor build --theme Test-Pointer --size 24 >/dev/null
check "a folder ewe-cursor did not write is never removed" "[ -d '$SB/data/icons/Ewe-pointer-00000000-rest' ]"
r="$(bin/ewe-cursor build --theme No-Such-Theme)"; code=$?
check "a theme that is not installed: ok false, exit 0, the effect goes off" "[ $code = 0 ] && [ \"$(key error)\" = no-theme ] && [ '$(cat "$SB/cfg/quickshell/cursor-theme.json")' = '{}' ]"
r="$(bin/ewe-cursor build --theme ../../etc)"
check "a theme name that is a path is refused" "[ \"$(key error)\" = no-theme ]"
r="$(bin/ewe-cursor build --theme Test-Pointer --size 4096)"
check "an absurd size is refused" "[ \"$(key error)\" = bad-size ]"

echo "ewe-cursor: $pass passed, $fail failed"
[ "$fail" = 0 ]
