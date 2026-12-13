#!/usr/bin/env bash
# ewe-power: quiet laptop power (docs/POWER-LIMITS.md). The root helper
# against fake machines — an AMD laptop, an Intel desktop, Intel laptops with
# one or both RAPL zones — and the person's CLI, ewe-conf's key and the
# installer script on top. Everything runs against a fake /sys and /proc,
# fakes for systemctl/busctl/qs/hyprctl on PATH and a throwaway
# XDG_CONFIG_HOME: never the live power limits, units or config.
set -u
cd "$(dirname "$0")/.."
H="$PWD/system/power/ewe-power-helper"
P="$PWD/bin/ewe-power"
A="$PWD/system/power/apply.sh"
SB="$(mktemp -d)"
trap 'chmod -R u+w "$SB" 2>/dev/null; rm -rf "$SB"' EXIT
pass=0; failn=0
# EWE_POWER_TEST_DEBUG=1: a failure prints the last JSON it looked at
check() { if eval "$2"; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL: $1"
          [ -n "${EWE_POWER_TEST_DEBUG:-}" ] && { cat "$SB/r" 2>/dev/null; echo; }; fi; }
j() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }
W=000000      # µW per W, as a suffix: 37$W = 37 W

mkdir -p "$SB/bin"
LOG="$SB/log"; : > "$LOG"
# one systemctl for the helper (is-active), the CLI (start the set@ unit —
# done here by running the helper's `set`, as the unit would) and apply.sh
cat > "$SB/bin/systemctl" <<EOF
#!/bin/sh
echo "systemctl \$*" >> "$LOG"
case "\$1" in
  is-active)
    shift; rc=3
    for u in "\$@"; do
      case "\$u" in -*) continue ;; esac
      if [ "\$u" = ewe-power.service ]; then v="\$(cat "$SB/active" 2>/dev/null || echo inactive)"
      else v="\$(cat "$SB/unit-\$u" 2>/dev/null || echo inactive)"; fi
      echo "\$v"; [ "\$v" = active ] && rc=0
    done
    exit \$rc ;;
  is-enabled) v="\$(cat "$SB/enabled" 2>/dev/null || echo disabled)"; echo "\$v"; [ "\$v" = enabled ]; exit ;;
  start)
    [ -e "$SB/deny" ] && { echo "Failed to start \$3: Interactive authentication required." >&2; exit 1; }
    case "\$3" in ewe-power-set@*.service) w="\${3#ewe-power-set@}"; "$H" set "\${w%.service}" >/dev/null ;; esac ;;
  enable) echo enabled > "$SB/enabled" ;;
  disable) echo disabled > "$SB/enabled" ;;
esac
exit 0
EOF
cat > "$SB/bin/busctl" <<EOF
#!/bin/sh
echo "busctl \$*" >> "$LOG"
[ -e "$SB/no-ppd" ] && exit 1
case "\$*" in *ActiveProfile*) printf 's "%s"\n' "\$(cat "$SB/ppd")" ;; esac
EOF
# ewe.conf for the CLI's own tests (the real ewe-conf is tested at the end)
cat > "$SB/bin/fake-conf" <<EOF
#!/bin/sh
case "\$1" in
  get) if [ -s "$SB/conf" ]; then cat "$SB/conf"; else echo '{"error": "no-key"}' >&2; exit 1; fi ;;
  set) case "\$3" in auto|off) echo "\$3" > "$SB/conf" ;; *) echo '{"error": "bad-value"}' >&2; exit 1 ;; esac ;;
