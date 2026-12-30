pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "Palette.js" as P

Row {
    id: graph
    required property var samples
    required property bool online
    spacing: 8

    function rate(n) {
        if (n == null)
            return "—";
        const units = ["B/s", "KiB/s", "MiB/s", "GiB/s"];
        let i = 0;
        while (n >= 1024 && i < units.length - 1) {
            n /= 1024;
            i++;
        }
        return n.toFixed(i && n < 100 ? 1 : 0) + " " + units[i];
    }
    Repeater {
        model: 2
        Rectangle {
            id: tile
            required property int index
            readonly property bool down: index === 0
            readonly property color ink: down ? P.deskSky : P.deskLilac
            readonly property var dataPoints: graph.samples.map(v => down ? v.rx : v.tx)
            readonly property real peak: Math.max(0, ...dataPoints)
            readonly property int cursor: hover.hovered ? Math.max(0, Math.min(dataPoints.length - 1, Math.round((hover.point.position.x - 8) / (width - 16) * 29) - 30 + dataPoints.length)) : dataPoints.length - 1
            readonly property var speed: dataPoints[cursor]
            readonly property int age: Math.max(0, Math.round(((graph.samples[dataPoints.length - 1]?.at ?? 0) - (graph.samples[cursor]?.at ?? 0)) / 1000))
            width: (graph.width - graph.spacing) / 2
            height: graph.height
            color: Qt.alpha(ink, .055)
            radius: 11
            Glyph {
                x: 6
                y: 3
                width: 18
                height: 22
                color: tile.ink
                text: tile.down ? "󰁅" : "󰁝"
                font.pixelSize: 16
            }
            Txt {
                x: 29
                y: 3
                height: 22
                width: parent.width - 34
                font.pixelSize: 12
                font.weight: Font.DemiBold
                text: graph.online ? graph.rate(tile.speed) : "—"
            }
            Canvas {
                id: chart
                x: 6
                y: 26
                width: parent.width - 12
                height: parent.height - 30
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    const low = height - 4, xmax = width - 3;
                    ctx.strokeStyle = Qt.alpha(tile.ink, .14);
                    ctx.lineWidth = 1;
                    ctx.beginPath();
                    ctx.moveTo(3, low);
                    ctx.lineTo(xmax, low);
                    ctx.stroke();
                    const ys = tile.dataPoints, n = ys.length;
                    if (!n || !graph.online)
                        return;
                    const scale = (low - 3) / Math.max(1024, tile.peak);
                    const dx = (xmax - 3) / 29;
                    const path = i => ({
                                x: xmax - (n - 1 - i) * dx,
                                y: low - ys[i] * scale
                            });
                    let p = path(0);
                    ctx.beginPath();
                    ctx.moveTo(p.x, p.y);
                    for (let i = 1; i < n; i++) {
                        p = path(i);
                        ctx.lineTo(p.x, p.y);
                    }
                    ctx.strokeStyle = tile.ink;
                    ctx.lineJoin = "round";
                    ctx.lineWidth = 1.8;
                    ctx.stroke();
                    ctx.lineTo(xmax, low);
                    ctx.lineTo(path(0).x, low);
                    ctx.closePath();
                    const fill = ctx.createLinearGradient(0, 0, 0, low);
                    fill.addColorStop(0, Qt.alpha(tile.ink, .38));
                    fill.addColorStop(1, Qt.alpha(tile.ink, .025));
                    ctx.fillStyle = fill;
                    ctx.fill();
                    const c = path(Math.max(0, Math.min(n - 1, tile.cursor)));
                    ctx.beginPath();
                    ctx.arc(c.x, c.y, 2.6, 0, 2 * Math.PI);
                    ctx.fillStyle = tile.ink;
                    ctx.fill();
                }
            }
            Connections {
                target: graph
                function onOnlineChanged() { chart.requestPaint(); }
            }
            onDataPointsChanged: chart.requestPaint()
            onCursorChanged: chart.requestPaint()
            HoverHandler {
                id: hover
            }
            ToolTip.visible: hover.hovered && tile.dataPoints.length > 0
            ToolTip.delay: 400
            ToolTip.text: (tile.down ? "Download" : "Upload") + " · TCP · " + (tile.age ? tile.age + " s ago" : "Now") + "\nPeak   " + graph.rate(tile.peak)
        }
    }
}
