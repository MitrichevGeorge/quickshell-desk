import "Palette.js" as P
import QtQuick

Item {
    property alias title: a.text
    property alias value: b.text
    property alias glyph: ico.text
    property color accent: P.deskSky
    height: 24
    width: parent.width
    Glyph {
        id: ico
        height: parent.height
        width: 20
        color: parent.accent
    }
    Txt {
        id: a
        x: 28
        height: parent.height
        font.weight: Font.DemiBold
    }
    Txt {
        id: b
        anchors.right: parent.right
        height: parent.height
        color: parent.accent
        font.weight: Font.DemiBold
    }
}
