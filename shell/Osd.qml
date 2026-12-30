pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

PanelWindow {
    id: osd
    signal syncKeyboard(int level)
    property bool keyboardEstimate: true
    readonly property bool calibrating: keyboard && keyboardEstimate && pointer.hovered
    property string kind: "volume"
    property int amount: 0
    property bool muted: false
    property int revision: 0
    readonly property string binder: Quickshell.shellPath("libexec/osd")
    readonly property bool keyboard: kind === "keyboard"
    readonly property bool brightness: kind === "brightness"
    readonly property bool mic: kind === "mic"
    readonly property color accent: keyboard ? P.deskLilac : muted ? P.deskRose : brightness ? "#ffda96" : P.deskSky
    function showLevel(source, value, mute) {
        const switching = kind !== source;
        kind = source;
        if (switching || !drag.pressed || keyboard) {
            ++revision;
            change.stop();
            amount = value;
        }
        muted = mute;
        visible = true;
        hide.restart();
    }
    Timer {
        id: hide
        interval: osd.keyboard ? 2600 : 1550
        onTriggered: {
            if (drag.pressed || (osd.keyboard && pointer.hovered))
                restart();
            else
                osd.visible = false;
        }
    }
    visible: false
    WlrLayershell.namespace: "desk-osd"
    WlrLayershell.layer: WlrLayer.Overlay
    anchors.top: true
    margins.top: 6
    exclusiveZone: 0
    color: "transparent"
    implicitWidth: 304
    implicitHeight: 48
    Glass {
        anchors.fill: parent
        radius: 24
        HoverHandler {
            id: pointer
        }
        Glyph {
            x: 10
            width: 36
            height: 48
            font.pixelSize: 21
            color: osd.accent
            text: osd.keyboard ? "󰌌" : osd.brightness ? "󰖨" : osd.mic ? (osd.muted ? "󰍭" : "󰍬") : (osd.muted ? "󰖁" : osd.amount < 40 ? "󰖀" : "󰕾")
        }
        Rectangle {
            x: 52
            y: 20
            visible: !osd.calibrating
            width: 182
            height: 8
            radius: 4
            color: "#30c0c5ea"
            Rectangle {
                height: 8
                radius: 4
                width: parent.width * (osd.keyboard ? osd.amount / 2 : Math.min(100, Math.max(0, osd.amount)) / 100)
                color: osd.accent
                Behavior on width {
                    enabled: osd.keyboard
                    NumberAnimation {
                        duration: 110
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }
        Txt {
            x: 239
            width: 55
            height: 48
            font.pixelSize: 13
            color: osd.accent
            horizontalAlignment: Text.AlignHCenter
            font.weight: Font.Bold
            text: osd.calibrating ? "Sync" : osd.keyboard ? osd.amount + " / 2" : osd.muted ? "Mute" : osd.amount + "%"
        }
        Row {
            x: 52
            y: 8
            spacing: 4
            visible: osd.calibrating
            Repeater {
                model: 3
                Btn {
                    required property int index
                    width: 58
                    height: 32
                    text: String(index)
                    selected: osd.amount === index
                    hint: "Match the actual backlight level"
                    onClicked: osd.syncKeyboard(index)
                }
            }
        }
        MouseArea {
            id: drag
            enabled: !osd.keyboard
            x: 44
            width: 198
            height: 48
            cursorShape: Qt.PointingHandCursor
            function update(n) {
                hide.restart();
                const target = Math.round(Math.max(osd.brightness ? 1 : 0, Math.min(100, n)));
                if (target === osd.amount)
                    return;
                ++osd.revision;
                osd.amount = target;
                if (!change.running)
                    change.start();
            }
            onPressed: e => update((e.x - 8) * 100 / 182)
            onPositionChanged: e => {
                if (pressed)
                    update((e.x - 8) * 100 / 182);
            }
            onWheel: e => {
                const delta = e.angleDelta.y;
                if (!delta)
                    return;
                update(osd.amount + Math.sign(delta) * 5 * Math.max(1, Math.round(Math.abs(delta) / 120)));
            }
        }
        Timer {
            id: change
            interval: 32
            onTriggered: {
                if (writer.running) {
                    restart();
                    return;
                }
                writer.serial = osd.revision;
                writer.command = [osd.binder, osd.kind, String(osd.amount), "--readback"];
                writer.running = true;
            }
        }
        // Keep writes ordered and ignore replies superseded by newer input.
        Process {
            id: writer
            property int serial: -1
            stdout: SplitParser {
                onRead: line => {
                    if (writer.serial !== osd.revision)
                        return;
                    const fields = line.trim().split(" ");
                    if (fields.length === 2 && Number.isFinite(Number(fields[0]))) {
                        osd.amount = Number(fields[0]);
                        osd.muted = fields[1] === "true";
                    }
                }
            }
            onExited: code => {
                if (code !== 0 && serial === osd.revision && osd.visible)
                    Quickshell.execDetached([osd.binder, osd.kind, "get"]);
            }
        }
    }
}
