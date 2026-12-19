pragma Singleton
import Quickshell
import QtQuick

// UI state shared by the bar, the launcher and the agent panel.
Singleton {
    property bool launcherOpen: false
    property bool agentsOpen: false
}
