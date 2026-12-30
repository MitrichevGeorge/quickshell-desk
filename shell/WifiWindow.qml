pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

PanelWindow {
    id: panel
    signal dismiss
    WlrLayershell.namespace: "desk-wifi"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    anchors {
        top: true
        right: true
    }
    margins {
        top: 6
        right: 6
    }
    implicitWidth: 392
    implicitHeight: Math.min(screen.height - 46, 608)
    exclusiveZone: 0
    color: "transparent"
    property var net: ({})
    property var current: null
    property var rows: ({
            nearby: [],
            saved: []
        })
    property var choice: null
    property bool devicesOpen: false
    property bool qrOpen: false
    readonly property bool sharingActive: !!choice?.uuid && online && choice.uuid === net.activeId
    onSharingActiveChanged: qrOpen = false
    readonly property var shareTarget: !choice?.uuid ? null : sharingActive ? current
        : rows.saved.find(entry => entry.uuid === choice.uuid) ?? null
    readonly property bool canShare: !!(fresh && net.running && shareTarget)
    onCanShareChanged: if (!canShare) qrOpen = false
    readonly property WifiQr qrPage: qr.item as WifiQr
    property var deviceSnapshot: null
    readonly property string infoScript: Quickshell.shellPath("libexec/wifi_info.py")
    onChoiceChanged: {
        devicesOpen = false;
        qrOpen = false;
    }
    onDevicesOpenChanged: {
        clearStatus.stop();
        status = "";
        failed = false;
    }
    onOnlineChanged: if (!online) devicesOpen = false
    function shareNetwork() {
        if (!canShare || devicesOpen)
            return;
        confirm = "";
        clearStatus.stop();
        status = "";
        failed = false;
        qrOpen = true;
    }
    readonly property WifiDevices devicePage: devices.item as WifiDevices
    readonly property bool discovering: devicesOpen && !!panel.devicePage?.loading
    readonly property bool updating: qrOpen ? !!qrPage?.loading : devicesOpen ? discovering : busy || scanWait.running
    function refresh() {
        if (qrOpen) {
            qrPage?.retry();
            return;
        }
        if (!available)
            return;
        if (devicesOpen) {
            if (!discovering) {
                status = "";
                failed = false;
                panel.devicePage?.refresh();
            }
            return;
        }
        if (!busy && !scanWait.running)
            run("scan");
    }
    property bool saved: false
    property string job: ""
    property string status: ""
    property string confirm: ""
    property bool failed: false
    property bool fresh: false
    property bool offline: false
    property double lastScan: -1
    property bool refreshOnOpen: false
    readonly property bool busy: !!job
    readonly property bool available: !!(fresh && net.running && net.device && net.hardware && net.radio && net.managed)
    readonly property bool online: available && net.connected && !!current
    readonly property string problem: offline ? "NetworkManager unavailable" : !fresh ? "Loading Wi-Fi…" : !net.running ? "NetworkManager is offline" : !net.device ? "No Wi-Fi adapter" : !net.hardware ? "Hardware switch off" : !net.radio ? "Wi-Fi is off" : !net.managed ? "Adapter unmanaged" : net.state === "need-auth" ? "Authentication required" : net.state === "ip-config" ? "Getting an address…" : net.state === "prepare" || net.state === "config" ? "Connecting…" : "Not connected"
    readonly property string internet: !online ? problem : ({
            "full": "Online",
            "portal": "Sign in required",
            "limited": "Limited access",
            "none": "Local only"
        })[net.network] ?? "Connected"
    readonly property string script: Quickshell.shellPath("libexec/wifi.py")
    readonly property var labels: ({
            scan: "Scanning Wi-Fi…",
            radio: "Switching radio…",
            connect: "Connecting…",
            join: "Connecting…",
            disconnect: "Disconnecting…",
            auto: "Updating profile…",
            forget: "Removing profile…"
        })
    function icon(n) {
        return n >= 75 ? "󰖩" : n >= 50 ? "󰤥" : n >= 25 ? "󰤢" : "󰤟";
    }
    function signalColor(n) {
        return n >= 65 ? P.deskMint : n >= 40 ? P.deskSky : P.deskPeach;
    }
    function info(message, bad = false) {
        failed = bad;
        status = message;
        clearStatus.interval = bad ? 6000 : 3000;
        clearStatus.restart();
    }
    function back() {
        confirm = "";
        if (qrOpen) {
            qrOpen = false;
            return;
        }
        if (devicesOpen) {
            devicesOpen = false;
            return;
        }
        if (choice) {
            choice = null;
            return;
        }
        if (browser.search.length) {
            browser.resetSearch();
            return;
        }
        dismiss();
    }
    function details(row) {
        confirm = "";
        choice = row;
    }
    function settings(uuid = "") {
        dismiss();
        Quickshell.execDetached(uuid ? ["nm-connection-editor", "--edit=" + uuid] : ["nm-connection-editor", "--show", "--type=802-11-wireless"]);
    }
    function copy(text) {
        if (!text)
            return;
        Quickshell.execDetached(["wl-copy", "--", text]);
        info("Copied");
    }
    function ask(action, caption) {
        if (confirm === action) {
            confirm = "";
            return true;
        }
        confirm = action;
        cancelConfirm.restart();
        info(caption);
        return false;
    }
    function run(action, data = {}) {
        if (busy || task.running || !fresh)
            return;
        if (action === "scan") {
            lastScan = net.scan;
            scanWait.restart();
        }
        confirm = "";
        status = "";
        failed = false;
        job = action;
        task.payload = JSON.stringify(Object.assign({
            op: action,
            device: net.device
        }, data));
        task.running = true;
    }
    function result(ok, message) {
        if (job !== "scan" || (!ok && !devicesOpen))
            info(message, !ok);
        if (!ok && job === "scan")
            scanWait.stop();
        if (ok && ["join", "connect", "forget", "disconnect", "radio"].includes(job)) {
            choice = null;
            saved = false;
            browser.resetSearch();
        }
        job = "";
    }
    onBusyChanged: if (busy) grab.active = false
    onVisibleChanged: {
        if (!visible) grab.active = false;
        retry.stop();
        if (visible) {
            refreshOnOpen = true;
            fresh = false;
            offline = false;
            browser.resetSearch();
            saved = false;
            monitor.running = true;
            browser.find();
        } else {
            scanWait.stop();
            monitor.running = false;
            confirm = "";
            choice = null;
            refreshOnOpen = false;
        }
    }
    Timer {
        id: clearStatus
        onTriggered: {
            panel.status = "";
            panel.failed = false;
        }
    }
    Timer {
        id: cancelConfirm
        interval: 3200
        onTriggered: panel.confirm = ""
    }
    Timer {
        id: scanWait
        interval: 45000
        onTriggered: if (!panel.devicesOpen) panel.info("Scan delayed · showing last results")
    }
    Timer {
        id: retry
        interval: 3000
        onTriggered: if (panel.visible)
            monitor.running = true
    }
    Process {
        id: monitor
        command: ["python3", "-B", panel.script, "watch"]
        stdout: SplitParser {
            onRead: line => {
                const msg = JSON.parse(line);
                if (!msg.status)
                    return;
                if (panel.net.deviceKey !== msg.status.deviceKey || panel.net.activeId !== msg.status.activeId || panel.net.device !== msg.status.device) {
                    panel.devicesOpen = false;
                    panel.qrOpen = false;
                    panel.deviceSnapshot = null;
                }
                if (panel.qrOpen && !panel.sharingActive && msg.list) {
                    const target = panel.shareTarget;
                    const next = msg.list.saved.find(entry => entry.uuid === target?.uuid);
                    if (!next || next.name !== target.name || next.hidden !== target.hidden || next.profile !== target.profile)
                        panel.qrOpen = false;
                }
                // The monitor preloads this once per link, before Devices is opened.
                if (msg.deviceSnapshot && msg.deviceSnapshot.key === msg.status.deviceKey &&
                    (!panel.deviceSnapshot || panel.deviceSnapshot.saved < msg.deviceSnapshot.saved))
                    panel.deviceSnapshot = msg.deviceSnapshot;
                panel.net = msg.status;
                panel.current = msg.current ?? null;
                if (msg.list)
                    panel.rows = msg.list;
                panel.fresh = true;
                panel.offline = false;
                if (panel.refreshOnOpen) {
                    panel.refreshOnOpen = false;
                    if (panel.available && !panel.busy && (msg.status.scanAge < 0 || msg.status.scanAge > 45))
                        panel.run("scan");
                }
                if (scanWait.running && msg.status.scan > panel.lastScan) {
                    scanWait.stop();
                    if (!panel.devicesOpen)
                        panel.info("Networks updated");
                }
            }
        }
        onExited: (code, status) => {
            if (panel.visible && code !== 0) {
                panel.offline = true;
                panel.fresh = false;
                retry.restart();
            }
        }
    }
    Process {
        id: task
        property string payload: ""
        command: ["python3", "-B", panel.script, "action"]
        stdinEnabled: true
        onStarted: {
            write(payload + "\n");
            payload = "";
        }
        stdout: SplitParser {
            onRead: line => {
                const answer = JSON.parse(line);
                panel.result(answer.ok, answer.message);
            }
        }
        onExited: (code, exitStatus) => {
            payload = "";
            if (panel.job)
                panel.result(false, "Action failed · try again");
        }
    }
    Timer {
        id: grabDelay
        interval: 250
        running: panel.visible && !panel.busy
        onTriggered: grab.active = true
    }
    HyprlandFocusGrab {
        id: grab
        windows: [panel]
        onCleared: if (panel.visible && !panel.busy)
            panel.dismiss()
    }
    Glass {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: panel.back()
        Keys.onPressed: e => {
            if (e.modifiers & Qt.ControlModifier && e.key === Qt.Key_F && (panel.devicesOpen || !panel.choice)) {
                if (panel.devicesOpen)
                    panel.devicePage?.find();
                else
                    browser.find();
                e.accepted = true;
            }
            if (e.key === Qt.Key_F5 && (panel.available || panel.qrOpen)) {
                panel.refresh();
                e.accepted = true;
            }
        }
        Row {
            x: 10
            y: 9
            spacing: 5
            Item {
                width: panel.qrOpen ? 332 : 212
                height: 36
                Btn {
                    visible: !!panel.choice
                    glyph: "󰁍"
                    flatStyle: true
                    hint: "Back"
                    width: 36
                    height: 36
                    onClicked: panel.back()
                }
                Glyph {
                    visible: !panel.choice
                    text: panel.net.radio ? "󰖩" : "󰖪"
                    color: P.deskLilac
                    font.pixelSize: 21
                    height: 36
                    width: 36
                }
                Txt {
                    x: 40
                    height: 36
                    font.weight: Font.Bold
                    font.pixelSize: 17
                    text: panel.qrOpen ? "Share Wi-Fi" : panel.devicesOpen ? "Devices" : panel.choice ? (panel.choice.manual ? "Hidden network" : "Network details") : "Wi-Fi"
                }
            }
            Btn {
                width: 35
                height: 36
                glyph: "󰑓"
                visible: !panel.qrOpen
                enabled: panel.available && !panel.updating
                hint: panel.devicesOpen ? "Refresh devices · F5" : "Scan Wi-Fi · F5"
                onClicked: panel.refresh()
            }
            Btn {
                width: 35
                height: 36
                glyph: "󰒓"
                visible: !panel.qrOpen
                hint: "Network settings"
                onClicked: panel.settings()
            }
            Btn {
                width: 35
                height: 36
                glyph: "󰐥"
                visible: !panel.qrOpen
                selected: !!panel.net.radio
                soft: true
                accent: panel.confirm === "off" ? P.deskCoral : P.deskMint
                enabled: panel.fresh && !!panel.net.device && !!panel.net.hardware && !panel.busy
                hint: panel.net.radio ? "Turn Wi-Fi off" : "Turn Wi-Fi on"
                onClicked: {
                    if (!panel.online || panel.ask("off", "Press again to turn off Wi-Fi"))
                        panel.run("radio", {
                            on: !panel.net.radio
                        });
                }
            }
            Btn {
                width: 35
                height: 36
                glyph: "󰅖"
                accent: P.deskRose
                hint: "Close"
                onClicked: panel.dismiss()
            }
        }
        WifiBrowser {
            id: browser
            controller: panel
            anchors {
                fill: parent
                topMargin: 54
                leftMargin: 9
                rightMargin: 9
                bottomMargin: 36
            }
            visible: !panel.choice
        }
        Loader {
            anchors.fill: browser
            active: !!panel.choice && !panel.devicesOpen && !panel.qrOpen
            sourceComponent: WifiDetails {
                controller: panel
            }
        }
        Loader {
            id: qr
            anchors.fill: browser
            active: panel.qrOpen && panel.visible
            sourceComponent: WifiQr {
                controller: panel
            }
        }
        Loader {
            id: devices
            anchors.fill: browser
            active: panel.devicesOpen
            sourceComponent: WifiDevices {
                controller: panel
            }
        }
        Item {
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                bottomMargin: 5
            }
            height: 27
            Glyph {
                x: 10
                height: 27
                width: 22
                font.pixelSize: 15
                text: panel.updating ? "󰑐" : panel.qrOpen ? "󰌾" : panel.failed || panel.offline ? "󰀪" : panel.status ? "󰄬" : "󰈀"
                color: panel.failed || panel.offline ? P.deskRose : panel.updating ? P.deskAmber : P.deskMint
                property real phase: 0
                rotation: panel.updating ? phase : 0
                NumberAnimation on phase {
                    from: 0
                    to: 360
                    duration: 900
                    loops: Animation.Infinite
                    running: panel.visible && panel.updating
                }
            }
            Txt {
                x: 37
                height: 27
                width: 258
                font.pixelSize: 12
                color: panel.failed ? P.deskRose : "#c3cbe3"
                text: panel.qrOpen ? (panel.qrPage?.footer || "") : panel.devicesOpen
                    ? (panel.discovering ? (panel.devicePage?.progressText || "Discovering devices…") : panel.status || panel.devicePage?.summary || "")
                    : panel.labels[panel.job] || panel.status || (scanWait.running ? "Scanning Wi-Fi…" : panel.available ? (panel.net.device + (panel.net.metered ? " · Metered" : "")) : panel.problem)
            }
            Txt {
                anchors.right: parent.right
                anchors.rightMargin: 15
                height: 27
                font.pixelSize: 11
                color: P.deskMuted
                text: panel.qrOpen ? "Esc · Back" : panel.devicesOpen ? (panel.devicePage?.stamp || "") : panel.available && panel.net.scanAge >= 0 ? (panel.net.scanAge < 60 ? panel.net.scanAge + "s" : Math.floor(panel.net.scanAge / 60) + "m") + " ago" : ""
            }
        }
    }
}
