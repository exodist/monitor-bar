pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Samples /proc and sysfs on a timer and keeps history for the graphs.
// With cfg.remote set, the same readings come from another machine instead: one long-running shell loop there
// (started through the cfg.remote command, e.g. ssh) prints them every interval, and each complete snapshot is
// sampled like the local files.
Singleton {
    id: root

    readonly property bool remote: Config.cfg.remote.length > 0
    property bool remoteUp: false    // a snapshot arrived recently
    property var snap: ({})          // the latest complete remote snapshot: section name -> text
    property var _part: ({})         // the snapshot being read
    property string _section: ""
    property real _lastSnap: 0

    readonly property int historyLen: Config.cfg.history

    // CPU
    property real cpu: 0
    property var cpuHist: []
    property var coreBuckets: [0, 0, 0, 0] // <=25, <=50, <=75, >75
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

    // A /proc file's text: the local file, or its section of the remote snapshot.
    function read(fv, name) {
        if (root.remote)
            return root.snap[name] || "";
        fv.reload();
        return fv.text();
    }

    // ms timestamp for rates; remote: the other machine's uptime, so ssh delays don't skew them
    function now() {
        return root.remote ? parseFloat(root.snap.uptime) * 1000 : Date.now();
    }

    function sampleCpu() {
        const cur = {};
        for (const line of read(statFile, "stat").split("\n")) {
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
            for (const k in cur) {
                if (k === "cpu" || !prev[k])
                    continue;
                const u = usage(k);
                b[u <= 25 ? 0 : u <= 50 ? 1 : u <= 75 ? 2 : 3]++;
            }
            root.coreBuckets = b;
        }
        root._prevCpu = cur;
    }

    function sampleMem() {
        const m = {};
        for (const line of read(memFile, "meminfo").split("\n")) {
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
        const now = root.now();
        let rx = 0, tx = 0;
        for (const line of read(netFile, "netdev").split("\n")) {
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

    // Reads a number from a sysfs file (remote: its snapshot section); NaN if unreadable.
    function readNum(fv, name) {
        if (root.remote)
            return name in root.snap ? parseFloat(root.snap[name]) : NaN;
        if (!fv.path)
            return NaN;
        fv.reload();
        return parseFloat(fv.text());
    }

    function sampleGpu() {
        if (!root.gpuDev)
            return;
        const v = readNum(gpuBusyFile, "gpubusy");
        if (!isNaN(v)) {
            root.gpu = v;
            root.gpuHist = push(root.gpuHist, v);
        }

        const vu = readNum(vramUsedFile, "vramused"), vt = readNum(vramTotalFile, "vramtotal");
        if (!isNaN(vu) && !isNaN(vt)) {
            root.vramUsed = vu;
            root.vramTotal = vt;
            root.vramHist = push(root.vramHist, pct(vu, vt));
        }
        const gu = readNum(gttUsedFile, "gttused"), gt = readNum(gttTotalFile, "gtttotal");
        if (!isNaN(gu) && !isNaN(gt)) {
            root.gttUsed = gu;
            root.gttTotal = gt;
        }

        const t = readNum(gpuTempFile, "gputemp");
        root.gpuTemp = isNaN(t) ? -1 : t / 1000;
        let w = readNum(gpuPowerAvgFile, "gpupoweravg");
        if (isNaN(w))
            w = readNum(gpuPowerInFile, "gpupowerin");
        root.gpuPower = isNaN(w) ? -1 : w / 1e6;
    }

    function sampleMisc() {
        root.loadAvg = read(loadFile, "loadavg").trim().split(/\s+/).slice(0, 3).map(Number);
        const t = readNum(cpuTempFile, "cputemp");
        root.cpuTemp = isNaN(t) ? -1 : t / 1000;
    }

    function sampleDisk() {
        const now = root.now();
        let rd = 0, wr = 0;
        for (const line of read(diskFile, "diskstats").split("\n")) {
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
    FileView { id: cpuTempFile; path: root.remote ? "" : root.cpuTempPath; blockLoading: true; printErrors: false }
    FileView { id: gpuBusyFile; path: !root.remote && root.gpuDev ? root.gpuDev + "/gpu_busy_percent" : ""; blockLoading: true; printErrors: false }
    FileView { id: vramUsedFile; path: !root.remote && root.gpuDev ? root.gpuDev + "/mem_info_vram_used" : ""; blockLoading: true; printErrors: false }
    FileView { id: vramTotalFile; path: !root.remote && root.gpuDev ? root.gpuDev + "/mem_info_vram_total" : ""; blockLoading: true; printErrors: false }
    FileView { id: gttUsedFile; path: !root.remote && root.gpuDev ? root.gpuDev + "/mem_info_gtt_used" : ""; blockLoading: true; printErrors: false }
    FileView { id: gttTotalFile; path: !root.remote && root.gpuDev ? root.gpuDev + "/mem_info_gtt_total" : ""; blockLoading: true; printErrors: false }
    FileView { id: gpuTempFile; path: !root.remote && root.gpuHwmon ? root.gpuHwmon + "/temp1_input" : ""; blockLoading: true; printErrors: false }
    FileView { id: gpuPowerAvgFile; path: !root.remote && root.gpuHwmon ? root.gpuHwmon + "/power1_average" : ""; blockLoading: true; printErrors: false }
    FileView { id: gpuPowerInFile; path: !root.remote && root.gpuHwmon ? root.gpuHwmon + "/power1_input" : ""; blockLoading: true; printErrors: false }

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

    function shq(v) {
        return "'" + String(v).replace(/'/g, "'\\''") + "'";
    }

    // Runs on the remote machine under sh: discovery (NICs, disks, GPU, CPU sensor) every 30 rounds, /proc and
    // sysfs readings every round, df every $4 rounds; each section starts with an "@@name" line, "@@end" closes
    // a snapshot.
    readonly property string remoteScript: `
iv=$1 gpu=$2 ct=$3 dfe=$4 n=0
s() { echo "@@$1"; }
disc() {
    ifaces=$(for i in /sys/class/net/*; do [ -e "$i/device" ] && echo "\${i##*/}"; done)
    disks=$(for b in /sys/block/*; do [ -e "$b/device" ] && echo "\${b##*/}"; done)
    gd= gh=
    if [ "$gpu" != none ]; then
        if [ "$gpu" = auto ]; then set -- /sys/class/drm/card*/device; else set -- "$gpu"; fi
        for d; do
            [ -r "$d/gpu_busy_percent" ] || continue
            gd=$d
            for h in "$d"/hwmon/hwmon*; do [ -d "$h" ] && gh=$h && break; done
            break
        done
    fi
    ctp=
    case $ct in
        none) ;;
        auto) for h in /sys/class/hwmon/hwmon*; do
                  case "$(cat "$h/name")" in k10temp|coretemp|zenpower) ctp=$h/temp1_input; break;; esac
              done;;
        *) ctp=$ct;;
    esac
}
f() { [ -r "$2" ] && { s "$1"; cat "$2"; }; }
while :; do
    [ $((n % 30)) -eq 0 ] && disc
    s ifaces; echo "$ifaces"
    s disks; echo "$disks"
    s gpudev; echo "$gd"
    f uptime /proc/uptime; f stat /proc/stat; f meminfo /proc/meminfo
    f netdev /proc/net/dev; f loadavg /proc/loadavg; f diskstats /proc/diskstats
    [ -n "$ctp" ] && f cputemp "$ctp"
    if [ -n "$gd" ]; then
        f gpubusy "$gd/gpu_busy_percent"
        f vramused "$gd/mem_info_vram_used"; f vramtotal "$gd/mem_info_vram_total"
        f gttused "$gd/mem_info_gtt_used"; f gtttotal "$gd/mem_info_gtt_total"
        if [ -n "$gh" ]; then
            f gputemp "$gh/temp1_input"; f gpupoweravg "$gh/power1_average"; f gpupowerin "$gh/power1_input"
        fi
    fi
    [ $((n % dfe)) -eq 0 ] && { s df; df -B1 --output=source,fstype,target,used,size 2>/dev/null; }
    s end
    n=$((n + 1))
    sleep "$iv"
done`

    function lines(t) {
        return (t || "").trim().split("\n").filter(x => x);
    }

    // A complete snapshot from the remote machine: take its discovery results, then sample it.
    function applySnap(part) {
        // df comes every few rounds; keep the last one between them
        if (!("df" in part) && "df" in root.snap)
            part.df = root.snap.df;
        const hadDf = "df" in part && part.df !== root.snap.df;
        root.snap = part;
        root._lastSnap = Date.now();
        root.remoteUp = true;

        const ifaces = lines(part.ifaces), disks = lines(part.disks);
        if (ifaces.join(",") !== root.physIfaces.join(","))
            root.physIfaces = ifaces;
        if (disks.join(",") !== root.physDisks.join(","))
            root.physDisks = disks;
        root.gpuDev = (part.gpudev || "").trim();
        if (!root.gpuDev)
            root.gpu = -1;

        root.sampleCpu();
        root.sampleMem();
        root.sampleNet();
        root.sampleGpu();
        root.sampleDisk();
        root.sampleMisc();
        if (hadDf)
            root.parseDf(part.df);
    }

    Process {
        id: remoteProc
        command: root.remote ? Config.cfg.remote.concat(["sh -c " + root.shq(root.remoteScript) + " sh "
            + [Config.cfg.interval / 1000, Config.cfg.gpu, Config.cfg.cpuTemp,
               Math.max(1, Math.round(Config.cfg.diskInterval / Config.cfg.interval))].map(root.shq).join(" ")]) : []
        running: root.remote
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("@@")) {
                    const name = line.slice(2);
                    if (name === "end") {
                        root.applySnap(root._part);
                        root._part = {};
                        root._section = "";
                    } else {
                        root._section = name;
                        root._part[name] = "";
                    }
                } else if (root._section !== "") {
                    root._part[root._section] += line + "\n";
                }
            }
        }
        onExited: {
            root.remoteUp = false;
            root._part = {};
            root._section = "";
            if (root.remote)
                remoteRetry.start();
        }
    }

    // reconnect after the remote command ends (machine asleep, network gone, ...)
    Timer {
        id: remoteRetry
        interval: 10000
        onTriggered: if (root.remote) remoteProc.running = true
    }

    // a stream that stalls without ending counts as down too
    Timer {
        interval: Config.cfg.interval
        running: root.remote
        repeat: true
        onTriggered: if (root.remoteUp && Date.now() - root._lastSnap > 5 * Config.cfg.interval) root.remoteUp = false
    }

    function setupSensors() {
        if (root.remote)
            return;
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
            if (!root.remote)
                dfProc.running = true;
        }
    }

    Timer {
        interval: Config.cfg.interval
        running: !root.remote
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
        running: !root.remote
        repeat: true
        triggeredOnStart: true
        onTriggered: dfProc.running = true
    }

    // NICs and disks come and go (USB, hotplug); recheck occasionally.
    Timer {
        interval: 30000
        running: !root.remote
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            ifaceProc.running = true;
            diskProc.running = true;
        }
    }

    Component.onCompleted: setupSensors()
}
