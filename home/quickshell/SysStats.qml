pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// CPU, memory and network for the bar. A singleton, so one poll serves every monitor.
Singleton {
    id: root

    property int cpu: 0
    property int mem: 0
    property var lastCpu: null
    // NetworkManager's view: the active connection's name and type, empty when offline.
    property string netName: ""
    property string netType: ""         // wifi | ethernet | vpn | ...
    readonly property bool online: netName !== ""

    Process {
        id: stats
        command: ["sh", "-c", "head -1 /proc/stat; grep -E '^(MemTotal|MemAvailable):' /proc/meminfo"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n")
                // user nice system idle iowait irq softirq steal [guest guest_nice]
                // guest time is already counted inside user and nice: summing it again
                // inflates the total, so stop at steal.
                const f = lines[0].trim().split(/\s+/).slice(1, 9).map(Number)
                const idle = f[3] + f[4]
                const total = f.reduce((a, b) => a + b, 0)
                if (root.lastCpu) {
                    const dt = total - root.lastCpu.total
                    if (dt > 0) root.cpu = Math.round(100 * (1 - (idle - root.lastCpu.idle) / dt))
                }
                root.lastCpu = { idle, total }
                const kb = l => Number(l.split(/\s+/)[1])
                root.mem = Math.round(100 * (1 - kb(lines[2]) / kb(lines[1])))
            }
        }
    }
    Timer { interval: 2000; running: true; repeat: true; triggeredOnStart: true; onTriggered: stats.running = true }

    // Active connections, no Wi-Fi scan. Prefers the primary device's connection.
    Process {
        id: net
        command: ["sh", "-c", "nmcli -t -f TYPE,STATE,CONNECTION device 2>/dev/null | grep ':connected:' | grep -v '^loopback:' | head -1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const line = text.trim()
                if (line === "") { root.netName = ""; root.netType = ""; return }
                const i = line.indexOf(":connected:")
                root.netType = line.slice(0, i)
                root.netName = line.slice(i + ":connected:".length).replace(/\\:/g, ":")
            }
        }
    }
    Timer { interval: 10000; running: true; repeat: true; triggeredOnStart: true; onTriggered: net.running = true }
}
