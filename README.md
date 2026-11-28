# monitor-bar

A narrow system-monitor bar for the side of a screen, built on
[Quickshell](https://quickshell.org) for the niri compositor. It shows a
btop-style summary in a vertical strip:

- **CPU**: total load with graph, temperature, per-core load buckets
  (≤25% green, ≤50% blue, ≤75% yellow, >75% red), load average
- **GPU**: load with graph, temperature, power, VRAM and GTT usage
- **Memory**: total, used, available, cached, free (each % + graph)
- **Network**: down/up rates summed across physical NICs (no loopback,
  bridges, VPNs, or VM interfaces)
- **Disk IO**: read/write rates summed across whole physical disks
- **Filesystems**: used/total per mount

CPU and GPU graphs color each sample by the same bands as the core buckets.

The bar is a layer-shell panel with an exclusive zone, so niri reserves its
strip of the screen the same way it does for a top bar.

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
    "filesystems": {
        "show": ["/home"]
    }
}
```

| Key | Default | Meaning |
|---|---|---|
| `screens` | `[]` | Outputs to show the bar on, by connector or niri name (see below). Empty = all. |
| `excludeScreens` | `[]` | Outputs to never show the bar on, same forms as `screens`. |
| `side` | `"left"` | `"left"` or `"right"`. |
| `width` | `170` | Bar width in logical pixels. |
| `interval` | `1000` | ms between live samples (CPU, GPU, RAM, net, disk IO). |
| `diskInterval` | `10000` | ms between filesystem usage samples. |
| `history` | `60` | Samples kept per graph. |
| `graphHeight` | `26` | Graph height in pixels. |
| `fontFamily` | `"monospace"` | |
| `fontSize` | `11` | Pixel size. |
| `radius` | `12` | Corner radius on the edge away from the screen edge. |
| `gpu` | `"auto"` | `"auto"`, `"none"`, or a DRM device dir such as `/sys/class/drm/card1/device`. |
| `cpuTemp` | `"auto"` | `"auto"`, `"none"`, or a hwmon `temp*_input` path. Auto picks k10temp, coretemp, or zenpower. |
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

The niri names come from `niri msg --json outputs`, re-queried whenever a
screen is added or removed. Without niri, only connector names match.

## Layout

| File | Purpose |
|---|---|
| `shell.qml` | Entry point; creates one bar per selected screen. |
| `Config.qml` | Defaults, loads and watches `config.json`. |
| `Outputs.qml` | Maps connectors to niri output names for screen selection. |
| `Stats.qml` | All sampling and history. |
| `Bar.qml` | The panel window and its rows. |
| `Metric.qml`, `Graph.qml`, `Section.qml`, `Label.qml` | Display pieces. |
