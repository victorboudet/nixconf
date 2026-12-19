//@ pragma UseQApplication
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import QtQuick

// Entry point. Quickshell reloads on save: edit these files and watch them change live.
ShellRoot {
    // One bar per screen
    Variants {
        model: Quickshell.screens
        Bar {
            required property var modelData
            screen: modelData
        }
    }

    Launcher {}
    AgentPanel {}
    Notifications {}

    // Keybinds call these:  qs ipc call launcher toggle  /  qs ipc call agents toggle
    IpcHandler {
        target: "launcher"
        function toggle(): void { Ui.agentsOpen = false; Ui.launcherOpen = !Ui.launcherOpen }
    }
    IpcHandler {
        target: "agents"
        function toggle(): void { Ui.launcherOpen = false; Ui.agentsOpen = !Ui.agentsOpen }
    }

    // Low battery warning (replaces the old low_battery.sh loop).
    QtObject {
        id: battery
        readonly property var dev: UPower.displayDevice
        readonly property real pct: dev ? (dev.percentage <= 1 ? dev.percentage * 100 : dev.percentage) : 100
        readonly property bool discharging: dev && dev.state === UPowerDeviceState.Discharging
        property int lastWarned: 101
        onPctChanged: {
            if (!discharging) { lastWarned = 101; return }
            for (const level of [20, 10, 5]) {
                if (pct <= level && lastWarned > level) {
                    lastWarned = level
                    Quickshell.execDetached(["notify-send", "-a", "battery",
                        "-u", level <= 10 ? "critical" : "normal",
                        "Low battery", Math.round(pct) + "% left"])
                    break
                }
            }
        }
    }
}
