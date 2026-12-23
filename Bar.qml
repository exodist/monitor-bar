import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root

    readonly property var cfg: Config.forScreen(screen)
    readonly property var c: Config.cfg.colors
    readonly property string side: ["left", "right", "top", "bottom"].includes(cfg.side) ? cfg.side : "left"
    readonly property bool vertical: side === "left" || side === "right"
    // A bar whose tiles fit in less than the screen's length shrinks to fit
    // them and sits centered along its edge, unless cfg.fill keeps it edge to edge.
    readonly property int contentLength: (vertical ? main.implicitHeight : main.implicitWidth) + 2 * flick.anchors.margins
    readonly property bool centered: !cfg.fill && screen && contentLength < (vertical ? screen.height : screen.width)

    anchors {
        top: side === "top" || (side !== "bottom" && !centered)
        bottom: side === "bottom" || (side !== "top" && !centered)
        left: side === "left" || (side !== "right" && !centered)
        right: side === "right" || (side !== "left" && !centered)
    }

    implicitWidth: vertical ? cfg.width : centered ? contentLength : 0
    implicitHeight: vertical ? (centered ? contentLength : 0) : Math.max(cfg.height, main.implicitHeight + 16)
    exclusiveZone: vertical ? implicitWidth : implicitHeight
    color: "transparent"

    WlrLayershell.namespace: "monitor-bar"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    function fmtRate(b) {
        if (b >= 1e9)
            return (b / 1e9).toFixed(2) + " GB/s";
        if (b >= 1e6)
            return (b / 1e6).toFixed(1) + " MB/s";
        if (b >= 1e3)
            return (b / 1e3).toFixed(0) + " KB/s";
        return b.toFixed(0) + " B/s";
    }

    function fmtSize(b) {
        const u = ["B", "K", "M", "G", "T", "P"];
        let i = 0;
        while (b >= 1024 && i < u.length - 1) {
            b /= 1024;
            i++;
        }
        return (b >= 100 || i === 0 ? b.toFixed(0) : b.toFixed(1)) + u[i];
    }

    // Same bands as the core buckets: <=25 green, <=50 blue, <=75 yellow, >75 red.
    function loadColor(v) {
        return Qt.color(v <= 25 ? c.green : v <= 50 ? c.blue : v <= 75 ? c.yellow : c.red);
    }

    function fmtTemp(t) {
        return t >= 0 ? " " + Math.round(t) + "°" : "";
    }

    function fmtLoad(v) {
        return v.toFixed(v < 10 ? 2 : v < 100 ? 1 : 0);
    }

    function fmtPct(v) {
        return v.toFixed(0) + "%";
    }

    // Tile id -> heading group and component. "multi" tiles lay out several
    // tile-sized pieces themselves (one per filesystem).
    readonly property var catalog: ({
        "cpu": { group: "CPU / GPU", comp: cpuTile },
        "cores": { group: "CPU / GPU", comp: coresTile },
        "gpu": { group: "CPU / GPU", comp: gpuTile },
        "vram": { group: "Memory", comp: vramTile },
        "mem.used": { group: "Memory", comp: memUsedTile },
        "mem.avail": { group: "Memory", comp: memAvailTile },
        "mem.cached": { group: "Memory", comp: memCachedTile },
        "mem.free": { group: "Memory", comp: memFreeTile },
        "net.down": { group: "Network", comp: netDownTile },
        "net.up": { group: "Network", comp: netUpTile },
        "disk.read": { group: "Disk IO", comp: diskReadTile },
        "disk.write": { group: "Disk IO", comp: diskWriteTile },
        "fs": { group: "Filesystems", comp: fsTile, multi: true }
    })

    // cfg.tiles split into runs of consecutive tiles in the same group.
    readonly property var groups: {
        const out = [];
        for (const id of cfg.tiles) {
            const t = catalog[id];
            if (!t) {
                console.warn("monitor-bar: unknown tile:", id);
                continue;
            }
            const last = out[out.length - 1];
            if (last && last.title === t.group)
                last.tiles.push(id);
            else
                out.push({ title: t.group, tiles: [id] });
        }
        return out;
    }

    // Space between tiles in a group, and between groups.
    readonly property int tileSpacing: vertical ? 6 : 10
    readonly property int groupSpacing: vertical ? 4 : 18

    Rectangle {
        anchors.fill: parent
        color: root.c.background
        readonly property int r: root.cfg.radius
        topLeftRadius: root.side === "right" || root.side === "bottom" ? r : 0
        topRightRadius: root.side === "left" || root.side === "bottom" ? r : 0
        bottomLeftRadius: root.side === "right" || root.side === "top" ? r : 0
        bottomRightRadius: root.side === "left" || root.side === "top" ? r : 0
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 8
        contentWidth: main.implicitWidth
        contentHeight: main.implicitHeight
        flickableDirection: root.vertical ? Flickable.VerticalFlick : Flickable.HorizontalFlick
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        // A horizontal bar scrolls sideways with a plain mouse wheel.
        WheelHandler {
            enabled: !root.vertical
            acceptedDevices: PointerDevice.Mouse
            target: null
            onWheel: ev => {
                const d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.angleDelta.x;
                flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, flick.contentX - d));
            }
        }

        GridLayout {
            id: main
            width: root.vertical ? flick.width : implicitWidth
            flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
            rows: root.vertical ? -1 : 1
            columns: root.vertical ? 1 : -1
            rowSpacing: root.groupSpacing
            columnSpacing: root.groupSpacing

            // Optional title (the machine shown, for a remote bar), "offline" while its stream is down
            Section {
                visible: root.cfg.title !== ""
                Layout.fillWidth: root.vertical
                Layout.alignment: Qt.AlignTop | Qt.AlignLeft
                title: root.cfg.title
                value: Stats.remote && !Stats.remoteUp ? "offline" : ""
            }

            Repeater {
                model: root.groups

                // Heading over a run of tiles laid out along the bar.
                ColumnLayout {
                    id: group
                    required property var modelData
                    Layout.fillWidth: root.vertical
                    Layout.alignment: Qt.AlignTop | Qt.AlignLeft
                    spacing: 4

                    Section {
                        title: group.modelData.title
                        value: group.modelData.title === "Memory" ? root.fmtSize(Stats.memTotal) : ""
                    }

                    GridLayout {
                        Layout.fillWidth: root.vertical
                        flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
                        rows: root.vertical ? -1 : 1
                        columns: root.vertical ? 1 : -1
                        rowSpacing: root.tileSpacing
                        columnSpacing: root.tileSpacing

                        Repeater {
                            model: group.modelData.tiles

                            Loader {
                                required property var modelData
                                readonly property var tile: root.catalog[modelData]
                                sourceComponent: tile.comp
                                visible: item !== null && item.shown !== false
                                Layout.fillWidth: root.vertical
                                Layout.preferredWidth: root.vertical || tile.multi ? -1 : root.cfg.tileWidth
                                Layout.alignment: Qt.AlignTop | Qt.AlignLeft
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: cpuTile
        ColumnLayout {
            spacing: 4
            Metric {
                label: "CPU" + root.fmtTemp(Stats.cpuTemp)
                value: root.fmtPct(Stats.cpu)
                color: root.loadColor(Stats.cpu)
                colorFor: root.loadColor
                values: Stats.cpuHist
            }
            Metric {
                label: "Load"
                value: Stats.loadAvg.map(root.fmtLoad).join(" ")
            }
        }
    }

    Component {
        id: coresTile
        ColumnLayout {
            spacing: 4
            Repeater {
                model: [
                    { label: "Cores ≤25%", color: root.c.green },
                    { label: "Cores ≤50%", color: root.c.blue },
                    { label: "Cores ≤75%", color: root.c.yellow },
                    { label: "Cores >75%", color: root.c.red }
                ]
                Metric {
                    required property var modelData
                    required property int index
                    label: modelData.label
                    value: Stats.coreBuckets[index]
                    color: modelData.color
                }
            }
        }
    }

    Component {
        id: gpuTile
        Metric {
            readonly property bool shown: Stats.gpu >= 0
            label: "GPU" + root.fmtTemp(Stats.gpuTemp) + (Stats.gpuPower >= 0 ? " " + Stats.gpuPower.toFixed(1) + "W" : "")
            value: root.fmtPct(Stats.gpu)
            color: root.loadColor(Stats.gpu)
            colorFor: root.loadColor
            values: Stats.gpuHist
        }
    }

    Component {
        id: vramTile
        ColumnLayout {
            readonly property bool shown: Stats.vramTotal > 0 || Stats.gttTotal > 0
            spacing: 4
            Metric {
                label: "VRAM " + root.fmtSize(Stats.vramUsed) + "/" + root.fmtSize(Stats.vramTotal)
                visible: Stats.vramTotal > 0
                value: root.fmtPct(Stats.pct(Stats.vramUsed, Stats.vramTotal))
                color: root.c.gpu
                values: Stats.vramHist
            }
            Metric {
                label: "GTT " + root.fmtSize(Stats.gttUsed) + "/" + root.fmtSize(Stats.gttTotal)
                visible: Stats.gttTotal > 0
                value: root.fmtPct(Stats.pct(Stats.gttUsed, Stats.gttTotal))
                color: root.c.gpu
            }
        }
    }

    Component {
        id: memUsedTile
        Metric {
            label: "Used " + root.fmtSize(Stats.memUsed)
            value: root.fmtPct(Stats.pct(Stats.memUsed, Stats.memTotal))
            color: root.c.ram
            values: Stats.memUsedHist
        }
    }

    Component {
        id: memAvailTile
        Metric {
            label: "Avail " + root.fmtSize(Stats.memAvail)
            value: root.fmtPct(Stats.pct(Stats.memAvail, Stats.memTotal))
            color: root.c.ram
            values: Stats.memAvailHist
        }
    }

    Component {
        id: memCachedTile
        Metric {
            label: "Cached " + root.fmtSize(Stats.memCached)
            value: root.fmtPct(Stats.pct(Stats.memCached, Stats.memTotal))
            color: root.c.ram
            values: Stats.memCachedHist
        }
    }

    Component {
        id: memFreeTile
        Metric {
            label: "Free " + root.fmtSize(Stats.memFree)
            value: root.fmtPct(Stats.pct(Stats.memFree, Stats.memTotal))
            color: root.c.ram
            values: Stats.memFreeHist
        }
    }

    Component {
        id: netDownTile
        Metric {
            label: "Down"
            value: root.fmtRate(Stats.netDown)
            color: root.c.net
            values: Stats.netDownHist
            max: 0
            minScale: 10240
        }
    }

    Component {
        id: netUpTile
        Metric {
            label: "Up"
            value: root.fmtRate(Stats.netUp)
            color: root.c.net
            values: Stats.netUpHist
            max: 0
            minScale: 10240
        }
    }

    Component {
        id: diskReadTile
        Metric {
            label: "Read"
            value: root.fmtRate(Stats.diskRead)
            color: root.c.disk
            values: Stats.diskReadHist
            max: 0
            minScale: 102400
        }
    }

    Component {
        id: diskWriteTile
        Metric {
            label: "Write"
            value: root.fmtRate(Stats.diskWrite)
            color: root.c.disk
            values: Stats.diskWriteHist
            max: 0
            minScale: 102400
        }
    }

    // One tile per filesystem.
    Component {
        id: fsTile
        GridLayout {
            flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
            rows: root.vertical ? -1 : 1
            columns: root.vertical ? 1 : -1
            rowSpacing: root.tileSpacing
            columnSpacing: root.tileSpacing

            Repeater {
                model: Stats.filesystems
                ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: root.vertical
                    Layout.preferredWidth: root.vertical ? -1 : root.cfg.tileWidth
                    Layout.alignment: Qt.AlignTop
                    spacing: 1

                    Label {
                        Layout.fillWidth: true
                        text: modelData.mount
                        elide: Text.ElideMiddle
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            text: root.fmtSize(modelData.used) + " / " + root.fmtSize(modelData.size)
                            color: root.c.dim
                        }
                        Label {
                            text: root.fmtPct(Stats.pct(modelData.used, modelData.size))
                            color: root.c.disk
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 3
                        color: Qt.alpha(root.c.disk, 0.15)
                        Rectangle {
                            height: parent.height
                            width: parent.width * Math.min(1, modelData.used / modelData.size)
                            color: root.c.disk
                        }
                    }
                }
            }
        }
    }
}
