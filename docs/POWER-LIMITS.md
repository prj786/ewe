# Quiet laptop power — the sustained power limit per power profile

**Status:** built 2026-12-13 on `feat/power-limits`, not released. The root
write has not run on real hardware yet (see *Owner test*).

## The problem

Measured on the owner's ASUS Zenbook S 14 (Core Ultra 7 258V, Lunar Lake,
kernel 7.3, power-profiles-daemon, no thermald): the processor's sustained
limit (PL1) is **37 W** and the burst limit (PL2) **40 W** in Quiet, Balanced
*and* Performance, on both RAPL interfaces. On Linux the ASUS profiles change
only the fan curve and EPP. On Windows, Intel's DTT holds PL1 to
**12 / 17 / 24 / 28 W** (Whisper / Standard / Performance / Full speed;
Notebookcheck). Intel rates this chip at **17 W base power**. So on Linux the
laptop runs hot and loud in every mode.

Many recent Intel laptops are built this way: the firmware sets PL1 to the
most the cooling can ever take and leaves it to DTT (a Windows service) to
bring it down while the laptop runs.

## What ewe does

On an Intel laptop, `ewe-power.service` sets PL1 by the power profile:

| profile | PL1 | this laptop |
|---|---|---|
| Power saver | 0.7 × base power, not below 8 W | 11.9 W (Windows: 12) |
| Balanced | the base power | 17 W (Windows: 17) |
| Performance | the firmware's own value, untouched | 37 W |

The rules:

- **PL1 only.** PL2 (the short bursts that make the desktop feel quick) and the
  time windows are never written.
- **Never above the firmware's value:** the target is min(target, firmware).
- **Every package zone:** `intel-rapl:N` (MSR) and `intel-rapl-mmio:N` (MMIO);
  the hardware obeys the lower one, and firmware often locks one of them. A
  locked zone is recorded and left; the other carries the limit.
- **The firmware's value** is the one found before ewe's first write this boot
  (`/run/ewe-power/state.json`). A value that changes under ewe (the firmware
  after a wake or on the charger, an admin) becomes the new ceiling and the
  limit is applied again. A value the hardware rounded (RAPL counts in 1/8 W)
  is still ewe's.
- **Back to the firmware's values** when the choice is off, when the service
  stops (ExecStopPost), when the profile is Performance and when another owner
  appears.
- **Re-applied** on every power-profiles-daemon change (ActiveProfile on D-Bus;
  platform_profile cannot be watched), on a wake (logind PrepareForSleep), on a
  charger change (UPower OnBattery), when the profiles daemon (re)starts, and
  once a minute.
- **Scope:** Intel processors (`GenuineIntel`), laptops only (a battery that
  powers the computer, so not a mouse's `scope=Device`, or DMI chassis type
  8, 9, 10, 14, 31 or 32), RAPL present, and a base power the processor reports.
  AMD, desktops and the rest: `ewe-power status` says why and nothing runs.

The base power is the processor's own rating, the thermal spec power in
`MSR_PKG_POWER_INFO` (0x614, bits 14:0). The kernel publishes it on both RAPL
interfaces as the package zone's `constraint_<long_term>_max_power_uw`
(`intel_rapl_common.c`: PL1's max power is `THERMAL_SPEC_POWER`), readable
without root. On this laptop: 17 000 000 µW, the same 17 W Intel publishes.

## The choice: ewe's own helper, not thermald

Two ways were weighed: (a) Intel's **thermald** in adaptive mode, which reads
the laptop's own DTT tables (GDDV) the way Windows does, or (b) a **small root
helper** that sets PL1 from the base power. **ewe ships (b).**

What was checked about thermald (Arch `extra/thermald` 2.5.13, read from its
source):

- It supports Lunar Lake (model 0xBD), Arrow Lake (0xC5/0xC6/0xB5), Panther
  Lake and Meteor Lake. Lunar Lake and newer are *adaptive only*: without a
  usable GDDV thermald does nothing there.
- It follows power-profiles-daemon: `ActiveProfile` becomes the DTT "power
  slider" condition (25 / 75 / 100). But a laptop's tables only follow it when
  the OEM wrote them on the power slider.
- This laptop's GDDV (`/sys/bus/platform/devices/INTC1068:00/data_vault`,
  LZMA, readable) picks the mode from **ODVP0**, an OEM variable the ASUS
  firmware sets, not from the power slider: Standard PL1 17–22 W, Whisper
  12–17, Performance 24–28, Full speed 28–33. ODVP0 reads 0 (Standard) on
  Balanced; whether the firmware updates it when Linux switches
  platform_profile is untested. The tables also use conditions thermald
  cannot read (screen state, condition 78).

