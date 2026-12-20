pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Agent hub status, from `agent status --json` (modules/agents/agent.sh).
Singleton {
    id: root

    property var vms: []
    property string ollama: "unknown"
    property string gpu: "unknown"         // active | suspended | suspending | resuming | unsupported | error | absent
    property string profile: "unknown"     // default | battery-saver
    // Set when the last read failed (CLI error, bad JSON, registry problem).
    // The panel then shows the last known state as stale and offers no actions.
    property string error: ""
    // Last failed start/stop (e.g. polkit refused), cleared by the next action.
    property string actionError: ""
    property bool loaded: false
    readonly property bool stale: error !== "" || !loaded
    readonly property int running: vms.filter(v => v.state === "active").length

    function refresh() { if (!proc.running) proc.running = true }

    // Run `agent <args...>` (start/stop/ollama), then refresh. A failure is shown in the panel.
    function run(args) {
        root.actionError = ""
        const p = actionComponent.createObject(root, { command: ["agent"].concat(args) })
        p.running = true
    }

    // Open a window (attach, files): it outlives the shell, so it is not tracked.
    function launch(args) { Quickshell.execDetached(["agent"].concat(args)) }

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
        // The CLI always prints one JSON object, with ok: false and an error on failure.
        stdout: StdioCollector {
            onStreamFinished: {
                let d = null
                try { d = JSON.parse(text) } catch (e) {}
                if (!d) {
                    root.error = "cannot read `agent status --json`"
                    return
                }
                // Even on failure the CLI reports Ollama and the GPU.
                root.ollama = d.ollama ?? "unknown"
                root.gpu = d.gpu ?? "unknown"
                root.profile = d.profile ?? "unknown"
                if (d.ok && Array.isArray(d.vms)) {
                    root.vms = d.vms
                    root.error = ""
                    root.loaded = true
                } else {
                    root.error = d.error || "agent status failed"
                }
            }
        }
    }

    // One process per action, so the exit code is seen.
    Component {
        id: actionComponent
        Process {
            id: action
            stderr: StdioCollector {
                onStreamFinished: if (text.trim() !== "") root.actionError = text.trim()
            }
            onExited: code => {
                if (code !== 0 && root.actionError === "")
                    root.actionError = action.command.join(" ") + " failed (" + code + ")"
                root.refresh()
                action.destroy()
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
}
