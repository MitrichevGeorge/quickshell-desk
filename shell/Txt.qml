import "Palette.js" as P
import QtQuick

Text {
    color: P.deskText
    font.family: "Noto Sans"
    font.pixelSize: 13
    font.weight: Font.Medium
    font.features: {
        "tnum": 1
    }
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    elide: Text.ElideRight
    maximumLineCount: 1
}
