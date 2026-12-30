//@ pragma AppId org.quickshell.desk.spotlight
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick.Controls.Basic

ShellRoot {
    id: root
    property string panel: ""
    property double openedAt: 0
    function open(name) {
        const mode = name;
        if (["launcher", "windows", "actions", "web"].includes(name))
            name = "launcher";
        if (name === "hibernate") name = "power";
        if (name === "calendar")
            calendar.reset();
        if (name === "system" || name === "display") {
            menu.tab = name === "display" ? 1 : 0;
            menu.pinned = true;
            name = "menu";
        } else if (name === "menu") {
            menu.tab = 0;
            menu.pinned = false;
        }
        openedAt = Date.now();
        panel = name;
        if (mode === "hibernate") {
            powerMenu.select(3);
            powerMenu.choose(3);
        }
        if (name === "launcher")
            launcher.openMode(mode);
        leave.stop();
        approach.stop();
        if (name === "menu" || name === "calendar")
            approach.restart();
    }
    GlobalShortcut {
        appid: "desk"
        name: "launcher"
        description: "Toggle app launcher"
        onPressed: root.open(root.panel === "launcher" ? "" : "launcher")
    }
    GlobalShortcut {
        appid: "desk"
        name: "power"
        description: "Toggle power menu"
        onPressed: root.open(root.panel === "power" ? "" : "power")
    }
    PowerMenu {
        id: powerMenu
        visible: root.panel === "power"
        onDismiss: root.open("")
        onRequested: action => {
            if (root.panel !== "power") return
            root.open("")
            Quickshell.execDetached([Quickshell.shellPath("libexec/power-action"), action])
        }
    }
    Launcher {
        id: launcher
        visible: root.panel === "launcher"
        onNavigate: name => { if (root.panel === "launcher") root.open(name); }
        onCreateQr: content => {
            root.open("qr")
            qrTool.prefill(content)
        }
    }
    QrGenerator {
        id: qrTool
        visible: root.panel === "qr"
        onDismiss: root.open("")
    }
    property var xraySamples: []
    property var xrayLatest: ({})
    Process {
        id: xrayHistory
        command: ["python3", "-B", Quickshell.shellPath("libexec/xray_history.py")]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const sample = JSON.parse(line);
                root.xrayLatest = sample;
                if (sample.rx != null && sample.tx != null)
                    root.xraySamples = root.xraySamples.slice(-29).concat([{rx: sample.rx, tx: sample.tx, at: Date.now()}]);
            }
        }
        onExited: code => { if (code !== 42) historyRetry.restart(); }
    }
    Timer {
        id: historyRetry
        interval: 3000
        onTriggered: xrayHistory.running = true
    }
    GlobalShortcut {
        appid: "desk"
        name: "keyboard-light"
        description: "Track keyboard backlight"
        onPressed: kbdLight.pressed("toggle")
    }
    KeyboardLight {
        id: kbdLight
        onShow: level => osd.showLevel("keyboard", level, false)
    }
    IpcHandler {
        target: "desk"
        function openPanel(name: string): void {
            root.open(name);
        }
        function toggle(name: string): void {
            root.open(root.panel === name ? "" : name);
        }
        function close(): void {
            root.open("");
        }
        function status(): string {
            return root.panel + " " + menu.tab + " " + (menu.d.cpu ?? "") + " " + osd.visible;
        }
        function trafficHistory(): string {
            return root.xraySamples.length + " " + JSON.stringify(root.xrayLatest);
        }
        function keyboard(direction: string): void {
            kbdLight.pressed(direction);
        }
        function osdUpdate(kind: string, level: int, muted: bool): void {
            osd.showLevel(kind, level, muted);
        }
    }
    NetworkTools {
        visible: root.panel === "netcheck" || root.panel === "speedtest"
        mode: root.panel === "speedtest" ? "speedtest" : "netcheck"
        onDismiss: root.open("")
    }
    Shortcuts {
        visible: root.panel === "shortcuts"
        onDismiss: root.open("")
    }
    BluetoothWindow {
        visible: root.panel === "bluetooth"
        onDismiss: root.open("")
        onBack: root.open(menu.tab ? "display" : "system")
    }
    WifiWindow {
        visible: root.panel === "wifi"
        onDismiss: root.open("")
    }
    Timer {
        id: approach
        interval: 6000
        onTriggered: if ((root.panel === "menu" || root.panel === "calendar") && !menuHover.hovered && !clockHover.hovered && !(root.panel === "menu" && menu.pinned))
            root.open("")
    }
    Timer {
        id: leave
        interval: 360
        onTriggered: if ((root.panel === "menu" || root.panel === "calendar") && !menuHover.hovered && !clockHover.hovered && !(root.panel === "menu" && menu.pinned))
            root.open("")
    }
    function hoverChanged(inside) {
        if (inside) {
            leave.stop();
            if (Date.now() - root.openedAt > 300)
                approach.stop();
        } else if (!approach.running || Date.now() - root.openedAt > 300)
            leave.restart();
    }
    PanelWindow {
        visible: root.panel === "menu"
        WlrLayershell.namespace: "desk-popup"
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
        exclusiveZone: 0
        color: "transparent"
        implicitWidth: 368
        // Keep the layer surface fixed while its visible card changes height.
        implicitHeight: Math.min(screen.height - 46, 74 + 494 + menu.graphHeight + 16)
        mask: Region { item: menuGlass }
        Glass {
            id: menuGlass
            lighterBackground: true
            anchors.top: parent.top
            width: parent.width
            height: Math.min(parent.height, menu.implicitHeight + 16)
            focus: true
            Keys.onEscapePressed: root.open("")
            Keys.onLeftPressed: menu.tab = 0
            Keys.onRightPressed: menu.tab = 1
            HoverHandler {
                id: menuHover
                onHoveredChanged: root.hoverChanged(hovered)
            }
            MenuView {
                id: menu
                samples: root.xraySamples
                xrayLatest: root.xrayLatest
                anchors.fill: parent
                anchors.margins: 8
                visible: root.panel === "menu"
                onClose: root.open("")
                onBluetooth: root.open("bluetooth")
                onWifi: root.open("wifi")
                onPower: root.open("power")
            }
        }
    }
    PanelWindow {
        visible: root.panel === "calendar"
        WlrLayershell.namespace: "desk-clock"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        anchors.top: true
        margins.top: 6
        exclusiveZone: 0
        color: "transparent"
        implicitWidth: 328
        implicitHeight: Math.min(screen.height - 46, calendar.implicitHeight + 16)
        Glass {
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: root.open("")
            Keys.onLeftPressed: calendar.shift(-1)
            Keys.onRightPressed: calendar.shift(1)
            HoverHandler {
                id: clockHover
                onHoveredChanged: root.hoverChanged(hovered)
            }
            CalendarView {
                id: calendar
                anchors.fill: parent
                anchors.margins: 8
                visible: root.panel === "calendar"
                onDismiss: root.open("")
            }
        }
    }
    Osd {
        id: osd
        keyboardEstimate: !kbdLight.readable
        onSyncKeyboard: n => kbdLight.sync(n)
    }
}
