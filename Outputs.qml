pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Maps connector names (DP-6) to niri's stable output names
// ("Dell Inc. DELL U4025QW 72RVC34", as `niri msg outputs` prints them and
// niri's config matches them). Connector names can change across reboots and
// docking, so config entries may use either form. Re-queried on hotplug.
Singleton {
    id: root

    // connector -> "Make Model Serial"
    property var names: ({})
    // Bars wait for this so a screen is never matched against a stale map.
    property bool loaded: false

    function matches(screen, entry) {
        return entry === screen.name || entry === names[screen.name];
    }

    function matchesAny(screen, list) {
        for (const e of list)
            if (matches(screen, e))
                return true;
        return false;
    }

    property bool pending: false

    function refresh() {
        if (proc.running)
            pending = true;
        else
            proc.running = true;
    }

    Connections {
        target: Quickshell
        function onScreensChanged() {
            settle.restart();
        }
    }

    // Hotplug arrives as a burst of changes; query once it settles.
    Timer {
        id: settle
        interval: 250
        onTriggered: root.refresh()
    }

    // If niri cannot even be started, stop holding the bars back.
    Timer {
        interval: 2000
        running: !root.loaded
        onTriggered: root.loaded = true
    }

    Process {
        id: proc
        running: true
        command: ["niri", "msg", "--json", "outputs"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = {};
                try {
                    const data = JSON.parse(text);
                    for (const k in data) {
                        const o = data[k];
                        // Same format niri uses for output names; missing parts are "Unknown".
                        out[o.name] = [o.make, o.model, o.serial].map(p => p || "Unknown").join(" ");
                    }
                } catch (e) {
                    console.warn("monitor-bar: cannot parse niri outputs:", e);
                }
                root.names = out;
                root.loaded = true;
            }
        }
        onExited: code => {
            // Not niri, or niri not reachable: connector names still work.
            if (code !== 0)
                root.loaded = true;
            if (root.pending) {
                root.pending = false;
                running = true;
            }
        }
    }
}
