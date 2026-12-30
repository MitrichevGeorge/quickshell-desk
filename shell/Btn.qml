import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic

Button {
    id: b
    property string glyph: ""
    property string hint: ""
    property color accent: P.deskLilac
    property bool selected: false
    property bool flatStyle: false
    property bool soft: false
    property int glyphSize: 17
    property int labelSize: 12
    property int rounding: 10
    readonly property color ink: selected && !soft ? P.deskInk : selected || hovered ? accent : "#d0d4e8"
    implicitWidth: Math.max(32, line.implicitWidth + 20)
    implicitHeight: 32
    padding: 0
    hoverEnabled: true
    opacity: enabled ? 1 : .4
    scale: down ? .95 : 1
    Behavior on scale {
        NumberAnimation {
            duration: 90
        }
    }
    Accessible.name: hint || text
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    ToolTip.visible: hint.length > 0 && (hovered || visualFocus) && !down
    ToolTip.delay: 500
    ToolTip.text: hint
    contentItem: Item {
        Row {
            id: line
            anchors.centerIn: parent
            spacing: 7
            Glyph {
                text: b.glyph
                visible: !!text
                color: b.ink
                font.pixelSize: b.glyphSize
                height: b.height
                width: b.glyphSize + 1
            }
            Txt {
                text: b.text
                visible: !!text
                color: b.ink
                font.weight: Font.DemiBold
                font.pixelSize: b.labelSize
                height: b.height
            }
        }
    }
    background: Rectangle {
        radius: b.rounding
        color: b.selected ? (b.soft ? Qt.alpha(b.accent, b.hovered ? .26 : .16) : b.hovered ? Qt.lighter(b.accent, 1.08) : b.accent) : b.hovered ? "#20e5e8ff" : b.flatStyle ? "transparent" : "#0fe5e8ff"
        Behavior on color {
            ColorAnimation {
                duration: 120
            }
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 2
            width: 12
            height: 2
            radius: 1
            visible: b.visualFocus
            color: b.ink
        }
    }
}
