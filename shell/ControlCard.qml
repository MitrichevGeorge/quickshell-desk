import "Palette.js" as P
import QtQuick

Card {
    id: section
    required property color tint
    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop {
            position: 0
            color: Qt.alpha(section.tint, .12)
        }
        GradientStop {
            position: 1
            color: Qt.alpha(P.deskCard, .06)
        }
    }
}
