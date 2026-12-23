# monitor-bar

A system-monitor bar for any edge of a screen, built on
[Quickshell](https://quickshell.org) for the niri compositor. It shows a
btop-style summary as a vertical strip on the left or right, or a horizontal
strip on the top or bottom, configurable per screen:

- **CPU**: total load with graph, temperature, per-core load buckets
  (≤25% green, ≤50% blue, ≤75% yellow, >75% red), load average
- **GPU**: load with graph, temperature, power, VRAM and GTT usage
- **Memory**: total (in the heading), used, available, cached, free (each % + graph)
- **Network**: down/up rates summed across physical NICs (no loopback,
  bridges, VPNs, or VM interfaces)
- **Disk IO**: read/write rates summed across whole physical disks
- **Filesystems**: used/total per mount

CPU and GPU graphs color each sample by the same bands as the core buckets.

The bar is a layer-shell panel with an exclusive zone, so niri reserves its
strip of the screen the same way it does for a top bar.

The display is made of tiles (see [Tiles](#tiles)). On the left or right
they stack down the bar; on the top or bottom they sit side by side, the bar
is as tall as the tallest tile, and it scrolls sideways (mouse wheel) when
the tiles do not fit. On any side, a bar whose tiles fit in less than the
screen's length is only as long as they need and sits centered.

## Requirements

- Quickshell (`qs`)
- A Wayland compositor with wlr-layer-shell (tested on niri)
- Linux `/proc` and sysfs. GPU stats use the amdgpu sysfs interface
  (`gpu_busy_percent`, `mem_info_*`); on other GPUs the GPU rows are hidden.
- `df` from coreutils

No other languages or helpers are needed; it is all QML and JavaScript.

## Running

```sh
qs -p /path/to/monitor-bar
```

Add `-d` to detach. Stop it with:

```sh
qs kill -p /path/to/monitor-bar
```

Edits to the QML files and to `config.json` are picked up live.

### Start with niri

In `~/.config/niri/config.kdl`:

```kdl
spawn-at-startup "qs" "-p" "/path/to/monitor-bar"
```

## Configuration

`config.json` in the project directory is merged over the defaults in
`Config.qml`, so it only needs the keys you want to change. It is not
tracked; start from the sample:

```sh
cp config.json.sample config.json
```

Without a `config.json` the defaults apply, including a bar on every screen.
Example:

```json
{
    "screens": ["Dell Inc. DELL U4025QW 72RVC34"],
    "side": "left",
    "width": 170,
    "perScreen": {
        "eDP-1": { "side": "bottom", "tileWidth": 150 }
    }
}
```

| Key | Default | Meaning |
|---|---|---|
| `screens` | `[]` | Outputs to show the bar on, by connector or niri name (see below). Empty = all. |
| `excludeScreens` | `[]` | Outputs to never show the bar on, same forms as `screens`. |
| `side` | `"left"` | `"left"`, `"right"`, `"top"`, or `"bottom"`. |
| `width` | `170` | Bar width in logical pixels, on the left or right. |
| `height` | `0` | Minimum bar height on the top or bottom. The bar grows to fit the tallest tile. |
| `tileWidth` | `170` | Width of each tile on the top or bottom. |
| `fill` | `false` | Keep the bar the whole length of its edge even when the tiles need less (otherwise it shrinks and centers). |
| `tiles` | all | Tile ids to show, in order. See [Tiles](#tiles). |
| `perScreen` | `{}` | Layout overrides per output. See [Per-screen layout](#per-screen-layout). |
| `interval` | `1000` | ms between live samples (CPU, GPU, RAM, net, disk IO). |
| `diskInterval` | `10000` | ms between filesystem usage samples. |
| `history` | `60` | Samples kept per graph. |
| `graphHeight` | `26` | Graph height in pixels. |
| `fontFamily` | `"monospace"` | |
| `fontSize` | `11` | Pixel size. |
| `radius` | `12` | Corner radius on the corners away from the screen edge. |
| `gpu` | `"auto"` | `"auto"`, `"none"`, or a DRM device dir such as `/sys/class/drm/card1/device`. |
| `cpuTemp` | `"auto"` | `"auto"`, `"none"`, or a hwmon `temp*_input` path. Auto picks k10temp, coretemp, or zenpower. |
| `remote` | `[]` | Command prefix that runs a shell command on another machine, e.g. `["ssh", "host"]`. Non-empty = show that machine's stats. See [Remote machine](#remote-machine). |
| `title` | `""` | Heading at the top of the bar, e.g. the remote machine's name. Empty = none. |
| `filesystems.include` | `[]` | If non-empty, show only these mountpoints, in this order. |
| `filesystems.exclude` | `[]` | Mountpoint globs to hide, e.g. `"/var/*"`. |
| `filesystems.show` | `[]` | Mountpoints always shown, even when dedupe would hide them. |
| `filesystems.excludeTypes` | pseudo filesystems | Filesystem types to skip (tmpfs, overlay, ...). |
| `filesystems.dedupeBySource` | `true` | One row per device; for btrfs subvolumes the shortest mountpoint wins. |
| `colors.*` | see `Config.qml` | Section colors and the four load-band colors. |

### Selecting screens

Entries in `screens` and `excludeScreens` can be either form `niri msg outputs`
prints:

```
Output "Dell Inc. DELL U4025QW 72RVC34" (DP-6)
```

- The niri name, `"Dell Inc. DELL U4025QW 72RVC34"` (make, model, serial).
  This follows the monitor, so prefer it: connector names like `DP-6` can
  change between reboots and dock/undock cycles. It is the same string niri's
  own `output "..."` blocks match.
- The connector, `"DP-6"`.

The same forms are used as keys in `perScreen`.

The niri names come from `niri msg --json outputs`, re-queried whenever a
screen is added or removed. Without niri, only connector names match.

### Per-screen layout

`perScreen` maps an output (connector or niri name) to keys merged over the
top level for that screen. Only layout keys apply per screen: `side`,
`width`, `height`, `tileWidth`, `fill`, `tiles`, and `radius`. For example, a bar on
the left of every screen except the laptop panel, which gets it along the
bottom with fewer tiles:

```json
{
    "side": "left",
    "perScreen": {
        "eDP-1": {
            "side": "bottom",
            "tileWidth": 150,
            "tiles": ["cores", "cpu", "gpu", "mem.used", "net.down", "net.up", "fs"]
        }
    }
}
```

### Remote machine

With `remote` set, the bar shows another machine's stats instead of this
one's. It runs the `remote` command once with a shell command appended (as a
single argument, the way `ssh` takes one) and keeps it running: a small `sh`
loop on the other machine prints its `/proc` and sysfs readings every
`interval`, and `df` every `diskInterval`. Nothing needs installing there
beyond `sh`, `cat`, and coreutils `df`; `gpu` and `cpuTemp` paths are the
remote machine's.

```json
{
    "remote": ["ssh", "-o", "BatchMode=yes", "-o", "ServerAliveInterval=15", "bigbox"],
    "title": "bigbox"
}
```

Use a key that needs no passphrase or an agent, since nobody is there to type
one. If the command ends (the machine sleeps, the network drops), the bar
retries every 10 seconds; while no data arrives the title reads `offline`.
Rates are computed from the remote machine's uptime, so network delays don't
skew them.

### Tiles

| Id | Group | Shows |
|---|---|---|
| `cores` | CPU / GPU | Core counts per load band |
| `cpu` | CPU / GPU | CPU load + temperature, graph, load average |
| `gpu` | CPU / GPU | GPU load, temperature, power, graph |
| `mem.used` | Memory | Used + graph |
| `mem.avail` | Memory | Available + graph |
| `mem.cached` | Memory | Cached + graph |
| `mem.free` | Memory | Free + graph |
| `vram` | Memory | VRAM usage + graph, GTT usage |
| `net.down` | Network | Download rate + graph |
| `net.up` | Network | Upload rate + graph |
| `disk.read` | Disk IO | Read rate + graph |
| `disk.write` | Disk IO | Write rate + graph |
| `fs` | Filesystems | One tile per filesystem |

Consecutive tiles in the same group share a heading. GPU tiles hide
themselves when there is no supported GPU.

## Layout

| File | Purpose |
|---|---|
| `shell.qml` | Entry point; creates one bar per selected screen. |
| `Config.qml` | Defaults, loads and watches `config.json`. |
| `Outputs.qml` | Maps connectors to niri output names for screen selection. |
| `Stats.qml` | All sampling and history, local or through `remote`. |
| `Bar.qml` | The panel window, its tiles, and their layout. |
| `Metric.qml`, `Graph.qml`, `Section.qml`, `Label.qml` | Display pieces. |
