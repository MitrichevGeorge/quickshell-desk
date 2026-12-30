pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "Palette.js" as P

PanelWindow {
    id: panel
    signal dismiss()
    signal requested(string action)
    WlrLayershell.namespace: "desk-popup"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusiveZone: 0
    color: "transparent"
    implicitWidth: Math.min(510, screen.width - 24)
    implicitHeight: compact ? 314 : 222
    readonly property bool compact: width < 430
    readonly property var choices: [
        {label: "Power off", key: "off", icon: "󰐥", tint: P.deskRose},
        {label: "Sleep", key: "sleep", icon: "󰤄", tint: P.deskLilac},
        {label: "Restart", key: "restart", icon: "󰜉", tint: P.deskMint},
        {label: "Hibernate", key: "hibernate", icon: "󰒲", tint: P.deskSky}
    ]
    property int selected: 1
    property int armed: -1
    function select(index) {
        armed = -1
        selected = (index + choices.length) % choices.length
    }
    function choose(index) {
        selected = index
        if (armed !== index) {
            armed = index
            disarm.restart()
        } else if (guard.elapsed) {
            const action = choices[index].key
            armed = -1
            requested(action)
        }
    }
    function cancel() {
        if (armed >= 0) armed = -1
        else dismiss()
    }
    onVisibleChanged: {
        select(1)
        if (!visible) grab.active = false
    }
    onArmedChanged: {
        guard.elapsed = false
        if (armed >= 0) guard.restart()
        else { guard.stop(); disarm.stop() }
    }
    Timer { id: guard; property bool elapsed: false; interval: 300; onTriggered: elapsed = true }
    Timer { id: disarm; interval: 10000; onTriggered: panel.armed = -1 }
    Timer { interval: 160; running: panel.visible; onTriggered: grab.active = true }
    HyprlandFocusGrab {
        id: grab
        windows: [panel]
        onCleared: if (panel.visible) panel.dismiss()
    }
    Glass {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            const k = event.key
            if (event.isAutoRepeat) return
            if (k === Qt.Key_Escape || k === Qt.Key_Backspace) panel.cancel()
            else if (k === Qt.Key_Left || k === Qt.Key_Backtab) panel.select(panel.selected - 1)
            else if (k === Qt.Key_Right || k === Qt.Key_Tab) panel.select(panel.selected + 1)
            else if (k === Qt.Key_Down || k === Qt.Key_Up)
                panel.select(panel.selected + (k === Qt.Key_Up ? -1 : 1) * (panel.compact ? 2 : 1))
            else if (k >= Qt.Key_1 && k <= Qt.Key_4) {
                panel.select(k - Qt.Key_1)
                panel.choose(panel.selected)
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space)
                panel.choose(panel.selected)
            else return
            event.accepted = true
        }
        Txt { x: 20; y: 12; height: 34; text: "Power"; font.pixelSize: 19; font.weight: Font.DemiBold }
        Btn {
            anchors.right: parent.right; anchors.rightMargin: 14; y: 12
            width: 34; height: 34; focusPolicy: Qt.NoFocus
            glyph: "󰅖"; hint: "Close"; onClicked: panel.dismiss()
        }
        Grid {
            id: grid
            x: 14; y: 58; width: parent.width - 28
            spacing: 8; columns: panel.compact ? 2 : 4
            Repeater {
                model: panel.choices
                delegate: Rectangle {
                    id: tile
                    required property var modelData
                    required property int index
                    readonly property bool armed: panel.armed === index
                    readonly property bool active: panel.selected === index || mouse.containsMouse
                    readonly property color ink: armed ? P.deskInk : modelData.tint
                    width: (grid.width - grid.spacing * (grid.columns - 1)) / grid.columns
                    height: panel.compact ? 96 : 112
                    color: armed ? modelData.tint : Qt.alpha(modelData.tint, active ? .20 : .075)
                    radius: 15
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Txt { x: 10; y: 7; text: tile.index + 1; font.pixelSize: 11; color: tile.armed ? P.deskInk : P.deskMuted }
                    Glyph {
                        width: parent.width; height: 40; y: parent.height / 2 - 30
                        text: tile.armed ? "󰄬" : tile.modelData.icon
                        color: tile.ink; font.pixelSize: 31
                    }
                    Txt {
                        y: parent.height / 2 + 11; width: parent.width; height: 24
                        horizontalAlignment: Text.AlignHCenter; font.weight: Font.DemiBold
                        text: tile.armed ? "Confirm" : tile.modelData.label
                        color: tile.armed ? P.deskInk : P.deskText
                    }
                    Rectangle {
                        width: 26; height: 3; radius: 2; color: tile.ink
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 5
                        visible: panel.selected === tile.index && !tile.armed
                    }
                    MouseArea {
                        id: mouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: panel.choose(tile.index)
                    }
                }
            }
        }
        Txt {
            x: 18; width: parent.width - 36; height: 42
            anchors.bottom: parent.bottom; anchors.bottomMargin: 4
            horizontalAlignment: Text.AlignHCenter; font.pixelSize: 12
            color: panel.armed < 0 ? P.deskMuted : panel.choices[panel.armed].tint
            text: panel.armed < 0 ? "1–4   Select      Enter   Choose      Esc   Close"
                  : panel.choices[panel.armed].label + "?" + "    Enter   Confirm    Esc   Cancel"
        }
    }
}
