import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root

    readonly property var c: Config.cfg.colors
    readonly property bool onRight: Config.cfg.side === "right"

    anchors {
        top: true
        bottom: true
        left: !onRight
        right: onRight
    }

    implicitWidth: Config.cfg.width
    exclusiveZone: implicitWidth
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

    Rectangle {
        anchors.fill: parent
        color: root.c.background
        topLeftRadius: root.onRight ? Config.cfg.radius : 0
        bottomLeftRadius: root.onRight ? Config.cfg.radius : 0
        topRightRadius: root.onRight ? 0 : Config.cfg.radius
        bottomRightRadius: root.onRight ? 0 : Config.cfg.radius
    }

    Flickable {
        anchors.fill: parent
        anchors.margins: 8
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: col
            width: parent.width
            spacing: 4

            Section { title: "CPU / GPU" }

            Metric {
                label: "CPU" + root.fmtTemp(Stats.cpuTemp)
                value: root.fmtPct(Stats.cpu)
                color: root.loadColor(Stats.cpu)
                colorFor: root.loadColor
                values: Stats.cpuHist
            }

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

            // Proportional strip of the four buckets.
            Row {
                Layout.fillWidth: true
                Layout.preferredHeight: 4
                Repeater {
                    model: [root.c.green, root.c.blue, root.c.yellow, root.c.red]
                    Rectangle {
                        required property var modelData
                        required property int index
                        height: 4
                        width: Stats.coreCount > 0 ? col.width * Stats.coreBuckets[index] / Stats.coreCount : 0
                        color: modelData
                    }
                }
            }

            Metric {
                Layout.topMargin: 2
                label: "Load"
                value: Stats.loadAvg.map(root.fmtLoad).join(" ")
            }

            Metric {
                Layout.topMargin: 6
                label: "GPU" + root.fmtTemp(Stats.gpuTemp) + (Stats.gpuPower >= 0 ? " " + Stats.gpuPower.toFixed(1) + "W" : "")
                visible: Stats.gpu >= 0
                value: root.fmtPct(Stats.gpu)
                color: root.loadColor(Stats.gpu)
                colorFor: root.loadColor
                values: Stats.gpuHist
            }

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

            Section { title: "Memory" }

            Metric {
                label: "Total"
                value: root.fmtSize(Stats.memTotal)
            }
            Metric {
                label: "Used " + root.fmtSize(Stats.memUsed)
                value: root.fmtPct(Stats.pct(Stats.memUsed, Stats.memTotal))
                color: root.c.ram
                values: Stats.memUsedHist
            }
            Metric {
                label: "Avail " + root.fmtSize(Stats.memAvail)
                value: root.fmtPct(Stats.pct(Stats.memAvail, Stats.memTotal))
                color: root.c.ram
                values: Stats.memAvailHist
            }
            Metric {
                label: "Cached " + root.fmtSize(Stats.memCached)
                value: root.fmtPct(Stats.pct(Stats.memCached, Stats.memTotal))
                color: root.c.ram
                values: Stats.memCachedHist
            }
            Metric {
                label: "Free " + root.fmtSize(Stats.memFree)
                value: root.fmtPct(Stats.pct(Stats.memFree, Stats.memTotal))
                color: root.c.ram
                values: Stats.memFreeHist
            }

            Section { title: "Network" }

            Metric {
                label: "Down"
                value: root.fmtRate(Stats.netDown)
                color: root.c.net
                values: Stats.netDownHist
                max: 0
                minScale: 10240
            }
            Metric {
                label: "Up"
                value: root.fmtRate(Stats.netUp)
                color: root.c.net
                values: Stats.netUpHist
                max: 0
                minScale: 10240
            }

            Section { title: "Disk IO" }

            Metric {
                label: "Read"
                value: root.fmtRate(Stats.diskRead)
                color: root.c.disk
                values: Stats.diskReadHist
                max: 0
                minScale: 102400
            }
            Metric {
                label: "Write"
                value: root.fmtRate(Stats.diskWrite)
                color: root.c.disk
                values: Stats.diskWriteHist
                max: 0
                minScale: 102400
            }

            Section { title: "Filesystems" }

            Repeater {
                model: Stats.filesystems
                ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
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
