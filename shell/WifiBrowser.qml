pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic

Item {
    id: browser
    required property var controller
    readonly property var c: controller
    readonly property var n: c.net
    readonly property var a: c.current ?? {}
    readonly property string search: field.text
    readonly property string needle: search.toLowerCase().trim()
    readonly property var filtered: {
        if (!c.fresh)
            return [];
        const list = c.saved ? c.rows.saved : c.available ? c.rows.nearby : [];
        return !needle ? list : list.filter(r => [r.name, r.profile, r.security, r.band, r.bound].join(" ").toLowerCase().includes(needle));
    }
    function resetSearch() {
        field.clear();
        list.currentIndex = -1;
        list.positionViewAtBeginning();
    }
    function find() {
        field.forceActiveFocus();
        field.selectAll();
    }
    function navigate(step) {
        if (!filtered.length)
            return;
        list.currentIndex = Math.min(filtered.length - 1, Math.max(0, list.currentIndex + step));
        list.positionViewAtIndex(list.currentIndex, ListView.Contain);
    }
    function select() {
        if (filtered.length)
            c.details(filtered[Math.max(0, list.currentIndex)]);
    }
    Card {
        id: hero
        width: parent.width
        height: 132
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {
                position: 0
                color: browser.c.online ? "#33389e99" : "#22a5aaff"
            }
            GradientStop {
                position: 1
                color: "#11c4ceff"
            }
        }
        Item {
            visible: browser.c.online
            anchors.fill: parent
            Rectangle {
                x: 12
                y: 13
                width: 46
                height: 46
                radius: 15
                color: "#20" + P.deskMint.slice(1)
                Glyph {
                    anchors.centerIn: parent
                    font.pixelSize: 26
                    color: P.deskMint
                    text: browser.c.icon(browser.a.signal ?? 0)
                }
            }
            MouseArea {
                width: 306
                height: 64
                cursorShape: Qt.PointingHandCursor
                onClicked: browser.c.details(browser.a)
            }
            Txt {
                x: 70
                y: 10
                height: 24
                width: 210
                text: browser.a.name || "Hidden network"
                font.pixelSize: 16
                font.weight: Font.Bold
            }
            Txt {
                x: 70
                y: 34
                height: 21
                width: 232
                font.pixelSize: 11
                color: browser.n.network === "full" ? P.deskMint : "#ffd197"
                text: [browser.c.internet, browser.a.band, browser.a.security].filter(Boolean).join("  ·  ")
            }
            Btn {
                x: 314
                y: 14
                width: 46
                height: 40
                glyph: "󰋼"
                accent: P.deskMint
                hint: "Connection details"
                onClicked: browser.c.details(browser.a)
            }
            Row {
                x: 12
                y: 69
                spacing: 4
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        height: 30
                        width: 114
                        radius: 9
                        color: "#2b0d1426"
                        Glyph {
                            x: 6
                            height: 30
                            width: 20
                            font.pixelSize: 16
                            color: ["#9edefd", "#ccb8ff", browser.c.signalColor(browser.a.signal ?? 0)][parent.index]
                            text: ["󰁅", "󰁝", "󰢾"][parent.index]
                        }
                        Txt {
                            x: 29
                            height: 30
                            width: 83
                            font.pixelSize: 12
                            text: [browser.n.down, browser.n.up, browser.n.dbm || ((browser.a.signal ?? 0) + "%")][parent.index] ?? "—"
                        }
                    }
                }
            }
            Btn {
                x: 6
                y: 101
                flatStyle: true
                width: 148
                height: 28
                glyph: "󰆏"
                glyphSize: 13
                labelSize: 11
                text: browser.n.ipv4?.[0] ?? "IPv6"
                hint: "Copy IP address"
                onClicked: browser.c.copy(browser.n.ipv4?.[0] || browser.n.ipv6?.[0])
            }
            Txt {
                x: 165
                y: 101
                height: 28
                font.pixelSize: 11
                color: "#b2bed6"
                text: browser.n.rate ? browser.n.rate + " Mbps" : ""
            }
            Btn {
                x: 262
                y: 101
                height: 28
                width: 106
                flatStyle: true
                glyph: "󰅛"
                glyphSize: 14
                labelSize: 11
                accent: P.deskCoral
                enabled: !browser.c.busy
                text: browser.c.confirm === "disconnect" ? "Confirm" : "Disconnect"
                onClicked: if (browser.c.ask("disconnect", "Press again to disconnect"))
                    browser.c.run("disconnect", {
                        uuid: browser.a.uuid
                    })
            }
        }
        Column {
            visible: !browser.c.online
            anchors.centerIn: parent
            spacing: 8
            Glyph {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "󰖪"
                font.pixelSize: 24
                color: "#acb6dc"
            }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: browser.c.problem
                font.pixelSize: 14
            }
            Btn {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: !!browser.n.hardware && !browser.n.radio && !!browser.n.device
                text: "Enable Wi-Fi"
                selected: true
                onClicked: browser.c.run("radio", {
                    on: true
                })
            }
        }
    }
    WifiInput {
        id: field
        width: parent.width
        y: 140
        placeholderText: browser.c.saved ? "Search saved profiles" : "Search networks"
        onTextChanged: {
            list.currentIndex = -1;
            list.positionViewAtBeginning();
        }
        Keys.onDownPressed: browser.navigate(1)
        Keys.onUpPressed: browser.navigate(-1)
        onAccepted: browser.select()
    }
    Row {
        y: 186
        spacing: 5
        Btn {
            width: 125
            height: 32
            text: "Nearby  " + (browser.c.available ? browser.c.rows.nearby.length : 0)
            selected: !browser.c.saved
            soft: true
            glyph: "󰖩"
            onClicked: {
                browser.c.saved = false;
                browser.resetSearch();
            }
        }
        Btn {
            width: 124
            height: 32
            text: "Saved  " + browser.c.rows.saved.length
            selected: browser.c.saved
            soft: true
            glyph: "󰓎"
            onClicked: {
                browser.c.saved = true;
                browser.resetSearch();
            }
        }
        Btn {
            width: 115
            height: 32
            text: "Hidden"
            glyph: "󰐕"
            hint: "Join a hidden network"
            enabled: browser.c.available && !browser.c.busy
            onClicked: browser.c.details({
                manual: true,
                name: "",
                auth: "wpa-psk"
            })
        }
    }
    ListView {
        id: list
        y: 226
        width: parent.width
        height: Math.max(0, parent.height - y)
        model: browser.filtered.length
        currentIndex: -1
        clip: true
        spacing: 4
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        ScrollBar.vertical: ScrollBar {
            policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        }
        delegate: Rectangle {
            id: tile
            required property int index
            readonly property var row: browser.filtered[index] ?? {}
            readonly property bool inRange: !!row.ap
            readonly property string meta: row.active ? "Connected" : row.compatible === false ? "Bound to " + (row.bound || "another adapter") : !inRange ? "Out of range" : (row.bands ?? [row.band]).join(" / ")
            width: list.width - 5
            height: 55
            radius: 12
            color: over.hovered || ListView.isCurrentItem ? "#22bdc4ff" : "#0edbe2ff"
            HoverHandler {
                id: over
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                property var pressedRow: null
                onPressedChanged: if (pressed)
                    pressedRow = tile.row
                onTapped: browser.c.details(pressedRow ?? tile.row)
            }
            Glyph {
                x: 8
                width: 33
                height: 55
                font.pixelSize: 21
                text: tile.inRange ? browser.c.icon(tile.row.signal) : "󰓎"
                color: tile.inRange ? browser.c.signalColor(tile.row.signal) : "#919bb6"
            }
            Txt {
                x: 49
                y: 6
                height: 22
                width: 219
                text: (browser.c.saved ? tile.row.profile : tile.row.name) || "—"
                font.weight: Font.DemiBold
            }
            Row {
                x: 49
                y: 28
                spacing: 5
                Glyph {
                    height: 20
                    font.pixelSize: 12
                    color: tile.row.auth === "open" ? "#ffd197" : "#a6b1cd"
                    text: "󰌾"
                    visible: tile.row.auth !== "open"
                }
                Txt {
                    height: 20
                    width: 207
                    font.pixelSize: 11
                    color: tile.row.auth === "open" ? "#ffd197" : "#b3bdd6"
                    text: [tile.row.security, tile.meta, tile.row.uuid && !browser.c.saved ? "Saved" : ""].filter(Boolean).join("  ·  ")
                }
            }
            Txt {
                x: 271
                width: 48
                height: 55
                horizontalAlignment: Text.AlignRight
                font.pixelSize: 12
                text: tile.inRange ? tile.row.signal + "%" : ""
                color: "#bcc6de"
            }
            Glyph {
                x: 327
                width: 35
                height: 55
                text: tile.row.active ? "󰄬" : "󰅂"
                color: tile.row.active ? P.deskMint : "#a8b1ce"
            }
        }
    }
    Column {
        visible: !browser.filtered.length
        anchors.centerIn: list
        spacing: 10
        Glyph {
            anchors.horizontalCenter: parent.horizontalCenter
            font.pixelSize: 25
            color: "#a2accd"
            text: browser.needle ? "󰍉" : "󰖪"
        }
        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            font.pixelSize: 13
            color: "#b4bfd9"
            text: !browser.c.fresh ? browser.c.problem : browser.needle ? "No matches" : browser.c.saved ? "No saved networks" : !browser.c.available ? browser.c.problem : browser.c.online ? "No other networks nearby" : "No networks found"
        }
    }
}