Why (b) is right for most Intel laptops and safe for everyone:

1. **It works the same everywhere.** thermald's result depends on how each
   OEM wrote its tables: power slider, OEM variables, or conditions that only
   a Windows OEM service can set ("SW OEM"; thermald says they never match).
   When no condition matches, thermald falls back to the table with the
   **highest** PL1, which is louder than doing nothing. ThinkPads with DYTC
   are blocklisted, and laptops without a GDDV get nothing. The base power is
   on every Intel chip with RAPL.
2. **It can only lower, and only one thing.** PL1, never above the
   firmware's value, and back to the firmware's values on stop. thermald takes
   *exclusive* control of RAPL, intel_pstate limits and the passive cooling
   tables, and its tracker has a long record of machines held at low clocks
   by tables it misread. Arch does not install or enable it by default.
3. **It is small enough to review:** one Python file, no firmware blob parsing
   as root, a fixed vocabulary from the user (on or off).

What (b) gives up: the OEM's own fine tuning, such as this laptop's Standard
range going up to 22 W when cool, and the temperature-driven passive tables.
The processor's own thermal control (TCC/PROCHOT) and the firmware's fan curve
still apply. A later version could read the GDDV's PL1 values as targets
where they exist; the rule "never above the firmware" would stay.

**One owner per knob.** If thermald (or `throttled`) is running, the helper
puts the firmware's values back and steps aside (`mechanism: "thermald"`).
"Running" means its systemd unit is active (`thermald.service`,
`throttled.service`, `lenovo_fix.service`), or a process of that name that
**root** started by hand (real uid 0 in `/proc/<pid>/status`). A user's
process with that name never counts, or any user could make the service step
aside. In
the other direction, `thermald.service.d/50-ewe-power.conf` gives thermald an
`ExecCondition` (`ewe-power-helper thermald-ok`) that skips it (it does not
fail it) while ewe manages the limit. ewe's unit is ordered `Before=thermald`
so at boot ewe wins when both are enabled. `ewe-power set off` hands the limit
to thermald at its next start. Without ewe's helper the drop-in lets thermald
run as usual.

## Who has it on: new installs only

**The owner's decision (2026-12-13): quiet power limits are on by default for
NEW installs only.** A computer that already ran ewe and updates to this
version keeps today's behaviour (the firmware's limits; the service runs but
holds nothing) until its person turns it on in Settings → Power, or accepts
Shaun's setup suggestion (`ewe-power set auto`, with Undo = `set off`).

The **system side is the source of the default**, not ewe.conf: ewe.conf is
per-user and only ewe-conf writes it, so a package scriptlet cannot. The
first time the feature arrives, `system/power/apply.sh` decides:

| how it arrives | what apply.sh records |
|---|---|
| new install: the package's `post_install`, or phase 30 with no ewe.conf yet | nothing (= auto): the limit is held from the first boot |
| update: the package's `post_upgrade` (`--upgrade`), or phase 30 when `~/.config/ewe/ewe.conf` exists | `/var/lib/ewe-power/mode` = `off` |

