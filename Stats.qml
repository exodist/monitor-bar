pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Samples /proc and sysfs on a timer and keeps history for the graphs.
Singleton {
    id: root

    readonly property int historyLen: Config.cfg.history

    // CPU
    property real cpu: 0
    property var cpuHist: []
    property var coreBuckets: [0, 0, 0, 0] // <=25, <=50, <=75, >75
    property int coreCount: 0
    property var loadAvg: [0, 0, 0]
    property real cpuTemp: -1 // °C, -1 = unavailable
    property string cpuTempPath: ""

    // GPU (-1 = unavailable)
    property real gpu: -1
    property var gpuHist: []
    property string gpuDev: ""   // e.g. /sys/class/drm/card1/device
    property string gpuHwmon: "" // hwmon dir under gpuDev
    property real gpuTemp: -1
    property real gpuPower: -1   // watts
    property real vramUsed: 0
    property real vramTotal: 0
    property var vramHist: []
    property real gttUsed: 0
    property real gttTotal: 0

    // RAM, bytes
    property real memTotal: 0
    property real memUsed: 0
    property real memAvail: 0
    property real memCached: 0
    property real memFree: 0
    property var memUsedHist: []
    property var memAvailHist: []
    property var memCachedHist: []
    property var memFreeHist: []

    // Network, bytes/sec across physical interfaces
    property real netDown: 0
    property real netUp: 0
    property var netDownHist: []
    property var netUpHist: []
    property var physIfaces: []

    // Disk IO, bytes/sec across physical disks
    property real diskRead: 0
    property real diskWrite: 0
    property var diskReadHist: []
    property var diskWriteHist: []
    property var physDisks: []

    // Filesystems: [{ source, type, mount, used, size }]
    property var filesystems: []

    property var _prevCpu: null
    property var _prevNet: null
    property real _prevNetTime: 0
    property var _prevDisk: null
    property real _prevDiskTime: 0

    function push(arr, v) {
        const out = arr.slice(Math.max(0, arr.length - historyLen + 1));
        out.push(v);
        return out;
    }

    function pct(part, total) {
        return total > 0 ? 100 * part / total : 0;
    }

    function sampleCpu() {
        statFile.reload();
        const cur = {};
        for (const line of statFile.text().split("\n")) {
            if (!line.startsWith("cpu"))
                continue;
            const f = line.trim().split(/\s+/);
            // user nice system idle iowait irq softirq steal
            const n = f.slice(1, 9).map(Number);
            const total = n.reduce((a, b) => a + b, 0);
            cur[f[0]] = { idle: n[3] + n[4], total: total };
        }

        if (root._prevCpu) {
            const prev = root._prevCpu;
            const usage = k => {
                const dt = cur[k].total - prev[k].total;
                return dt > 0 ? 100 * (1 - (cur[k].idle - prev[k].idle) / dt) : 0;
            };
            root.cpu = usage("cpu");
            root.cpuHist = push(root.cpuHist, root.cpu);

            const b = [0, 0, 0, 0];
            let count = 0;
            for (const k in cur) {
                if (k === "cpu" || !prev[k])
                    continue;
                const u = usage(k);
                b[u <= 25 ? 0 : u <= 50 ? 1 : u <= 75 ? 2 : 3]++;
                count++;
            }
            root.coreBuckets = b;
            root.coreCount = count;
        }
        root._prevCpu = cur;
    }

    function sampleMem() {
        memFile.reload();
        const m = {};
        for (const line of memFile.text().split("\n")) {
            const match = line.match(/^(\w+):\s+(\d+)/);
            if (match)
                m[match[1]] = Number(match[2]) * 1024;
        }
        root.memTotal = m.MemTotal || 0;
        root.memAvail = m.MemAvailable || 0;
        root.memFree = m.MemFree || 0;
        root.memCached = (m.Cached || 0) + (m.SReclaimable || 0);
        root.memUsed = root.memTotal - root.memAvail;

        root.memUsedHist = push(root.memUsedHist, pct(root.memUsed, root.memTotal));
        root.memAvailHist = push(root.memAvailHist, pct(root.memAvail, root.memTotal));
        root.memCachedHist = push(root.memCachedHist, pct(root.memCached, root.memTotal));
        root.memFreeHist = push(root.memFreeHist, pct(root.memFree, root.memTotal));
    }

    function sampleNet() {
        netFile.reload();
        const now = Date.now();
        let rx = 0, tx = 0;
        for (const line of netFile.text().split("\n")) {
            const idx = line.indexOf(":");
            if (idx < 0)
                continue;
            const name = line.slice(0, idx).trim();
            if (root.physIfaces.indexOf(name) < 0)
                continue;
            const f = line.slice(idx + 1).trim().split(/\s+/);
            rx += Number(f[0]);
            tx += Number(f[8]);
        }

        if (root._prevNet && root._prevNet.ifaces === root.physIfaces.join(",")) {
            const dt = (now - root._prevNetTime) / 1000;
            if (dt > 0) {
                root.netDown = Math.max(0, (rx - root._prevNet.rx) / dt);
                root.netUp = Math.max(0, (tx - root._prevNet.tx) / dt);
                root.netDownHist = push(root.netDownHist, root.netDown);
                root.netUpHist = push(root.netUpHist, root.netUp);
            }
        }
        root._prevNet = { rx: rx, tx: tx, ifaces: root.physIfaces.join(",") };
        root._prevNetTime = now;
    }

    // Reads a number from a sysfs file; NaN if unreadable.
    function readNum(fv) {
        if (!fv.path)
            return NaN;
        fv.reload();
        return parseFloat(fv.text());
    }

    function sampleGpu() {
        if (!root.gpuDev)
            return;
        const v = readNum(gpuBusyFile);
        if (!isNaN(v)) {
            root.gpu = v;
            root.gpuHist = push(root.gpuHist, v);
        }

        const vu = readNum(vramUsedFile), vt = readNum(vramTotalFile);
        if (!isNaN(vu) && !isNaN(vt)) {
            root.vramUsed = vu;
            root.vramTotal = vt;
            root.vramHist = push(root.vramHist, pct(vu, vt));
        }
        const gu = readNum(gttUsedFile), gt = readNum(gttTotalFile);
        if (!isNaN(gu) && !isNaN(gt)) {
            root.gttUsed = gu;
            root.gttTotal = gt;
        }

        const t = readNum(gpuTempFile);
        root.gpuTemp = isNaN(t) ? -1 : t / 1000;
        let w = readNum(gpuPowerAvgFile);
        if (isNaN(w))
            w = readNum(gpuPowerInFile);
        root.gpuPower = isNaN(w) ? -1 : w / 1e6;
    }

    function sampleMisc() {
        loadFile.reload();
        root.loadAvg = loadFile.text().trim().split(/\s+/).slice(0, 3).map(Number);
        const t = readNum(cpuTempFile);
        root.cpuTemp = isNaN(t) ? -1 : t / 1000;
    }

    function sampleDisk() {
        diskFile.reload();
        const now = Date.now();
        let rd = 0, wr = 0;
        for (const line of diskFile.text().split("\n")) {
            const f = line.trim().split(/\s+/);
            if (f.length < 10 || root.physDisks.indexOf(f[2]) < 0)
                continue;
            // sectors read / written; diskstats sectors are always 512 bytes
            rd += Number(f[5]) * 512;
            wr += Number(f[9]) * 512;
        }

        const key = root.physDisks.join(",");
        if (root._prevDisk && root._prevDisk.disks === key) {
            const dt = (now - root._prevDiskTime) / 1000;
            if (dt > 0) {
                root.diskRead = Math.max(0, (rd - root._prevDisk.rd) / dt);
                root.diskWrite = Math.max(0, (wr - root._prevDisk.wr) / dt);
                root.diskReadHist = push(root.diskReadHist, root.diskRead);
                root.diskWriteHist = push(root.diskWriteHist, root.diskWrite);
            }
        }
        root._prevDisk = { rd: rd, wr: wr, disks: key };
        root._prevDiskTime = now;
    }

    function globMatch(pattern, s) {
        const re = "^" + pattern.replace(/[.+^${}()|[\]\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".") + "$";
        return new RegExp(re).test(s);
    }

    function parseDf(text) {
        const fc = Config.cfg.filesystems;
        let rows = [];
        const lines = text.trim().split("\n").slice(1);
        for (const line of lines) {
            const f = line.trim().split(/\s+/);
            if (f.length < 5)
                continue;
            rows.push({ source: f[0], type: f[1], mount: f.slice(2, f.length - 2).join(" "), used: Number(f[f.length - 2]), size: Number(f[f.length - 1]) });
        }

        rows = rows.filter(r => r.size > 0 && fc.excludeTypes.indexOf(r.type) < 0);

        if (fc.include.length > 0) {
            rows = fc.include.map(m => rows.find(r => r.mount === m)).filter(r => r);
        } else {
            const shown = r => fc.show.indexOf(r.mount) >= 0;
            rows = rows.filter(r => shown(r) || !fc.exclude.some(p => globMatch(p, r.mount)));
            if (fc.dedupeBySource) {
                const best = {};
                for (const r of rows) {
                    const cur = best[r.source];
                    if (!cur || r.mount.length < cur.mount.length)
                        best[r.source] = r;
                }
                rows = rows.filter(r => shown(r) || best[r.source] === r);
            }
        }
        root.filesystems = rows;
    }

    FileView { id: statFile; path: "/proc/stat"; blockLoading: true }
    FileView { id: memFile; path: "/proc/meminfo"; blockLoading: true }
    FileView { id: netFile; path: "/proc/net/dev"; blockLoading: true }
    FileView { id: loadFile; path: "/proc/loadavg"; blockLoading: true }
    FileView { id: diskFile; path: "/proc/diskstats"; blockLoading: true }
    FileView { id: cpuTempFile; path: root.cpuTempPath; blockLoading: true; printErrors: false }
    FileView { id: gpuBusyFile; path: root.gpuDev ? root.gpuDev + "/gpu_busy_percent" : ""; blockLoading: true; printErrors: false }
    FileView { id: vramUsedFile; path: root.gpuDev ? root.gpuDev + "/mem_info_vram_used" : ""; blockLoading: true; printErrors: false }
    FileView { id: vramTotalFile; path: root.gpuDev ? root.gpuDev + "/mem_info_vram_total" : ""; blockLoading: true; printErrors: false }
    FileView { id: gttUsedFile; path: root.gpuDev ? root.gpuDev + "/mem_info_gtt_used" : ""; blockLoading: true; printErrors: false }
    FileView { id: gttTotalFile; path: root.gpuDev ? root.gpuDev + "/mem_info_gtt_total" : ""; blockLoading: true; printErrors: false }
    FileView { id: gpuTempFile; path: root.gpuHwmon ? root.gpuHwmon + "/temp1_input" : ""; blockLoading: true; printErrors: false }
    FileView { id: gpuPowerAvgFile; path: root.gpuHwmon ? root.gpuHwmon + "/power1_average" : ""; blockLoading: true; printErrors: false }
    FileView { id: gpuPowerInFile; path: root.gpuHwmon ? root.gpuHwmon + "/power1_input" : ""; blockLoading: true; printErrors: false }

    // Physical NICs are the ones backed by a device (excludes lo, veth, bridges, tun, wg, ...).
    Process {
        id: ifaceProc
        command: ["sh", "-c", "for i in /sys/class/net/*; do [ -e \"$i/device\" ] && echo \"${i##*/}\"; done"]
        stdout: StdioCollector {
            onStreamFinished: root.physIfaces = text.trim().split("\n").filter(s => s)
        }
    }

    // Whole physical disks (excludes partitions, loop, zram, dm, md).
    Process {
        id: diskProc
        command: ["sh", "-c", "for b in /sys/block/*; do [ -e \"$b/device\" ] && echo \"${b##*/}\"; done"]
        stdout: StdioCollector {
            onStreamFinished: root.physDisks = text.trim().split("\n").filter(s => s)
        }
    }

    // Prints the GPU device dir, then its hwmon dir. Takes an optional device dir to use.
    Process {
        id: gpuProc
        property string dev: ""
        command: ["sh", "-c", "for d in ${1:-/sys/class/drm/card*/device}; do [ -r \"$d/gpu_busy_percent\" ] || continue; echo \"$d\"; for h in \"$d\"/hwmon/hwmon*; do [ -d \"$h\" ] && echo \"$h\" && break; done; break; done", "sh", dev]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                root.gpuDev = lines[0] || "";
                root.gpuHwmon = lines[1] || "";
            }
        }
    }

    Process {
        id: cpuTempProc
        command: ["sh", "-c", "for h in /sys/class/hwmon/hwmon*; do case \"$(cat \"$h/name\")\" in k10temp|coretemp|zenpower) echo \"$h/temp1_input\"; break;; esac; done"]
        stdout: StdioCollector {
            onStreamFinished: root.cpuTempPath = text.trim()
        }
    }

    Process {
        id: dfProc
        command: ["df", "-B1", "--output=source,fstype,target,used,size"]
        stdout: StdioCollector {
            onStreamFinished: root.parseDf(text)
        }
    }

    function setupSensors() {
        const g = Config.cfg.gpu;
        if (g === "none") {
            root.gpuDev = "";
            root.gpuHwmon = "";
            root.gpu = -1;
        } else {
            gpuProc.dev = g === "auto" ? "" : g;
            gpuProc.running = true;
        }

        const t = Config.cfg.cpuTemp;
        if (t === "none") {
            root.cpuTempPath = "";
            root.cpuTemp = -1;
        } else if (t === "auto") {
            cpuTempProc.running = true;
        } else {
            root.cpuTempPath = t;
        }
    }

    Connections {
        target: Config
        function onCfgChanged() {
            root.setupSensors();
            dfProc.running = true;
        }
    }

    Timer {
        interval: Config.cfg.interval
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.sampleCpu();
            root.sampleMem();
            root.sampleNet();
            root.sampleGpu();
            root.sampleDisk();
            root.sampleMisc();
        }
    }

    Timer {
        interval: Config.cfg.diskInterval
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: dfProc.running = true
    }

    // NICs and disks come and go (USB, hotplug); recheck occasionally.
    Timer {
        interval: 30000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            ifaceProc.running = true;
            diskProc.running = true;
        }
    }

    Component.onCompleted: setupSensors()
}
