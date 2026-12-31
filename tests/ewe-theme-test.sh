#!/usr/bin/env bash
# ewe-theme tests — sandboxed ewe.conf, no shell, no hooks. Covers the Ewe
# design system v3 generator: the default build (byte-identical CSS, every
# token in the JSON, no Fluent alias left), the two built-in schemes (embedded
# = the shipped asset files; set/remove refused; duplicate/export), the
# pre-v3 conf values (scheme = accent, corner = round, bar icon_size), role
# derivation for dark AND light imports (Base16, Omarchy, Catppuccin, Gogh,
# a wallpaper), overrides + semantic, the guarantees, look presets,
# accessibility modes, the --scheme/--selector build, and the fan-out into
# colorscheme.sh + ewe-conf (validation, defaults).
set -euo pipefail
cd "$(dirname "$0")/.."
SB="$(mktemp -d)"; trap 'rm -rf "$SB"' EXIT
export XDG_CONFIG_HOME="$SB/cfg" XDG_STATE_HOME="$SB/state" XDG_DATA_HOME="$SB/data" HOME="$SB/home"
mkdir -p "$SB/cfg/ewe" "$SB/cfg/quickshell" "$SB/cfg/hypr/generated" "$SB/home" "$SB/state"
T="bin/ewe-theme"; CONF="$SB/cfg/ewe/ewe.conf"; TOK="$SB/cfg/quickshell/theme-tokens.json"
pass=0; failn=0
check() { if eval "$2"; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL: $1"; fi; }
role() { python3 -c "import json,sys; d=json.load(sys.stdin); print(d['color'][sys.argv[1]])" "$1"; }
shape() { python3 -c "import json,sys; d=json.load(sys.stdin); print(d['shape'][sys.argv[1]])" "$1"; }
size() { python3 -c "import json,sys; d=json.load(sys.stdin); print(d['size'][sys.argv[1]])" "$1"; }
inp()  { python3 -c "import json,sys; d=json.load(sys.stdin); print(d['input'].get(sys.argv[1],''))" "$1"; }
jq_()  { python3 -c "import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1], {'d': d}))" "$1"; }
L()    { python3 -c "
import sys; h=sys.argv[1].lstrip('#')[-6:]
def lin(c):
    c/=255; return c/12.92 if c<=0.04045 else ((c+0.055)/1.055)**2.4
r,g,b=(lin(int(h[i:i+2],16)) for i in (0,2,4)); Y=0.2126*r+0.7152*g+0.0722*b
print(round(116*(Y**(1/3) if Y>216/24389 else (24389/27*Y+16)/116)-16))" "$1"; }
CR()   { python3 -c "
import sys
def lin(c):
    c/=255; return c/12.92 if c<=0.04045 else ((c+0.055)/1.055)**2.4
def lum(h):
    h=h.lstrip('#')[-6:]; r,g,b=(lin(int(h[i:i+2],16)) for i in (0,2,4)); return 0.2126*r+0.7152*g+0.0722*b
a,b=lum(sys.argv[1]),lum(sys.argv[2]); print('%.2f'%((max(a,b)+0.05)/(min(a,b)+0.05)))" "$1" "$2"; }

# 1. the default build: Ewe Dark, the committed CSS byte for byte ----------
$T build --json "$TOK" --css "$SB/tokens.css" >/dev/null
check "default build is byte-identical to design/tokens.css" "cmp -s design/tokens.css '$SB/tokens.css'"
check "tokens.css names design system version 3" "grep -q 'Ewe design system, version 3' '$SB/tokens.css'"
show="$($T show)"
check "defaults: scheme ewe-dark, accent ewellow, corner medium, stroke thin" "[ \"$(echo "$show" | inp scheme_slug)\" = ewe-dark ] && [ \"$(echo "$show" | inp accent)\" = '#eeb407' ] && [ \"$(echo "$show" | inp corner)\" = medium ] && [ \"$(echo "$show" | inp stroke)\" = thin ]"
check "every Ewe colour role is emitted" "echo '$show' | python3 -c '
import json,sys; c=json.load(sys.stdin)[\"color\"]
need=[\"ewellow\",\"black\"]+[\"ewellow-%d\"%s for s in (50,100,200,300,400,500,600,700,800,900,950)]+[\"neutral-%d\"%s for s in (0,50,100,200,300,400,500,600,700,800,850,900,950)]
need+=[\"surface-base\",\"surface-raised\",\"surface-overlay\",\"surface-sunken\",\"surface-hover\",\"surface-pressed\",\"surface-selected\",\"scrim\",\"glass-base\",\"glass-raised\",\"glass-border\",\"glass-hover\",\"glass-pressed\",\"glass-accent\",\"border-subtle\",\"border-strong\",\"text-primary\",\"text-secondary\",\"text-muted\",\"text-disabled\",\"accent\",\"accent-hover\",\"accent-pressed\",\"on-accent\",\"accent-subtle\",\"accent-text\",\"focus-ring\",\"success\",\"warning\",\"danger\",\"info\",\"success-subtle\",\"warning-subtle\",\"danger-subtle\",\"info-subtle\",\"on-status\"]
miss=[k for k in need if not c.get(k)]; assert not miss, miss'"
check "no Fluent alias is emitted, in the JSON or the CSS" "echo '$show' | python3 -c '
import json,sys; d=json.load(sys.stdin)
gone=[\"fg-1\",\"bg-1\",\"brand-bg\",\"stroke-1\",\"card-selected\",\"subtle\",\"panel\",\"link\",\"shadow-key\"]
assert not [k for k in gone if k in d[\"color\"]], d[\"color\"].keys()
assert not [k for k in (\"radius-control\",\"radius-panel\",\"outline-width\",\"stroke-width\",\"border\") if k in d[\"shape\"]]
assert not [k for k in (\"fs-body\",\"control\",\"pad\",\"gap\",\"space-m\") if k in d[\"size\"]]
assert not [k for k in d[\"css_vars\"] if k in (\"--fg-1\",\"--bg-3\",\"--brand-bg\",\"--bar-alpha\",\"--bg-3-bar\",\"--radius\",\"--pad\",\"--elevation\")]
' && python3 -c 'import json; assert \"themes\" not in json.load(open(\"$TOK\"))' && ! grep -qE -- '--(fg|bg|stroke|brand)-[0-9a-z]' '$SB/tokens.css'"
check "shape: v3 radii + widths" "[ \"$(echo "$show" | shape primary)\" = 8 ] && [ \"$(echo "$show" | shape rounded)\" = 10 ] && [ \"$(echo "$show" | shape border-width-1)\" = 1 ] && [ \"$(echo "$show" | shape focus-width)\" = 1 ] && [ \"$(echo "$show" | shape field-border-width)\" = 1 ]"
check "size: the type scale, controls, bar, icons, panels" "[ \"$(echo "$show" | size font-size-md)\" = 13 ] && [ \"$(echo "$show" | size control-md)\" = 28 ] && [ \"$(echo "$show" | size bar-height)\" = 40 ] && [ \"$(echo "$show" | size icon-lg)\" = 20 ] && [ \"$(echo "$show" | size panel-lg)\" = 560 ] && [ \"$(echo "$show" | size blur-glass)\" = 24 ]"
check "glass, opacity, motion, type styles, bar block in the JSON" "python3 -c '
import json; d=json.load(open(\"$TOK\"))
assert d[\"version\"]==3
assert d[\"color\"][\"glass-base\"].startswith(\"#cc\"), d[\"color\"][\"glass-base\"]   # 0.8 alpha as #AARRGGBB
assert d[\"color\"][\"scrim\"].startswith(\"#a3\"), d[\"color\"][\"scrim\"]           # 0.64
assert d[\"opacity\"][\"opacity-glass\"]==0.8 and d[\"opacity\"][\"opacity-app\"]==0.85
assert d[\"motion\"][\"durFast\"]==150 and d[\"motion\"][\"durBase\"]==200 and d[\"motion\"][\"durSlow\"]==250 and d[\"motion\"][\"durDim\"]==1500
assert d[\"motion\"][\"easing\"][\"slow\"]==\"InOutCubic\"
assert d[\"type\"][\"styles\"][\"body\"][\"size\"]==13 and d[\"type\"][\"styles\"][\"h1\"][\"weight\"]==600 and d[\"type\"][\"styles\"][\"mono\"][\"family\"]==\"mono\"
assert d[\"type\"][\"sans\"][0]==\"Geist\"
assert d[\"bar\"]=={\"icon_size\":\"normal\",\"size\":\"normal\",\"height\":40,\"module\":32,\"icon\":20,\"padding\":4}, d[\"bar\"]
assert d[\"shadow\"][\"shadow-float\"][\"y\"]==2 and d[\"gradient\"][\"gradient-ember\"][\"css\"].startswith(\"linear-gradient(160deg\")
assert d[\"scheme\"][\"slug\"]==\"ewe-dark\" and d[\"scheme\"][\"builtin\"] and d[\"scheme\"][\"palette\"][\"base00\"]==\"#0b0a08\"
assert d[\"adjusted\"]==[], d[\"adjusted\"]
assert d[\"input\"][\"variant\"]==\"dark\"
'"
check "the CSS carries the type-style classes and the font stacks" "grep -q '^\.body { font-family: var(--font-sans); font-size: 13px; line-height: 18px; font-weight: 400; }' '$SB/tokens.css' && grep -q '^\.overline .*letter-spacing: 0.06em' '$SB/tokens.css' && grep -q -- '--font-sans: \"Geist\", \"Noto Sans Georgian\"' '$SB/tokens.css'"
check "the CSS still says --accent: var(--accent-default)" "grep -q -- '--accent: var(--accent-default);' '$SB/tokens.css' && grep -q -- '--accent-default: #eeb407;' '$SB/tokens.css'"

# 2. the built-in schemes ---------------------------------------------------
check "built-ins are the shipped asset files, byte for byte" "python3 -c '
import json,sys
sys.argv=[\"x\"]; src=open(\"bin/ewe-theme\").read()
ns={\"__file__\": \"bin/ewe-theme\"}; exec(src.split(\"# ═══ the accent ramp\")[0], ns)
for slug in (\"ewe-dark\",\"ewe-light\"):
    a=json.load(open(\"design/system/assets/Schemes/%s.json\"%slug)); b=ns[\"BUILTIN_BY_SLUG\"][slug]
    for k in a: assert a[k]==b[k], (slug,k,a[k],b[k])
'"
check "built-ins are data only: palette, accent, variant, semantic — no overrides" "python3 -c '
import json,sys
sys.argv=[\"x\"]; src=open(\"bin/ewe-theme\").read()
ns={\"__file__\": \"bin/ewe-theme\"}; exec(src.split(\"# ═══ one black, one white\")[0], ns)
for b in ns[\"BUILTIN_SCHEMES\"]:
    assert \"overrides\" not in b, b[\"slug\"]
    assert set(b) <= {\"slug\",\"name\",\"author\",\"variant\",\"builtin\",\"accent\",\"semantic\",\"palette\"}, set(b)
'"
# one black, one white: every colour the default builds emit (CSS + JSON, dark
# and light) is a palette entry, a ramp step, a neutral or a derived role /
# gradient stop, and none lies outside black (#020202) .. neutral-0 (#fefdfc)
$T build --json "$SB/one-dark.json" --css "$SB/one-dark.css" --scheme ewe-dark >/dev/null
$T build --json /dev/null --css "$SB/one-light.css" --scheme ewe-light >/dev/null
cp "$CONF" "$SB/conf.bak" 2>/dev/null || true
printf 'schema = 1\n[desktop.theme]\nscheme = "ewe-light"\n' > "$CONF"
$T build --json "$SB/one-light.json" --css /dev/null >/dev/null
if [ -f "$SB/conf.bak" ]; then cp "$SB/conf.bak" "$CONF"; else rm -f "$CONF"; fi
check "one black, one white: no #ffffff / #000000 and no colour outside the derived set in the emitted CSS/JSON" "python3 - '$SB' <<'PY'
import json, re, sys
sb = sys.argv[1]
def okL(h):
    def lin(x):
        x /= 255; return x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4
    r, g, b = (lin(int(h[i:i + 2], 16)) for i in (1, 3, 5))
    l = (0.4122214708*r + 0.5363325363*g + 0.0514459929*b) ** (1/3)
    m = (0.2119034982*r + 0.6806995451*g + 0.1073969566*b) ** (1/3)
    s = (0.0883024619*r + 0.2817188376*g + 0.6299787005*b) ** (1/3)
    return 100 * (0.2104542553*l + 0.7936177850*m - 0.0040720468*s)
def colours(text):
    out = set()
    for h in re.findall(r'#([0-9a-fA-F]{8}|[0-9a-fA-F]{6})\\b', text):
        out.add('#' + h[-6:].lower())
    for r, g, b in re.findall(r'rgba?\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*,\\s*(\\d+)', text):
        out.add('#%02x%02x%02x' % (int(r), int(g), int(b)))
    return out
for v in ('dark', 'light'):
    d = json.load(open('%s/one-%s.json' % (sb, v)))
    allowed = set(d['scheme']['palette'].values()) | set(d['brand'].values()) | set(d['grey'].values())
    allowed |= {c[-6:] and '#' + c[-6:] for c in d['color'].values() if c.startswith('#')}
    for g in d['gradient'].values():
        allowed |= {s[0] for s in g['stops']}
    # the Accent picker's presets are foundations too (values to pick, not roles)
    allowed |= {p['hex'] for p in d.get('accent_presets', [])} | {p['ink'] for p in d.get('accent_presets', [])}
    for f in ('one-%s.css' % v, 'one-%s.json' % v):
        text = open('%s/%s' % (sb, f)).read()
        text = re.sub(r'/\\*.*?\\*/', '', text, flags=re.S)     # the header's example accent
        found = colours(text)
        assert '#ffffff' not in found and '#000000' not in found, (f, 'a second white or black')
        stray = sorted(c for c in found if c not in allowed)
        assert not stray, (f, 'colours from nowhere', stray)
        out = sorted(c for c in found if not okL('#020202') - 1e-6 <= okL(c) <= okL('#fefdfc') + 1e-6)
        assert not out, (f, 'outside black .. neutral-0', out)
PY"
check "accent presets: the Accent picker's nine, ewellow first, each with its ink" "python3 -c '
import json; d=json.load(open(\"$SB/one-dark.json\")); p=d[\"accent_presets\"]
assert [x[\"name\"] for x in p]==[\"Ewellow\",\"Amber\",\"Coral\",\"Rose\",\"Iris\",\"Sky\",\"Teal\",\"Moss\",\"Stone\"], p
assert p[0][\"hex\"]==\"#eeb407\" and all(x[\"ink\"] in (\"#020202\",\"#fefdfc\") for x in p)
'"
check "accent presets: show carries the same list for the apps' pickers" "$T show | python3 -c '
import json,sys; d=json.load(sys.stdin); t=json.load(open(\"$SB/one-dark.json\"))
assert d[\"accent_presets\"]==t[\"accent_presets\"], d.get(\"accent_presets\")
'"
lst="$($T scheme list)"
check "list: both built-ins first, marked builtin, ewe-dark current" "echo '$lst' | python3 -c 'import json,sys; d=json.load(sys.stdin); s=d[\"schemes\"]; assert [x[\"slug\"] for x in s[:2]]==[\"ewe-dark\",\"ewe-light\"]; assert all(x[\"builtin\"] for x in s[:2]); assert s[0][\"current\"] and not s[1][\"current\"]; assert d[\"current\"]==\"ewe-dark\"'"
r="$($T scheme --no-hooks set accent '#ff0000' || true)"
check "set on a built-in is refused" "echo '$r' | grep -q '\"builtin\"' && ! grep -q 'ff0000' '$CONF' 2>/dev/null"
r="$($T scheme --no-hooks remove ewe-light || true)"
check "remove on a built-in is refused" "echo '$r' | grep -q '\"builtin\"'"
r="$($T scheme --no-hooks set overrides.accent-text '#ff0000' --slug ewe-light || true)"
check "set overrides.<role> on a built-in is refused too" "echo '$r' | grep -q '\"builtin\"'"
$T scheme export ewe-light > "$SB/ewe-light.yaml"
check "export of a built-in is the asset YAML shape (builtin, semantic, no overrides)" "grep -q '^builtin: true' '$SB/ewe-light.yaml' && grep -q '^semantic: true' '$SB/ewe-light.yaml' && ! grep -q '^overrides:' '$SB/ewe-light.yaml' && grep -q '^slug: \"ewe-light\"' '$SB/ewe-light.yaml'"
r="$($T scheme --no-hooks import "$SB/ewe-light.yaml" || true)"
check "importing it back under the built-in slug is refused" "echo '$r' | grep -q '\"builtin\"'"
r="$($T scheme --no-hooks import "$SB/ewe-light.yaml" --slug my-light)"
rj() { python3 -c 'import json,sys; d=json.load(sys.stdin); assert not d["scheme"].get("builtin") or d["scheme"]["slug"]=="ewe-light"; assert not d["scheme"].get("overrides"); print(json.dumps(d["roles"], sort_keys=True))'; }
mine="$($T scheme show my-light | rj)"; theirs="$($T scheme show ewe-light | rj)"
check "…but works under another slug, not builtin, no overrides, and derives the same roles" "echo '$r' | grep -q '\"slug\": \"my-light\"' && [ -n '$mine' ] && [ '$mine' = '$theirs' ]"
r="$($T scheme --no-hooks duplicate ewe-dark --name "My dark")"
check "duplicate a built-in: a user copy with the accent it wore" "echo '$r' | grep -q '\"slug\": \"my-dark\"' && $T scheme show my-dark | python3 -c 'import json,sys; d=json.load(sys.stdin)[\"scheme\"]; assert not d.get(\"builtin\") and d[\"accent\"]==\"#eeb407\" and d[\"palette\"][\"base00\"]==\"#0b0a08\"'"
$T scheme --no-hooks set accent '#7e9cd8' --slug my-dark >/dev/null
check "the copy can be changed (set accent)" "$T scheme show my-dark | grep -q '\"accent\": \"#7e9cd8\"'"
show="$($T scheme show ewe-light)"
check "show ewe-light: roles, and nothing adjusted (overlay stays neutral-0: no room above it)" "echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"roles\"][\"surface-base\"]==\"#f4f2ee\" and d[\"roles\"][\"text-primary\"]==\"#0b0a08\" and d[\"roles\"][\"surface-overlay\"]==\"#fefdfc\"; assert d[\"adjusted\"]==[], d[\"adjusted\"]'"
$T scheme --no-hooks apply ewe-light >/dev/null
show="$($T show)"
check "apply ewe-light: variant light, light roles, dark accent text, on-accent black" "[ \"$(echo "$show" | inp variant)\" = light ] && [ \"$(echo "$show" | role surface-base)\" = '#f4f2ee' ] && [ \"$(echo "$show" | role accent-text)\" = '#805708' ] && [ \"$(echo "$show" | role on-accent)\" = '#020202' ] && [ \"$(echo "$show" | role glass-accent)\" = '#5a3b09' ]"

# 3. pre-v3 conf values keep working ----------------------------------------
cat > "$CONF" <<'C'
schema = 1
[desktop.theme]
scheme = "accent"
accent = "#1b559c"
corner = "round"
stroke = "none"
[desktop.bar]
icon_size = "large"
C
show="$($T show)"
check "scheme = accent reads as ewe-dark wearing the person's accent" "[ \"$(echo "$show" | inp scheme)\" = accent ] && [ \"$(echo "$show" | inp scheme_slug)\" = ewe-dark ] && [ \"$(echo "$show" | role accent)\" = '#1b559c' ] && [ \"$(echo "$show" | role ewellow)\" = '#eeb407' ] && [ \"$(echo "$show" | role ewellow-500)\" = '#1b559c' ]"
check "a dark blue accent: the ramp, accent-text and focus-ring are blue; on-accent flips to neutral-0 (the one white)" "[ \"$(echo "$show" | role on-accent)\" = '#fefdfc' ] && python3 -c \"
import colorsys
for h in ('$(echo "$show" | role accent-text)', '$(echo "$show" | role ewellow-900)', '$(echo "$show" | role focus-ring)'):
    r,g,b=(int(h.lstrip('#')[i:i+2],16)/255 for i in (0,2,4)); hh,s,v=colorsys.rgb_to_hsv(r,g,b); assert 0.5<hh<0.7 and s>0.15, (h,hh,s)\""
$T build --json "$SB/blue.json" --css /dev/null >/dev/null
check "gradients follow the accent: ewellow stops from the blue ramp, glow in the accent, night = raised -> base" "python3 -c '
import json, colorsys; d=json.load(open(\"$SB/blue.json\")); g=d[\"gradient\"]; c=d[\"color\"]
for h in (g[\"gradient-ewellow\"][\"stops\"][0][0], g[\"gradient-ewellow\"][\"stops\"][1][0]):
    r,gg,b=(int(h.lstrip(\"#\")[i:i+2],16)/255 for i in (0,2,4)); hh,sat,v=colorsys.rgb_to_hsv(r,gg,b); assert 0.5<hh<0.7, h
assert g[\"gradient-glow\"][\"stops\"][0][0]==\"#1b559c\"
assert [s[0] for s in g[\"gradient-night\"][\"stops\"]]==[c[\"surface-raised\"],c[\"surface-base\"]]
assert d[\"shadow\"][\"shadow-float\"][\"color\"].endswith(\"020202\")
'"
check "corner = round maps to large (6/8/12/16)" "[ \"$(echo "$show" | inp corner)\" = large ] && [ \"$(echo "$show" | shape slight)\" = 6 ] && [ \"$(echo "$show" | shape primary)\" = 12 ] && [ \"$(echo "$show" | shape rounded)\" = 16 ]"
check "stroke = none: outlines 0, field outlines stay 1, thick 2" "[ \"$(echo "$show" | shape border-width-1)\" = 0 ] && [ \"$(echo "$show" | shape field-border-width)\" = 1 ] && [ \"$(echo "$show" | shape border-width-2)\" = 2 ]"
check "bar icon_size = large is the large bar: 40 modules, 24 glyphs, 48 tall" "echo '$show' | jq_ 'd[\"bar\"][\"height\"]' | grep -qx 48 && echo '$show' | jq_ 'd[\"bar\"][\"icon\"]' | grep -qx 24"
$T scheme --no-hooks apply accent >/dev/null
check "apply accent writes ewe-dark" "grep -q 'scheme = \"ewe-dark\"' '$CONF'"

# 4. Base16 (Gruvbox dark, real values) ------------------------------------
cat > "$SB/gruvbox.yaml" <<'Y'
system: "base16"
name: "Gruvbox dark, medium"
author: "Dawid Kurek (dawikur@gmail.com), morhetz (https://github.com/morhetz/gruvbox)"
variant: "dark"
palette:
  base00: "#282828" # ----
  base01: "#3c3836"
  base02: "#504945"
  base03: "#665c54"
  base04: "#bdae93"
  base05: "#d5c4a1"
  base06: "#ebdbb2"
  base07: "#fbf1c7"
  base08: "#fb4934"
  base09: "#fe8019"
  base0A: "#fabd2f"
  base0B: "#b8bb26"
  base0C: "#8ec07c"
  base0D: "#83a598"
  base0E: "#d3869b"
  base0F: "#d65d0e"
Y
r="$($T scheme --no-hooks import "$SB/gruvbox.yaml" --apply)"
check "import base16 + apply" "echo '$r' | grep -q '\"applied\": true' && grep -q 'scheme = \"gruvbox-dark-medium\"' '$CONF'"
show="$($T show)"
check "surfaces: base = base00, raised = base01, hover = base02, overlay between 01 and 02" "[ \"$(echo "$show" | role surface-base)\" = '#282828' ] && [ \"$(echo "$show" | role surface-raised)\" = '#3c3836' ] && [ \"$(echo "$show" | role surface-hover)\" = '#504945' ] && [ $(L "$(echo "$show" | role surface-overlay)") -gt $(L '#3c3836') ] && [ $(L "$(echo "$show" | role surface-overlay)") -lt $(L '#504945') ]"
check "text: secondary = base06, disabled = base03; primary = base05 lifted for 4.5:1 on pressed, muted = base04 lifted for hover, both recorded" "echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); a=[x for x in d[\"adjusted\"] if x[\"role\"]==\"text-primary\"]; assert a and a[0][\"from\"]==\"#d5c4a1\" and \"pressed\" in a[0][\"why\"], d[\"adjusted\"]' && [ $(L "$(echo "$show" | role text-primary)") -gt $(L '#d5c4a1') ] && [ \"$(echo "$show" | role text-secondary)\" = '#ebdbb2' ] && [ \"$(echo "$show" | role text-disabled)\" = '#665c54' ] && [ $(L "$(echo "$show" | role text-muted)") -gt $(L '#bdae93') ] && echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); a=[x for x in d[\"adjusted\"] if x[\"role\"]==\"text-muted\"]; assert a and a[0][\"from\"]==\"#bdae93\", d[\"adjusted\"]'"
check "no accent in the file: base0A is the accent (the guide), ramp anchored on it" "[ \"$(echo "$show" | inp accent)\" = '#fabd2f' ] && [ \"$(echo "$show" | role accent)\" = '#fabd2f' ] && echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"brand\"][\"500\"]==\"#fabd2f\"'"
check "semantic: danger/warning/success/info from base08/09/0B/0D (each verbatim, or lifted and recorded)" "echo '$show' | python3 -c '
import json,sys; d=json.load(sys.stdin); c=d[\"color\"]; adj={a[\"role\"]: a for a in d[\"adjusted\"]}
for role, want in ((\"danger\",\"#fb4934\"),(\"warning\",\"#fe8019\"),(\"success\",\"#b8bb26\"),(\"info\",\"#83a598\")):
    assert c[role]==want or (role in adj and adj[role][\"from\"]==want), (role, c[role], adj.get(role))'"
check "pressed is lighter than hover on a dark scheme; sunken darker than base" "[ $(L "$(echo "$show" | role surface-pressed)") -gt $(L "$(echo "$show" | role surface-hover)") ] && [ $(L "$(echo "$show" | role surface-sunken)") -lt $(L '#282828') ]"
check "guarantee: text-muted reads 4.5:1 on every resting surface" "python3 -c \"
import sys; assert float('$(CR "$(echo "$show" | role text-muted)" "$(echo "$show" | role surface-hover)")') >= 4.5\""
check "input reports scheme + variant + effective accent" "[ \"$(echo "$show" | inp variant)\" = dark ] && [ \"$(echo "$show" | inp scheme_name)\" = 'Gruvbox dark, medium' ]"
check "tokens.json carries the palette for kitty" "$T build --css /dev/null >/dev/null && grep -q '\"base0D\": \"#83a598\"' '$TOK'"
$T scheme --no-hooks set semantic false >/dev/null
check "semantic = false: Ewe's own status colours" "[ \"$($T show | role warning)\" = '#f9a870' ] && [ \"$($T show | role success)\" = '#69d6aa' ]"
$T scheme --no-hooks set semantic true >/dev/null

# 5. overrides: set, export, round-trip, clear ------------------------------
$T scheme --no-hooks set overrides.border-subtle '#ff00ff' >/dev/null
check "set overrides.<role> lands in the roles" "[ \"$($T show | role border-subtle)\" = '#ff00ff' ] && grep -q 'border-subtle = \"#ff00ff\"' '$CONF'"
r="$($T scheme --no-hooks set overrides.not-a-role '#ff00ff' || true)"
check "an unknown role is refused" "echo '$r' | grep -q 'bad-field'"
$T scheme --no-hooks set accent '#fe8019' >/dev/null
$T scheme export > "$SB/exported.yaml"
check "export is base24 YAML with slug, accent, semantic and overrides" "grep -q '^system: \"base24\"' '$SB/exported.yaml' && grep -q '^slug: \"gruvbox-dark-medium\"' '$SB/exported.yaml' && grep -q '^accent: \"#fe8019\"' '$SB/exported.yaml' && grep -q '^semantic: true' '$SB/exported.yaml' && grep -q '^overrides:' '$SB/exported.yaml' && grep -q '^  border-subtle: \"#ff00ff\"' '$SB/exported.yaml' && ! grep -q '^builtin' '$SB/exported.yaml'"
$T scheme --no-hooks import "$SB/exported.yaml" --name "Gruvbox copy" >/dev/null
check "re-import keeps palette, accent and overrides" "$T scheme show gruvbox-copy | python3 -c 'import json,sys; d=json.load(sys.stdin); s=d[\"scheme\"]; assert s[\"palette\"][\"base0F\"]==\"#d65d0e\" and s[\"accent\"]==\"#fe8019\" and s[\"overrides\"]=={\"border-subtle\":\"#ff00ff\"}; assert d[\"roles\"][\"border-subtle\"]==\"#ff00ff\"'"
$T scheme --no-hooks set overrides.border-subtle none >/dev/null
check "clearing an override goes back to the derived value" "[ \"$($T show | role border-subtle)\" = '#504945' ]"
cat > "$SB/ov.yaml" <<'Y'
system: "base24"
name: "Overridden"
variant: "dark"
semantic: false
palette:
  base00: "#101014"
  base01: "#1a1a20"
  base02: "#2a2a32"
  base03: "#50505a"
  base04: "#9a9aa4"
  base05: "#e0e0e6"
  base06: "#c8c8d0"
  base07: "#f4f4f8"
  base08: "#ff6b6b"
  base09: "#ffa94d"
  base0A: "#ffd43b"
  base0B: "#69db7c"
  base0C: "#66d9e8"
  base0D: "#74c0fc"
  base0E: "#da77f2"
  base0F: "#c0a080"
overrides:
  accent-text: "#a0c8ff"
  surface-overlay: "#33333c"
Y
$T scheme --no-hooks import "$SB/ov.yaml" >/dev/null
check "import reads semantic + overrides from the file" "$T scheme show overridden | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"scheme\"][\"semantic\"] is False and d[\"scheme\"][\"overrides\"][\"surface-overlay\"]==\"#33333c\"; assert d[\"roles\"][\"accent-text\"]==\"#a0c8ff\" and d[\"roles\"][\"surface-overlay\"]==\"#33333c\" and d[\"roles\"][\"warning\"]==\"#f9a870\"'"

# 6. a LIGHT scheme (Solarized light, real values) -------------------------
cat > "$SB/sol.yaml" <<'Y'
system: "base16"
name: "Solarized Light"
variant: "light"
palette:
  base00: "#fdf6e3"
  base01: "#eee8d5"
  base02: "#93a1a1"
  base03: "#839496"
  base04: "#657b83"
  base05: "#586e75"
  base06: "#073642"
  base07: "#002b36"
  base08: "#dc322f"
  base09: "#cb4b16"
  base0A: "#b58900"
  base0B: "#859900"
  base0C: "#2aa198"
  base0D: "#268bd2"
  base0E: "#6c71c4"
  base0F: "#d33682"
Y
$T scheme --no-hooks import "$SB/sol.yaml" --apply >/dev/null
show="$($T show)"
check "light: variant light, base = base00, raised = base01, text-primary = base05 or darker (recorded)" "[ \"$(echo "$show" | inp variant)\" = light ] && [ \"$(echo "$show" | role surface-base)\" = '#fdf6e3' ] && [ \"$(echo "$show" | role surface-raised)\" = '#eee8d5' ] && [ $(L "$(echo "$show" | role text-primary)") -le $(L '#586e75') ]"
check "light: hover DARKENS, text is ink on paper (4.5:1 on hover)" "[ $(L "$(echo "$show" | role surface-hover)") -lt $(L "$(echo "$show" | role surface-raised)") ] && python3 -c \"assert float('$(CR "$(echo "$show" | role text-primary)" "$(echo "$show" | role surface-hover)")') >= 4.5\""
check "light: a Base16-convention palette (base07 = darkest ink) still gets a light overlay and selected" "[ $(L "$(echo "$show" | role surface-overlay)") -ge $(L '#fdf6e3') ] && [ \"$(echo "$show" | role surface-selected)\" = \"$(echo "$show" | role surface-overlay)\" ]"
check "light: every text role reads 4.5:1 on hover (the guarantees did their job, and said so)" "python3 -c \"assert float('$(CR "$(echo "$show" | role text-muted)" "$(echo "$show" | role surface-hover)")') >= 4.5 and float('$(CR "$(echo "$show" | role accent-text)" "$(echo "$show" | role surface-hover)")') >= 4.5\" && echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); assert any(a[\"role\"]==\"text-primary\" and \"could not\" not in a[\"why\"] for a in d[\"adjusted\"]), d[\"adjusted\"]'"
check "light: on-accent is picked for the fill" "[ -n \"$(echo "$show" | role on-accent)\" ]"

# 6b. a FLAT light scheme (surfaces two L* apart) still has visible layer steps
cat > "$SB/flat.yaml" <<'Y'
system: "base16"
name: "Flat light"
variant: "light"
palette:
  base00: "#ffffff"
  base01: "#fdfdfd"
  base02: "#fafafa"
  base03: "#d0d0d0"
  base04: "#7a7a7a"
  base05: "#3a3a3a"
  base06: "#202020"
  base07: "#ffffff"
  base08: "#d02020"
  base09: "#d07020"
  base0A: "#c0a000"
  base0B: "#308030"
  base0C: "#208090"
  base0D: "#2060c0"
  base0E: "#8040a0"
  base0F: "#806040"
Y
$T scheme --no-hooks import "$SB/flat.yaml" --apply >/dev/null
show="$($T show)"
check "flat light: raised, overlay and hover each sit at least 2 L off the surface below; base only clamped" "echo '$show' | python3 -c '
import json,sys,math
d=json.load(sys.stdin); c=d[\"color\"]
def lin(x):
    x/=255; return x/12.92 if x<=0.04045 else ((x+0.055)/1.055)**2.4
def okL(h):
    h=h.lstrip(\"#\"); r,g,b=(lin(int(h[i:i+2],16)) for i in (0,2,4))
    l=(0.4122214708*r+0.5363325363*g+0.0514459929*b)**(1/3); m=(0.2119034982*r+0.6806995451*g+0.1073969566*b)**(1/3); s=(0.0883024619*r+0.2817188376*g+0.6299787005*b)**(1/3)
    return 100*(0.2104542553*l+0.7936177850*m-0.0040720468*s)
assert c[\"surface-base\"]==\"#fefdfc\"          # #ffffff clamps to neutral-0, the one white
for below,role in ((\"surface-base\",\"surface-raised\"),(\"surface-raised\",\"surface-overlay\"),(\"surface-raised\",\"surface-hover\")):
    assert abs(okL(c[role])-okL(c[below]))>=1.9, (role, c[role], below, c[below])
roles=[a[\"role\"] for a in d[\"adjusted\"]]; assert \"surface-raised\" in roles, roles'"
$T scheme --no-hooks import "$SB/gruvbox.yaml" --apply >/dev/null
$T scheme --no-hooks set accent '#fe8019' >/dev/null      # the override the later ewe-conf check expects
show="$($T show)"
check "gruvbox (well spaced) is left alone by the surface step rule" "[ \"$(echo "$show" | role surface-raised)\" = '#3c3836' ] && [ \"$(echo "$show" | role surface-hover)\" = '#504945' ]"

# 6c. the warning-vs-accent rule ---------------------------------------------
$T scheme --no-hooks set accent '#fe8019' >/dev/null
show="$($T show)"
check "an orange accent: warning (base09, the same orange) turns toward red and is recorded" "echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); adj=[a for a in d[\"adjusted\"] if a[\"role\"]==\"warning\"]; assert adj and \"red\" in adj[0][\"why\"], d[\"adjusted\"]; assert d[\"color\"][\"warning\"]!=\"#fe8019\"'"

# 7. Omarchy colors.toml -----------------------------------------------------
mkdir -p "$SB/tokyo-night"; cat > "$SB/tokyo-night/colors.toml" <<'T2'
mode = "dark"
accent = "#7aa2f7"
selection = "#33467c"
muted = "#565f89"
background = "#1a1b26"
dark_background = "#16161e"
darker_background = "#101014"
lighter_background = "#24283b"
foreground = "#a9b1d6"
dark_foreground = "#787c99"
light_foreground = "#c0caf5"
bright_foreground = "#ffffff"
red = "#f7768e"
yellow = "#e0af68"
orange = "#ff9e64"
green = "#9ece6a"
cyan = "#7dcfff"
blue = "#7aa2f7"
magenta = "#bb9af7"
brown = "#c0a36e"
bright_red = "#ff7a93"
bright_yellow = "#ffcf7a"
bright_green = "#b9f27c"
bright_cyan = "#8fd6ff"
bright_blue = "#8fb8ff"
bright_magenta = "#d0aaff"
T2
r="$($T scheme --no-hooks import "$SB/tokyo-night/colors.toml")"
check "omarchy: named after the dir, base11 = darker_background, accent kept" "echo '$r' | grep -q '\"name\": \"tokyo-night\"' && $T scheme show tokyo-night | grep -q '\"base11\": \"#101014\"' && $T scheme show tokyo-night | grep -q '\"accent\": \"#7aa2f7\"'"

# 8. Catppuccin palette.json (the fixture) ----------------------------------
r="$($T scheme --no-hooks import tests/fixtures/catppuccin-palette.json)"
check "catppuccin: mocha, base = base00, crust = base11, accent blue" "echo '$r' | grep -q 'Catppuccin Mocha' && $T scheme show catppuccin-mocha | grep -q '\"base00\": \"#1e1e2e\"' && $T scheme show catppuccin-mocha | grep -q '\"base11\": \"#11111b\"' && $T scheme show catppuccin-mocha | grep -q '\"accent\": \"#89b4fa\"'"
r="$($T scheme --no-hooks import tests/fixtures/catppuccin-palette.json --flavour latte)"
check "catppuccin latte: a light variant" "$T scheme show catppuccin-latte | grep -q '\"variant\": \"light\"'"
r="$($T scheme --no-hooks import tests/fixtures/catppuccin-palette.json --flavour frappe || true)"
check "catppuccin: a missing flavour is one clear error" "echo '$r' | grep -q 'no flavour'"

# 9. Gogh -------------------------------------------------------------------
cat > "$SB/gogh.yml" <<'G'
name: "Aco"
author: "Gogh"
variant: "dark"
color_01: "#3F3F3F"
color_02: "#FF0883"
color_03: "#83FF08"
color_04: "#FF8308"
color_05: "#0883FF"
color_06: "#8308FF"
color_07: "#08FF83"
color_08: "#B6B6B6"
color_09: "#424242"
color_10: "#FF1E8E"
color_11: "#8EFF1E"
color_12: "#FF8E1E"
color_13: "#1E8EFF"
color_14: "#8E1EFF"
color_15: "#1EFF8E"
color_16: "#C0C0C0"
background: "#1F1305"
foreground: "#B4E1FD"
cursor: "#B4E1FD"
G
r="$($T scheme --no-hooks import "$SB/gogh.yml")"
check "gogh: background = base00, red = base08, blue = base0D" "$T scheme show aco | grep -q '\"base00\": \"#1f1305\"' && $T scheme show aco | grep -q '\"base08\": \"#ff0883\"' && $T scheme show aco | grep -q '\"base0D\": \"#0883ff\"'"

# 10. from an image ----------------------------------------------------------
if command -v magick >/dev/null 2>&1; then
  magick -size 120x80 xc:'#1b2230' -fill '#e0803a' -draw 'rectangle 10,10 60,60' -fill '#2f4a7a' -draw 'rectangle 70,20 110,70' "$SB/wall.png"
  r="$($T scheme --no-hooks from-wallpaper --path "$SB/wall.png" --apply)"
  show="$($T show)"
  check "wallpaper: applied, dark surfaces, accent is the saturated colour" "echo '$r' | grep -q '\"applied\": true' && [ $(L "$(echo "$show" | role surface-base)") -lt 25 ] && [ \"$(echo "$show" | inp variant)\" = dark ]"
  acc="$(echo "$show" | role accent)"
  check "wallpaper: accent hue is orange-ish or blue-ish (from the image), not grey" "python3 -c \"
import sys,colorsys; h='$acc'.lstrip('#'); r,g,b=(int(h[i:i+2],16)/255 for i in (0,2,4)); hh,s,v=colorsys.rgb_to_hsv(r,g,b); assert s>0.3, (h,s)\""
  r="$($T scheme --no-hooks from-wallpaper --path "$SB/wall.png" --light --apply)"
  check "wallpaper --light: light surfaces" "[ $(L "$($T show | role surface-base)") -gt 85 ]"
else
  echo "skip: imagemagick not installed (wallpaper checks)"
fi

# 11. list / remove / back to the default ------------------------------------
check "list shows every imported scheme after the built-ins, with a swatch" "$T scheme list | python3 -c 'import json,sys; d=json.load(sys.stdin); s={x[\"slug\"] for x in d[\"schemes\"]}; assert {\"ewe-dark\",\"ewe-light\",\"gruvbox-dark-medium\",\"solarized-light\",\"tokyo-night\",\"catppuccin-mocha\",\"catppuccin-latte\",\"aco\"} <= s, s; assert all(len(x[\"swatch\"])==5 for x in d[\"schemes\"])'"
$T scheme --no-hooks apply aco >/dev/null
$T scheme --no-hooks remove aco >/dev/null
check "remove drops it; removing the current scheme falls back to ewe-dark" "! $T scheme list | grep -q '\"slug\": \"aco\"' && grep -q 'scheme = \"ewe-dark\"' '$CONF'"
$T scheme --no-hooks apply ewe-dark >/dev/null
check "apply ewe-dark restores the default (CSS identical again)" "[ \"$($T show | inp scheme_slug)\" = ewe-dark ] && $T build --json /dev/null --css '$SB/t2.css' >/dev/null && cmp -s design/tokens.css '$SB/t2.css'"
r="$($T scheme --no-hooks apply nothing-here || true)"
check "apply an unknown slug is a clear error" "echo '$r' | grep -q 'no-scheme'"

# 12. look presets + accessibility modes -------------------------------------
cat > "$CONF" <<'C'
schema = 1
[desktop.theme]
corner = "small"
density = "roomy"
stroke = "thick"
bar_opacity = 80
[desktop.bar]
size = "large"
C
show="$($T show)"
check "corner small / density roomy / stroke thick" "[ \"$(echo "$show" | shape primary)\" = 4 ] && [ \"$(echo "$show" | shape rounded)\" = 6 ] && [ \"$(echo "$show" | size control-md)\" = 32 ] && [ \"$(echo "$show" | size control-lg)\" = 40 ] && [ \"$(echo "$show" | shape border-width-1)\" = 2 ] && [ \"$(echo "$show" | shape border-width-2)\" = 3 ] && [ \"$(echo "$show" | shape focus-width)\" = 1 ] && [ \"$(echo "$show" | shape field-border-width)\" = 2 ]"
check "presets never touch colours" "[ \"$(echo "$show" | role surface-raised)\" = '#151411' ]"
check "the v3 bar size = large still reads as icon_size large: 48 / 40 / 24, density ignored" "echo '$show' | jq_ 'd[\"bar\"]' | grep -q \"'height': 48, 'module': 40, 'icon': 24\""
check "Glass at 80: glass roles carry the alpha, blur on, bar_alpha 0.8" "echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"surface\"][\"bar_alpha\"]==0.8 and d[\"surface\"][\"blur\"] and d[\"surface\"][\"glass\"]; assert d[\"alpha\"][\"glass-base\"]==0.8 and d[\"alpha\"][\"glass-border\"]==0.1 and d[\"alpha\"][\"glass-pressed\"]==0.14; assert d[\"color\"][\"glass-border\"]==\"#fefdfc\"; assert d[\"css_vars\"][\"--glass-base\"]==\"rgba(11, 10, 8, 0.8)\"'"
# the 0.12.8 `surface = "glass"` leftover must not turn an explicit 100 back
# into the preset (2026-09-20: solid was unreachable on an upgraded box)
cat > "$CONF" <<'C'
schema = 1
[desktop.theme]
surface = "glass"
bar_opacity = 100
C
check "surface=glass + bar_opacity=100 stays solid" "$T show | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"surface\"][\"bar_alpha\"]==1.0 and not d[\"surface\"][\"glass\"]'"
cat > "$CONF" <<'C'
schema = 1
[desktop.theme]
surface = "glass"
C
check "surface=glass with no bar_opacity still reads as the Glass preset" "$T show | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"surface\"][\"bar_alpha\"]==0.8 and d[\"surface\"][\"glass\"]'"
cat > "$CONF" <<'C'
schema = 1
[desktop.theme]
bar_opacity = 80
corner = "none"
[desktop.accessibility]
increase_contrast = true
C
show="$($T show)"
check "increase contrast: border-subtle = border-strong, text-muted = text-secondary, hover = pressed, focus 2px, glass solid" "[ \"$(echo "$show" | role border-subtle)\" = \"$(echo "$show" | role border-strong)\" ] && [ \"$(echo "$show" | role text-muted)\" = \"$(echo "$show" | role text-secondary)\" ] && [ \"$(echo "$show" | role surface-hover)\" = \"$(echo "$show" | role surface-pressed)\" ] && [ \"$(echo "$show" | shape focus-width)\" = 2 ] && [ \"$(echo "$show" | shape field-border-width)\" = 2 ] && [ \"$(echo "$show" | role glass-border)\" = \"$(echo "$show" | role border-subtle)\" ] && echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"surface\"][\"bar_alpha\"]==1.0 and not d[\"surface\"][\"blur\"] and \"glass-base\" not in d[\"alpha\"]'"
check "corner none: every radius 0, pills square" "[ \"$(echo "$show" | shape primary)\" = 0 ] && [ \"$(echo "$show" | shape fully-rounded)\" = 0 ]"
cat > "$CONF" <<'C'
schema = 1
[desktop.theme]
bar_opacity = 60
app_blur = true
window_transparency = true
[desktop.accessibility]
reduce_transparency = true
reduce_motion = true
text_scale = 130
[desktop.animations]
speed = 2
C
show="$($T show)"
check "reduce transparency: bar solid, no blur, app blur and window transparency off" "echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); s=d[\"surface\"]; assert s[\"bar_alpha\"]==1.0 and not s[\"blur\"] and not s[\"app_blur\"] and s[\"app_alpha\"]==1.0 and s[\"inactive_alpha\"]==1.0 and s[\"solid\"]; assert d[\"color\"][\"glass-base\"]==d[\"color\"][\"surface-base\"] and d[\"color\"][\"glass-hover\"]==d[\"color\"][\"surface-hover\"]'"
check "reduce motion + speed 2: durations halved, then base/slow become fast fades, no slide" "echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); m=d[\"motion\"]; assert m[\"durFast\"]==75 and m[\"durBase\"]==75 and m[\"durSlow\"]==75 and m[\"durDim\"]==750 and m[\"reduceMotion\"] and m[\"slideOffset\"]==0, m'"
check "text size 130: the type scale grows, styles follow, the bar icons go one step up (normal → large, 48)" "[ \"$(echo "$show" | size font-size-md)\" = 17 ] && [ \"$(echo "$show" | size line-height-md)\" = 23 ] && echo '$show' | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"type\"][\"styles\"][\"body\"][\"size\"]==17 and d[\"type\"][\"scale\"]==130; assert d[\"bar\"][\"height\"]==48 and d[\"bar\"][\"icon_size\"]==\"large\"'"
check "text size 130: controls grow with the type (whole px), icons, spacing, panels and dock cells stay" "echo '$show' | python3 -c '
import json,sys; d=json.load(sys.stdin); z=d[\"size\"]
assert (z[\"control-sm\"],z[\"control-md\"],z[\"control-lg\"],z[\"control-xl\"],z[\"control-2xl\"])==(31,36,42,52,62), z
assert all(isinstance(z[k],int) for k in z if k.startswith(\"control-\"))
assert z[\"line-height-xs\"]==18                     # the badge: line-height-xs + 2 x border-width-1
assert (z[\"icon-lg\"],z[\"space-s\"],z[\"panel-md\"])==(20,8,400), z
assert d[\"dock\"][\"cell\"]=={\"small\":40,\"medium\":48,\"large\":64}, d[\"dock\"]
assert d[\"css_vars\"][\"--control-md\"]==\"36px\" and d[\"css_vars\"][\"--line-height-xs\"]==\"18px\"
'"
cat > "$CONF" <<'C'
schema = 1
[desktop.theme]
density = "roomy"
[desktop.accessibility]
text_scale = 115
C
show="$($T show)"
base_ctrl="$($T --conf /dev/null show | python3 -c 'import json,sys; z=json.load(sys.stdin)["size"]; print(z["control-sm"],z["control-md"],z["control-lg"],z["control-xl"],z["control-2xl"])')"
check "text size 115 on roomy: the preset's heights, then scaled and rounded (32→37, 40→46); 100 leaves them alone" "echo '$show' | python3 -c '
import json,sys; z=json.load(sys.stdin)[\"size\"]
assert (z[\"control-sm\"],z[\"control-md\"],z[\"control-lg\"],z[\"control-xl\"],z[\"control-2xl\"])==(28,37,46,46,55), z
assert z[\"font-size-md\"]==15 and z[\"line-height-xs\"]==16
' && [ \"$base_ctrl\" = '24 28 32 40 48' ]"
cat > "$CONF" <<'C'
schema = 1
[desktop.animations]
speed = 0
C
check "speed 0: every duration 0" "$T show | python3 -c 'import json,sys; m=json.load(sys.stdin)[\"motion\"]; assert m[\"durFast\"]==0 and m[\"durDim\"]==0'"

# 13. a design-time build for another scheme under a selector ---------------
: > "$CONF"
$T build --json /dev/null --css "$SB/light.css" --scheme ewe-light --selector ':root[data-theme="light"]' >/dev/null
check "--scheme ewe-light --selector: light values under the selector, live JSON untouched" "grep -q '^:root\[data-theme=\"light\"\] {' '$SB/light.css' && grep -q -- '  --surface-base: #f4f2ee;' '$SB/light.css' && grep -q -- '  --accent-text: #805708;' '$SB/light.css' && grep -q 'scheme ewe-light' '$SB/light.css' && ! grep -q '^:root {' '$SB/light.css'"
$T build --json /dev/null --css "$SB/t3.css" >/dev/null
check "the default build is unchanged by that" "cmp -s design/tokens.css '$SB/t3.css'"
r="$($T build --json /dev/null --css "$SB/none.css" --scheme nothing-here || true)"
check "--scheme with an unknown slug is a clear error" "echo '$r' | grep -q 'no-scheme'"

# 14. the fan-out: colorscheme.sh + ewe-conf, side effects shadowed ---------
mkdir -p "$SB/bin"
# helium-browser: colorscheme.sh dresses Helium only while it is installed
for c in gsettings hyprctl pkill dbus-send notify-send qs gio xdg-settings helium-browser; do printf '#!/bin/sh\nexit 0\n' > "$SB/bin/$c"; chmod +x "$SB/bin/$c"; done
# the session environment (0.43 cursor): logged, never the live user manager
for c in systemctl dbus-update-activation-environment; do printf '#!/bin/sh\necho "%s $*" >> "%s/session-env.log"\n' "$c" "$SB" > "$SB/bin/$c"; chmod +x "$SB/bin/$c"; done
export PATH="$SB/bin:$PATH"
$T scheme --no-hooks import "$SB/gruvbox.yaml" >/dev/null
$T scheme --no-hooks set accent '#fe8019' --slug gruvbox-dark-medium >/dev/null
$T scheme --no-hooks import "$SB/sol.yaml" >/dev/null
$T scheme --no-hooks apply gruvbox-dark-medium >/dev/null
$T build --css /dev/null >/dev/null
acc="$($T show | inp accent | tr -d '#')"
sh dotfiles/quickshell/scripts/colorscheme.sh dark "$acc" >/dev/null 2>&1 || true
fg1="$($T show | role text-primary | tr -d '#')"
check "qt6ct palette is built from the scheme (WindowText = text-primary, Button = surface-raised, Base = base00)" "grep -q \"active_colors=#ff$fg1, #ff3c3836, \" '$SB/cfg/qt6ct/colors/ewe-dark.conf' && grep -qi '#ff282828' '$SB/cfg/qt6ct/colors/ewe-dark.conf'"
check "kitty gets the sixteen ANSI colours from the scheme" "grep -q '^color0  #282828' '$SB/cfg/kitty/flock.conf' && grep -q '^color1  #fb4934' '$SB/cfg/kitty/flock.conf' && grep -q '^color15 #fbf1c7' '$SB/cfg/kitty/flock.conf'"
check "kdeglobals windows are the scheme's surfaces" "grep -q '^BackgroundNormal=60,56,54' '$SB/cfg/kdeglobals'"
check "dark scheme keeps prefer-dark + adw-gtk3-dark" "grep -q 'gtk-application-prefer-dark-theme=1' '$SB/cfg/gtk-3.0/settings.ini' && grep -q 'gtk-theme-name=adw-gtk3-dark' '$SB/cfg/gtk-3.0/settings.ini'"
$T scheme --no-hooks apply solarized-light >/dev/null
$T build --css /dev/null >/dev/null
sh dotfiles/quickshell/scripts/colorscheme.sh dark "$($T show | inp accent | tr -d '#')" >/dev/null 2>&1 || true
check "light scheme flips GTK to light + light icons + its own ANSI" "grep -q 'gtk-application-prefer-dark-theme=0' '$SB/cfg/gtk-3.0/settings.ini' && grep -q 'gtk-theme-name=adw-gtk3$' '$SB/cfg/gtk-3.0/settings.ini' && grep -q '^color0  #fdf6e3' '$SB/cfg/kitty/flock.conf'"
# light mode (owner, 2026-10-14): the built-in Ewe Light reaches every app,
# not only GTK: Zed says light with the scheme's own hues, and nothing keeps
# a dark-only grey (zathura's status line, Zed's placeholders) or Helium's
# dark frame
$T scheme --no-hooks apply ewe-light >/dev/null
$T build --css /dev/null >/dev/null
sh dotfiles/quickshell/scripts/colorscheme.sh dark eeb407 >/dev/null 2>&1 || true
ZJ="$SB/cfg/zed/themes/ewe.json"
check "ewe-light: Zed is a light theme with the scheme's syntax hues" "python3 -c 'import json,sys; t=json.load(open(sys.argv[1]))[\"themes\"][0]; st=t[\"style\"]; assert t[\"appearance\"]==\"light\" and st[\"syntax\"][\"keyword\"][\"color\"]==\"#814a8d\" and st[\"syntax\"][\"string\"][\"color\"]==\"#047554\"' '$ZJ' && ! grep -qi '636366\\|fb4934\\|fabd2f' '$ZJ'"
check "ewe-light: zathura's status line is no dark-only grey; Helium's frame is light" "! grep -q aeaeb2 '$SB/cfg/zathura/flock-colors' && python3 -c 'import json,sys; c=json.load(open(sys.argv[1]))[\"theme\"][\"colors\"]; assert min(c[\"frame\"])>200 and max(c[\"tab_text\"])<80' '$SB/state/ewe/helium/theme/manifest.json'"
check "ewe-light: GTK light, light icons, prefer-light" "grep -q 'gtk-application-prefer-dark-theme=0' '$SB/cfg/gtk-3.0/settings.ini' && grep -qE 'gtk-icon-theme-name=(Ewe-[0-9a-f]{8}|Papirus-Light)$' '$SB/cfg/gtk-3.0/settings.ini'"
$T scheme --no-hooks apply ewe-dark >/dev/null
$T build --css /dev/null >/dev/null
sh dotfiles/quickshell/scripts/colorscheme.sh dark eeb407 >/dev/null 2>&1 || true
check "ewe-dark: kitty wears Ewe Dark's palette, GTK dark again" "grep -q '^color0  #0b0a08' '$SB/cfg/kitty/flock.conf' && grep -q 'gtk-application-prefer-dark-theme=1' '$SB/cfg/gtk-3.0/settings.ini'"
check "ewe-dark: Zed is dark again and its code wears the scheme (keyword = base0E, string = base0B); Helium's frame is dark" "python3 -c 'import json,sys; t=json.load(open(sys.argv[1]))[\"themes\"][0]; s=t[\"style\"][\"syntax\"]; assert t[\"appearance\"]==\"dark\" and s[\"keyword\"][\"color\"]==\"#e0a4ee\" and s[\"string\"][\"color\"]==\"#69d6aa\"' '$SB/cfg/zed/themes/ewe.json' && python3 -c 'import json,sys; c=json.load(open(sys.argv[1]))[\"theme\"][\"colors\"]; assert max(c[\"frame\"])<60' '$SB/state/ewe/helium/theme/manifest.json'"
# no colour of our own (owner, 2026-12-31: "we shouldn't be creating new
# colors"): every hex in Zed's theme and kitty's flock.conf, opacity aside, is
# one of the scheme's — a palette slot or a token. And the accent is the
# token file's, whatever the caller believes it is.
ours() { python3 - "$TOK" "$SB/cfg/zed/themes/ewe.json" "$SB/cfg/kitty/flock.conf" <<'PY'
import json, re, sys
tok = json.load(open(sys.argv[1]))
known = {h.lower()[-6:] for h in re.findall(r'"#([0-9a-fA-F]{6,8})"', json.dumps(tok))}
bad = {}
for f in sys.argv[2:]:
    text = "\n".join(l for l in open(f) if not l.startswith("#"))
    for h in re.findall(r'#([0-9a-fA-F]{8}|[0-9a-fA-F]{6})\b', text):
        if h[:6].lower() not in known: bad.setdefault(f.rsplit("/", 1)[1], set()).add(h)
if bad: print("not in the scheme:", bad)
sys.exit(bool(bad))
PY
}
for s in gruvbox-dark-medium solarized-light ewe-light ewe-dark; do
    $T scheme --no-hooks apply "$s" >/dev/null; $T build --css /dev/null >/dev/null
    sh dotfiles/quickshell/scripts/colorscheme.sh dark 62a8f5 >/dev/null 2>&1 || true
    check "$s: Zed and kitty use no colour outside the scheme" ours
    check "$s: a stale accent from the caller is ignored, the scheme's is worn" "! grep -qi 62a8f5 '$SB/cfg/kitty/flock.conf' '$SB/cfg/zed/themes/ewe.json' '$SB/cfg/kdeglobals' && grep -qi \"^cursor  *\$($T show | inp accent)\" '$SB/cfg/kitty/flock.conf'"
    check "$s: Zed's terminal and kitty show the same sixteen colours" "python3 -c '
import json,re,sys
st=json.load(open(sys.argv[1]))[\"themes\"][0][\"style\"]; k=dict(re.findall(r\"(?m)^(color[0-9]+) +(#[0-9a-f]+)\", open(sys.argv[2]).read().lower()))
for i,n in enumerate(\"black red green yellow blue magenta cyan white\".split()):
    assert st[\"terminal.ansi.\"+n].lower()==k[\"color%d\"%i] and st[\"terminal.ansi.bright_\"+n].lower()==k[\"color%d\"%(i+8)], n' '$SB/cfg/zed/themes/ewe.json' '$SB/cfg/kitty/flock.conf'"
done
check "kitty.conf's fallbacks are Ewe Dark's own values" "python3 -c '
import re,sys
rd=lambda f: dict(re.findall(r\"(?m)^([a-z_0-9]+) +(#[0-9a-fA-F]{6})\", open(f).read()))
a,b=rd(sys.argv[1]),rd(sys.argv[2]); bad={k:(v,b.get(k)) for k,v in a.items() if v.lower()!=b.get(k,\"\").lower()}
assert len(a)>20 and not bad, bad' dotfiles/kitty/kitty.conf '$SB/cfg/kitty/flock.conf'"
check "the prompt names the terminal's colours, no hex of its own" "! grep -qE '#[0-9a-fA-F]{6}' dotfiles/oh-my-posh/flock.omp.json"
# ewe-conf: the border follows the scheme's accent, user-theme.json carries the choice
bin/ewe-conf set --no-hooks desktop.theme.scheme '"gruvbox-dark-medium"' >/dev/null
check "ewe-conf: user-theme.json says scheme, window border = the scheme accent" "grep -q '\"scheme\": \"gruvbox-dark-medium\"' '$SB/cfg/quickshell/user-theme.json' && grep -q 'active_border = \"rgba(fe8019ff)\"' '$SB/cfg/hypr/generated/user.lua'"
bin/ewe-conf set --no-hooks desktop.theme.scheme '"ewe-dark"' >/dev/null
check "ewe-conf: back to ewe-dark, border = desktop.theme.accent (ewellow by default)" "grep -q 'active_border = \"rgba(eeb407ff)\"' '$SB/cfg/hypr/generated/user.lua'"
check "ewe-conf get: an unwritten v3 key answers its default" "[ \"$(bin/ewe-conf get desktop.theme.corner)\" = medium ] && [ \"$(bin/ewe-conf get desktop.bar.icon_size)\" = normal ] && [ \"$(bin/ewe-conf get desktop.accessibility.text_scale)\" = 100 ] && [ \"$(bin/ewe-conf get desktop.accessibility.reduce_motion)\" = false ]"
r="$(bin/ewe-conf set --no-hooks desktop.theme.corner '"blob"' 2>&1 || true)"
check "ewe-conf set: an unknown corner is refused, nothing written" "echo '$r' | grep -q 'bad-value' && ! grep -q 'blob' '$CONF'"
r="$(bin/ewe-conf set --no-hooks desktop.accessibility.text_scale 120 2>&1 || true)"
check "ewe-conf set: text_scale must be 100/115/130" "echo '$r' | grep -q 'bad-value'"
bin/ewe-conf set --no-hooks desktop.animations.detail '{"enabled":false,"global":{"ms":400,"curve":"overshoot"},"anims":{"layers":{"on":true,"ms":300,"curve":"overshoot","style":"popin"}}}' >/dev/null 2>&1
check "no overshoot: a Bouncy animation detail is saved as the default (Snappy) preset, on/off kept" "bin/ewe-conf get desktop.animations.detail | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"enabled\"] is False and d[\"global\"]==({\"ms\":300,\"curve\":\"snap\"}) and d[\"anims\"][\"layers\"][\"curve\"]==\"quick\"; assert \"overshoot\" not in json.dumps(d)'"
bin/ewe-conf set --no-hooks desktop.accessibility.increase_contrast true >/dev/null
check "ewe-conf set accessibility: routed to theme, tokens rebuilt with the remap" "grep -q 'increase_contrast = true' '$CONF' && python3 -c 'import json; d=json.load(open(\"$TOK\")); assert d[\"shape\"][\"focus-width\"]==2 and d[\"accessibility\"][\"increase_contrast\"]'"
bin/ewe-conf set --no-hooks desktop.accessibility.reduce_transparency true >/dev/null
bin/ewe-conf set --no-hooks desktop.theme.bar_opacity 80 >/dev/null
check "ewe-conf: reduce transparency keeps the compositor blur out of user.lua" "! grep -q 'ewe-bar-blur' '$SB/cfg/hypr/generated/user.lua'"
bin/ewe-conf set --no-hooks desktop.accessibility.reduce_transparency false >/dev/null
bin/ewe-conf set --no-hooks desktop.accessibility.increase_contrast false >/dev/null
check "ewe-conf: bar_opacity 80 alone blurs behind every panel of the shell, plugins' too" "grep -q 'ewe-bar-blur.*\^quickshell:\.\*\\$' '$SB/cfg/hypr/generated/user.lua'"
check "ewe-conf: the full-screen covers and the dialogs get no blur, after the rule for all" "grep -A3 'ewe-bar-blur' '$SB/cfg/hypr/generated/user.lua' | grep -q 'ewe-no-layer-blur.*overview.*auth.*blur = false'"
check "ewe-conf: Glass without App blur keeps windows unblurred, and blur shows what is behind (no xray)" "grep -q 'ewe-no-app-blur' '$SB/cfg/hypr/generated/user.lua' && grep -q 'xray = false' '$SB/cfg/hypr/generated/user.lua' && ! grep -q 'xray = true' '$SB/cfg/hypr/generated/user.lua'"
check "Glass at 80: the Glass material stays at opacity-glass, the bar alone takes the slider" "$T show | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"surface\"][\"bar_alpha\"]==0.8 and d[\"alpha\"][\"glass-base\"]==0.8'"
bin/ewe-conf set --no-hooks desktop.theme.bar_opacity 25 >/dev/null
check "Glass at 25: the bar goes to 0.25, the Overview/widget material stays 0.8" "$T show | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"surface\"][\"bar_alpha\"]==0.25 and d[\"alpha\"][\"glass-base\"]==0.8 and d[\"alpha\"][\"glass-raised\"]==0.8'"
bin/ewe-conf set --no-hooks desktop.theme.app_blur true >/dev/null
check "ewe-conf: App blur — windows see-through only where blur runs (EWE_NO_BLUR guard), no no-blur rule" "grep -B1 'active_opacity = 0.85' '$SB/cfg/hypr/generated/user.lua' | grep -q EWE_NO_BLUR && ! grep -q 'ewe-no-app-blur' '$SB/cfg/hypr/generated/user.lua'"
bin/ewe-conf set --no-hooks desktop.theme.app_blur false >/dev/null
bin/ewe-conf set --no-hooks desktop.theme.bar_opacity 80 >/dev/null
bin/ewe-conf set --no-hooks desktop.theme.corner '"round"' >/dev/null
check "ewe-conf: the pre-v3 corner value still passes and reads as large" "[ \"$($T show | inp corner)\" = large ]"

# Zed reads fonts.conf's folders itself and takes no woff2: it needs the TTF
# cuts, and nobody who asks fontconfig may see a second Geist
FC="dotfiles/fontconfig/fonts.conf"; FD="dotfiles/quickshell/fonts/geist-ttf"
check "Zed's fonts: the families settings.json names are there as TTF" "for f in Geist-400 Geist-600 Geist-Italic-400 GeistMono-400 GeistMono-600 GeistMono-Italic-400; do [ -s $FD/\$f.ttf ] || exit 1; done; [ -s $FD/GEIST-LICENSE ] && grep -q '<dir prefix=\"relative\">../quickshell/fonts/geist-ttf</dir>' $FC"
if command -v fc-list >/dev/null; then
    mkdir -p "$SB/fc/quickshell/fonts"; cp -r dotfiles/fontconfig "$SB/fc/"; cp -r dotfiles/quickshell/fonts/geist dotfiles/quickshell/fonts/geist-ttf "$SB/fc/quickshell/fonts/"
    XDG_CONFIG_HOME="$SB/fc" XDG_CACHE_HOME="$SB/fccache" fc-list > "$SB/fc.txt" 2>/dev/null || true
    check "Zed's fonts: fontconfig keeps the one variable Geist" "grep -q 'fc/quickshell/fonts/geist/Geist-Variable' '$SB/fc.txt' && ! grep -q geist-ttf '$SB/fc.txt'"
fi

# 15. the pointer: [desktop.cursor] → colorscheme.sh → every toolkit + the live one
printf '#!/bin/sh\necho "$*" >> "%s/hyprctl.log"\n' "$SB" > "$SB/bin/hyprctl"; chmod +x "$SB/bin/hyprctl"
bin/ewe-conf set --no-hooks desktop.theme.scheme '"ewe-light"' >/dev/null
sh dotfiles/quickshell/scripts/colorscheme.sh dark eeb407 >/dev/null 2>&1 || true
check "cursor auto on a light scheme: the black Mocu at 24, in GTK and ~/.icons/default" "grep -q 'gtk-cursor-theme-name=Mocu-Black-Right' '$SB/cfg/gtk-3.0/settings.ini' && grep -q 'gtk-cursor-theme-size=24' '$SB/cfg/gtk-4.0/settings.ini' && grep -q 'Inherits=Mocu-Black-Right' '$SB/home/.icons/default/index.theme'"
bin/ewe-conf set --no-hooks desktop.cursor.size 48 >/dev/null
bin/ewe-conf set --no-hooks desktop.cursor.color '"white"' >/dev/null
check "ewe-conf: the click effect is on by default, and off reaches user-theme.json" "[ \"\$(bin/ewe-conf get desktop.cursor.click_effect)\" = true ] && bin/ewe-conf set --no-hooks desktop.cursor.click_effect off >/dev/null && grep -q '\"cursorClick\": false' '$SB/cfg/quickshell/user-theme.json' && bin/ewe-conf set --no-hooks desktop.cursor.click_effect true >/dev/null"
check "ewe-conf: cursor size + colour reach user-theme.json" "grep -q '\"cursorSize\": 48' '$SB/cfg/quickshell/user-theme.json' && grep -q '\"cursorColor\": \"white\"' '$SB/cfg/quickshell/user-theme.json'"
rm -f "$SB/hyprctl.log"
HYPRLAND_INSTANCE_SIGNATURE="sig-test" sh dotfiles/quickshell/scripts/colorscheme.sh dark eeb407 >/dev/null 2>&1 || true
check "cursor white/48 wins over the light scheme's black, and moves the live pointer" "grep -q 'gtk-cursor-theme-name=Mocu-White-Right' '$SB/cfg/gtk-3.0/settings.ini' && grep -q 'gtk-cursor-theme-size=48' '$SB/cfg/gtk-3.0/settings.ini' && grep -qx 'setcursor Mocu-White-Right 48' '$SB/hyprctl.log'"
check "apps started later follow it: session env says XCURSOR_THEME=default (~/.icons/default) at size 48" "grep -q 'systemctl --user set-environment XCURSOR_THEME=default XCURSOR_SIZE=48' '$SB/session-env.log' && grep -q 'dbus-update-activation-environment XCURSOR_THEME=default XCURSOR_SIZE=48' '$SB/session-env.log' && grep -q 'Inherits=Mocu-White-Right' '$SB/home/.icons/default/index.theme'"
r="$(bin/ewe-conf set --no-hooks desktop.cursor.size 50 2>&1 || true)"
check "ewe-conf set: a cursor size no theme draws is refused" "echo '$r' | grep -q 'bad-value' && [ \"\$(bin/ewe-conf get desktop.cursor.size)\" = 48 ]"
# ewe's own cursors (the ewe-cursor-theme package): theme × colour, Mocu where they are not installed
export EWE_CURSOR_BASE="$SB/cursors"
cursor_is() { sh dotfiles/quickshell/scripts/colorscheme.sh dark eeb407 >/dev/null 2>&1 || true; grep -qx "gtk-cursor-theme-name=$1" "$SB/cfg/gtk-3.0/settings.ini" && grep -qx "Inherits=$1" "$SB/home/.icons/default/index.theme"; }
check "ewe-conf: the cursor theme is Mocu until somebody picks one" "[ \"\$(bin/ewe-conf get desktop.cursor.theme)\" = mocu ]"
bin/ewe-conf set --no-hooks desktop.cursor.theme '"delta-sight"' >/dev/null
check "a cursor theme from the account that this computer does not have: Mocu stays" "grep -q '\"cursorTheme\": \"delta-sight\"' '$SB/cfg/quickshell/user-theme.json' && cursor_is Mocu-White-Right"
for t in Ewe-White Ewe-Black Ewe-Facet-White Ewe-Facet-Black; do mkdir -p "$SB/cursors/$t/cursors"; : > "$SB/cursors/$t/cursors/left_ptr"; done
check "Delta Sight, white" "cursor_is Ewe-White"
bin/ewe-conf set --no-hooks desktop.cursor.color '"auto"' >/dev/null
check "Delta Sight, auto on a light scheme: the black one" "cursor_is Ewe-Black"
bin/ewe-conf set --no-hooks desktop.cursor.theme '"facet-spine"' >/dev/null
check "Facet Spine, auto on a light scheme: the black one" "cursor_is Ewe-Facet-Black"
bin/ewe-conf set --no-hooks desktop.cursor.color '"white"' >/dev/null
check "Facet Spine, white" "cursor_is Ewe-Facet-White"
line="$(grep -m1 'gtk-cursor-theme-name=' dotfiles/hypr/start-hyprland.sh)"
check "the login script reads ewe's cursor back too" "[ \"\$(_gtkini='$SB/cfg/gtk-3.0/settings.ini'; eval \"\$line\"; echo \"\$_v\")\" = Ewe-Facet-White ]"
r="$(bin/ewe-conf set --no-hooks desktop.cursor.theme '"../evil"' 2>&1 || true)"
check "ewe-conf set: a cursor theme ewe does not know is refused" "echo '$r' | grep -q 'bad-value' && [ \"\$(bin/ewe-conf get desktop.cursor.theme)\" = facet-spine ]"
bin/ewe-conf set --no-hooks desktop.cursor.theme '"mocu"' >/dev/null
check "back to Mocu" "cursor_is Mocu-White-Right"
unset EWE_CURSOR_BASE
r="$(bin/ewe-conf set --no-hooks desktop.game.level '"turbo"' 2>&1 || true)"
check "ewe-conf set: game level must be auto, balanced or ultra; unset it reads auto" "echo '$r' | grep -q 'bad-value' && [ \"\$(bin/ewe-conf get desktop.game.level)\" = auto ] && [ \"\$(bin/ewe-conf get desktop.game.auto)\" = true ]"
check "ewe-conf get: unset display auto, fullscreen true, fps_cap off" "[ \"\$(bin/ewe-conf get desktop.game.display)\" = auto ] && [ \"\$(bin/ewe-conf get desktop.game.fullscreen)\" = true ] && [ \"\$(bin/ewe-conf get desktop.game.fps_cap)\" = off ]"
bin/ewe-conf set --no-hooks desktop.game.level ultra >/dev/null
bin/ewe-conf set --no-hooks desktop.game.display DP-1 >/dev/null
bin/ewe-conf set --no-hooks desktop.game.fullscreen false >/dev/null
bin/ewe-conf set --no-hooks desktop.game.fps_cap 50 >/dev/null
check "ewe-conf set: level ultra, display DP-1, fullscreen false, fps_cap 50 (a number)" "[ \"\$(bin/ewe-conf get desktop.game.level)\" = ultra ] && [ \"\$(bin/ewe-conf get desktop.game.display)\" = DP-1 ] && [ \"\$(bin/ewe-conf get desktop.game.fullscreen)\" = false ] && grep -qx 'fps_cap = 50' '$SB/cfg/ewe/ewe.conf'"
bin/ewe-conf set --no-hooks desktop.game.fps_cap '"AUTO"' >/dev/null
check "ewe-conf set: fps_cap auto (any case) is stored as auto" "[ \"\$(bin/ewe-conf get desktop.game.fps_cap)\" = auto ]"
r1="$(bin/ewe-conf set --no-hooks desktop.game.fps_cap 20 2>&1 || true)"; r2="$(bin/ewe-conf set --no-hooks desktop.game.fps_cap 500 2>&1 || true)"
r3="$(bin/ewe-conf set --no-hooks desktop.game.display '"DP 1; rm"' 2>&1 || true)"; r4="$(bin/ewe-conf set --no-hooks desktop.game.fullscreen maybe 2>&1 || true)"
check "ewe-conf set: fps_cap 20 and 500, a display with a space, fullscreen maybe are refused" "echo '$r1' | grep -q bad-value && echo '$r2' | grep -q bad-value && echo '$r3' | grep -q bad-value && echo '$r4' | grep -q bad-value && [ \"\$(bin/ewe-conf get desktop.game.fps_cap)\" = auto ]"
check "ewe-conf: the game keys reach user-theme.json" "grep -q '\"gameDisplay\": \"DP-1\"' '$SB/cfg/quickshell/user-theme.json' && grep -q '\"gameFpsCap\": \"auto\"' '$SB/cfg/quickshell/user-theme.json'"
# a game setting, hooks on, inside a session: the shell's copy only — no
# theme rebuild, no colorscheme.sh, no Hyprland reload (it would bring back
# the effects game mode turned off, mid-game)
printf '#!/bin/sh\necho "qs $*" >> "%s/qs.log"\n' "$SB" > "$SB/bin/qs"; chmod +x "$SB/bin/qs"
: > "$SB/hyprctl.log"
HYPRLAND_INSTANCE_SIGNATURE="sig-test" bin/ewe-conf set desktop.game.level balanced >/dev/null
check "ewe-conf set desktop.game.* (hooks on): user-theme.json follows, no Hyprland reload" "grep -q '\"gameLevel\": \"balanced\"' '$SB/cfg/quickshell/user-theme.json' && ! grep -q reload '$SB/hyprctl.log' && grep -q 'settings reload' '$SB/qs.log'"
HYPRLAND_INSTANCE_SIGNATURE="sig-test" bin/ewe-conf set desktop.cursor.size 24 >/dev/null
check "…while a theme setting still reloads Hyprland (the shim sees it)" "grep -qx reload '$SB/hyprctl.log'"
: > "$SB/hyprctl.log"
HYPRLAND_INSTANCE_SIGNATURE="sig-test" bin/ewe-conf absorb user-theme "$(python3 -c "import json,sys; d=json.load(open(sys.argv[1])); d['gameLevel']='ultra'; print(json.dumps(d))" "$SB/cfg/quickshell/user-theme.json")" >/dev/null
check "ewe-conf absorb with only gameLevel changed (Settings' level): stored, no Hyprland reload" "[ \"\$(bin/ewe-conf get desktop.game.level)\" = ultra ] && ! grep -q reload '$SB/hyprctl.log'"
HYPRLAND_INSTANCE_SIGNATURE="sig-test" bin/ewe-conf absorb user-theme "$(python3 -c "import json,sys; d=json.load(open(sys.argv[1])); d['gameLevel']='balanced'; d['cursorSize']=36; print(json.dumps(d))" "$SB/cfg/quickshell/user-theme.json")" >/dev/null
check "…with a theme pref changed too: the full apply, Hyprland reloads" "[ \"\$(bin/ewe-conf get desktop.game.level)\" = balanced ] && grep -qx reload '$SB/hyprctl.log'"
bin/ewe-conf set --no-hooks desktop.cursor.size 24 >/dev/null
for k in level display fullscreen fps_cap; do bin/ewe-conf unset --no-hooks "desktop.game.$k" >/dev/null; done
# after the upgrade: older versions wrote "gameLevel": "ultra" into everyone's
# user-theme.json, and Settings saves that whole file back. `apply --only
# game` (ewe-setup, phase 60) gives an account with no level in ewe.conf
# "auto" there, keeps a level written in ewe.conf, and touches nothing else
python3 - "$SB/cfg/quickshell/user-theme.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["gameLevel"] = "ultra"; d["barLayout"] = "merged"
json.dump(d, open(sys.argv[1], "w"))
PY
: > "$SB/hyprctl.log"
HYPRLAND_INSTANCE_SIGNATURE="sig-test" bin/ewe-conf apply --only game --no-hooks
check "apply --only game: no level in ewe.conf → the shell's copy says auto; other prefs untouched, no reload" "grep -q '\"gameLevel\": \"auto\"' '$SB/cfg/quickshell/user-theme.json' && grep -q '\"barLayout\": \"merged\"' '$SB/cfg/quickshell/user-theme.json' && ! grep -q reload '$SB/hyprctl.log'"
bin/ewe-conf set --no-hooks desktop.game.level ultra >/dev/null
python3 - "$SB/cfg/quickshell/user-theme.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["gameLevel"] = "balanced"; d["barLayout"] = "split"
json.dump(d, open(sys.argv[1], "w"))
PY
bin/ewe-conf apply --only game --no-hooks
check "apply --only game: a level written in ewe.conf (ultra) is kept, not migrated" "grep -q '\"gameLevel\": \"ultra\"' '$SB/cfg/quickshell/user-theme.json' && [ \"\$(bin/ewe-conf get desktop.game.level)\" = ultra ]"
bin/ewe-conf unset --no-hooks desktop.game.level >/dev/null
check "ewe-setup and phase 60 refresh the shell's game prefs" "grep -q 'ewe-conf\" apply --only game --no-hooks' packaging/ewe-setup && grep -q 'ewe-conf\" apply --only game --no-hooks' phases/60-userconfig.sh"
bin/ewe-conf set --no-hooks desktop.theme.scheme '"ewe-dark"' >/dev/null

echo "ewe-theme: $pass passed, $failn failed"
[ "$failn" = 0 ]
