import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// App launcher (SUPER+R). Type to filter, ↑/↓ or Tab to move, Enter to launch, Esc to close.
PanelWindow {
    id: win

    visible: Ui.launcherOpen
    anchors { top: true; bottom: true; left: true; right: true }
    color: Qt.rgba(0, 0, 0, 0.45)
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "hub-launcher"

    property string query: ""
    property int selected: 0
    readonly property int rowHeight: 44
    readonly property int maxRows: 8

    function score(app, q) {
        const name = (app.name || "").toLowerCase()
        if (name.startsWith(q)) return 3
        if (name.includes(q)) return 2
        const extra = [app.genericName || "", app.comment || "", (app.keywords || []).join(" ")]
            .join(" ").toLowerCase()
        return extra.includes(q) ? 1 : 0
    }

    readonly property var results: {
        const q = query.toLowerCase().trim()
        const apps = DesktopEntries.applications.values.filter(a => !a.noDisplay)
        if (q === "")
            return apps.slice().sort((a, b) => a.name.localeCompare(b.name))
        return apps.map(a => ({ a: a, s: score(a, q) }))
            .filter(x => x.s > 0)
            .sort((x, y) => (y.s - x.s) || x.a.name.localeCompare(y.a.name))
            .map(x => x.a)
    }

    function close() { Ui.launcherOpen = false }
    function launch(app) {
        if (!app) return
        app.execute()
        close()
    }
    function move(delta) {
        if (results.length === 0) return
        selected = (selected + delta + results.length) % results.length
        list.positionViewAtIndex(selected, ListView.Contain)
    }

    onVisibleChanged: {
        if (visible) {
            input.text = ""
            selected = 0
            input.forceActiveFocus()
        }
    }

    // click outside = close
    MouseArea { anchors.fill: parent; onClicked: win.close() }

    Rectangle {
        id: box
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(parent.height * 0.18)
        width: 560
        height: col.implicitHeight + 24
        radius: Theme.radius
        color: Theme.bgAlt
        border.color: Theme.border
        border.width: 1

        MouseArea { anchors.fill: parent } // swallow clicks inside the box

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 42
                radius: Theme.radius
                color: Theme.surface
                border.color: Theme.accent
                border.width: 1

                Text {
                    anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                    text: "λ"
                    color: Theme.accent
                    font.family: Theme.monoFont
                    font.pixelSize: Theme.fontSize + 2
                }

                TextInput {
                    id: input
                    anchors { fill: parent; leftMargin: 38; rightMargin: 12 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.fg
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.bg
                    font.family: Theme.monoFont
                    font.pixelSize: Theme.fontSize + 1
                    clip: true

                    onTextChanged: { win.query = text; win.selected = 0 }
                    Keys.onEscapePressed: win.close()
                    Keys.onDownPressed: win.move(1)
                    Keys.onUpPressed: win.move(-1)
                    Keys.onTabPressed: win.move(1)
                    Keys.onBacktabPressed: win.move(-1)
                    Keys.onReturnPressed: win.launch(win.results[win.selected])
                    Keys.onEnterPressed: win.launch(win.results[win.selected])

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: input.text === ""
                        text: "search apps"
                        color: Theme.muted
                        font: input.font
                    }
                }
            }

            ListView {
                id: list
                Layout.fillWidth: true
                implicitHeight: Math.min(win.results.length, win.maxRows) * win.rowHeight
                clip: true
                model: win.results
                currentIndex: win.selected
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool current: index === win.selected

                    width: list.width
                    height: win.rowHeight
                    radius: Theme.radius
                    color: current ? Theme.surface : "transparent"

                    Rectangle {
                        visible: row.current
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        width: 2; height: parent.height - 16
                        color: Theme.accent
                    }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                        spacing: 12

                        IconImage {
                            implicitSize: 24
                            source: Quickshell.iconPath(row.modelData.icon, "application-x-executable")
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                Layout.fillWidth: true
                                text: row.modelData.name
                                color: row.current ? Theme.fg : Theme.fgDim
                                font.family: Theme.uiFont
                                font.pixelSize: Theme.fontSize
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: text !== ""
                                text: row.modelData.genericName || row.modelData.comment || ""
                                color: Theme.muted
                                font.family: Theme.uiFont
                                font.pixelSize: Theme.fontSize - 3
                                elide: Text.ElideRight
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: win.selected = row.index
                        onClicked: win.launch(row.modelData)
                    }
                }
            }

            Text {
                visible: win.results.length === 0
                Layout.alignment: Qt.AlignHCenter
                text: "nothing matches"
                color: Theme.muted
                font.family: Theme.monoFont
                font.pixelSize: Theme.fontSize - 1
            }
        }
    }
}
