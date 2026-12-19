import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts

// Notification daemon + popups (top right). Click a card to dismiss it.
Scope {
    id: root

    NotificationServer {
        id: server
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        onNotification: n => { n.tracked = true }
    }

    PanelWindow {
        visible: server.trackedNotifications.values.length > 0
        anchors { top: true; right: true }
        margins { top: 8; right: 8 }
        exclusiveZone: 0
        implicitWidth: 380
        implicitHeight: column.implicitHeight
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "hub-notifications"

        ColumnLayout {
            id: column
            width: parent.width
            spacing: 8

            Repeater {
                model: server.trackedNotifications

                delegate: Rectangle {
                    id: card
                    required property var modelData
                    readonly property bool critical: modelData.urgency === NotificationUrgency.Critical

                    Layout.fillWidth: true
                    implicitHeight: content.implicitHeight + 22
                    radius: Theme.radius
                    color: Theme.bgAlt
                    border.color: critical ? Theme.red : Theme.border
                    border.width: 1

                    // expire after the app's timeout (or 6 s); critical ones stay
                    Timer {
                        running: !card.critical
                        interval: {
                            const t = card.modelData.expireTimeout
                            if (!(t > 0)) return 6000
                            return Math.min(t < 100 ? t * 1000 : t, 15000)
                        }
                        onTriggered: card.modelData.expire()
                    }

                    MouseArea { anchors.fill: parent; onClicked: card.modelData.dismiss() }

                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 8 }
                        width: 2
                        radius: 1
                        color: card.critical ? Theme.red : Theme.accent
                    }

                    ColumnLayout {
                        id: content
                        anchors { left: parent.left; right: parent.right; top: parent.top
                                  leftMargin: 20; rightMargin: 12; topMargin: 11 }
                        spacing: 3

                        Text {
                            Layout.fillWidth: true
                            text: (card.modelData.appName || "notification").toLowerCase()
                            color: Theme.muted
                            font.family: Theme.monoFont
                            font.pixelSize: Theme.fontSize - 3
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: card.modelData.summary
                            color: Theme.fg
                            font.family: Theme.uiFont
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                            wrapMode: Text.Wrap
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: card.modelData.body
                            textFormat: Text.StyledText
                            color: Theme.fgDim
                            font.family: Theme.uiFont
                            font.pixelSize: Theme.fontSize - 1
                            wrapMode: Text.Wrap
                            maximumLineCount: 5
                            elide: Text.ElideRight
                        }
                        RowLayout {
                            visible: card.modelData.actions.length > 0
                            Layout.topMargin: 4
                            spacing: 6
                            Repeater {
                                model: card.modelData.actions
                                delegate: Rectangle {
                                    id: action
                                    required property var modelData
                                    implicitWidth: actionText.implicitWidth + 16
                                    implicitHeight: 24
                                    radius: Theme.radius - 2
                                    color: actionArea.containsMouse ? Theme.overlay : Theme.surface
                                    Text {
                                        id: actionText
                                        anchors.centerIn: parent
                                        text: action.modelData.text
                                        color: Theme.fg
                                        font.family: Theme.uiFont
                                        font.pixelSize: Theme.fontSize - 2
                                    }
                                    MouseArea {
                                        id: actionArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: action.modelData.invoke()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
