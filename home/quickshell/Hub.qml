pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Agent hub status, from `agent status --json` (modules/agents/agent.sh).
Singleton {
    id: root

    property var vms: []
    property string ollama: "inactive"
    property string gpu: "absent"          // suspended | active | absent
    readonly property int running: vms.filter(v => v.state === "active").length

    function refresh() { if (!proc.running) proc.running = true }

    // Run `agent <args...>` in the background, then refresh soon after.
    function run(args) {
        Quickshell.execDetached(["agent"].concat(args))
        soon.restart()
    }

    function stateColor(state) {
        switch (state) {
        case "active": return Theme.green
        case "activating":
        case "deactivating":
        case "reloading": return Theme.yellow
        case "failed": return Theme.red
        default: return Theme.muted
        }
    }

    Process {
        id: proc
        command: ["agent", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text)
                    root.vms = d.vms
                    root.ollama = d.ollama
                    root.gpu = d.gpu
                } catch (e) {}
            }
        }
    }

    Timer {
        interval: Ui.agentsOpen ? 1500 : 5000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
    Timer { id: soon; interval: 700; onTriggered: root.refresh() }
}
