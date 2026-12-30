pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: panel

    property var rows: []
    property string category: "All"
    property bool failed: false
    readonly property var matches: {
        const words = query.text.toLowerCase().split(/[ +]+/);
        return rows.filter((r) => {
            return (category === "All" || r.group === category) && words.every((w) => {
                return (r.label + " " + r.keys + " " + r.group).toLowerCase().includes(w);
            });
        });
    }

    signal dismiss()

    WlrLayershell.namespace: "desk-shortcuts"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusiveZone: 0
    implicitWidth: Math.min(640, screen.width - 40)
    implicitHeight: Math.min(666, screen.height - 70)
    color: "transparent"
    onVisibleChanged: {
        if (visible) {
            category = "All";
            query.clear();
            failed = false;
            reader.running = true;
            Qt.callLater(() => {
                return query.forceActiveFocus();
            });
        }
    }
    onMatchesChanged: {
        if (list) {
            list.positionViewAtBeginning();
        }
    }

    Process {
        id: reader

        command: ["python3", "-B", Quickshell.shellPath("libexec/shortcuts.py")]
        onExited: (code) => {
            return panel.failed = code !== 0;
        }

        stdout: SplitParser {
            onRead: (line) => {
                return panel.rows = JSON.parse(line);
            }
        }

    }

    Glass {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: panel.dismiss()
        Keys.onPressed: (event) => {
            if ((event.modifiers & Qt.MetaModifier) && (event.key === Qt.Key_Slash || event.key === Qt.Key_Period)) {
                panel.dismiss();
                event.accepted = true;
            }
        }

        Txt {
            x: 22
            y: 14
            height: 34
            text: "Keyboard shortcuts"
            font.pixelSize: 20
            font.weight: Font.DemiBold
        }

        Btn {
            anchors.right: parent.right
            anchors.rightMargin: 16
            y: 14
            glyph: "󰅖"
            text: "Esc"
            accent: P.deskRose
            onClicked: panel.dismiss()
        }

        Card {
            x: 16
            y: 60
            width: parent.width - 32
            height: 42
            radius: 12

            Glyph {
                width: 44
                height: 42
                color: P.deskLilac
                text: "󰍉"
            }

            TextField {
                id: query

                anchors.fill: parent
                anchors.leftMargin: 42
                anchors.rightMargin: 52
                focus: true
                color: P.deskText
                font.family: "Noto Sans"
                font.pixelSize: 14
                placeholderText: "Search apps, actions or keys"
                placeholderTextColor: P.deskMuted
                background: null
                Keys.onDownPressed: list.incrementCurrentIndex()
                Keys.onUpPressed: list.decrementCurrentIndex()
                Keys.onEscapePressed: panel.dismiss()
            }

            Txt {
                anchors.right: parent.right
                anchors.rightMargin: 16
                height: 42
                color: P.deskLilac
                text: panel.matches.length
            }

        }

        Row {
            x: 16
            y: 114
            spacing: 6

            Repeater {
                model: ["All", "Apps", "Desktop", "Windows", "Workspaces", "Media"]

                Btn {
                    required property string modelData

                    text: modelData
                    selected: panel.category === modelData
                    onClicked: {
                        panel.category = modelData;
                        query.forceActiveFocus();
                    }
                }

            }

        }

        ListView {
            id: list

            anchors.fill: parent
            anchors.margins: 16
            anchors.topMargin: 158
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: panel.matches
            spacing: 2

            Txt {
                visible: !panel.matches.length || panel.failed
                anchors.centerIn: parent
                text: panel.failed ? "Could not read Hyprland bindings" : reader.running ? "Loading…" : "No matching shortcuts"
            }

            ScrollBar.vertical: ScrollBar {
            }

            delegate: Rectangle {
                id: row

                required property var modelData
                required property int index

                width: list.width - 10
                height: 42
                radius: 10
                color: hover.hovered ? "#22" + P.deskCard.slice(1) : index % 2 === 0 ? "#10" + P.deskCard.slice(1) : "transparent"

                HoverHandler {
                    id: hover
                }

                Image {
                    id: icon

                    x: 12
                    y: 10
                    sourceSize.width: 22
                    sourceSize.height: 22
                    width: 22
                    height: 22
                    source: !row.modelData.icon ? "" : row.modelData.icon.startsWith("/") ? "file://" + row.modelData.icon : Quickshell.iconPath(row.modelData.icon, true)
                }

                Glyph {
                    x: 12
                    height: 42
                    width: 22
                    visible: icon.status !== Image.Ready
                    color: P.deskSky
                    text: ({
                        "Windows": "󰖲",
                        "Workspaces": "󰕮",
                        "Desktop": "󰍹",
                        "Media": "󰎈"
                    })[row.modelData.group] || "󰀻"
                }

                Txt {
                    x: 48
                    height: 42
                    width: caps.x - 56
                    text: row.modelData.label
                    font.pixelSize: 14
                }

                Row {
                    id: caps

                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    y: 8
                    spacing: 5

                    Repeater {
                        model: row.modelData.keys.split(" ")

                        Rectangle {
                            required property string modelData

                            radius: 7
                            color: "#16" + P.deskCard.slice(1)
                            width: Math.max(28, key.implicitWidth + 16)
                            height: 26

                            Txt {
                                id: key

                                anchors.centerIn: parent
                                text: parent.modelData
                                color: P.deskLilac
                                font.pixelSize: 12
                            }

                        }

                    }

                }

            }

        }

    }

}