In both cases the service is enabled once and `/var/lib/ewe-power/enabled-once`
is written, so later upgrades change nothing (they never turn it off again,
and never back on). `[system.power] limits` in ewe.conf is the person's saved
choice: **unset means no opinion**, and the machine's own default stands
(`ewe-conf get` answers nothing; `ewe-power sync` follows nothing).
`ewe-power status` reports `mode` from the system side, the choice really in
effect, so Settings and Shaun show the truth. `ewe-power set auto` saves the
choice, removes the "off" record, applies the limit, and enables and starts
the service so the limit still holds after a reboot.

## How a person's choice reaches root

The only choice is on or off: `[system.power] limits = "auto" | "off"` in
ewe.conf (unset = the machine's default, above; under `[system]`, so it is
this machine's own and never synced). The pattern is a **polkit-allowed unit
start** with no argument from the user:

```
ewe Settings / Shaun ── ewe-power set off ── ewe-conf set system.power.limits off
                                         └─ systemctl start ewe-power-set@off.service
                                               (70-ewe-power.rules: start of exactly
                                                set@auto / set@off, local active session)
                                                     └─ ewe-power-helper set off   (root)
                                                          /var/lib/ewe-power/mode = off
                                                          firmware values back
```

- `ewe-conf set system.power.limits …` on its own (a direct write) hands off
  to `ewe-power sync` the way `desktop.ime` hands off to `ewe-ime` (only on a
  write of that key, never on a full apply). `EWE_POWER_SELF=1` stops the
  hand-off while `ewe-power set` is the writer.
- The polkit rule allows the same people power-profiles-daemon lets switch to
  Performance, which raises the limit far more.
- `set auto` also enables and starts `ewe-power.service` when it is disabled
  or stopped (a masked unit stays masked). An explicit "on" from the person
  at the computer outweighs an earlier `disable`.

## Files

| repo | package | install.sh machine |
|---|---|---|
| `bin/ewe-power` | `/usr/bin/ewe-power` | `~/.local/bin` link (ewe-setup) |
| `system/power/ewe-power-helper` | `/usr/lib/ewe/ewe-power-helper` | `/usr/local/lib/ewe/…` |
| `system/power/ewe-power.service`, `ewe-power-set@.service` | `/usr/lib/systemd/system/` | `/etc/systemd/system/` (pointed at /usr/local) |
| `system/power/thermald-50-ewe-power.conf` | `…/thermald.service.d/50-ewe-power.conf` | the same under /etc |
| `system/power/70-ewe-power.rules` | `/usr/share/polkit-1/rules.d/` | `/etc/polkit-1/rules.d/` |
| `system/power/apply.sh` | run by `ewe.install` (post_install/upgrade, pre_remove) | run by phase 30, `uninstall.sh --purge` |

`apply.sh` enables the service **once** on a supported laptop
(`/var/lib/ewe-power/enabled-once`, so an admin's later `disable` stands),
restarts a running one onto a new helper, and removes install.sh copies when
the package's helper is present (they would shadow its units). Runtime state is
`/run/ewe-power/state.json` (0644); the choice is `/var/lib/ewe-power/mode`.

Every install.sh copy carries the line `# ewe: managed copy, removed on
upgrade` (`//` in the polkit rule). Only a file with that line is refreshed or
removed. An admin's own file of the same name never has it: a
`systemctl edit --full` copy of the package's unit, or a tightened polkit rule.
Deleting the line from a copy makes it the admin's.

## The contract: `ewe-power status`

ewe Settings (Power) and Shaun's setup advisor read exactly this:

```json
{"ok": true, "supported": true, "reason": "", "on": true, "mode": "auto",
 "mechanism": "ewe", "profile": "balanced", "base_w": 17.0, "pl1_w": 17.0,
 "pl2_w": 40.0, "firmware_pl1_w": 37.0, "firmware_pl2_w": 40.0, "laptop": true,
 "zones": [{"name": "intel-rapl:0", "locked": false, "pl1_w": 17.0},
           {"name": "intel-rapl-mmio:0", "locked": false, "pl1_w": 17.0}],
 "errors": []}
```

- **`mode`** is the choice in effect (`auto` | `off`). It is what a switch
  shows.
- **`on`** says whether ewe *holds* a lower limit right now: the service runs,
  the system side is on auto, no other owner, and at least one zone carries
  ewe's value and is not locked. `on` is false on Performance (the firmware's
  own limit is in force), when the firmware's limit is already at or below the
  target, when every zone is locked, and when the service is stopped. A UI
  must never say "on" from `mode` alone.
- **`reason`** is one plain sentence whenever `on` is false or something is
  off. Examples: "thermald sets the power limits…", "The ewe-power service is
  not running…", "The firmware has locked this laptop's power limit…",
  "Saved as off, but the system did not follow: …", "Performance uses the
  firmware's own limit (37 W)". It is `""` only when ewe holds the limit and
  nothing went wrong.
- **`zones`**: each RAPL package zone (`intel-rapl:N` = MSR,
  `intel-rapl-mmio:N` = MMIO). `locked` means the firmware refuses writes
  there until a reboot; the hardware obeys the lowest `pl1_w`.
- **`errors`**: what went wrong, in plain words. That is a write the processor
  refused, or the system refusing to follow a change (polkit). A refused
  follow is remembered in `$XDG_RUNTIME_DIR/ewe/power-follow.json` until the
  system side matches, so every later status still says it.
- **`mechanism`** is `ewe` | `thermald` | `throttled` | `firmware`.

`set auto|off` and `sync` answer the same shape. Errors are
`{ok: false, error, code}` with `bad-arg`, `conf` or `not-applied` (saved, but
the system side did not follow). `ewe-power-helper check` (read-only, anyone)
has the same facts plus each zone's `held`.

## Tests

`tests/ewe-power-test.sh`: fake /sys and /proc for an AMD laptop, an Intel
desktop (with only a mouse battery), a convertible, no RAPL, both zones, MSR or
MMIO only, a locked zone, firmware below base, zones that disagree, a 9 W chip.
It covers the three profiles, power-profiles-daemon versus platform_profile, a
firmware reset after a wake or on the charger, 1/8 W rounding, off/auto/restore,
thermald and throttled (by unit, by a root process, and never by a user's
process of that name), `thermald-ok`, the CLI's exact keys, `on` and `reason`
when zones are locked, on Performance, with the firmware already low, and
when polkit refuses (remembered). It also covers ewe-conf's key and hand-off,
apply.sh in both homes with the managed-copy marker, the new-install versus
upgrade default (then `set auto` really on, `set off` as Undo, a later
upgrade changing nothing), and the polkit rule (under node).
`EWE_POWER_TEST_DEBUG=1` prints the JSON behind a failure. The daemon loop
was smoke-tested against a fake sysfs with the real D-Bus.

## Owner test (needs root on the real laptop)

1. `sudo pacman -U` the built package (or `bash install.sh --no-packages`).
   This laptop is an existing install, so it arrives **off**: `ewe-power
   status` says `mode: "off"`, `on: false`, `pl1_w: 37`, reason "Off: the
   firmware's own limit applies (37 W)". Then `ewe-power set auto` (no
   password): `on: true`, `pl1_w: 17`, `firmware_pl1_w: 37`.
2. `cat /sys/class/powercap/intel-rapl{,-mmio}:0/constraint_0_power_limit_uw`
   should show 17000000 on both (or the MSR one unchanged with a `locked` zone
   in `ewe-power-helper check`).
3. Switch Quiet / Balanced / Performance: 11.9 / 17 / 37 W within a second.
4. A long load in Balanced: package power settles near 17 W (`turbostat` or
   `s-tui`), the fan stays lower than today.
5. Suspend and wake; plug and unplug the charger: still 17 W.
6. `ewe-power set off`: 37 W back. `set auto`: 17 W.
7. Optional, to compare with thermald: read
   `/sys/bus/platform/devices/INTC1068:00/odvp0` in each profile.
