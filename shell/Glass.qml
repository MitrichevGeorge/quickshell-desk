import "Palette.js" as P
import QtQuick

Rectangle {
    id: glass
    property bool lighterBackground: false
    radius: 21
    gradient: Gradient {
        GradientStop {
            position: 0
            color: (glass.lighterBackground ? "#d1" : "#e2") + P.glassTop.slice(1)
        }
        GradientStop {
            position: 0.5
            color: (glass.lighterBackground ? "#c5" : "#d7") + P.glassMiddle.slice(1)
        }
        GradientStop {
            position: 1
            color: (glass.lighterBackground ? "#cd" : "#df") + P.glassBase.slice(1)
        }
    }
}
