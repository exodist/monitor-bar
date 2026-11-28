pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Loads config.json from the shell directory, merged over defaults.
// The file is watched; edits apply live.
Singleton {
    id: root

    readonly property var defaults: ({
        // Outputs by connector ("DP-1") or niri name ("Make Model Serial"),
        // as `niri msg outputs` prints them. Empty list = all screens.
        screens: [],
        excludeScreens: [],
        side: "left",            // "left" or "right"
        width: 170,
        interval: 1000,          // ms between live samples (CPU, GPU, RAM, net, disk IO)
        diskInterval: 10000,     // ms between filesystem usage samples (df)
        history: 60,             // samples kept per graph
        graphHeight: 26,
        fontFamily: "monospace",
        fontSize: 11,
        radius: 12,              // corner radius on the edge facing away from the screen edge
        gpu: "auto",             // "auto", "none", or a DRM device dir, e.g. "/sys/class/drm/card1/device"
        cpuTemp: "auto",         // "auto", "none", or a hwmon temp*_input path
        filesystems: {
            include: [],         // mountpoints; non-empty = show only these, in this order
            exclude: [],         // mountpoint globs, e.g. "/var/*"
            show: [],            // mountpoints always shown, even when dedupe would hide them
            excludeTypes: ["tmpfs", "devtmpfs", "efivarfs", "overlay", "squashfs", "ramfs", "devpts", "proc", "sysfs", "cgroup2", "fuse.portal", "fuse.gvfsd-fuse"],
            dedupeBySource: true // btrfs subvolumes etc: one row per device
        },
        colors: {
            background: "#14161b",
            text: "#d8dee9",
            dim: "#7b8394",
            separator: "#2a2f3a",
            cpu: "#88c0d0",
            gpu: "#b48ead",
            ram: "#a3be8c",
            net: "#ebcb8b",
            disk: "#81a1c1",
            green: "#4caf50",
            blue: "#42a5f5",
            yellow: "#fdd835",
            red: "#ef5350"
        }
    })

    property var cfg: defaults
    // Bars wait for this so defaults never briefly apply to every screen.
    property bool loaded: false

    function merge(base, over) {
        if (over === null || over === undefined)
            return base;
        if (typeof base !== "object" || Array.isArray(base) || typeof over !== "object" || Array.isArray(over))
            return over;
        const out = {};
        for (const k in base)
            out[k] = base[k];
        for (const k in over)
            out[k] = k in base ? merge(base[k], over[k]) : over[k];
        return out;
    }

    FileView {
        path: Quickshell.shellPath("config.json")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.cfg = root.merge(root.defaults, JSON.parse(text()));
            } catch (e) {
                console.warn("monitor-bar: bad config.json:", e);
            }
            root.loaded = true;
        }
        onLoadFailed: {
            root.cfg = root.defaults;
            root.loaded = true;
        }
    }
}
