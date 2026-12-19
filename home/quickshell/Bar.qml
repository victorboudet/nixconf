import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import Quickshell.Services.UPower
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import QtQuick
import QtQuick.Layouts

// Top bar:  λ  workspaces  window-title  ·  clock  ·  tray agents gpu cpu mem wifi vol bat
PanelWindow {
    id: bar

    anchors { top: true; left: true; right: true }
    implicitHeight: Theme.barHeight
    color: Theme.bg

    // ---------- building blocks ----------
    component Label: Text {
        color: Theme.fg
        font.family: Theme.monoFont
        font.pixelSize: Theme.fontSize
        verticalAlignment: Text.AlignVCenter
    }

    component Chip: Rectangle {
        id: chip
        property string icon: ""
        property string label: ""
        property color iconColor: Theme.accent
        property color labelColor: Theme.fg
        signal clicked(var mouse)
        signal scrolled(var wheel)

        implicitWidth: row.implicitWidth + 14
        implicitHeight: Theme.barHeight - 8
        radius: Theme.radius
        color: area.containsMouse ? Theme.surface : "transparent"
        Behavior on color { ColorAnimation { duration: 120 } }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6
            Label { text: chip.icon; color: chip.iconColor; visible: text !== "" }
            Label { text: chip.label; color: chip.labelColor; visible: text !== "" }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: m => chip.clicked(m)
            onWheel: w => chip.scrolled(w)
        }
    }

    // bottom hairline
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        color: Theme.border
    }

    // ---------- data ----------
    PwObjectTracker { objects: [Pipewire.defaultAudioSink] }
    readonly property var sink: Pipewire.defaultAudioSink

    readonly property var battery: UPower.displayDevice
    readonly property real batteryPct: battery ? (battery.percentage <= 1 ? battery.percentage * 100 : battery.percentage) : 0
    readonly property bool charging: battery && (battery.state === UPowerDeviceState.Charging
                                              || battery.state === UPowerDeviceState.FullyCharged)

    property int cpu: 0
    property int mem: 0
    property var lastCpu: null
    property string ssid: ""

    Process {
        id: stats
        command: ["sh", "-c", "head -1 /proc/stat; grep -E '^(MemTotal|MemAvailable):' /proc/meminfo"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n")
                const f = lines[0].trim().split(/\s+/).slice(1).map(Number)
                const idle = f[3] + f[4]
                const total = f.reduce((a, b) => a + b, 0)
                if (bar.lastCpu) {
                    const dt = total - bar.lastCpu.total
                    if (dt > 0) bar.cpu = Math.round(100 * (1 - (idle - bar.lastCpu.idle) / dt))
                }
                bar.lastCpu = { idle, total }
                const kb = l => Number(l.split(/\s+/)[1])
                bar.mem = Math.round(100 * (1 - kb(lines[2]) / kb(lines[1])))
            }
        }
    }
    Timer { interval: 2000; running: true; repeat: true; triggeredOnStart: true; onTriggered: stats.running = true }

    Process {
        id: wifi
        command: ["sh", "-c", "nmcli -t -f ACTIVE,SSID dev wifi 2>/dev/null | grep '^yes:' | head -1 | cut -d: -f2-"]
        stdout: StdioCollector { onStreamFinished: bar.ssid = text.trim() }
    }
    Timer { interval: 10000; running: true; repeat: true; triggeredOnStart: true; onTriggered: wifi.running = true }

    SystemClock { id: clock; precision: SystemClock.Minutes }

    // ---------- left ----------
    RowLayout {
        anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 4

        Chip {
            label: "λ"
            labelColor: Theme.accent
            onClicked: Ui.launcherOpen = !Ui.launcherOpen
        }

        Repeater {
            model: Hyprland.workspaces
            delegate: Rectangle {
                id: ws
                required property var modelData
                readonly property bool focused: Hyprland.focusedWorkspace?.id === modelData.id
                visible: modelData.id > 0 && (!modelData.monitor || modelData.monitor.name === bar.screen.name)

                implicitWidth: focused ? 28 : 18
                implicitHeight: Theme.barHeight - 12
                radius: Theme.radius - 2
                color: focused ? Theme.accent : (wsArea.containsMouse ? Theme.overlay : Theme.surface)
                Behavior on implicitWidth { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 160 } }

                Label {
                    anchors.centerIn: parent
                    text: ws.modelData.id
                    font.pixelSize: Theme.fontSize - 3
                    font.bold: ws.focused
                    color: ws.focused ? Theme.bg : Theme.subtle
                }
                MouseArea {
                    id: wsArea
                    anchors.fill: parent
                    hoverEnabled: true
                    // Hyprland 0.57 dispatchers are Lua expressions.
                    onClicked: Hyprland.dispatch("hl.dsp.focus({ workspace = " + ws.modelData.id + " })")
                }
            }
        }

        Label {
            Layout.leftMargin: 10
            Layout.maximumWidth: bar.width * 0.28
            text: ToplevelManager.activeToplevel?.title ?? ""
            color: Theme.muted
            elide: Text.ElideRight
        }
    }

    // ---------- center ----------
    Label {
        anchors.centerIn: parent
        text: Qt.formatDateTime(clock.date, "ddd dd MMM").toLowerCase() + "  " + Qt.formatDateTime(clock.date, "HH:mm")
        color: Theme.fg
        font.bold: true
    }

    // ---------- right ----------
    RowLayout {
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 2

        Repeater {
            model: SystemTray.items
            delegate: MouseArea {
                id: trayItem
                required property var modelData
                implicitWidth: 18
                implicitHeight: 18
                Layout.rightMargin: 4
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                IconImage { anchors.fill: parent; source: trayItem.modelData.icon }
                onClicked: m => {
                    if (m.button === Qt.RightButton && trayItem.modelData.hasMenu) {
                        const pos = trayItem.mapToItem(null, 0, 0)
                        trayItem.modelData.display(bar, pos.x, bar.implicitHeight)
                    } else {
                        trayItem.modelData.activate()
                    }
                }
            }
        }

        // Agents: one dot per VM, colored by state. Click = panel.
        Rectangle {
            implicitWidth: agentsRow.implicitWidth + 14
            implicitHeight: Theme.barHeight - 8
            radius: Theme.radius
            color: Ui.agentsOpen ? Theme.overlay : (agentsArea.containsMouse ? Theme.surface : "transparent")
            Row {
                id: agentsRow
                anchors.centerIn: parent
                spacing: 5
                Label { text: "agents"; color: Hub.running > 0 ? Theme.accent : Theme.muted }
                Repeater {
                    model: Hub.vms
                    delegate: Rectangle {
                        required property var modelData
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7; height: 7; radius: 4
                        color: Hub.stateColor(modelData.state)
                    }
                }
            }
            MouseArea {
                id: agentsArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: { Ui.launcherOpen = false; Ui.agentsOpen = !Ui.agentsOpen }
            }
        }

        Chip {
            label: "gpu"
            labelColor: Hub.gpu === "active" ? Theme.green : Theme.muted
            visible: Hub.gpu !== "absent"
            onClicked: { Ui.agentsOpen = !Ui.agentsOpen }
        }

        Chip { icon: "cpu"; iconColor: Theme.muted; label: bar.cpu + "%"; labelColor: bar.cpu > 80 ? Theme.orange : Theme.fg }
        Chip { icon: "mem"; iconColor: Theme.muted; label: bar.mem + "%"; labelColor: bar.mem > 85 ? Theme.orange : Theme.fg }

        Chip {
            icon: "\uf1eb"
            iconColor: bar.ssid !== "" ? Theme.accent : Theme.muted
            label: bar.ssid !== "" ? bar.ssid : "offline"
            labelColor: bar.ssid !== "" ? Theme.fg : Theme.muted
            onClicked: Quickshell.execDetached(["nm-connection-editor"])
        }

        Chip {
            readonly property bool muted: bar.sink?.audio?.muted ?? false
            icon: muted ? "\uf026" : "\uf028"
            iconColor: muted ? Theme.muted : Theme.accent
            label: Math.round((bar.sink?.audio?.volume ?? 0) * 100) + "%"
            onClicked: m => {
                if (m.button === Qt.RightButton) Quickshell.execDetached(["pavucontrol"])
                else if (bar.sink?.audio) bar.sink.audio.muted = !bar.sink.audio.muted
            }
            onScrolled: w => {
                if (!bar.sink?.audio) return
                const step = w.angleDelta.y > 0 ? 0.05 : -0.05
                bar.sink.audio.volume = Math.max(0, Math.min(1, bar.sink.audio.volume + step))
            }
        }

        Chip {
            visible: bar.battery?.isLaptopBattery ?? false
            icon: bar.charging ? "\uf0e7"
                : bar.batteryPct > 80 ? "\uf240"
                : bar.batteryPct > 55 ? "\uf241"
                : bar.batteryPct > 30 ? "\uf242"
                : bar.batteryPct > 10 ? "\uf243" : "\uf244"
            iconColor: bar.charging ? Theme.green : (bar.batteryPct <= 20 ? Theme.red : Theme.accent)
            label: Math.round(bar.batteryPct) + "%"
        }
    }
}
