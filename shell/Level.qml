import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic

Item {
    id: level
    required property string title
    required property string glyph
    required property real current
    property int minimum: 0
    property int maximum: 100
    property int step: 1
    property color accent: P.deskSky
    property bool spectrum: false
    property string unit: "%"
    signal changed(int n)
    height: 48
    width: parent.width - 28
    opacity: enabled ? 1 : 0.5
    Heading {
        title: level.title
        glyph: level.glyph
        accent: level.accent
        value: level.enabled ? Math.round(s.value) + level.unit : "—"
    }
    Slider {
        id: s
        width: parent.width
        y: 22
        height: 26
        from: level.minimum
        to: level.maximum
        stepSize: level.step
        snapMode: Slider.SnapAlways
        wheelEnabled: true
        leftPadding: 0
        rightPadding: 0
        Accessible.name: level.title
        Binding on value {
            value: level.current
            when: !s.pressed && !hold.running
            restoreMode: Binding.RestoreNone
        }
        onMoved: {
            hold.restart();
            delay.restart();
        }
        Timer {
            id: hold
            interval: 1400
        }
        Timer {
            id: delay
            interval: 85
            onTriggered: level.changed(Math.round(s.value))
        }
        background: Rectangle {
            x: 0
            y: 8
            width: s.availableWidth
            height: 10
            radius: 5
            color: "#22d6ddff"
            gradient: level.spectrum ? temperature : null
            Gradient {
                id: temperature
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0
                    color: "#ff966d"
                }
                GradientStop {
                    position: .45
                    color: "#ffdeb3"
                }
                GradientStop {
                    position: 1
                    color: "#91b7ff"
                }
            }
            Rectangle {
                visible: level.enabled && !level.spectrum
                width: 10 + (parent.width - 10) * s.visualPosition
                height: parent.height
                radius: parent.radius
                color: level.accent
            }
        }
        handle: Rectangle {
            visible: level.enabled
            x: s.visualPosition * (s.availableWidth - width)
            y: (s.height - height) / 2
            width: 18
            height: width
            radius: width / 2
            color: P.deskText
            scale: s.pressed ? 1.18 : s.hovered || s.visualFocus ? 1.1 : 1
            Behavior on scale {
                NumberAnimation {
                    duration: 110
                    easing.type: Easing.OutCubic
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: 10
                height: width
                radius: width / 2
                color: level.spectrum ? P.deskInk : level.accent
            }
        }
    }
}
