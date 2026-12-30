pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic
import Quickshell.Io

Flickable {
    id: page
    required property var controller
    readonly property var c: controller
    readonly property var n: c.net
    readonly property var initial: c.choice ?? {}
    readonly property bool activeNet: !!initial.uuid && n.activeId === initial.uuid && c.online
    readonly property var p: activeNet ? c.current : (initial.uuid ? c.rows.saved.find(x => x.uuid === initial.uuid) : c.rows.nearby.find(x => x.ap === initial.ap)) ?? initial
    readonly property bool manual: !!initial.manual
    readonly property bool known: !!p.uuid
    property var link: ({})
    Process {
        command: ["python3", "-B", page.c.infoScript, "link", page.n.device || ""]
        running: page.activeNet && page.visible
        stdout: SplitParser {
            onRead: line => page.link = JSON.parse(line)
        }
    }
    property int mode: 0
    readonly property string auth: manual ? ["wpa-psk", "sae", "open"][mode] : p.auth ?? ""
    readonly property bool password: !known && ["wpa-psk", "sae"].includes(auth)
    readonly property bool advanced: !known && ["legacy", "eap"].includes(auth)
    readonly property bool hasAP: !!p.ap
    property bool remember: auth !== "open"
    Component.onCompleted: {
        if (manual)
            ssid.forceActiveFocus();
        else if (password)
            pass.forceActiveFocus();
    }
    clip: true
    contentWidth: width
    contentHeight: stack.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    function connectNetwork() {
        if (c.busy || !c.available)
            return;
        if (known)
            c.run("connect", {
                uuid: p.uuid,
                ap: p.ap
            });
        else {
            c.run("join", {
                name: manual ? ssid.text : p.name,
                ap: p.ap,
                auth: auth,
                secret: password ? pass.text : "",
                auto: remember
            });
            pass.clear();
        }
    }
    ScrollBar.vertical: ScrollBar {
        policy: page.contentHeight > page.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
    }
    Column {
        id: stack
        width: parent.width
        spacing: 8
        Card {
            visible: !page.manual
            height: 76
            Rectangle {
                x: 12
                y: 13
                width: 50
                height: 50
                radius: 15
                color: "#1797e6cd"
                Glyph {
                    anchors.centerIn: parent
                    text: page.hasAP ? page.c.icon(page.p.signal) : "󰓎"
                    font.pixelSize: 25
                    color: P.deskMint
                }
            }
            Txt {
                x: 74
                y: 12
                width: share.visible ? 239 : 285
                height: 27
                font.pixelSize: 16
                font.weight: Font.Bold
                text: page.p.name || "—"
            }
            Txt {
                x: 74
                y: 39
                width: share.visible ? 239 : 288
                height: 22
                color: "#b2beda"
                font.pixelSize: 12
                text: [page.activeNet ? page.c.internet : "", page.p.security, page.hasAP ? page.p.signal + "%" : page.p.bound || "Out of range", page.n.metered && page.activeNet ? "Metered" : ""].filter(Boolean).join("  ·  ")
            }
            Btn {
                id: share
                visible: page.c.canShare && ["open", "wpa-psk", "sae"].includes(page.auth)
                enabled: !page.c.busy || page.c.job === "scan"
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 40
                height: 40
                glyph: "󰐲"
                glyphSize: 22
                selected: true
                soft: true
                hint: "Share Wi-Fi · QR code"
                onClicked: page.c.shareNetwork()
            }
        }
        WifiInput {
            id: ssid
            visible: page.manual
            width: parent.width
            placeholderText: "Network name (SSID)"
            glyph: "󰖩"
            maximumLength: 32
            onAccepted: if (page.password)
                pass.forceActiveFocus()
        }
        Row {
            visible: page.manual
            spacing: 7
            Repeater {
                model: ["WPA2", "WPA3", "Open"]
                Btn {
                    required property int index
                    required property string modelData
                    width: 120
                    text: modelData
                    selected: page.mode === index
                    soft: true
                    onClicked: {
                        page.mode = index;
                        pass.clear();
                    }
                }
            }
        }
        Card {
            visible: page.activeNet
            height: 88
            Txt {
                x: 14
                width: 217
                y: 7
                height: 23
                font.pixelSize: 15
                font.weight: Font.Bold
                color: P.deskMint
                text: page.link.mode ? page.link.wifi + "  ·  " + page.link.mode : "Wi-Fi link"
            }
            Txt {
                x: 14
                width: 218
                y: 30
                height: 18
                font.pixelSize: 11
                color: "#b4c0da"
                text: page.link.supported ? "AP   " + page.link.supported : page.n.device
            }
            Btn {
                x: 241
                y: 10
                width: 123
                height: 36
                glyph: "󰒍"
                text: "Devices"
                hint: "Discover local devices"
                soft: true
                selected: true
                onClicked: {
                    page.c.confirm = "";
                    page.c.devicesOpen = true;
                }
            }
            Row {
                x: 12
                y: 54
                Repeater {
                    model: [page.link.rx || "—", page.link.tx || (page.n.rate ? page.n.rate + " Mbps" : "—"), page.link.signal || page.n.dbm || "—"]
                    Item {
                        required property int index
                        required property string modelData
                        width: 118
                        height: 25
                        Glyph {
                            width: 20
                            height: 25
                            font.pixelSize: 15
                            text: ["󰁅", "󰁝", "󰤨"][parent.index]
                            color: [P.deskMint, P.deskLilac, P.deskSky][parent.index]
                        }
                        Txt {
                            x: 24
                            width: 92
                            height: 25
                            font.pixelSize: 12
                            text: parent.modelData
                        }
                        HoverHandler {
                            id: tip
                        }
                        ToolTip.visible: tip.hovered
                        ToolTip.delay: 400
                        ToolTip.text: ["Receive PHY rate", "Transmit PHY rate", "Signal strength"][index]
                    }
                }
            }
        }
        Card {
            visible: page.hasAP && !page.manual
            height: 58
            Row {
                x: 7
                y: 8
                Repeater {
                    model: ["Band", "Channel", "Width", "Max PHY"]
                    Item {
                        required property int index
                        required property string modelData
                        width: 90
                        height: 42
                        Txt {
                            width: 90
                            horizontalAlignment: Text.AlignHCenter
                            font.pixelSize: 11
                            color: "#acb5d0"
                            text: parent.modelData
                        }
                        Txt {
                            width: 90
                            horizontalAlignment: Text.AlignHCenter
                            y: 19
                            font.weight: Font.DemiBold
                            font.pixelSize: 12
                            text: [page.p.band, page.p.channel, page.p.width ? page.p.width + " MHz" : "—", page.p.rate ? page.p.rate + " Mbps" : "—"][parent.index] ?? "—"
                        }
                    }
                }
            }
        }
        WifiInput {
            id: pass
            visible: page.password
            width: parent.width
            secret: true
            placeholderText: "Wi-Fi password"
            glyph: "󰌾"
            maximumLength: 64
            enabled: !page.c.busy
            onAccepted: if (join.enabled)
                page.connectNetwork()
        }
        Card {
            visible: !page.advanced
            height: 43
            Glyph {
                x: 13
                height: 43
                color: P.deskLilac
                text: "󰑐"
            }
            Txt {
                x: 42
                height: 43
                text: "Auto-join"
            }
            Btn {
                x: 297
                y: 6
                width: 68
                height: 31
                selected: page.known ? !!page.p.auto : page.remember
                soft: true
                accent: P.deskMint
                text: selected ? "On" : "Off"
                enabled: !page.c.busy
                onClicked: if (page.known)
                    page.c.run("auto", {
                        uuid: page.p.uuid,
                        on: !selected
                    })
                else
                    page.remember = !page.remember
            }
        }
        Txt {
            width: parent.width
            leftPadding: 7
            color: "#ffcb98"
            font.pixelSize: 12
            text: page.advanced ? "Use NetworkManager to configure this network." : page.p.compatible === false ? "Profile restricted to another adapter." : !page.activeNet && page.auth === "open" ? "Open network · traffic is not encrypted by Wi-Fi." : !page.c.available ? page.c.problem : ""
            visible: !!text
        }
        Row {
            spacing: 6
            Btn {
                id: join
                visible: !page.activeNet && !page.advanced
                width: page.known ? 178 : 374
                height: 38
                text: page.c.busy && ["join", "connect"].includes(page.c.job) ? "Connecting…" : page.known && !page.hasAP && !page.p.hidden ? "Unavailable" : "Connect"
                selected: true
                accent: P.deskMint
                glyph: "󰖩"
                enabled: page.c.available && !page.c.busy && page.p.compatible !== false && (page.hasAP || page.p.hidden || page.manual && !!ssid.text) && (!page.password || pass.text.length > 0)
                onClicked: page.connectNetwork()
            }
            Btn {
                visible: page.activeNet
                width: 178
                height: 38
                glyph: "󰅛"
                accent: P.deskCoral
                selected: true
                soft: true
                text: page.c.confirm === "disconnect" ? "Confirm" : "Disconnect"
                enabled: !page.c.busy
                onClicked: if (page.c.ask("disconnect", "Press again to disconnect"))
                    page.c.run("disconnect", {
                        uuid: page.p.uuid
                    })
            }
            Btn {
                visible: page.known || page.advanced
                width: page.advanced ? 374 : page.activeNet ? 190 : 136
                height: 38
                glyph: "󰒓"
                text: page.advanced ? "Advanced settings" : "Edit profile"
                onClicked: page.c.settings(page.p.uuid)
            }
            Btn {
                visible: page.known && !page.activeNet
                enabled: !page.c.busy
                width: 48
                height: 38
                glyph: page.c.confirm === "forget" ? "󰄬" : "󰆴"
                hint: "Forget profile"
                selected: page.c.confirm === "forget"
                accent: P.deskCoral
                onClicked: if (page.c.ask("forget", "Press again to forget profile"))
                    page.c.run("forget", {
                        uuid: page.p.uuid
                    })
            }
        }
        Card {
            id: facts
            readonly property var lines: [["Profile", page.p.profile], ["IPv4", page.activeNet ? page.n.ipv4?.join(", ") : ""], ["Gateway", page.activeNet ? page.n.gateway : ""], ["DNS", page.activeNet ? page.n.dns?.join(", ") : ""], ["IPv6", page.activeNet ? page.n.ipv6?.join(", ") : ""], ["Connected", page.activeNet ? page.link.duration : ""], ["RX", page.activeNet ? page.link.rxMode : ""], ["TX", page.activeNet ? page.link.txMode : ""], ["WMM", page.activeNet ? page.link.wmm : ""], ["MFP", page.activeNet ? page.link.mfp : ""], ["BSSID", page.p.bssid], ["Device MAC", page.activeNet ? page.n.mac : ""], ["Frequency", page.p.freq ? page.p.freq + " MHz" : ""], ["Last used", !page.activeNet && page.p.stamp ? Qt.formatDateTime(new Date(1000 * page.p.stamp), "yyyy-MM-dd HH:mm") : ""]].filter(item => !!item[1])
            visible: lines.length > 0
            height: lines.length * 28 + 10
            Column {
                x: 5
                y: 5
                Repeater {
                    model: facts.lines.length
                    Rectangle {
                        required property int index
                        property var line: facts.lines[index] ?? ["", ""]
                        width: 364
                        height: 28
                        radius: 8
                        color: copyHover.hovered ? "#16ffffff" : "transparent"
                        Txt {
                            x: 9
                            height: 28
                            color: "#aab6d3"
                            font.pixelSize: 11
                            text: parent.line[0]
                        }
                        Txt {
                            x: 92
                            width: 237
                            height: 28
                            font.pixelSize: 12
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideMiddle
                            text: parent.line[1]
                        }
                        Glyph {
                            x: 338
                            height: 28
                            font.pixelSize: 13
                            color: P.deskSky
                            text: "󰆏"
                        }
                        HoverHandler {
                            id: copyHover
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler {
                            onTapped: page.c.copy(parent.line[1])
                        }
                    }
                }
            }
        }
    }
}
