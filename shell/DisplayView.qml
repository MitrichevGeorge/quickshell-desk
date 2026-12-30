pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

Column {
    id: view
    required property var controller
    readonly property var d: controller.d
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var mic: Pipewire.defaultAudioSource
    PwObjectTracker {
        objects: [view.sink, view.mic].filter(o => !!o)
    }
    spacing: 8

    ControlCard {
        height: 108
        tint: P.deskAmber
        Level {
            x: 14
            y: 9
            title: "Brightness"
            glyph: "󰖨"
            minimum: 1
            enabled: view.d.bright != null
            current: view.d.bright ?? 1
            accent: P.deskAmber
            onChanged: n => view.controller.act("bright", n)
        }
        Rectangle {
            x: 12
            y: 61
            width: parent.width - 24
            height: 36
            radius: 11
            color: Qt.alpha(P.glassBase, .36)
            Row {
                anchors.fill: parent
                anchors.margins: 3
                Repeater {
                    model: [10, 30, 60, 100]
                    Btn {
                        required property int modelData
                        required property int index
                        width: parent.width / 4
                        height: parent.height
                        rounding: 8
                        text: modelData + "%"
                        glyph: ["󰃞", "󰃟", "󰃝", "󰃠"][index]
                        glyphSize: 15
                        accent: P.deskAmber
                        selected: view.d.bright === modelData
                        flatStyle: true
                        onClicked: view.controller.act("bright", modelData)
                    }
                }
            }
        }
    }
    ControlCard {
        height: 110
        tint: P.deskSky
        Level {
            x: 14
            y: 9
            title: "Volume"
            glyph: view.sink?.audio?.muted ? "󰖁" : "󰕾"
            current: 100 * (view.sink?.audio?.volume ?? 0)
            enabled: !!view.sink?.audio
            onChanged: n => {
                if (view.sink?.audio) {
                    view.sink.audio.volume = n / 100;
                    view.controller.feedback("Volume · " + n + "%");
                }
            }
        }
        Row {
            x: 12
            y: 61
            spacing: 6
            width: parent.width - 24
            Repeater {
                model: 2
                Btn {
                    required property int index
                    readonly property var node: index ? view.mic : view.sink
                    readonly property bool muted: !!node?.audio?.muted
                    readonly property string name: index ? "Mic" : "Sound"
                    width: (parent.width - 100) / 2
                    height: 36
                    enabled: !!node?.audio
                    selected: enabled
                    soft: true
                    accent: muted ? P.deskCoral : P.deskMint
                    glyph: index ? (muted ? "󰍭" : "󰍬") : (muted ? "󰖁" : "󰕾")
                    text: name + (!enabled ? " —" : muted ? " off" : " on")
                    hint: (muted ? "Unmute " : "Mute ") + (index ? "microphone" : "output")
                    onClicked: {
                        const target = !muted;
                        node.audio.muted = target;
                        view.controller.feedback(name + (target ? " muted" : " unmuted"));
                    }
                }
            }
            Btn {
                width: 88
                height: 36
                glyph: "󰒓"
                text: "Mixer"
                onClicked: {
                    view.controller.close();
                    Quickshell.execDetached(["pavucontrol"]);
                }
            }
        }
    }
    ControlCard {
        height: 200
        tint: P.deskLilac
        Heading {
            x: 14
            y: 10
            width: parent.width - 110
            title: "Color filter"
            glyph: "󰖔"
            accent: P.deskPeach
        }
        Btn {
            id: toggle
            anchors.right: parent.right
            anchors.rightMargin: 12
            y: 6
            width: 76
            height: 32
            flatStyle: true
            selected: !!view.d.sun
            enabled: !view.controller.busy && !!view.d.can_sun
            hint: selected ? "Disable color filter" : "Enable color filter"
            onClicked: view.controller.act("sun", "toggle")
            background: Rectangle {
                radius: 10
                color: toggle.hovered || toggle.visualFocus ? Qt.alpha(P.deskCard, .1) : "transparent"
            }
            contentItem: Item {
                Txt {
                    height: parent.height
                    width: 30
                    font.pixelSize: 12
                    text: view.d.sun === undefined ? "—" : toggle.selected ? "On" : "Off"
                    color: toggle.selected ? P.deskPeach : P.deskMuted
                    horizontalAlignment: Text.AlignHCenter
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: 2
                    width: 36
                    height: 20
                    radius: 10
                    color: toggle.selected ? P.deskPeach : Qt.alpha(P.deskCard, .22)
                    Rectangle {
                        x: toggle.selected ? 19 : 3
                        y: 3
                        width: 14
                        height: 14
                        radius: 7
                        color: toggle.selected ? P.deskInk : P.deskText
                        Behavior on x {
                            NumberAnimation {
                                duration: 140
                                easing.type: Easing.OutCubic
                            }
                        }
                    }
                }
            }
        }
        Row {
            x: 12
            y: 43
            spacing: 6
            width: parent.width - 24
            Repeater {
                model: [3500, 5000, 6500]
                Btn {
                    id: preset
                    required property int index
                    required property int modelData
                    width: (parent.width - 12) / 3
                    height: 45
                    glyph: ["󰖔", "", "󰖙"][index]
                    text: ["Night", "Read", "Day"][index]
                    accent: [P.deskPeach, P.deskAmber, P.deskSky][index]
                    soft: true
                    selected: view.d.temp === modelData
                    onClicked: view.controller.act("temp", modelData)
                    contentItem: Item {
                        Row {
                            anchors.centerIn: parent
                            spacing: 9
                            Glyph {
                                height: 36
                                color: preset.accent
                                text: preset.glyph
                                font.pixelSize: 20
                            }
                            Column {
                                Txt {
                                    height: 19
                                    text: preset.text
                                    color: preset.ink
                                    font.weight: Font.DemiBold
                                }
                                Txt {
                                    height: 16
                                    text: preset.modelData + " K"
                                    color: P.deskMuted
                                    font.pixelSize: 11
                                }
                            }
                        }
                    }
                }
            }
        }
        Level {
            x: 14
            y: 94
            title: "Temperature"
            glyph: "󰔏"
            unit: " K"
            minimum: 1000
            maximum: 10000
            step: 100
            enabled: view.d.temp != null
            current: view.d.temp ?? 6000
            spectrum: true
            accent: P.deskPeach
            onChanged: n => view.controller.act("temp", n)
        }
        Level {
            x: 14
            y: 143
            title: "Gamma"
            glyph: "󰃠"
            minimum: 5
            enabled: view.d.gamma != null
            current: view.d.gamma ?? 100
            accent: P.deskLilac
            onChanged: n => view.controller.act("gamma", n)
        }
    }
}
