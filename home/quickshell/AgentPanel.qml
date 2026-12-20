import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Agent hub panel (SUPER+A): start/stop/attach the agent VMs, toggle Ollama, see the dGPU state.
PanelWindow {
    id: panel

    visible: Ui.agentsOpen
    anchors { top: true; right: true }
    margins { top: 6; right: 8 }
    exclusiveZone: 0
    implicitWidth: 400
    implicitHeight: box.implicitHeight
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    WlrLayershell.namespace: "hub-agents"

    onVisibleChanged: if (visible) { Hub.refresh(); keys.forceActiveFocus() }

    component Btn: Rectangle {
        id: btn
        property string text: ""
        property color textColor: Theme.fg
        signal clicked()
        implicitWidth: t.implicitWidth + 18
        implicitHeight: 26
        opacity: enabled ? 1 : 0.4
        radius: Theme.radius - 2
        color: a.containsMouse ? Theme.overlay : Theme.surface
        border.color: a.containsMouse ? Theme.accent : Theme.border
        border.width: 1
        Behavior on border.color { ColorAnimation { duration: 120 } }
        Text {
            id: t
            anchors.centerIn: parent
            text: btn.text
            color: btn.textColor
            font.family: Theme.monoFont
            font.pixelSize: Theme.fontSize - 2
        }
        MouseArea { id: a; anchors.fill: parent; hoverEnabled: true; onClicked: btn.clicked() }
    }

    component Mono: Text {
        color: Theme.fg
        font.family: Theme.monoFont
        font.pixelSize: Theme.fontSize
    }

    Item {
        id: keys
        focus: true
        Keys.onEscapePressed: Ui.agentsOpen = false
    }

    Rectangle {
        id: box
        width: parent.width
        implicitHeight: col.implicitHeight + 28
        radius: Theme.radius
        color: Theme.bgAlt
        border.color: Theme.border
        border.width: 1

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 10

            // header
            RowLayout {
                Layout.fillWidth: true
                Mono { text: "agent hub"; color: Theme.accent; font.bold: true }
                Item { Layout.fillWidth: true }
                Mono {
                    text: Hub.stale ? "state unknown" : Hub.running + "/" + Hub.vms.length + " running"
                    color: Hub.stale ? Theme.yellow : Theme.muted
                    font.pixelSize: Theme.fontSize - 2
                }
            }

            // errors: a failed status read (stale data, actions disabled) or a failed action
            Repeater {
                model: [Hub.error, Hub.actionError].filter(e => e !== "")
                delegate: Mono {
                    required property var modelData
                    Layout.fillWidth: true
                    text: modelData
                    color: Theme.red
                    font.pixelSize: Theme.fontSize - 2
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
            }

            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }

            // one row per VM
            Repeater {
                model: Hub.vms
                delegate: ColumnLayout {
                    id: vm
                    required property var modelData
                    readonly property bool up: modelData.state === "active"
                    readonly property bool busy: ["activating", "deactivating", "reloading"].includes(modelData.state)
                    // Only offer actions on a fresh, known state.
                    readonly property bool known: !Hub.stale && modelData.state !== "unknown"
                    Layout.fillWidth: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle {
                            width: 8; height: 8; radius: 4
                            color: Hub.stateColor(vm.modelData.state)
                            SequentialAnimation on opacity {
                                running: vm.busy
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.3; duration: 500 }
                                NumberAnimation { to: 1; duration: 500 }
                            }
                        }
                        Mono { text: vm.modelData.name; font.bold: true }
                        Mono {
                            Layout.fillWidth: true
                            text: vm.modelData.description
                            color: Theme.muted
                            font.pixelSize: Theme.fontSize - 2
                            elide: Text.ElideRight
                        }
                        Mono {
                            text: vm.modelData.vcpu + "c · " + Math.round(vm.modelData.memory / 1024) + "G"
                            color: Theme.muted
                            font.pixelSize: Theme.fontSize - 3
                        }
                    }

                    RowLayout {
                        Layout.leftMargin: 16
                        spacing: 6
                        Btn {
                            enabled: vm.known
                            text: vm.up || vm.busy ? "stop" : "start"
                            textColor: vm.up ? Theme.red : Theme.green
                            onClicked: Hub.run([vm.up || vm.busy ? "stop" : "start", vm.modelData.name])
                        }
                        Btn {
                            enabled: vm.known
                            text: "attach"
                            textColor: Theme.accent
                            onClicked: { Hub.launch(["term", vm.modelData.name]); Ui.agentsOpen = false }
                        }
                        Btn {
                            text: "files"
                            onClicked: { Hub.launch(["files", vm.modelData.name]); Ui.agentsOpen = false }
                        }
                        Mono {
                            Layout.leftMargin: 4
                            text: vm.modelData.ip
                            color: Theme.muted
                            font.pixelSize: Theme.fontSize - 3
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }

            // local models
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    width: 8; height: 8; radius: 4
                    color: Hub.stateColor(Hub.ollama)
                }
                Mono { text: "ollama"; font.bold: true }
                Mono {
                    Layout.fillWidth: true
                    text: (Hub.ollama === "active" ? "serving on :11434"
                           : Hub.ollama === "unknown" ? "state unknown" : Hub.ollama)
                          + (Hub.profile === "battery-saver" ? " · cpu only" : "")
                    color: Theme.muted
                    font.pixelSize: Theme.fontSize - 2
                }
                Btn {
                    enabled: Hub.ollama !== "unknown"
                    text: Hub.ollama === "active" ? "stop" : "start"
                    textColor: Hub.ollama === "active" ? Theme.red : Theme.green
                    onClicked: Hub.run(["ollama", "toggle"])
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    width: 8; height: 8; radius: 4
                    color: Hub.gpu === "active" ? Theme.green : Theme.muted
                }
                Mono { text: "rtx 5070 ti"; font.bold: true }
                Mono {
                    Layout.fillWidth: true
                    // PCI runtime PM state only; it says nothing exact about power draw.
                    text: {
                        switch (Hub.gpu) {
                        case "active": return "awake"
                        case "suspended": return "asleep"
                        case "suspending": return "going to sleep"
                        case "resuming": return "waking up"
                        case "absent": return Hub.profile === "battery-saver"
                            ? "off (battery-saver boot)" : "not found"
                        case "unsupported": return "no runtime power management"
                        default: return "state unknown (" + Hub.gpu + ")"
                        }
                    }
                    color: Theme.muted
                    font.pixelSize: Theme.fontSize - 2
                }
            }

            Mono {
                Layout.topMargin: 2
                text: "esc / super+a to close · `agent` in a terminal"
                color: Theme.muted
                font.pixelSize: Theme.fontSize - 3
            }
        }
    }
}
