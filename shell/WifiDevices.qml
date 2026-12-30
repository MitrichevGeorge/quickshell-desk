import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic
import Quickshell.Io

Item {
    id: page
    required property var controller
    property var n: ({})
    property var peers: []
    property double saved: 0
    property bool fromCache: false
    property double now: Date.now() / 1000
    property string progressText: ""
    property var added: []
    readonly property var badges: ({
        http:   { glyph: "󰖟", color: P.deskSky,   label: "HTTP · 80" },
        https:  { glyph: "󰌾", color: P.deskMint,  label: "HTTPS · 443" },
        ssh:    { glyph: "󰌆", color: P.deskLilac, label: "SSH · 22" },
        telnet: { glyph: "󰆍", color: P.deskPeach, label: "Telnet · 23" }
    })
    function iconFor(device) {
        if (device.state === "Local") return "󰌢";
        if (device.gateway) return "󰑩";
        const title = device.title.toLowerCase();
        if (/printer|laserjet|inkjet/.test(title)) return "󰐪";
        if (/iphone|phone|pixel|android/.test(title)) return "󰄜";
        if (/tablet|ipad/.test(title)) return "󰓶";
        if (/chromecast|television|smart[ -]?tv|\btv\b/.test(title)) return "󰔂";
        if (/macbook|laptop|notebook/.test(title)) return "󰌢";
        if (/speaker|sonos|homepod/.test(title)) return "󰓃";
        return "󰒍";
    }
    readonly property string stamp: {
        if (!saved) return "";
        const age = Math.max(0, now - saved);
        if (age < 60) return "Just now";
        if (age < 3600) return Math.floor(age / 60) + "m ago";
        if (age < 86400) return Math.floor(age / 3600) + "h ago";
        return Math.floor(age / 86400) + "d ago";
    }
    Timer {
        running: page.visible && page.saved > 0
        repeat: true
        interval: 15000
        onTriggered: page.now = Date.now() / 1000
    }
    Timer {
        id: highlight
        interval: 4800
        onTriggered: page.added = []
    }
    property var sources: []
    readonly property bool loading: discovery.running
    readonly property string summary: fromCache ? "Saved list  ·  F5 to refresh"
        : sources.length ? sources.join("  ·  ") : "Neighbor cache only"
    readonly property var devices: {
        const local = {
            title: "This device",
            vendor: n.device,
            mac: n.mac || "",
            ips: (n.ipv4 || []).concat(n.ipv6 || []),
            state: "Local"
        };
        const result = peers.map(p => {
            const gw = p.ips.includes(n.gateway);
            return Object.assign({}, p, {
                gateway: gw,
                title: gw ? "Gateway" : p.name || (p.vendor && p.vendor !== "Private MAC" ? p.vendor : p.sources?.includes("UPnP") ? "UPnP device" : "Device")
            });
        });
        // A gateway is part of the current IP configuration even before
        // the first neighbor entry appears. Never imply it's reachable.
        if (n.gateway && !local.ips.includes(n.gateway) && !result.some(p => p.gateway))
            result.unshift({title: "Gateway", gateway: true, ips: [n.gateway], state: "Configured"});
        // Preserve the numeric IP order within both groups.
        return [local, ...result.filter(p => p.gateway), ...result.filter(p => !p.gateway)];
    }
    readonly property var filtered: {
        const key = search.text.trim().toLowerCase();
        if (!key) return devices;
        const service = Object.prototype.hasOwnProperty.call(badges, key);
        return devices.filter(p => service ? p.services?.includes(key)
            : [p.title, p.name, p.vendor, p.mac, p.state, ...(p.sources || []), ...(p.services || []), ...p.ips].join(" ").toLowerCase().includes(key));
    }
    function find() {
        search.forceActiveFocus();
        search.selectAll();
    }
    function refresh(manual = true) {
        if (loading || !controller.online)
            return;
        n = controller.net;
        progressText = saved ? "Refreshing devices…" : "Discovering devices…";
        discovery.command = ["python3", "-B", controller.infoScript, manual ? "refresh" : "discover", n.device, n.deviceKey || ""];
        discovery.running = true;
    }
    function applySnapshot(snapshot, cached) {
        const previous = peers;
        const compare = !cached && saved > 0;
        const next = snapshot.devices;
        added = [];
        highlight.stop();
        if (compare) {
            // Match shared MACs by address first, then allow a unique MAC to move.
            const byMac = new Map(), byIp = new Map(), used = new Set(), fresh = [];
            previous.forEach((p, i) => {
                if (p.mac) byMac.set(p.mac, byMac.has(p.mac) ? null : i);
                p.ips.forEach(ip => byIp.set(ip, i));
            });
            for (const p of next) {
                let i;
                for (const ip of p.ips) {
                    const other = byIp.get(ip);
                    if (other !== undefined && (!p.mac || !previous[other].mac || p.mac === previous[other].mac) && !used.has(other)) {
                        i = other;
                        break;
                    }
                }
                if (i === undefined && p.mac)
                    i = byMac.get(p.mac);
                if (i == null || used.has(i))
                    fresh.push(p.ips[0]);
                else
                    used.add(i);
            }
            added = fresh;
            const removed = previous.length - used.size;
            const delta = [];
            if (fresh.length) delta.push("+" + fresh.length + " added");
            if (removed) delta.push("−" + removed + " removed");
            controller.info(delta.join("  ·  ") || "No changes");
            if (fresh.length) highlight.restart();
        }
        const offset = list.contentY - list.originY;
        if (JSON.stringify(previous) !== JSON.stringify(next)) {
            peers = next;
            list.forceLayout();
            list.contentY = list.originY + Math.max(0, Math.min(offset, list.contentHeight - list.height));
        }
        sources = snapshot.sources;
        now = Date.now() / 1000;
        saved = snapshot.saved;
        fromCache = cached;
    }
    Component.onCompleted: {
        n = controller.net;
        const snapshot = controller.deviceSnapshot;
        if (n.deviceKey && snapshot && snapshot.key === n.deviceKey && now - snapshot.saved < 7 * 86400) {
            applySnapshot(snapshot, true);
            if (now - saved >= 120 || !peers.length || peers.some(p => !p.services))
                refresh();
        } else {
            refresh(false);
        }
    }
    Component.onDestruction: discovery.running = false
    Process {
        id: discovery
        stdout: SplitParser {
            onRead: line => {
                if (!page.controller.devicesOpen || page.n.deviceKey !== page.controller.net.deviceKey || page.n.device !== page.controller.net.device)
                    return;
                const msg = JSON.parse(line);
                if (msg.error) {
                    page.controller.info(page.saved ? "Update failed · list kept" : "Device discovery unavailable", true);
                    return;
                }
                if (msg.pending) {
                    if (!page.saved && msg.devices) page.peers = msg.devices;
                    if (msg.progress) page.progressText = msg.progress;
                    return;
                }
                if (msg.key !== page.n.deviceKey) return;
                page.applySnapshot(msg, false);
                if (msg.key) page.controller.deviceSnapshot = msg;
                if (msg.cacheError)
                    page.controller.info("Updated · could not save", true);
            }
        }
        onExited: code => {
            if (code !== 0 && page.controller.devicesOpen)
                page.controller.info("Device discovery failed", true);
        }
    }
    WifiInput {
        id: search
        width: parent.width
        placeholderText: "Name, IP, MAC, vendor or service"
        onTextChanged: list.positionViewAtBeginning()
    }
    Txt {
        x: 5
        y: 41
        height: 30
        width: 275
        text: page.controller.current?.name || page.n.device || ""
        color: "#c1cbe5"
        font.pixelSize: 12
    }
    Txt {
        anchors.right: parent.right
        anchors.rightMargin: 6
        y: 41
        height: 30
        text: search.text.trim() ? page.filtered.length + " / " + page.devices.length : page.devices.length + (page.devices.length === 1 ? " device" : " devices")
        color: P.deskMint
        font.pixelSize: 12
    }
    ListView {
        id: list
        anchors.fill: parent
        anchors.topMargin: 72
        clip: true
        spacing: 7
        boundsBehavior: Flickable.StopAtBounds
        model: page.filtered
        ScrollBar.vertical: ScrollBar {}
        delegate: Card {
            id: tile
            required property var modelData
            readonly property var d: modelData
            readonly property bool recent: d.state !== "Local" && page.added.includes(d.ips[0])
            readonly property string detail: [d.gateway ? d.name : "", d.vendor !== d.title ? d.vendor : "", ...(d.sources || [])].filter(Boolean).join(" · ")
            width: ListView.view.width
            height: 45 + addresses.implicitHeight + 5
            Rectangle {
                x: 10
                y: 9
                width: 32
                height: 32
                radius: 10
                color: tile.recent ? "#4097e6cd" : "#1797e6cd"
                Behavior on color { ColorAnimation { duration: 180 } }
                Glyph {
                    anchors.centerIn: parent
                    color: P.deskMint
                    text: page.iconFor(tile.d)
                }
            }
            Txt {
                x: 52
                y: 7
                height: 20
                width: 222 - badgesRow.width
                font.weight: Font.Bold
                text: tile.d.title
            }
            Row {
                id: badgesRow
                anchors.right: parent.right
                anchors.rightMargin: 101
                y: 5
                spacing: 3
                Repeater {
                    model: tile.d.services || []
                    Rectangle {
                        id: badge
                        required property string modelData
                        readonly property var service: page.badges[modelData]
                        width: 23
                        height: 22
                        radius: 7
                        color: Qt.alpha(service.color, over.hovered ? .25 : .11)
                        Accessible.role: Accessible.StaticText
                        Accessible.name: service.label + (page.fromCache ? " · Last advertised" : " · Advertised")
                        Glyph {
                            anchors.centerIn: parent
                            font.pixelSize: 15
                            color: badge.service.color
                            text: badge.service.glyph
                        }
                        HoverHandler { id: over }
                        ToolTip.visible: over.hovered
                        ToolTip.delay: 180
                        ToolTip.text: Accessible.name
                    }
                }
            }
            Txt {
                x: 52
                y: 26
                height: 16
                width: 221
                font.pixelSize: 11
                color: "#b1bed8"
                text: tile.detail || (tile.d.ips.length === 1 ? (tile.d.ips[0].includes(":") ? "IPv6" : "IPv4") : tile.d.ips.length + " addresses")
            }
            Rectangle {
                x: 279
                y: 13
                width: 85
                height: 24
                radius: 8
                color: Qt.alpha(stateText.color, 0.11)
                Txt {
                    id: stateText
                    anchors.centerIn: parent
                    font.pixelSize: 11
                    color: tile.recent ? P.deskMint : page.fromCache && tile.d.state !== "Local" ? P.deskMuted : tile.d.state === "Advertised" ? P.deskSky : tile.d.state === "Reachable" ? P.deskMint : tile.d.state === "Stale" ? "#ffcb98" : "#bdafff"
                    text: tile.recent ? "New" : page.fromCache && !["Local", "Configured"].includes(tile.d.state) ? "Saved" : tile.d.state
                }
            }
            Column {
                id: addresses
                x: 6
                y: 45
                Repeater {
                    model: tile.d.ips.concat(tile.d.mac ? [tile.d.mac] : [])
                    Rectangle {
                        id: address
                        required property int index
                        required property string modelData
                        width: tile.width - 12
                        height: 24
                        radius: 7
                        color: hover.hovered ? "#16ffffff" : "transparent"
                        Txt {
                            x: 8
                            height: 24
                            font.pixelSize: 11
                            color: "#adb8d1"
                            text: address.index === tile.d.ips.length ? "MAC" : address.modelData.includes(":") ? "IPv6" : "IPv4"
                        }
                        Txt {
                            x: 50
                            height: 24
                            width: 275
                            horizontalAlignment: Text.AlignRight
                            font.pixelSize: 12
                            elide: Text.ElideMiddle
                            text: address.modelData
                        }
                        Glyph {
                            x: 335
                            height: 24
                            font.pixelSize: 13
                            color: P.deskSky
                            text: "󰆏"
                        }
                        HoverHandler {
                            id: hover
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler {
                            onTapped: page.controller.copy(address.modelData)
                        }
                        ToolTip.visible: hover.hovered
                        ToolTip.delay: 500
                        ToolTip.text: address.modelData
                    }
                }
            }
        }
        Txt {
            anchors.centerIn: parent
            visible: !list.count && (!page.loading || !!page.saved)
            text: "No matches"
            color: "#b1bed8"
        }
        footer: Txt {
            width: list.width
            height: visible ? 38 : 0
            horizontalAlignment: Text.AlignHCenter
            visible: list.count === 1 && !page.peers.length && !!page.stamp
            text: "No other devices visible"
            color: "#b1bed8"
        }
    }
}
