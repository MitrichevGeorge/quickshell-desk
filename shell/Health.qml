pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io

Row {
    id: health

    property var dataSet: ({
    })

    height: 54
    spacing: 6

    Timer {
        interval: 15000
        triggeredOnStart: true
        repeat: true
        running: health.visible
        onTriggered: {
            if (!reader.running) {
                reader.running = true;
            }
        }
    }

    Process {
        id: reader

        command: ["python3", "-B", Quickshell.shellPath("libexec/health.py")]
        onExited: (code) => {
            if (code !== 0)
                health.dataSet = {
            };

        }

        stdout: SplitParser {
            onRead: (line) => {
                return health.dataSet = JSON.parse(line);
            }
        }

    }

    Repeater {
        model: 2

        Card {
            id: tile

            required property int index
            readonly property bool ssd: index === 1
            readonly property var d: health.dataSet
            readonly property bool missing: ssd ? d.wear == null : d.count == null
            readonly property color tint: missing ? P.deskMuted : (ssd ? d.alarm : d.count > 0) ? P.deskRose : (ssd && d.stale) ? P.deskAmber : ssd ? P.deskSky : P.deskMint

            width: ssd ? health.width - 146 : 140
            height: health.height
            ToolTip.visible: hover.hovered
            ToolTip.text: missing ? "Unavailable" : ssd ? d.details ?? "" : "systemd · system + user\n" + ((d.units ?? []).join("\n") || "No failed units")

            Glyph {
                x: 9
                width: 26
                height: parent.height
                color: tile.tint
                text: tile.ssd ? "󰋊" : tile.d.count === 0 ? "󰄬" : "󰀪"
            }

            Txt {
                x: 42
                y: 7
                font.pixelSize: 11
                color: P.deskMuted
                text: tile.ssd ? "NVMe SSD" : "Failed units"
            }

            Txt {
                x: 42
                y: 23
                width: parent.width - 46
                color: tile.tint
                text: tile.missing ? "—" : !tile.ssd ? String(tile.d.count) : (tile.d.stale ? "Stale · " : tile.d.temp != null ? tile.d.temp + " °C  ·  " : "") + tile.d.wear + "% wear"
            }

            HoverHandler {
                id: hover
            }

        }

    }

}
