pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic

Column {
    id: view
    required property var controller
    readonly property var d: controller.d
    readonly property var b: d.bat ?? {}
    readonly property color batteryColor: Number(b.cap) < 16 ? P.deskCoral : P.deskMint
    spacing: 6
    Card {
        id: power
        height: 124
        property bool details: false
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {
                position: 0
                color: "#263eb5ab"
            }
            GradientStop {
                position: 1
                color: "#10dde4ff"
            }
        }
        Item {
            visible: !power.details
            x: 12
            y: 4
            width: parent.width - 24
            height: 74
            Item {
                width: 66
                height: 66
                y: 4
                Canvas {
                    anchors.fill: parent
                    property real amount: (Number(view.b.cap) || 0) / 100
                    property color tint: view.batteryColor
                    onAmountChanged: requestPaint()
                    onTintChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d");
                        c.reset();
                        c.lineWidth = 5;
                        c.strokeStyle = "#24ffffff";
                        c.beginPath();
                        c.arc(33, 33, 29, 0, 2 * Math.PI);
                        c.stroke();
                        c.lineCap = "round";
                        c.strokeStyle = tint;
                        c.beginPath();
                        c.arc(33, 33, 29, -Math.PI / 2, (2 * amount - .5) * Math.PI);
                        c.stroke();
                    }
                }
                Txt {
                    anchors.centerIn: parent
                    font.pixelSize: 17
                    font.weight: Font.Bold
                    text: view.b.status === "AC power" ? "AC" : (view.b.cap ?? "–") + "%"
                }
                TapHandler {
                    onTapped: power.details = true
                }
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
            }
            Txt {
                x: 80
                y: 12
                height: 26
                text: view.b.status ?? "Battery"
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }
            Txt {
                x: 80
                y: 39
                height: 20
                color: "#bcc9df"
                font.pixelSize: 12
                text: [view.b.eta, view.b.stats?.[0]].filter(Boolean).join("  ·  ")
            }
            Btn {
                x: 250
                y: 21
                width: 36
                glyph: selected ? "󰤄" : "󰤅"
                soft: true
                selected: !!view.d.lid
                accent: P.deskMint
                hint: "Allow lid handler: " + (selected ? "on" : "off")
                visible: !!view.d.can_lid
                enabled: !view.controller.busy
                onClicked: view.controller.act("lid", selected ? "off" : "on")
            }
        }
        Grid {
            x: 12
            y: 9
            columns: 4
            visible: power.details
            Repeater {
                model: ["Power", "Current", "Voltage", "Left", "Health", "Cycles", "Limit", "Full / rated"]
                Item {
                    required property int index
                    required property string modelData
                    height: 37
                    width: [69, 69, 69, 91][index % 4]
                    Txt {
                        text: parent.modelData
                        font.pixelSize: 10
                        color: "#adbad1"
                    }
                    Txt {
                        y: 15
                        font.pixelSize: 12
                        text: view.b.stats?.[parent.index] ?? "—"
                    }
                }
            }
        }
        Btn {
            x: 304
            y: 25
            width: 36
            glyph: power.details ? "󰅁" : "󰋼"
            hint: power.details ? "Battery overview" : "Battery details"
            onClicked: power.details = !power.details
        }
        Row {
            x: 12
            y: 82
            spacing: 5
            Repeater {
                model: ["power-saver", "balanced", "performance"]
                Btn {
                    required property int index
                    required property string modelData
                    width: 106
                    height: 34
                    text: ["Saver", "Balanced", "Boost"][index]
                    glyph: ["󰌪", "󰾅", "󰓅"][index]
                    accent: [P.deskMint, "#a5c9ff", "#ffbd91"][index]
                    enabled: !!view.d.profile
                    selected: view.d.profile === modelData
                    onClicked: if (!selected)
                        view.controller.act("profile", modelData)
                }
            }
        }
    }
    Card {
        height: 86
        Heading {
            x: 12
            y: 6
            width: 328
            glyph: "󰻠"
            title: "CPU"
            value: view.d.cpu ?? "…"
        }
        Row {
            x: 12
            y: 35
            spacing: 5
            Repeater {
                id: cores
                model: view.d.cores?.length || 12
                Item {
                    id: core
                    required property int index
                    readonly property int load: view.d.cores?.[index] ?? 0
                    width: (328 + 5) / cores.count - 5
                    height: 46
                    Rectangle {
                        height: 27
                        width: parent.width
                        radius: 5
                        color: over.hovered ? "#38b5d4ff" : "#14bbcbff"
                        Rectangle {
                            anchors.bottom: parent.bottom
                            height: Math.max(3, 27 * core.load / 100)
                            width: parent.width
                            radius: Math.min(height / 2, 5)
                            color: core.load > 80 ? "#ffb797" : Qt.tint("#8eaefa", Qt.alpha("#9ef4f0", core.load / 120))
                            Behavior on height {
                                NumberAnimation {
                                    duration: 280
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }
                    }
                    Txt {
                        y: 29
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: 10
                        color: "#bec9e5"
                        text: core.load
                    }
                    HoverHandler {
                        id: over
                    }
                    ToolTip.visible: over.hovered
                    ToolTip.text: "Core " + index + "  ·  " + load + "%"
                }
            }
        }
    }
    Card {
        id: xray
        height: 52 + view.controller.graphHeight
        readonly property var rtt: view.controller.visible && !view.controller.offline && ready ? view.controller.xrayLatest?.rtt : null
        XrayGraph {
            x: 10
            y: 50
            width: parent.width - 20
            height: view.controller.graphHeight - 4
            samples: view.controller.samples
            online: xray.ready && !view.controller.offline
        }
        Rectangle {
            x: 118
            y: 7
            height: 20
            width: 106
            radius: 7
            color: Qt.alpha(badge.color, .10)
            Txt {
                id: badge
                anchors.centerIn: parent
                font.pixelSize: 11
                color: xray.rtt == null ? P.deskMuted : xray.rtt < 100 ? P.deskMint : xray.rtt < 220 ? P.deskAmber : P.deskRose
                text: "Ping   " + (xray.rtt == null ? "—" : xray.rtt + " ms")
            }
            HoverHandler { id: pingHover }
            ToolTip.visible: pingHover.hovered
            ToolTip.delay: 350
            ToolTip.text: "Median TCP round trip · active Xray connections"
        }
        readonly property string mode: view.d.xray?.mode ?? "unknown"
        readonly property bool ready: !!view.d.xray?.ready
        readonly property bool active: mode === "on"
        readonly property bool blocked: mode === "other" || mode === "unknown"
        readonly property color tint: !ready || blocked ? "#ffbd91" : active ? P.deskMint : "#b6c1dc"
        Rectangle {
            x: 12
            y: 8
            width: 36
            height: 36
            radius: 12
            color: Qt.alpha(xray.tint, .12)
            Glyph {
                anchors.centerIn: parent
                text: "󰒍"
                font.pixelSize: 20
                color: xray.tint
            }
        }
        Txt {
            x: 58
            y: 6
            height: 21
            text: "Xray"
            font.weight: Font.DemiBold
            font.pixelSize: 14
        }
        Txt {
            x: 58
            y: 26
            height: 17
            width: 198
            color: xray.tint
            font.pixelSize: 11
            text: xray.mode === "unknown" ? "Checking system proxy…" : xray.mode === "other" ? "Other proxy settings" : !xray.ready ? (xray.active ? "System proxy on · offline" : "Xray unavailable") : "System proxy  ·  " + (xray.active ? "On" : "Off")
        }
        Btn {
            x: 264
            y: 10
            width: 35
            glyph: "󰓅"
            hint: "Test HTTP and SOCKS5 · example.com"
            enabled: xray.ready && !view.controller.busy
            onClicked: view.controller.act("xrayTest", "check")
        }
        Btn {
            x: 305
            y: 10
            width: 35
            glyph: "󰐥"
            selected: xray.active
            soft: true
            accent: xray.tint
            hint: xray.active ? "Disable system proxy · keep Xray running" : "Use Xray · HTTP 10809 / SOCKS5 10880"
            enabled: !view.controller.busy && !xray.blocked && (xray.active || xray.ready)
            onClicked: view.controller.act("xray", xray.active ? "off" : "on")
        }
    }
    Repeater {
        model: view.d.wireguard ? 1 : 0
        Card {
            id: net
            required property int index
            height: 74
            readonly property bool up: !!view.d.wg
            readonly property color tint: up ? P.deskMint : "#afb6cd"
            readonly property var counters: view.d.tunnel
            readonly property string latency: view.controller.ping || ""
            readonly property string stateName: up ? "Connected" : "Offline"
            Rectangle {
                x: 12
                y: 7
                width: 36
                height: 36
                radius: 12
                color: Qt.alpha(net.tint, .12)
                Glyph {
                    anchors.centerIn: parent
                    color: net.tint
                    text: "󰒃"
                    font.pixelSize: 20
                }
            }
            Txt {
                x: 58
                y: 5
                height: 21
                font.weight: Font.DemiBold
                font.pixelSize: 14
                text: "WireGuard"
            }
            Txt {
                x: 58
                y: 25
                height: 16
                width: 190
                font.pixelSize: 11
                color: net.tint
                text: net.stateName + (net.latency ? "  ·  " + net.latency : "  ·  " + view.d.wireguard)
            }
            Btn {
                x: 264
                y: 9
                width: 35
                glyph: "󰓅"
                hint: "Ping endpoint"
                enabled: net.up && !view.controller.busy
                onClicked: view.controller.act("ping", view.d.wireguard)
            }
            Btn {
                x: 305
                y: 9
                width: 35
                glyph: "󰐥"
                hint: net.up ? "Disconnect" : "Connect"
                selected: net.up
                soft: true
                accent: net.tint
                enabled: !view.controller.busy && view.d.wg !== undefined
                onClicked: view.controller.act("wg", net.up ? "down" : "up")
            }
            Row {
                x: 12
                y: 42
                spacing: 8
                Repeater {
                    model: 2
                    Item {
                        required property int index
                        property var values: (net.counters?.[index] ?? "—").split("·")
                        width: 160
                        height: 28
                        Glyph {
                            x: 0
                            height: 28
                            width: 20
                            text: parent.index ? "󰁝" : "󰁅"
                            color: parent.index ? P.deskLilac : "#93dcf7"
                            font.pixelSize: 15
                        }
                        Txt {
                            x: 24
                            height: 28
                            width: 76
                            font.pixelSize: 12
                            text: parent.values[0].trim()
                        }
                        Txt {
                            anchors.right: parent.right
                            height: 28
                            font.pixelSize: 10
                            color: "#9faac3"
                            text: parent.values[1]?.trim() ?? ""
                        }
                        HoverHandler {
                            id: trafficHover
                        }
                        ToolTip.visible: trafficHover.hovered
                        ToolTip.text: (index ? "Upload" : "Download") + " · speed / total"
                    }
                }
            }
        }
    }
}
