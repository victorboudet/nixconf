pragma Singleton
import Quickshell
import QtQuick

// UI state shared by the bar, the launcher and the agent panel.
// Open them through these functions so only one popup is open at a time,
// whether from a bar click or a keybind (IPC).
Singleton {
    property bool launcherOpen: false
    property bool agentsOpen: false

    function toggleLauncher() { agentsOpen = false; launcherOpen = !launcherOpen }
    function toggleAgents() { launcherOpen = false; agentsOpen = !agentsOpen }
}
