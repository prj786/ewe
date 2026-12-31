# Troubleshooting

## Cast to TV: frozen picture, lag, or the TV drops after ~10 s

(Cast is the `ewe.cast` plugin since 0.25 — Komble → Plugins; the system
side below is installed for everyone.) What the 2026-08-21 investigation
found, in the order it bit:

1. **Capture freezes for good (static image on the TV, or the TV connects and
   drops ~10 s later because no frames ever arrive).** xdg-desktop-portal-
   hyprland 1.4.1 has a bug in its screencopy retry path: the first time the
   consumer (gnome-network-displays encoding 1080p in software) returns a
   PipeWire buffer late, the portal logs `Out of buffers` → `Retrying
   screencopy` → `tried scheduling on already scheduled cb` and then never
   asks the compositor for another frame. Upstream fixed it after the release
   (commits #422/#424/#425). ewe ships them as **`xdg-desktop-portal-hyprland
   1.4.1-2.1`** from `packages/patched/` (phase 20 builds it; it retires
   itself once the repos ship something newer). Check with
   `pacman -Q xdg-desktop-portal-hyprland` and
   `journalctl --user -u xdg-desktop-portal-hyprland | grep -c "Out of buffers"`.
   Measured: stock 1.4.1 delivered 7 frames to a slow consumer and froze;
   patched kept delivering at the consumer's pace indefinitely.
2. **Lag / stutter while it works.** Two causes, both fixable:
   - software x264 encoding — `gst-plugin-va` gives `vah264enc`, which
     gnome-network-displays prefers automatically (Intel iHD / AMD).
   - the Wi-Fi Direct link shares the channel of your Wi-Fi connection. On a
     2.4 GHz network that is a crowded 20 MHz channel for both. A fresh Arch
     also has no regulatory domain (`iw reg get` → `country 00`), which makes
     5 GHz receive-only, so Wi-Fi Direct can never use it: phase 30 installs
     `wireless-regdb` and sets the country from GeoIP. Then use a 5 GHz
     network, or disconnect Wi-Fi while casting.
3. **The TV drops on its own after a few minutes** (a working stream just
   stops; the journal shows `AP-STA-DISCONNECTED` from the TV then NM
   `peer-not-found`, and nothing else). The culprit is **Wi-Fi power saving**:
   the laptop is the Wi-Fi Direct group owner, and a radio that still power-saves
   its normal Wi-Fi link delivers the group's beacons and video late, so the TV
   gives up (measured 3.5 min on 2026-08-21). Phase 30 installs a NetworkManager
   dispatcher hook (`/etc/NetworkManager/dispatcher.d/50-ewe-cast-powersave`)
   that turns `power_save off` on the Wi-Fi interface while any `p2p-*`
   connection is up and back on after. Check it's there and, live,
   `iw dev wlan0 get power_save` should read `off` while casting.
4. **No sound on the TV (audio stays on the laptop).** gnome-network-displays
   makes a null sink (`gnome_network_displays_*`) and streams *its* monitor, but
   never moves your audio into it. The plugin's `cast-audio.sh` (started
   while casting) makes that sink the default and moves live streams
   onto it, restoring your speakers when casting stops. If sound doesn't follow,
   check `pactl get-default-sink` names the `gnome_network_displays` sink while
   casting; set it by hand in `pavucontrol` → Playback / Output Devices if not.
5. **"Connection failed" with nothing else.** The app is terse; the reason is
   in the journal. While casting, the shell tails NetworkManager +
   wpa_supplicant and toasts a translation (TV found · handshake timeout ·
   refused · connected-then-dropped). Raw: `journalctl -f -u NetworkManager -u
   wpa_supplicant`; the app's own debug trace is `~/.local/state/ewe/cast.log`.
   `supplicant-timeout` with no GO-negotiation lines = the TV wasn't listening
   (open Source → Screen Mirroring on it first).

Run the plugin's `cast-check.sh` (`~/.config/ewe/plugins/ewe.cast/`) any
time — it checks all of the above and prints the fix for each.

## Sync says another machine (named like this one) saved newer settings, and Push does nothing

**Symptom.** The desktop says *"Another machine (“laptop”) saved newer
settings"* — often naming **this** computer — every automatic push is
refused, and Sync shows no **Push anyway** or **Restore** to get out of
it.

**Cause (before ewe 0.25.1).** An upload that the server stored but whose
reply never came back (a lid closed mid-push, a dropped Wi-Fi), or a push
whose meta stamp (`ewe.conf.meta.json`) the server refused, left
`~/.local/state/ewe/sync.json` on the old ETag for good: every later push
read this machine's own upload as somebody else's. Sync's Push anyway /
Restore banner never appeared because it keyed on `sync-status`'s `error`,
which only carries transport errors. And the stamp names a machine by
hostname alone, so when two computers share one the message names this one.

**Fix.** Update (0.25.1 records the `sha256` of what it pushed and adopts its
own upload; `sync-status` reports `conflict` and `remote_is_this_machine`;
a refused stamp is a warning, not a failure — see
[EWE-CONF](EWE-CONF.md#sync)). Then once: **Sync → This machine → Push
anyway** (keep this machine's settings) or **Restore** (take the account's).
If two machines share a hostname, rename one (`hostnamectl hostname
desk-laptop`) so backups say who saved them. Check with `ewe-conf
sync-status`: `conflict` should be `null` and `in_sync` true.

## Settings stopped syncing, and nothing says so

**Symptom.** Changes made on this computer never reach the others, with no
message anywhere. `ewe-conf sync-status` answers `"conflict":
"remote-exists"` together with `"remote_is_this_machine": true`, the
`id` in `~/.local/state/ewe/sync.json` is empty, and every line of
`~/.local/state/ewe/sync.log` says `remote-exists`.

**Cause (before ewe 0.57.3).** After a save, ewe-conf records the ETag the
server gives the file. It read the reply's `ETag` header in that exact
spelling; a Nextcloud behind a proxy that lower-cases header names
(Cloudflare) answers `etag`, so the ETag was never found in the reply and
was asked for in a second request, on every save. The one time that request
failed, the record was written with an empty `id`. A record with no id read
as "this computer never synced", and a computer that never synced is refused
while the account holds a file — so every sync after that was refused, for
good.

**Fix.** Update to 0.57.3 or later: the next sync puts it right by itself
(the header is read in any case, and a record with the hash of what it synced
counts as a computer that synced — see [EWE-CONF](EWE-CONF.md#sync)). On an
older version, once: `ewe-conf push --force`. That is safe while
`remote_is_this_machine` is true: the account's copy is this computer's own
last save. Check with `ewe-conf sync-status`: `conflict` should be `null`
and `in_sync` true.

## Insomnia is on, but the screen still goes off after the lid was closed

**Symptom.** With Insomnia on, the lid is closed and opened again (or a
display is unplugged and plugged back). The bar still says Insomnia is on,
yet the computer dims, locks and sleeps as if it were off. Turning it off and
on again changes nothing; only restarting the shell does.

**Cause (before ewe 0.57.4, Insomnia 1.0.3).** Insomnia holds the idle clock
with an inhibitor that sits on a small invisible surface. That surface was on
one display. When the display goes, Hyprland closes the surface for good, and
nothing made another. The shell's own hold (music, a call, fullscreen) had the
same weakness.

Hyprland 0.57 adds a second trap: it looks at an inhibitor when it is made or
removed, and skips one whose surface is not on screen yet. An inhibitor made
together with its surface therefore holds nothing.

**Fix.** Update (0.57.4 keeps one surface per display, made again when the
display returns, and makes the inhibitor only after the surface is drawn).
On an older version, `systemctl --user restart ewe.service` brings Insomnia
back until the next time the lid is closed. Test:
`tests/ewe-insomnia-nest-test.sh`.

## The desktop is a flat dark colour, with no wallpaper

**Symptom.** After signing in on a slow start (the live session from a USB
stick, a new computer's first start) the desktop is black instead of the
wallpaper. `awww query` says `currently displaying: color: 000000`.

**Cause (before ewe 0.57.5).** `wallpaper.sh` started awww's daemon, waited
0.4 seconds and sent the picture once. A daemon that needed longer missed it,
and nothing sent it again.

**Fix.** Update: the script now asks the daemon which displays it has and draws
each one as it appears, for up to half a minute. On an older version,
`~/.config/hypr/scripts/wallpaper.sh --reapply` puts the wallpaper back.
Tests: `tests/ewe-wallpaper-test.sh`, and `tests/ewe-wallpaper-nest-test.sh`
with the real daemon started late.

## Settings says the shell isn't running, but it is

**Symptom.** Settings says the shell isn't running (and greys out what
only applies live) while the bar is plainly there.

**Cause (before ewe 0.25.1).** Settings asked the shell once, when it
opened. A shell restarting at that moment — login, an update, a plugin
install — a `qs ipc --pid` call aimed at a pid the restart had just
replaced, or a call that hung, left the note up for the life of the window.

**Fix.** Update. Settings now asks again whenever its window gets focus and
every 10 s while the shell is not answering, waits at most 3 s per call,
retries a failed `--pid` call once without the pid, and only says "not
running" after two misses in a row. Meanwhile, closing and reopening
Settings clears it; `qs ipc call settings ping` from a terminal answers the
same question.

## Sign-in: no keyring prompt, "keyring not showing up"

The account credential — the Nextcloud app password (RFC-005), and Google's
refresh token when that optional client is configured — lives in the Secret
Service keyring (`gnome-keyring`), which PAM creates and unlocks with your
login password at the greeter. When that works you never see a prompt at all.

**The cause, found 2026-09-03.** Arch's systemd preset *enables*
`gnome-keyring-daemon.socket`. That unit socket-activates the daemon at login
with **no password**, takes `org.freedesktop.secrets` before
`pam_gnome_keyring` can hand its own daemon your login password, and then
restarts it mid-login. One unit produced every reported symptom at once: no
`login` keyring is ever created (so you meet a *"Choose password for new
keyring"* prompt for a **Default keyring** instead of a silent unlock),
several prompts stack up unanswered behind whatever is on screen, and the
first sign-in dies with `keyring-timeout`. In the journal:

```text
sign-in failed: keyring-timeout
Stopping GNOME Keyring daemon... / Started GNOME Keyring daemon.
```

four seconds apart, at login.

`install.sh` phase 30 masks both `gnome-keyring-daemon.socket` and
`gnome-keyring-daemon.service` under `/etc/systemd/user`, leaving PAM as the
only starter; `ewe-setup` applies the same mask at user level, so a machine
installed before this heals itself at the next login without root. D-Bus
activation is left alone on purpose — its `Exec` is
`gnome-keyring-daemon --start`, which attaches to the PAM-started daemon
instead of spawning a second, password-less one.

Check it:

```sh
systemctl --user is-enabled gnome-keyring-daemon.socket   # expect: masked
ls ~/.local/share/keyrings/login.keyring                  # expect: present
```

**You already have a "Default keyring".** The mask stops a new machine from
ever getting one, but it cannot re-key the one you have: that keyring was
created with a password PAM does not know, so it stays locked until you type
it, at every start. Apps keep their passwords in it (it is the `default`), so
the prompt comes back after every boot. Found on the owner's machine
2026-10-18; at that boot two apps also asked at once and gnome-keyring
crashed (`gkd-secret-unlock.c:244 perform_next_unlock: assertion failed`),
and the copy D-Bus started next had no password at all.

With Safe installed (0.3.0+), move everything into `login` and keep the old
keyring as a backup — it asks for the old keyring's password one last time:

```sh
ewe-safe keyring status          # needs_repair: true when default isn't login
ewe-safe keyring repair --dry-run
ewe-safe keyring repair          # copies every item into login; default -> login
```

Safe → Settings → Keyring has the same as a button ("Fix the keyring password
prompt"). Nothing is deleted; remove the old keyring later in Seahorse once
everything works. Without Safe, clear it and let PAM start over:

```sh
ewe-auth keyring-reset      # or: mv ~/.local/share/keyrings{,.bak}
# log out and back in — PAM now creates login.keyring with your login
# password — then sign in again from Sync.
```

The old files are kept in `~/.local/share/keyrings.bak.<timestamp>`.

**Safe as your login unlock.** Safe (the password manager, RFC-008) can open
with your **login password** instead of its master password: turn it on in
Safe → Settings → Security, or `ewe-safe login enable`. With it on, Safe on
this computer is as strong as your login password; your copy in Nextcloud
still needs the master password. It rides in the same `login` keyring
`pam_gnome_keyring` already unlocks at the greeter (above), so when that
keyring is healthy Safe opens at login with no extra prompt — if the keyring
itself is stuck, fix it first (this section). Turn it back off with
`ewe-safe login disable`; the master password always works. `[safe]`
`unlock_at_login` (default true) controls the open-at-login step;
`confirm_cards` (default true) asks for the password again before a card is
filled.

**A prompt appears anyway.** Then it is a genuine request from some app, not
a stuck one — answer it with your **login password**. It is floated, centred
and kept small by a window rule (`dotfiles/hypr/hyprland.lua`; gcr's GTK
dialog has its own minimum width and will not shrink much past 400 px).
Before 0.9.16-2 the first-run Welcome overlay sat above every other window,
the keyring prompt included; Welcome now steps aside while a sign-in runs
and takes input only on its own card.

**The browser never opened** (no tab, "Waiting for the browser…"): the
helper now tries `xdg-open`, then the shipped browser by desktop id, then by
binary, and reports `browser-failed` instead of waiting five minutes. The
sign-in page's link is always available — **Open the sign-in page** /
**Copy the link** in Welcome and in Sync — and is also written to
`$XDG_RUNTIME_DIR/ewe-auth-consent-url` for the length of the attempt.
Command-line tools that open a browser (`gh auth login`, Python's
`webbrowser`) use `$BROWSER`, which the session sets to `gio launch` of the
shipped browser's desktop entry: it returns immediately, where `xdg-open`
would block until the first browser window closes and leave the tool
hanging after the web side already said "authorized".

Diagnose from a terminal: `ewe-auth status` (`keyring_state` is one of
`ok` · `missing` · `locked` · `unavailable`) and `ewe-auth login` (its
stderr carries the `consent-url:` line; the JSON result names the exact
failure). `install.sh --check-only` prints the same keyring notes.

## The laptop hard-freezes (must force power-off)

A full freeze — pointer stuck, keyboard dead, REISUB does nothing — is almost
never the shell itself: Quickshell runs as a respawning user service and
Hyprland crashes back to the greeter. A machine that needs the power button is
a **kernel/driver-level** hang, and on this hardware (Intel Lunar Lake, Arc
140V on the `xe` driver) the GPU/display driver is the prime suspect. The same
platform already needed one workaround in `hyprland.lua` (the CPU-buffer
hardware cursor — see the comment there), and blur has been removed from the
config partly to lower constant GPU load.

### 1. Capture evidence (do this first, after the next freeze)

The installer now enables the **persistent journal** (`/var/log/journal`,
phase 30), so the frozen boot's log survives the forced power-off. After
rebooting:

```bash
journalctl -b -1 -p err --no-pager | tail -60   # errors from the frozen boot
journalctl -b -1 --no-pager | tail -120          # the very last lines before it died
```

What to look for:

| Signature in the log | Meaning |
|---|---|
| `xe … GPU HANG`, `GT reset`, `GuC`, `engine reset`, `wedged` | GPU hang — go to step 2 |
| `drm … flip_done timed out`, `Atomic commit`, `PSR` | display/panel path — go to step 2 (PSR) |
| `Out of memory: Killed process` | OOM, not a driver bug — close/limit the culprit, keep zram |
| `thermal`, `critical temperature` | overheating — check dust/fans, power profile |
| log just *stops* mid-line with nothing above | often PSR/display or firmware — step 2 still worth trying |

### 2. Likely fixes, in order

1. **Update kernel + firmware first.** Lunar Lake support in `xe` matures with
   every release; many freeze reports are fixed by a newer `linux` +
   `linux-firmware` (GuC/DMC firmware ships there). `sudo pacman -Syu`, reboot.

2. **Disable PSR (Panel Self Refresh).** The single most common cause of
   hard display freezes on Lunar Lake laptops. Test it for one boot by adding
   a kernel parameter (edit the line in the bootloader menu, or make it
   permanent in `/etc/kernel/cmdline` / your bootloader config):

   ```
   xe.enable_psr=0
   ```

   If the freezes stop, keep it (costs a little battery). A softer variant to
   try after that: `xe.enable_psr=1` (PSR1 only) or
   `xe.enable_psr2_sel_fetch=0`.

3. **If the log showed GuC/GT resets** rather than PSR/flip lines, also try
   `xe.enable_dc=0` (display C-states off) for a boot.

4. **Make silent freezes logged freezes.** CachyOS boots with `nowatchdog` on
   the kernel command line, which disables hard-lockup detection — a locked-up
   kernel dies without a trace. Removing `nowatchdog` (and adding
   `softlockup_panic=0`) for a few boots lets the watchdog print a backtrace
   to the journal when the next freeze hits, turning "log just stops" into an
   actual culprit line.

5. **Still freezing with no log at all?** Test whether it's suspend-related
   (`s2idle` wake-ups): does it only happen after the lid was closed or the
   machine idled? Then look at `journalctl -b -1 | grep -i -E "suspend|resume|s2idle"`.

Report what `journalctl -b -1` showed when asking for help — with the
persistent journal in place there is finally something to read.

## Bluetooth: pairs from the terminal, not from the desktop

**Symptom.** `bluetoothctl pair XX:XX…` works; tapping the same device in
Quick settings or Settings does nothing, or connects for a second
and drops. Phones never show a "confirm this code" prompt on the PC side.

**Cause.** Pairing needs an `org.bluez.Agent1` in the session to answer
bluez's questions ("does 123456 match?", "type the PIN"). `bluetoothctl`
registers one for itself, which is why the terminal works. Quickshell has
none, blueman-applet is not run in ewe, so before 0.12.6 nothing answered and
bluez failed the pairing silently. The "drops after a second" half was a
device that was paired but never **trusted**.

**Fix (0.12.6).** The shell registers its own default agent (`BtAgent` →
`scripts/bt-agent.py`) and shows the question as a dialog; a tap pairs,
trusts and connects in one go, and a failure now says why under the list.
Check it is up:

```
grep bt-agent ~/.local/state/ewe/*.log        # "registered as default pairing agent"
pacman -Qq python-dbus python-gobject          # the agent's two deps
busctl --system tree org.bluez | grep dev_     # bluez sees the device at all?
```

If the agent line says "not registered", `systemctl restart bluetooth` and
the shell re-registers by itself.

**Still failing?** The error under the device list is bluez's, translated:

- *codes did not match / device refused* — the device wants to pair fresh:
  forget it on **both** sides and start over.
- *not in pairing mode / did not answer* — hold the device's pairing button
  until it blinks; many headsets stop advertising after 60 s.
- *device forgot this computer* — it was paired to another host; phase 30
  sets `JustWorksRepairing = always` so this re-pairs on the next attempt.
- *no matching profile* (audio) — `systemctl --user status wireplumber`;
  PipeWire's bluez plugin is what provides A2DP/HFP.

## "ewe uses too much RAM" / an app opens slowly

Measured on the owner's laptop (Intel Core Ultra, 30 GB, xe graphics) on
2026-11-08 — three causes, all fixed in 0.41 / Komble 0.22:

- **The meter counted the graphics driver's cache.** Kernel 6.18+ lists the
  pool of freed GPU buffers as `GPUReclaim` in `/proc/meminfo`; the driver
  hands it back the moment memory is needed (it went from 4.5 GB to 60 MB on
  its own that afternoon), but `MemAvailable` leaves it out, so every meter
  read it as used. System monitor 2.0.1 counts it as free. Check:
  `grep -E 'MemAvailable|GPU' /proc/meminfo`.
- **AppImages unpacked on every launch.** Google Chrome installed by Komble
  as an AppImage took 1.1-1.3 s to its first window, 0.5 s unpacked. Komble
  0.22 keeps an unpacked copy in `~/.local/share/appimages/.komble-run/` and
  converts existing installs the first time it starts — **open Komble once**
  after upgrading.
- **Memory tuning that did not match zram.** `system/tuning/apply.sh` (run by
  the package upgrade) turns zswap off (zram already compresses), sets
  swappiness 180 / page-cluster 0, huge pages to `madvise`, caps the journal
  at 1 GB and moves the file-index scan out of boot. Check:
  `sysctl vm.swappiness vm.page-cluster; cat /sys/module/zswap/parameters/enabled`.

What is left is what you run. Biggest on that laptop: Steam (~1.4 GB), ewe
browser started at sign-in in the background (~700 MB with no window — its
own settings, Start → **Open when I sign in** and **Keep running after the
last window closes**; off = a slower first window), 1Password (~320 MB).
To see it yourself, per program (proportional, so shared pages count once):

```sh
for p in /proc/[0-9]*; do s=$(awk '/^Pss:/{print $2}' $p/smaps_rollup 2>/dev/null) && echo "$s $(cat $p/comm)"; done \
  | awk '{a[$2]+=$1} END{for(k in a) printf "%6.0f MB  %s\n", a[k]/1024, k}' | sort -rn | head
```

## Chinese, Japanese or Korean text shows as boxes

Before 0.42 ewe installed no CJK font at all, so every such character drew as
a box (tofu). 0.42 depends on `adobe-source-han-sans-otc-fonts` (Source Han
Sans) and its fontconfig rules pick the Japanese, Korean or Traditional
Chinese shapes when the text says its language (Simplified Chinese otherwise).
Check:

```sh
pacman -Q adobe-source-han-sans-otc-fonts
fc-match 'sans-serif:lang=ja'   # → Source Han Sans
fc-match 'sans-serif:lang=ko'   # → Source Han Sans K
```

Apps that were open keep their old font list until restarted. In a terminal
a few characters shared between the languages keep their Chinese shape in
Japanese text (fontconfig's monospace rule); kana and Hangul are always right.

## Game mode does nothing

Two causes before 0.42, both fixed by the package upgrade:

- **GameMode's boost was never allowed.** Its polkit rule only trusts the
  `gamemode` group, which nobody is in, so every request ended "Not
  authorized" (`journalctl --user -u gamemoded | grep -i authoriz`). 0.42
  installs `/etc/polkit-1/rules.d/70-ewe-gamemode.rules` (administrators —
  the `wheel` group — may use it).
- **On integrated graphics a pinned CPU costs frames.** The CPU and the GPU
  share one power budget; GameMode's default (performance governor) starves
  the GPU. `ewe-game setup` writes `~/.config/gamemode.ini` that leaves the
  governor alone when only an integrated GPU is present, and Ultra raises the
  power profile to Performance instead.

Check what ran: `ewe-game status` lists every step of the current session,
with the reason a step was skipped, and `ready` says whether GameMode is
installed, allowed and configured. (Before 2026-12 `boost_allowed` always
said `false`: it looked for the rule in `/etc/polkit-1/rules.d`, which only
root and polkit may read. It now asks polkit itself, with `pkcheck`.) Ultra puts everything back when it turns
off; a game closing never turns off a game mode you turned on yourself.

## A game opens in a window, or on the wrong screen

- **You took it out of fullscreen once.** ewe remembers that per game and
  kind of window: `ewe-game status` lists it under `windowed_apps` (the
  Steam app id and the window's class, `570|dota2`). Make one of its windows
  fullscreen again (Super+F) and it opens fullscreen from then on. Under
  Proton a launcher has the game's class (`steam_app_N`), so taking a
  launcher out of fullscreen counts for the game too — fullscreen the game
  once to undo it.
- **The game display** is the largest external screen that is on, else the
  built-in one. Pick another in Settings → Power → Gaming
  (`desktop.game.display`); `ewe-game status` says which one it uses
  (`display`) and lists them all (`displays`).
- **A launcher stays as it is** on purpose: a floating window smaller than
  half the screen (and not a common game size of 1280x720 or more), or one
  titled like a launcher, setup, configuration, updater or crash reporter
  (or EA, Ubisoft Connect, Battle.net, Riot Client). A browser or helper a
  game opens is no game either: only the game's own program counts — one
  inside a Steam library (`steamapps/common`) or Proton's Wine.
- **The frame cap does nothing:** `fps_cap_why` in `ewe-game status` says
  why — MangoHud missing, or Steam started before the cap was on (restart
  Steam). It applies to games Steam starts, through Vulkan; OpenGL games
  and 32-bit games without lib32-mangohud are not capped.
- **Record a session:** `ewe-game trace` (Ctrl+C to stop) writes one line a
  second to `~/.local/state/ewe/game-trace-*.jsonl` — whether the game went
  straight to the display (`directScanoutTo`), VRR, memory including the
  graphics share (`GPUActive`), GPU clock and throttling, temperature, fan —
  and prints a summary.

## An app keeps pulling me to its workspace (Steam's pop-ups)

Before 0.43 a Window Rules "open on workspace N" moved EVERY window of that
app there, with the focus — and Steam's own toasts (friend online, download
done) are Steam windows, so each one dragged you to Steam's workspace. Since
0.43 such a window opens without taking the focus and goes to its workspace
quietly; you are taken along only when you started the app yourself (a key,
the launcher, the dock), or when it opens on the workspace you are on.
Steam's toasts show where you are, on top, and never take the keyboard.

## Clicking a link in the terminal does nothing

It opened — in the browser window on another workspace, which never came
forward. Since 0.43 an app may come forward when you clicked something in
another app (Hyprland's `focus_on_activate`, checked by an activation token;
X11 apps such as Steam only mark their window urgent: a dot in the bar and
the dock). A plain click opens a link in kitty; inside a program that uses
the mouse (vim, htop, some TUIs) hold `Ctrl` + `Shift` while clicking.

## A file dialog looks like GTK again, or opens behind the app

Since RFC-011 every app's Open, Save and "Open with" is ewe's own picker,
drawn by the shell above every window. A GTK dialog means one of three things:

- **The shell couldn't answer** (it was restarting, or a QML error), so
  `ewe-portal` handed that one request to the GTK dialog on purpose. The next
  dialog should be ewe's again.
- **The app never asks the portal.** GIMP, JetBrains IDEs, Steam, Wine and
  Java apps draw their own dialogs; nothing outside the app can change that.
  Firefox and GTK 3 apps need `GTK_USE_PORTAL=1` (a new session after
  upgrading), and Qt apps need qt6ct's `standard_dialogs=xdgdesktopportal`
  (colorscheme.sh writes it).
- **The routing isn't in place.** Check it:

```sh
ewe-portal status            # routing.ewe must be true, backend_activatable true
journalctl --user -u ewe-portal -n 20   # "GTK dialog for … — <why>"
```

`routing.ewe = false`: run `ewe-setup` (or `install.sh`), then
`systemctl --user restart xdg-desktop-portal`.

## The pointer did not change after Settings → Cursor

Apps kept the cursor theme the session started with. Since 0.43 the session
exports `XCURSOR_THEME=default` (`~/.icons/default`, which follows your
choice), so an app started after the change gets the new pointer; apps that
were already open keep theirs until restarted. A pointer that changes back by
itself was Hyprland writing its startup theme into GSettings
(`cursor.sync_gsettings_theme`, now off). Check:

```sh
gsettings get org.gnome.desktop.interface cursor-theme
cat ~/.icons/default/index.theme   # Inherits=Mocu-… or Ewe-…
```

## Another file manager opens instead of Files

"Show in folder" in a browser or a download list asks D-Bus for
`org.freedesktop.FileManager1`, and until this version the only answer on a
computer that once had Nemo was Nemo's (it calls itself "Files" too). ewe answers
now, per user:

```sh
cat ~/.local/share/dbus-1/services/org.freedesktop.FileManager1.service   # ewe-show-in-files
systemctl --user status ewe-show-in-files
xdg-mime query default inode/directory   # ewe-files-app.desktop
```

A file manager you chose in Settings → Default apps is used instead. `ewe-tidy
review` removes the old one.

## Nemo, if you keep it: "Open in Terminal" does nothing

"Open in Terminal" runs the terminal GSettings names, and Cinnamon's default
(`velocitty` since cinnamon-desktop 6.8) is not installed. ewe's defaults
(`ewe-terminal-here` — kitty on the workspace you are on, whatever a Window
Rule says; no Delete beside Move to Trash; thumbnails up to 50 MB; Compress →
.zip; the broken "Mount archive" hidden) are a dconf system db that only
`install.sh` installed before 0.43 — the package does now. Check:

```sh
ls /etc/dconf/db/ewe.d/ && cat /etc/dconf/profile/user   # system-db:ewe
gsettings get org.cinnamon.desktop.default-applications.terminal exec   # 'ewe-terminal-here'
```

Still `'velocitty'` on 0.43.0: that release wrote the key under
`/org/cinnamon/desktop/default-applications/terminal/`, but the schema's path
is `/org/cinnamon/desktop/applications/terminal/` — 0.43.1 fixes the path.
A value you once set yourself (`dconf read
/org/cinnamon/desktop/applications/terminal/exec`) wins over ewe's;
`dconf reset` it to follow the default. RAR archives need `unarchiver`, and
"Open With" a terminal program needs `xdg-terminal-exec` (both dependencies
since 0.43).