esac
EOF
printf '#!/bin/sh\necho "qs $*" >> "%s"\n' "$LOG" > "$SB/bin/qs"
printf '#!/bin/sh\necho "hyprctl $*" >> "%s"\n' "$LOG" > "$SB/bin/hyprctl"
chmod +x "$SB"/bin/*
export PATH="$SB/bin:$PATH" EWE_POWER_HELPER="$H" EWE_POWER_CONF="$SB/bin/fake-conf"
export HYPRLAND_INSTANCE_SIGNATURE=test-only-stub XDG_RUNTIME_DIR="$SB/rt"
echo active > "$SB/active"
# a process in the fake /proc: PID COMM UID [CMDLINE]
proc() { mkdir -p "$EWE_POWER_PROC/$1"; echo "$2" > "$EWE_POWER_PROC/$1/comm"
         printf 'Name:\t%s\nUid:\t%s\t%s\t%s\t%s\n' "$2" "$3" "$3" "$3" "$3" > "$EWE_POWER_PROC/$1/status"
         [ -n "${4:-}" ] && printf '%s' "$4" | tr ' ' '\0' > "$EWE_POWER_PROC/$1/cmdline"; return 0; }

# machine NAME VENDOR KIND(laptop|chassis|desktop) ZONES(both|msr|mmio|none)
#         [FW_PL1_W [BASE_W [MMIO_FW_PL1_W]]]
machine() {
    local m="$SB/$1" vendor="$2" kind="$3" zs="$4" fw="${5:-37}" base="${6:-17}" mfw="${7:-${5:-37}}"
    rm -rf "$m"; mkdir -p "$m/sys/class/powercap" "$m/sys/class/power_supply" "$m/sys/class/dmi/id" \
        "$m/sys/firmware/acpi" "$m/proc" "$m/run" "$m/lib"
    printf 'processor\t: 0\nvendor_id\t: %s\nmodel name\t: test\n' "$vendor" > "$m/proc/cpuinfo"
    # a wireless mouse's battery is no laptop's
    mkdir -p "$m/sys/class/power_supply/hidpp_battery_0"
    echo Battery > "$m/sys/class/power_supply/hidpp_battery_0/type"
    echo Device > "$m/sys/class/power_supply/hidpp_battery_0/scope"
    case "$kind" in
        laptop) mkdir -p "$m/sys/class/power_supply/BAT0"; echo Battery > "$m/sys/class/power_supply/BAT0/type"
                echo 3 > "$m/sys/class/dmi/id/chassis_type" ;;     # a battery decides, whatever DMI says
        chassis) echo 31 > "$m/sys/class/dmi/id/chassis_type" ;;  # a convertible without a battery reading
        desktop) echo 3 > "$m/sys/class/dmi/id/chassis_type" ;;
    esac
    echo balanced > "$m/sys/firmware/acpi/platform_profile"
    zone() {   # dir pl1 pl2 base
        mkdir -p "$1"; echo package-0 > "$1/name"; echo 1 > "$1/enabled"
        echo long_term > "$1/constraint_0_name"; echo "$2$W" > "$1/constraint_0_power_limit_uw"
        echo "$4$W" > "$1/constraint_0_max_power_uw"
        echo short_term > "$1/constraint_1_name"; echo "$3$W" > "$1/constraint_1_power_limit_uw"
        echo 0 > "$1/constraint_1_max_power_uw"
    }
    if [ "$zs" = both ] || [ "$zs" = msr ]; then
        zone "$m/sys/class/powercap/intel-rapl:0" "$fw" 40 "$base"
        # a subzone and the platform zone are not the package's
        mkdir -p "$m/sys/class/powercap/intel-rapl:0:0"; echo core > "$m/sys/class/powercap/intel-rapl:0:0/name"
        mkdir -p "$m/sys/class/powercap/intel-rapl:1"; echo psys > "$m/sys/class/powercap/intel-rapl:1/name"
    fi
    if [ "$zs" = both ] || [ "$zs" = mmio ]; then
        zone "$m/sys/class/powercap/intel-rapl-mmio:0" "$mfw" 40 "$base"
        echo peak_power > "$m/sys/class/powercap/intel-rapl-mmio:0/constraint_2_name"
        echo "95$W" > "$m/sys/class/powercap/intel-rapl-mmio:0/constraint_2_power_limit_uw"
    fi
    export EWE_POWER_SYS="$m/sys" EWE_POWER_PROC="$m/proc" EWE_POWER_RUN="$m/run" EWE_POWER_LIB="$m/lib"
    MSR="$m/sys/class/powercap/intel-rapl:0/constraint_0_power_limit_uw"
    MMIO="$m/sys/class/powercap/intel-rapl-mmio:0/constraint_0_power_limit_uw"
    MSR2="$m/sys/class/powercap/intel-rapl:0/constraint_1_power_limit_uw"
    MMIO2="$m/sys/class/powercap/intel-rapl-mmio:0/constraint_1_power_limit_uw"
}
pl() { cat "$1" 2>/dev/null; }
ap() { EWE_POWER_PROFILE="$1" "$H" apply >/dev/null; }

# ── who is supported ────────────────────────────────────────────────────────
machine amd AuthenticAMD laptop both
r="$("$H" check)"; printf %s "$r" > "$SB/r"
check "AMD: not supported, and says so" "[ \"\$(j < \"$SB/r\" 'd[\"supported\"], \"AMD\" in d[\"reason\"], d[\"laptop\"]')\" = 'False True True' ]"
ap balanced
check "AMD: nothing is written" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(pl \$MMIO)\" = 37$W ]"
r="$("$P" status)"; printf %s "$r" > "$SB/r"
check "AMD: status says not supported, firmware decides" "[ \"\$(j < \"$SB/r\" 'd[\"supported\"], d[\"on\"], d[\"mechanism\"], bool(d[\"reason\"])')\" = 'False False firmware True' ]"

machine desk GenuineIntel desktop both
r="$("$H" check)"; printf %s "$r" > "$SB/r"
check "Intel desktop (only a mouse battery): not supported, not a laptop" "[ \"\$(j < \"$SB/r\" 'd[\"supported\"], d[\"laptop\"], \"laptop\" in d[\"reason\"]')\" = 'False False True' ]"
ap balanced
check "desktop: nothing is written" "[ \"\$(pl \$MSR)\" = 37$W ]"

machine conv GenuineIntel chassis both
check "a convertible chassis counts as a laptop" "[ \"\$(\"$H\" check | j 'd[\"laptop\"], d[\"supported\"]')\" = 'True True' ]"

machine norapl GenuineIntel laptop none
check "no RAPL: not supported, says why" "[ \"\$(\"$H\" check | j 'd[\"supported\"], \"RAPL\" in d[\"reason\"]')\" = 'False True' ]"

# ── the three profiles, both zones ─────────────────────────────────────────
machine zen GenuineIntel laptop both 37 17
r="$("$H" check)"; printf %s "$r" > "$SB/r"
check "base power read from the package zone (17 W), firmware 37/40" "[ \"\$(j < \"$SB/r\" 'd[\"supported\"], d[\"base_w\"], d[\"pl1_w\"], d[\"firmware_pl1_w\"], d[\"pl2_w\"], len(d[\"zones\"])')\" = 'True 17.0 37.0 37.0 40.0 2' ]"
ap balanced
check "balanced: both zones at the base power" "[ \"\$(pl \$MSR)\" = 17$W ] && [ \"\$(pl \$MMIO)\" = 17$W ]"
check "balanced: PL2 never written" "[ \"\$(pl \$MSR2)\" = 40$W ] && [ \"\$(pl \$MMIO2)\" = 40$W ]"
r="$("$H" check)"; printf %s "$r" > "$SB/r"
check "balanced: check knows the firmware's 37 W behind ewe's 17" "[ \"\$(j < \"$SB/r\" 'd[\"pl1_w\"], d[\"firmware_pl1_w\"]')\" = '17.0 37.0' ]"
ap power-saver
check "power saver: 0.7 x base = 11.9 W on both zones" "[ \"\$(pl \$MSR)\" = 11900000 ] && [ \"\$(pl \$MMIO)\" = 11900000 ]"
ap performance
check "performance: the firmware's own 37 W back" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(pl \$MMIO)\" = 37$W ]"
ap balanced
check "balanced again: 17 W" "[ \"\$(pl \$MSR)\" = 17$W ]"

# the profile from power-profiles-daemon, then from platform_profile
echo power-saver > "$SB/ppd"
"$H" apply >/dev/null
check "the profile comes from power-profiles-daemon" "[ \"\$(pl \$MSR)\" = 11900000 ] && grep -q 'busctl --system get-property net.hadess.PowerProfiles' '$LOG'"
touch "$SB/no-ppd"
echo performance > "$EWE_POWER_SYS/firmware/acpi/platform_profile"
"$H" apply >/dev/null
check "without ppd: platform_profile performance → firmware's value" "[ \"\$(pl \$MSR)\" = 37$W ]"
echo quiet > "$EWE_POWER_SYS/firmware/acpi/platform_profile"
"$H" apply >/dev/null
check "without ppd: platform_profile quiet → power saver" "[ \"\$(pl \$MSR)\" = 11900000 ]"
rm -f "$SB/no-ppd"
check "apply --profile refuses a made-up profile" "[ \"\$(EWE_POWER_PROFILE= \"$H\" apply --profile turbo | j 'd[\"code\"]')\" = bad-arg ]"

# ── a firmware value that moves under ewe (a wake, the charger) ────────────
ap balanced
echo "37$W" > "$MMIO"                      # the firmware put its own back after a wake
ap balanced
check "after a wake: 17 W again, the firmware's 37 still remembered" "[ \"\$(pl \$MMIO)\" = 17$W ] && [ \"\$(\"$H\" check | j 'd[\"firmware_pl1_w\"]')\" = 37.0 ]"
echo "30$W" > "$MMIO"                      # on the charger the firmware says 30 now
ap balanced
ap performance
check "a new firmware value becomes the ceiling: performance restores 30 there, 37 on MSR" "[ \"\$(pl \$MMIO)\" = 30$W ] && [ \"\$(pl \$MSR)\" = 37$W ]"
echo "37$W" > "$MMIO"; ap performance
# RAPL counts in 1/8 W: 11.9 W reads back as 11.875 — still ewe's, not a new ceiling
ap power-saver; echo 11875000 > "$MSR"; ap power-saver
check "a value rounded by the hardware is still ewe's (firmware stays 37)" "[ \"\$(pl \$MSR)\" = 11875000 ] && [ \"\$(\"$H\" check | j 'd[\"zones\"][0][\"firmware_pl1_w\"]')\" = 37.0 ]"

# ── never above the firmware's value ───────────────────────────────────────
machine low GenuineIntel laptop both 15 17
ap balanced
check "firmware 15 W under a 17 W base: balanced leaves 15" "[ \"\$(pl \$MSR)\" = 15$W ] && [ \"\$(pl \$MMIO)\" = 15$W ]"
ap power-saver
check "power saver still lowers it to 11.9" "[ \"\$(pl \$MSR)\" = 11900000 ]"
ap performance
check "performance: 15 back, never 17 or more" "[ \"\$(pl \$MSR)\" = 15$W ]"
machine split GenuineIntel laptop both 37 17 25
ap balanced
check "zones 37/25: both to 17" "[ \"\$(pl \$MSR)\" = 17$W ] && [ \"\$(pl \$MMIO)\" = 17$W ]"
ap performance
check "zones 37/25: each gets its own firmware value back" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(pl \$MMIO)\" = 25$W ]"
check "check reports the lower zone as in force (25)" "[ \"\$(\"$H\" check | j 'd[\"pl1_w\"], d[\"firmware_pl1_w\"]')\" = '25.0 25.0' ]"
machine small GenuineIntel laptop both 9 9
ap power-saver
check "a 9 W chip: power saver stops at 8 W" "[ \"\$(pl \$MSR)\" = 8$W ]"

# ── one zone only ───────────────────────────────────────────────────────────
machine mmio GenuineIntel laptop mmio 37 17
ap balanced
check "MMIO only: base read there, set there" "[ \"\$(pl \$MMIO)\" = 17$W ] && [ \"\$(\"$H\" check | j 'd[\"base_w\"]')\" = 17.0 ]"
machine msr GenuineIntel laptop msr 37 17
ap balanced
check "MSR only: set there" "[ \"\$(pl \$MSR)\" = 17$W ]"

# ── a locked zone: the other one still holds the limit ─────────────────────
machine locked GenuineIntel laptop both 37 17
chmod 444 "$MSR"
ap balanced
r="$("$H" check)"; printf %s "$r" > "$SB/r"
check "MSR locked by the firmware: MMIO set to 17, the lock is the zone's state (not an error)" "[ \"\$(pl \$MMIO)\" = 17$W ] && [ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(j < \"$SB/r\" 'd[\"pl1_w\"], d[\"zones\"][0][\"locked\"], d[\"zones\"][1][\"held\"], d[\"errors\"]')\" = '17.0 True True []' ]"
: > "$SB/conf"
r="$(EWE_POWER_PROFILE=balanced "$P" status)"; printf %s "$r" > "$SB/r"
check "status, one zone locked: still on (MMIO holds 17), the lock shown in zones" "[ \"\$(j < \"$SB/r\" 'd[\"on\"], repr(d[\"reason\"]), [(z[\"name\"], z[\"locked\"], z[\"pl1_w\"]) for z in d[\"zones\"]]')\" = \"True '' [('intel-rapl:0', True, 37.0), ('intel-rapl-mmio:0', False, 17.0)]\" ]"
chmod 644 "$MSR"
machine locked2 GenuineIntel laptop both 37 17
chmod 444 "$MSR" "$MMIO"
ap balanced
r="$(EWE_POWER_PROFILE=balanced "$P" status)"; printf %s "$r" > "$SB/r"
check "status, every zone locked: NOT on, mechanism firmware, says the firmware locked it" "[ \"\$(j < \"$SB/r\" 'd[\"on\"], d[\"mechanism\"], \"locked\" in d[\"reason\"], d[\"pl1_w\"], all(z[\"locked\"] for z in d[\"zones\"])')\" = 'False firmware True 37.0 True' ]"
chmod 644 "$MSR" "$MMIO"

# ── off, on, restore ───────────────────────────────────────────────────────
machine zen GenuineIntel laptop both 37 17
ap balanced
r="$(EWE_POWER_PROFILE=balanced "$H" set off)"; printf %s "$r" > "$SB/r"
check "set off: the firmware's values back on both zones" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(pl \$MMIO)\" = 37$W ] && [ \"\$(cat \$EWE_POWER_LIB/mode)\" = off ]"
ap balanced
check "off stays off: a profile change writes nothing" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(\"$H\" check | j 'd[\"system_mode\"]')\" = off ]"
EWE_POWER_PROFILE=balanced "$H" set auto >/dev/null
check "set auto: 17 W again, the mode file gone" "[ \"\$(pl \$MSR)\" = 17$W ] && [ ! -e \$EWE_POWER_LIB/mode ]"
check "set refuses anything but auto|off" "[ \"\$(\"$H\" set maybe | j 'd[\"code\"]')\" = bad-arg ] && [ ! -e \$EWE_POWER_LIB/mode ]"
"$H" restore >/dev/null
check "restore (the unit stopping): firmware's values back" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(pl \$MMIO)\" = 37$W ]"
echo "33$W" > "$MSR"; "$H" restore >/dev/null
check "restore leaves a value that is not ewe's alone" "[ \"\$(pl \$MSR)\" = 33$W ]"

# ── one owner per knob ─────────────────────────────────────────────────────
machine zen GenuineIntel laptop both 37 17
ap balanced
proc 4141 thermald 1000                    # a user's process that calls itself thermald
proc 4144 python3 1000 "python3 /home/u/throttled.py"
ap balanced
check "a USER's process named thermald or running throttled.py changes nothing" "[ \"\$(pl \$MSR)\" = 17$W ] && [ \"\$(\"$H\" check | j 'd[\"other_owner\"]')\" = None ]"
echo active > "$SB/unit-thermald.service"
ap balanced
r="$("$H" check)"; printf %s "$r" > "$SB/r"
check "thermald.service active: ewe puts the firmware's 37 back and steps aside" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(pl \$MMIO)\" = 37$W ] && [ \"\$(j < \"$SB/r\" 'd[\"other_owner\"]')\" = thermald ]"
r="$("$P" status)"; printf %s "$r" > "$SB/r"
check "status: mechanism thermald, not on, says why" "[ \"\$(j < \"$SB/r\" 'd[\"mechanism\"], d[\"on\"], \"thermald\" in d[\"reason\"]')\" = 'thermald False True' ]"
rm -f "$SB/unit-thermald.service"
ap balanced
proc 4242 thermald 0                       # thermald started by hand, as root
ap balanced
check "a ROOT thermald without its unit: ewe steps aside too" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(\"$H\" check | j 'd[\"other_owner\"]')\" = thermald ]"
rm -rf "$EWE_POWER_PROC/4242"
echo active > "$SB/unit-throttled.service"
ap balanced
check "throttled.service active: ewe stays out" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(\"$H\" check | j 'd[\"other_owner\"]')\" = throttled ]"
rm -f "$SB/unit-throttled.service"
proc 4343 python3 0 "python3 /usr/lib/throttled/throttled.py"
ap balanced
check "root's python running throttled.py: ewe stays out" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(\"$H\" check | j 'd[\"other_owner\"]')\" = throttled ]"
rm -rf "$EWE_POWER_PROC/4343" "$EWE_POWER_PROC/4141" "$EWE_POWER_PROC/4144"
"$H" thermald-ok 2>/dev/null; rc=$?
check "thermald-ok: 1 while ewe manages the limit (thermald skipped)" "[ $rc = 1 ]"
echo inactive > "$SB/active"; "$H" thermald-ok; rc=$?; echo active > "$SB/active"
check "thermald-ok: 0 when ewe's service is not running" "[ $rc = 0 ]"
echo off > "$EWE_POWER_LIB/mode"; "$H" thermald-ok; rc=$?; rm -f "$EWE_POWER_LIB/mode"
check "thermald-ok: 0 when ewe's limits are off" "[ $rc = 0 ]"
machine amd AuthenticAMD laptop both; "$H" thermald-ok; rc=$?
check "thermald-ok: 0 on a machine ewe does not support" "[ $rc = 0 ]"

# ── the person's CLI: status, set, sync ────────────────────────────────────
machine zen GenuineIntel laptop both 37 17
export EWE_POWER_PROFILE=balanced
ap balanced
: > "$SB/conf"
r="$("$P" status)"; printf %s "$r" > "$SB/r"
check "status: exactly the documented keys" "[ \"\$(j < \"$SB/r\" '\",\".join(sorted(d))')\" = 'base_w,errors,firmware_pl1_w,firmware_pl2_w,laptop,mechanism,mode,ok,on,pl1_w,pl2_w,profile,reason,supported,zones' ]"
check "status: zones name/locked/pl1_w, no errors" "[ \"\$(j < \"$SB/r\" '[sorted(z) for z in d[\"zones\"]], [z[\"name\"] for z in d[\"zones\"]], [z[\"pl1_w\"] for z in d[\"zones\"]], d[\"errors\"]')\" = \"[['locked', 'name', 'pl1_w'], ['locked', 'name', 'pl1_w']] ['intel-rapl:0', 'intel-rapl-mmio:0'] [17.0, 17.0] []\" ]"
check "status: on, auto, ewe, balanced, 17 of 37, PL2 40" "[ \"\$(j < \"$SB/r\" 'd[\"on\"], d[\"mode\"], d[\"mechanism\"], d[\"profile\"], d[\"base_w\"], d[\"pl1_w\"], d[\"firmware_pl1_w\"], d[\"pl2_w\"], d[\"firmware_pl2_w\"], d[\"laptop\"], repr(d[\"reason\"])')\" = \"True auto ewe balanced 17.0 17.0 37.0 40.0 40.0 True ''\" ]"
: > "$LOG"
r="$("$P" set off)"; printf %s "$r" > "$SB/r"
check "set off: saved, the set@off unit started, firmware's 37 back" "[ \"\$(cat '$SB/conf')\" = off ] && grep -q 'systemctl start --no-ask-password ewe-power-set@off.service' '$LOG' && [ \"\$(pl \$MSR)\" = 37$W ]"
check "set off answers the status: off, not on, firmware" "[ \"\$(j < \"$SB/r\" 'd[\"ok\"], d[\"mode\"], d[\"on\"], d[\"mechanism\"], d[\"pl1_w\"]')\" = 'True off False firmware 37.0' ]"
: > "$LOG"
"$P" set off >/dev/null
check "set off again: no second unit start" "! grep -q 'ewe-power-set@' '$LOG'"
r="$("$P" set auto)"; printf %s "$r" > "$SB/r"
check "set auto: on again at 17 W" "[ \"\$(j < \"$SB/r\" 'd[\"on\"], d[\"mode\"], d[\"pl1_w\"]')\" = 'True auto 17.0' ]"
check "set takes only auto|off" "[ \"\$(\"$P\" set loud | j 'd[\"ok\"], d[\"code\"]')\" = 'False bad-arg' ] && [ \"\$(cat '$SB/conf')\" = auto ]"
touch "$SB/deny"
r="$("$P" set off)"; printf %s "$r" > "$SB/r"
check "polkit says no: saved, and the answer says the system side did not follow" "[ \"\$(j < \"$SB/r\" 'd[\"ok\"], d[\"code\"]')\" = 'False not-applied' ] && [ \"\$(pl \$MSR)\" = 17$W ]"
r="$("$P" status)"; printf %s "$r" > "$SB/r"
check "status then says the system refused (reason + errors), still holding 17" "[ \"\$(j < \"$SB/r\" 'd[\"on\"], \"did not follow\" in d[\"reason\"], \"authentication\" in d[\"reason\"], any(\"authentication\" in e for e in d[\"errors\"])')\" = 'True True True True' ]"
r="$("$P" status)"; printf %s "$r" > "$SB/r"
check "...and keeps saying it on the next status" "[ \"\$(j < \"$SB/r\" 'bool(d[\"errors\"]), \"did not follow\" in d[\"reason\"]')\" = 'True True' ]"
rm -f "$SB/deny"
r="$("$P" sync)"; printf %s "$r" > "$SB/r"
check "sync: the system side follows ewe.conf, the refusal forgotten" "[ \"\$(j < \"$SB/r\" 'd[\"mode\"], d[\"on\"], d[\"errors\"], \"Off\" in d[\"reason\"]')\" = 'off False [] True' ] && [ \"\$(pl \$MSR)\" = 37$W ]"
check "sync is a no-op while ewe-power itself writes" "[ \"\$(EWE_POWER_SELF=1 \"$P\" sync | j 'd[\"skipped\"]')\" = True ]"
echo inactive > "$SB/active"; echo auto > "$SB/conf"; "$P" sync >/dev/null
r="$("$P" status)"; printf %s "$r" > "$SB/r"
check "service not running: not on, says how to start it" "[ \"\$(j < \"$SB/r\" 'd[\"on\"], d[\"mechanism\"], \"not running\" in d[\"reason\"]')\" = 'False firmware True' ]"
echo active > "$SB/active"
ap performance
r="$(EWE_POWER_PROFILE=performance "$P" status)"; printf %s "$r" > "$SB/r"
check "Performance: not on (the firmware's 37 is in force), says so - never 'on at 37'" "[ \"\$(j < \"$SB/r\" 'd[\"on\"], d[\"mode\"], d[\"mechanism\"], d[\"pl1_w\"], d[\"reason\"]')\" = \"False auto firmware 37.0 Performance uses the firmware's own limit (37 W)\" ]"
machine low2 GenuineIntel laptop both 15 17; ap balanced
r="$("$P" status)"; printf %s "$r" > "$SB/r"
check "firmware already under the target: not on, says it is already low" "[ \"\$(j < \"$SB/r\" 'd[\"on\"], \"already at or below\" in d[\"reason\"], \"15 W\" in d[\"reason\"]')\" = 'False True True' ]"
machine zen GenuineIntel laptop both 37 17; ap balanced
check "unknown verb: JSON, exit 0" "\"$P\" fly | j 'd[\"code\"]' | grep -qx bad-verb"

# ── ewe-conf: the key, its vocabulary, its default, its hand-off ───────────
export XDG_CONFIG_HOME="$SB/cfg" XDG_STATE_HOME="$SB/state"
unset EWE_POWER_CONF
C="$PWD/bin/ewe-conf"
"$C" get system.power.limits >/dev/null 2>&1; rc=$?
check "ewe-conf: unset answers nothing (the machine's own default stands)" "[ $rc = 1 ]"
"$C" set system.power.limits loud 2>/dev/null; rc=$?
check "ewe-conf: refuses a word that is not auto|off" "[ $rc = 1 ] && ! grep -qs limits '$SB/cfg/ewe/ewe.conf'"
"$C" set system.power '{"limits": "max"}' 2>/dev/null; rc=$?
check "ewe-conf: a whole table with a bad word is refused too" "[ $rc = 1 ]"
machine zen GenuineIntel laptop both 37 17; ap balanced; : > "$LOG"
"$C" --no-hooks set system.power.limits OFF
check "ewe-conf: stored (lower-cased) under [system.power]" "grep -A2 '^\[system.power\]' '$SB/cfg/ewe/ewe.conf' | grep -q 'limits = \"off\"'"
check "ewe-conf: the write hands off to ewe-power sync (set@off started)" "grep -q 'ewe-power-set@off.service' '$LOG' && [ \"\$(pl \$MSR)\" = 37$W ]"
check "ewe-conf: no theme rebuild, no Hyprland reload for it" "! grep -q 'hyprctl reload' '$LOG' && [ ! -e '$SB/cfg/quickshell/user-theme.json' ]"
r="$("$P" set auto)"; printf %s "$r" > "$SB/r"
check "ewe-power set through the real ewe-conf: one unit start, on again" "[ \"\$(j < \"$SB/r\" 'd[\"mode\"], d[\"on\"]')\" = 'auto True' ] && [ \"\$(grep -c 'ewe-power-set@auto' '$LOG')\" = 1 ]"
: > "$LOG"; "$C" apply --no-hooks >/dev/null 2>&1
check "ewe-conf: a full apply never asks the system side" "! grep -q 'ewe-power-set@' '$LOG'"
check "[system] stays this machine's: system.power is LOCAL_ONLY" "python3 -c \"
import importlib.util, importlib.machinery as m
l = m.SourceFileLoader('c', '$C'); s = importlib.util.spec_from_loader('c', l); c = importlib.util.module_from_spec(s); l.exec_module(c)
assert c._shared({'system': {'power': {'limits': 'off'}}, 'desktop': {}}) == {'desktop': {}}
\""

# ── apply.sh: installed once, the package's files win, removed cleanly ─────
RT="$SB/root"; mkdir -p "$RT"
printf '#!/bin/sh\necho "{\\"ok\\": true, \\"supported\\": %s}"\n' true > "$SB/bin/check-yes"
printf '#!/bin/sh\necho "{\\"ok\\": true, \\"supported\\": false, \\"reason\\": \\"x\\"}"\n' > "$SB/bin/check-no"
chmod +x "$SB/bin/check-yes" "$SB/bin/check-no"
export EWE_POWER_ROOT="$RT"
echo disabled > "$SB/enabled"; : > "$LOG"
o="$(EWE_POWER_CHECK="$SB/bin/check-yes" sh "$A")"; printf %s "$o" > "$SB/o"
check "install.sh machine: helper, units, drop-in, rule in place" "[ -x '$RT/usr/local/lib/ewe/ewe-power-helper' ] && [ -f '$RT/etc/systemd/system/ewe-power.service' ] && [ -f '$RT/etc/systemd/system/ewe-power-set@.service' ] && [ -f '$RT/etc/systemd/system/thermald.service.d/50-ewe-power.conf' ] && [ -f '$RT/etc/polkit-1/rules.d/70-ewe-power.rules' ]"
check "install.sh machine: every copy carries the managed-copy marker" "for f in usr/local/lib/ewe/ewe-power-helper etc/systemd/system/ewe-power.service etc/systemd/system/ewe-power-set@.service etc/systemd/system/thermald.service.d/50-ewe-power.conf; do grep -qx '# ewe: managed copy, removed on upgrade' \"$RT/\$f\" || exit 1; done; grep -qx '// ewe: managed copy, removed on upgrade' '$RT/etc/polkit-1/rules.d/70-ewe-power.rules' && head -1 '$RT/usr/local/lib/ewe/ewe-power-helper' | grep -q '^#!' && python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' '$RT/usr/local/lib/ewe/ewe-power-helper'"
check "install.sh machine: the units point at /usr/local" "grep -q 'ExecStart=/usr/local/lib/ewe/ewe-power-helper daemon' '$RT/etc/systemd/system/ewe-power.service' && grep -q 'exec /usr/local/lib/ewe/ewe-power-helper thermald-ok' '$RT/etc/systemd/system/thermald.service.d/50-ewe-power.conf' && ! grep -q '/usr/lib/ewe' '$RT/etc/systemd/system/ewe-power-set@.service'"
check "supported: enabled --now once, and says so" "grep -q 'systemctl enable --now ewe-power.service' '$LOG' && [ -e '$RT/var/lib/ewe-power/enabled-once' ] && grep -q 'quiet laptop power is on' '$SB/o'"
echo disabled > "$SB/enabled"; : > "$LOG"
o="$(EWE_POWER_CHECK="$SB/bin/check-yes" sh "$A")"; printf %s "$o" > "$SB/o"
check "again after an admin disabled it: not re-enabled, nothing re-copied" "! grep -q 'enable --now' '$LOG' && [ -z '$o' ]"
echo enabled > "$SB/enabled"; : > "$LOG"
EWE_POWER_CHECK="$SB/bin/check-yes" sh "$A" >/dev/null
check "enabled: restarted onto the new helper" "grep -q 'systemctl try-restart ewe-power.service' '$LOG'"
rm -f "$RT/var/lib/ewe-power/enabled-once"; echo disabled > "$SB/enabled"; : > "$LOG"
EWE_POWER_CHECK="$SB/bin/check-no" sh "$A" >/dev/null
check "not supported: not enabled, not marked" "! grep -q 'enable --now' '$LOG' && [ ! -e '$RT/var/lib/ewe-power/enabled-once' ]"
# an admin's own copy (edited, marker line deleted) is never refreshed over
sed -i '/^# ewe: managed copy, removed on upgrade$/d; s/^Type=oneshot$/Type=oneshot\nTimeoutStartSec=20/' "$RT/etc/systemd/system/ewe-power-set@.service"
cp "$RT/etc/systemd/system/ewe-power-set@.service" "$SB/admin-set.service"
o="$(EWE_POWER_CHECK="$SB/bin/check-yes" sh "$A")"; printf %s "$o" > "$SB/o"
check "install.sh machine: a copy without the marker is the admin's - not overwritten" "cmp -s '$SB/admin-set.service' '$RT/etc/systemd/system/ewe-power-set@.service' && grep -q 'TimeoutStartSec=20' '$RT/etc/systemd/system/ewe-power-set@.service' && grep -q 'no ewe marker' '$SB/o'"
rm -f "$RT/etc/systemd/system/ewe-power-set@.service"
EWE_POWER_CHECK="$SB/bin/check-yes" sh "$A" >/dev/null
mkdir -p "$RT/usr/lib/ewe"; cp "$H" "$RT/usr/lib/ewe/ewe-power-helper"
# on the package machine an admin ran `systemctl edit --full ewe-power.service`
# (a copy of the package's unit: no marker)
grep -v 'managed copy\|Delete the line above' "$RT/etc/systemd/system/ewe-power.service" > "$SB/admin.service"
cp "$SB/admin.service" "$RT/etc/systemd/system/ewe-power.service"
o="$(EWE_POWER_CHECK="$SB/bin/check-yes" sh "$A")"; printf %s "$o" > "$SB/o"
check "package machine: the install.sh copies go (they would shadow its units)" "[ ! -e '$RT/usr/local/lib/ewe/ewe-power-helper' ] && [ ! -e '$RT/etc/systemd/system/ewe-power-set@.service' ] && [ ! -e '$RT/etc/polkit-1/rules.d/70-ewe-power.rules' ] && grep -q 'from the package' '$SB/o'"
check "package machine: the admin's systemctl edit --full copy (no marker) survives the upgrade" "cmp -s '$SB/admin.service' '$RT/etc/systemd/system/ewe-power.service' && grep -q 'no ewe marker' '$SB/o'"
rm -f "$RT/etc/systemd/system/ewe-power.service"
rm -rf "$RT/usr/lib/ewe"; EWE_POWER_CHECK="$SB/bin/check-yes" sh "$A" >/dev/null
echo 'polkit.addRule(function () {});' > "$RT/etc/polkit-1/rules.d/70-ewe-power.rules"   # someone else's file by that name
echo enabled > "$SB/enabled"; : > "$LOG"
o="$(sh "$A" --remove)"; printf %s "$o" > "$SB/o"
check "--remove: stopped and disabled (firmware's values back), files gone" "grep -q 'systemctl disable --now ewe-power.service' '$LOG' && [ ! -e '$RT/usr/local/lib/ewe/ewe-power-helper' ] && [ ! -e '$RT/etc/systemd/system/ewe-power.service' ] && [ ! -e '$RT/etc/systemd/system/thermald.service.d' ]"
check "--remove: a file without the marker (someone else's) is left alone" "[ -e '$RT/etc/polkit-1/rules.d/70-ewe-power.rules' ] && grep -q 'no ewe marker' '$SB/o'"
unset EWE_POWER_ROOT

# ── on by default for NEW installs only (the owner, 2026-12-13) ────────────
export EWE_POWER_CONF="$SB/bin/fake-conf"     # a person who never touched the switch
# a new install (post_install, or phase 30 without ewe.conf)
RF="$SB/root-fresh"; mkdir -p "$RF"
echo disabled > "$SB/enabled"; : > "$LOG"
o="$(EWE_POWER_ROOT="$RF" EWE_POWER_CHECK="$SB/bin/check-yes" sh "$A")"; printf %s "$o" > "$SB/o"
check "new install: service enabled, nothing recorded (= auto), says it is on" "grep -q 'systemctl enable --now ewe-power.service' '$LOG' && [ ! -e '$RF/var/lib/ewe-power/mode' ] && grep -q 'quiet laptop power is on' '$SB/o'"
machine fresh GenuineIntel laptop both 37 17; export EWE_POWER_LIB="$RF/var/lib/ewe-power"
echo active > "$SB/active"; : > "$SB/conf"; ap balanced
r="$("$P" status)"; printf %s "$r" > "$SB/r"
check "new install: status says on, mode auto, 17 W of 37" "[ \"\$(j < \"$SB/r\" 'd[\"mode\"], d[\"on\"], d[\"pl1_w\"], d[\"firmware_pl1_w\"], repr(d[\"reason\"])')\" = \"auto True 17.0 37.0 ''\" ]"

# an existing install that updates to the feature (post_upgrade, or phase 30
# with ewe.conf present)
RU="$SB/root-upgraded"; mkdir -p "$RU"
echo disabled > "$SB/enabled"; : > "$LOG"
o="$(EWE_POWER_ROOT="$RU" EWE_POWER_CHECK="$SB/bin/check-yes" sh "$A" --upgrade)"; printf %s "$o" > "$SB/o"
check "upgrade bringing the feature: recorded off, service enabled but idle, says how to turn it on" "[ \"\$(cat '$RU/var/lib/ewe-power/mode')\" = off ] && grep -q 'systemctl enable --now ewe-power.service' '$LOG' && grep -q 'available and off' '$SB/o' && grep -q 'ewe-power set auto' '$SB/o'"
machine upgraded GenuineIntel laptop both 37 17; export EWE_POWER_LIB="$RU/var/lib/ewe-power"
: > "$SB/conf"; ap balanced
check "upgrade: today's behaviour kept - the firmware's 37 W, nothing written" "[ \"\$(pl \$MSR)\" = 37$W ] && [ \"\$(pl \$MMIO)\" = 37$W ]"
r="$("$P" status)"; printf %s "$r" > "$SB/r"
check "upgrade: status tells the truth - mode off, not on, firmware, Off reason" "[ \"\$(j < \"$SB/r\" 'd[\"mode\"], d[\"on\"], d[\"mechanism\"], d[\"reason\"]')\" = \"off False firmware Off: the firmware's own limit applies (37 W)\" ]"
"$H" thermald-ok; rc=$?
check "upgrade: off, so thermald may run" "[ $rc = 0 ]"
: > "$LOG"; "$P" sync >/dev/null
check "upgrade: sync with no saved choice turns nothing on" "! grep -q 'ewe-power-set@' '$LOG' && [ \"\$(pl \$MSR)\" = 37$W ]"
: > "$LOG"; echo disabled > "$SB/enabled"
r="$("$P" set auto)"; printf %s "$r" > "$SB/r"
check "then set auto (Settings, Shaun): really on - 17 W, mode auto, the record gone" "[ \"\$(j < \"$SB/r\" 'd[\"ok\"], d[\"mode\"], d[\"on\"], d[\"pl1_w\"]')\" = 'True auto True 17.0' ] && [ ! -e '$RU/var/lib/ewe-power/mode' ] && [ \"\$(cat '$SB/conf')\" = auto ]"
check "set auto enables the service for good (it holds after a reboot)" "grep -q 'systemctl enable --now --no-block ewe-power.service' '$LOG'"
r="$("$P" set off)"; printf %s "$r" > "$SB/r"
check "Shaun's Undo (set off): firmware's 37 back, mode off" "[ \"\$(j < \"$SB/r\" 'd[\"mode\"], d[\"on\"], d[\"pl1_w\"]')\" = 'off False 37.0' ]"
"$P" set auto >/dev/null; : > "$LOG"
o="$(EWE_POWER_ROOT="$RU" EWE_POWER_CHECK="$SB/bin/check-yes" sh "$A" --upgrade)"
check "a later upgrade never turns it off again" "[ ! -e '$RU/var/lib/ewe-power/mode' ] && [ \"\$(pl \$MSR)\" = 17$W ]"

# ── the polkit rule allows exactly the two words ───────────────────────────
if command -v node >/dev/null 2>&1; then
    r="$(node -e '
      let rule; const polkit = { Result: { YES: "yes" }, addRule: f => { rule = f; } };
      eval(require("fs").readFileSync(process.argv[1], "utf8"));
      const a = (unit, verb) => ({ id: "org.freedesktop.systemd1.manage-units", lookup: k => ({ unit, verb })[k] });
      const here = { local: true, active: true }, away = { local: false, active: true };
      console.log([rule(a("ewe-power-set@off.service", "start"), here), rule(a("ewe-power-set@auto.service", "start"), here),
        rule(a("ewe-power-set@max.service", "start"), here), rule(a("ewe-power.service", "start"), here),
        rule(a("ewe-power-set@off.service", "stop"), here), rule(a("ewe-power-set@off.service", "start"), away)].join(","));
    ' system/power/70-ewe-power.rules)"
    check "polkit: start of set@off/set@auto for the person here, nothing else" "[ '$r' = 'yes,yes,,,,' ]"
fi

echo "ewe-power: $pass passed, $failn failed"
[ "$failn" = 0 ]
