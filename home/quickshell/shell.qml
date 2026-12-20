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
        function toggle(): void { Ui.toggleLauncher() }
    }
    IpcHandler {
        target: "agents"
        function toggle(): void { Ui.toggleAgents() }
    }

    // Low battery warning (replaces the old low_battery.sh loop).
    // Checked when the battery appears, when it starts discharging and on every change;
    // warns once per threshold, for the most urgent one crossed, and resets on charge.
    QtObject {
        id: battery
        readonly property var dev: UPower.displayDevice
        readonly property bool ready: dev ? (dev.ready ?? true) : false
        readonly property real pct: dev ? (dev.percentage <= 1 ? dev.percentage * 100 : dev.percentage) : 100
        readonly property bool discharging: !!dev && dev.state === UPowerDeviceState.Discharging
        property int lastWarned: 101

        function check() {
            if (!ready) return
            if (!discharging) { lastWarned = 101; return }
            const crossed = [5, 10, 20].find(level => pct <= level)   // most urgent first
            if (crossed === undefined || crossed >= lastWarned) return
            lastWarned = crossed
            Quickshell.execDetached(["notify-send", "-a", "battery",
                "-u", crossed <= 10 ? "critical" : "normal",
                "Low battery", Math.round(pct) + "% left"])
        }
        onReadyChanged: check()
        onDischargingChanged: check()
        onPctChanged: check()
        Component.onCompleted: check()
    }
}
