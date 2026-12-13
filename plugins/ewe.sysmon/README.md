# System monitor — an ewe plugin

`ewe.sysmon` — first-party, shipped inside the ewe payload.

CPU, memory and internet speed in the bar. Click the readout for the
details, and put the same card on your desktop if you want it.

Install: Komble → Plugins, or

    ewe-plugin install ewe.sysmon

## What you get

- **In the bar** — a small readout, on by default: `7%  39%  ↓ 1.2 MB/s`.
  *In the bar* chooses what it shows: all three, CPU + memory, or only the
  speed (then download and upload). *Show in the bar* is ewe's own switch
  (Komble → Plugins → System monitor, or `ewe-plugin bar ewe.sysmon off`).
- **The card** — click the readout: CPU with the last minute as a line,
  memory ("6.1 GB of 15.5 GB", how much of it the graphics hold, how much is
  in swap — see *Graphics memory* below), and the internet:
  download, upload and the connection they go through ("Wi-Fi · home",
  "Ethernet", "VPN", "Offline"). The cog opens the plugin in Komble.
- **On the desktop** — the same numbers as a desktop widget. Off until you
  turn it on: the card's *Show on desktop* switch, or *Show on the desktop*
  in Komble. Both are ewe's own switch (`ewe-plugin place ewe.sysmon
  --visible on|off`), so they always agree. Drag it, pin it above your
  windows or lock it like any widget.

Speeds are in MB/s like downloads (1024-based, as browsers count) or, with
*Speed in* set to Mbit/s, in bits like speed tests (1000-based).

    ewe-plugin set ewe.sysmon bar_shows "CPU + memory"    # "All three" | "CPU + memory" | "Speed"
    ewe-plugin set ewe.sysmon speed_unit Mbit/s           # "MB/s" | "Mbit/s"

Since 2.0.0 the plugin is no longer in Quick settings (the CPU and memory
tile is gone); the readout opens its own card instead.

## Graphics memory

On a computer whose GPU is the processor's own (an Intel or AMD laptop), the
GPU has no memory of its own: it borrows RAM. Since kernel 6.18
`/proc/meminfo` says how much — `GPUActive` (held by the graphics right
now) and `GPUReclaim` (the driver's cache of freed buffers, handed back
under pressure like file cache).

- **Used** leaves `GPUReclaim` out (since 2.0.1): it is free memory in all
  but name — on an Intel laptop it made 4.5 GB look used that no program held.
- **For graphics** is `GPUActive`, the part of *used* the GPU holds: the
  card's caption says "28% in use · 1.1 GB for graphics · swap empty", the
  desktop widget shows it under the total, and the bar readout's tooltip
  "memory 28% (1.1 GB for graphics)".

On older kernels there are no such lines and nothing changes: no graphics
share, *used* as before. A GPU the counters do not see (most discrete cards)
reports 0, and the share stays hidden.

## How it measures

Nothing is sampled unless something shows it: the readout while its bar is
up, the card while it is open, the widget while it is on the desktop. Then
every 1.5 s while the card or the widget is up (3 s with the bar readout
alone; both doubled on battery), one `sh` process (`sample.sh`) reads
`/proc/stat`, `/proc/meminfo` (with `GPUActive` and `GPUReclaim` where the
kernel has them), the default route (`/proc/net/route`, lowest
metric), that interface's byte counters (`/proc/net/dev`) and the clock
(`/proc/uptime`), and prints one JSON object. The speed is the change in
the counters over the real time between two samples; there is none on the
first sample, after the connection changed interface, or after a counter
reset. Wi-Fi is told from `/sys/class/net/<if>/wireless`; the network name
comes from the shell's own network reading.

`./test.sh` checks `sample.sh` against fixture files (`SYSMON_STAT`,
`SYSMON_MEMINFO`, `SYSMON_ROUTE`, `SYSMON_NETDEV`, `SYSMON_UPTIME`,
`SYSMON_SYSNET`) and once against the real machine.

IPC: `qs ipc call ewe.sysmon toggle|hide` opens or closes the card (under
the readout on the focused screen). Needs only `sh`.
