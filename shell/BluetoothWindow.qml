pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "Palette.js" as P

PanelWindow {
    id: panel
    signal dismiss()
    signal back()
    WlrLayershell.namespace: "desk-popup"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    anchors { top: true; right: true }
    margins { top: 6; right: 6 }
    implicitWidth: Math.min(368, screen.width - 12)
    implicitHeight: Math.min(546, screen.height - 46)
    color: "transparent"
    exclusiveZone: 0

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool powered: adapter?.enabled ?? false
    readonly property bool blocked: adapter?.state === BluetoothAdapterState.Blocked
    readonly property bool busy: task.running || job !== ""
    property bool nearby: false
    property bool keyboardSelection: false
    property string expanded: ""
    property string confirm: ""
    property string job: ""
    property string message: ""
    property bool failed: false
    readonly property var devices: visible && powered ? Array.from(adapter.devices.values) : []
    readonly property var saved: devices.filter(d => d.paired || d.connected)
    readonly property var found: devices.filter(d => !d.paired && !d.connected)
    readonly property int connected: saved.filter(d => d.connected).length
    readonly property var rows: nearby ? found : saved.slice().sort((a,b) => Number(b.connected) - Number(a.connected) || a.name.localeCompare(b.name))

    function icon(d) {
        const name = d.icon || ""
        if (name.includes("head")) return "󰋋"
        if (name.includes("audio")) return "󰓃"
        if (name.includes("mouse")) return "󰍽"
        if (name.includes("keyboard")) return "󰌌"
        if (name.includes("phone")) return "󰏲"
        if (name.includes("gaming")) return "󰊴"
        if (name.includes("computer")) return "󰌢"
        return "󰂯"
    }
    function feedback(text, bad = false) {
        message = text
        failed = bad
        clear.restart()
    }
    function stopScan() {
        scanTimer.stop()
        if (scanner.running) scanner.running = false
    }
    function scan() {
        if (!powered || busy || scanner.running) return
        nearby = true
        message = ""
        scanner.running = true
        scanTimer.restart()
    }
    function selectTab(value) {
        nearby = value
        if (value) scan()
        else stopScan()
    }
    function run(action, d) {
        if (busy || !adapter) return
        const base = ["busctl", "--system", "--timeout=60s"]
        const device = d?.dbusPath || ""
        if (action === "Power") {
            stopScan()
            task.command = base.concat(["set-property", "org.bluez", adapter.dbusPath, "org.bluez.Adapter1", "Powered", "b", powered ? "false" : "true"])
        } else if (!device) return
        else if (action === "Forget")
            task.command = base.concat(["call", "org.bluez", adapter.dbusPath, "org.bluez.Adapter1", "RemoveDevice", "o", device])
        else if (action === "Trust" || action === "Untrust")
            task.command = base.concat(["set-property", "org.bluez", device, "org.bluez.Device1", "Trusted", "b", action === "Trust" ? "true" : "false"])
        else
            task.command = base.concat(["call", "org.bluez", device, "org.bluez.Device1", action])
        job = action
        message = ""
        confirm = ""
        task.running = true
    }
    onVisibleChanged: {
        stopScan()
        expanded = ""; confirm = ""; nearby = false; message = ""; keyboardSelection = false
        if (!visible) grab.active = false
        else list.currentIndex = 0
    }
    onPoweredChanged: if (!powered) { stopScan(); nearby = false; expanded = "" }
    onNearbyChanged: { expanded = ""; list.currentIndex = 0; keyboardSelection = false }
    onExpandedChanged: confirm = ""
    Timer { id: clear; interval: 4500; onTriggered: panel.message = "" }
    Timer { id: scanTimer; interval: 20000; onTriggered: panel.stopScan() }
    Timer { interval: 5000; running: panel.confirm !== ""; onTriggered: panel.confirm = "" }
    Timer { interval: 220; running: panel.visible && !panel.busy; onTriggered: grab.active = true }
    HyprlandFocusGrab {
        id: grab
        windows: [panel]
        onCleared: if (panel.visible && !panel.busy) panel.dismiss()
    }
    onBusyChanged: if (busy) grab.active = false
    Process {
        id: scanner
        command: ["bluetoothctl", "--timeout", "20", "scan", "on"]
        onExited: code => {
            if (scanTimer.running && code !== 0) panel.feedback("Scan failed", true)
            scanTimer.stop()
        }
    }
    Process {
        id: task
        onExited: code => {
            const action = panel.job
            panel.job = ""
            if (code !== 0) {
                panel.feedback(action + " failed · Check the device", true)
                return
            }
            if (action === "Pair") {
                panel.selectTab(false)
                panel.feedback("Paired · Select Connect")
            } else {
                if (action === "Forget") panel.expanded = ""
                panel.feedback(({Connect:"Connected", Disconnect:"Disconnected", Forget:"Device forgotten", Trust:"Trusted", Untrust:"Trust removed", Power:"Bluetooth updated"})[action] || "Done")
            }
        }
    }
    Glass {
        lighterBackground: true
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: {
            if (panel.confirm) panel.confirm = ""
            else if (panel.expanded) panel.expanded = ""
            else panel.dismiss()
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_R) panel.scan()
            else if (event.key === Qt.Key_Left) panel.selectTab(false)
            else if (event.key === Qt.Key_Right && panel.powered) panel.selectTab(true)
            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                if (!panel.keyboardSelection) list.currentIndex = 0
                else if (event.key === Qt.Key_Down) list.incrementCurrentIndex()
                else list.decrementCurrentIndex()
                panel.keyboardSelection = true
            }
            else if (event.key === Qt.Key_Return && panel.keyboardSelection && list.currentItem) list.currentItem.activate()
            else if (event.key === Qt.Key_Backspace) panel.back()
            else return
            event.accepted = true
        }
        Row {
            x: 10; y: 10; width: parent.width - 20; height: 36; spacing: 6
            Btn { width: 34; height: 36; glyph: "󰅁"; hint: "Control center"; onClicked: panel.back() }
            Txt { width: parent.width - 160; height: 36; text: "Bluetooth"; font.pixelSize: 18; font.weight: Font.DemiBold }
            Btn { width: 34; height: 36; glyph: scanner.running ? "󰓛" : "󰑐"; hint: scanner.running ? "Stop scan" : "Scan  ·  R"; enabled: panel.powered && !panel.busy; onClicked: scanner.running ? panel.stopScan() : panel.scan() }
            Btn { width: 34; height: 36; glyph: panel.powered ? "󰂯" : "󰂲"; selected: panel.powered; accent: P.deskSky; enabled: !!panel.adapter && !panel.blocked && !panel.busy; hint: panel.powered ? "Turn off" : "Turn on"; onClicked: panel.run("Power") }
            Btn { width: 34; height: 36; glyph: "󰅖"; hint: "Close"; onClicked: panel.dismiss() }
        }
        Row {
            x: 10; y: 56; width: parent.width - 20; spacing: 6
            Repeater {
                model: ["Saved", "Nearby"]
                Btn {
                    required property int index
                    required property string modelData
                    width: (parent.width - 6)/2; height: 34
                    enabled: panel.powered
                    text: modelData + "   " + (index ? panel.found : panel.saved).length
                    selected: panel.nearby === (index === 1)
                    onClicked: panel.selectTab(index === 1)
                }
            }
        }
        ListView {
            id: list
            anchors.fill: parent; anchors.topMargin: 100; anchors.bottomMargin: 44; anchors.leftMargin: 10; anchors.rightMargin: 10
            clip: true; spacing: 5; boundsBehavior: Flickable.StopAtBounds
            model: panel.rows
            ScrollBar.vertical: ScrollBar {}
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                readonly property var d: modelData
                readonly property bool open: panel.expanded === d.address
                width: list.width; height: open ? 109 : 62; radius: 14
                color: Qt.alpha(P.deskCard, open || mouse.containsMouse ? .12 : .065)
                function activate() { panel.run(d.connected ? "Disconnect" : d.paired ? "Connect" : "Pair", d) }
                MouseArea {
                    id: mouse
                    width: parent.width - 106; height: 62; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        panel.keyboardSelection = false
                        list.currentIndex = row.index
                        panel.expanded = row.open ? "" : row.d.address
                    }
                }
                Glyph {
                    width: 46; height: 62; font.pixelSize: 22
                    color: row.d.connected ? P.deskMint : P.deskSky
                    text: panel.icon(row.d)
                }
                Txt {
                    x: 46; y: 9; height: 23; width: parent.width - 152
                    text: row.d.name || row.d.address; font.weight: Font.DemiBold
                }
                Txt {
                    x: 46; y: 32; height: 19; width: parent.width - 152; font.pixelSize: 11
                    color: row.d.connected ? P.deskMint : P.deskMuted
                    text: row.d.pairing ? "Pairing…" : row.d.connected ? "Connected" + (row.d.batteryAvailable ? "   ·   " + Math.round(row.d.battery * 100) + "%" : "") : row.d.paired ? (row.d.trusted ? "Saved   ·   Trusted" : "Saved") : "Nearby"
                }
                Btn {
                    x: parent.width - 100; y: 15; width: 92
                    text: row.d.connected ? "Disconnect" : row.d.paired ? "Connect" : "Pair"
                    selected: !row.d.connected; soft: true
                    enabled: !panel.busy && !row.d.pairing
                    onClicked: row.activate()
                }
                Row {
                    x: 10; y: 63; spacing: 6; width: parent.width - 20; visible: row.open
                    Txt { width: parent.width - (row.d.paired ? 173 : 0); height: 34; font.pixelSize: 11; color: P.deskMuted; text: row.d.address }
                    Btn { visible: row.d.paired; enabled: !panel.busy; width: 75; text: row.d.trusted ? "Untrust" : "Trust"; onClicked: panel.run(text, row.d) }
                    Btn {
                        visible: row.d.paired; enabled: !panel.busy; width: 86; accent: P.deskRose; soft: true; selected: true
                        text: panel.confirm === row.d.address ? "Confirm" : "Forget"
                        onClicked: {
                            if (panel.confirm === row.d.address) panel.run("Forget", row.d)
                            else panel.confirm = row.d.address
                        }
                    }
                }
            }
            highlight: Item {
                Rectangle { anchors.verticalCenter: parent.verticalCenter; height: 24; width: 3; color: P.deskLilac; radius: 2; visible: panel.keyboardSelection }
            }
        }
        Column {
            anchors.centerIn: parent; spacing: 8; visible: !list.count
            Glyph { width: 260; text: panel.powered ? "󰂱" : "󰂲"; color: P.deskSky; font.pixelSize: 36 }
            Txt { width: 260; horizontalAlignment: Text.AlignHCenter; text: !panel.adapter ? "No Bluetooth adapter" : panel.blocked ? "Bluetooth blocked" : !panel.powered ? "Bluetooth is off" : panel.nearby ? (scanner.running ? "Looking for devices…" : "No devices nearby") : "No saved devices" }
            Btn { anchors.horizontalCenter: parent.horizontalCenter; visible: !!panel.adapter && !panel.blocked && !scanner.running; enabled: !panel.busy; text: panel.powered ? "Scan" : "Turn on"; onClicked: panel.powered ? panel.scan() : panel.run("Power") }
        }
        Txt {
            x: 17; y: parent.height - 37; height: 29; width: parent.width - 34; font.pixelSize: 12
            color: panel.busy || scanner.running ? P.deskAmber : panel.message && panel.failed ? P.deskRose : P.deskMuted
            text: panel.job === "Pair" ? "Pairing · Check your notifications" : panel.job ? panel.job + "…" : panel.message || (scanner.running ? "Scanning…" : panel.powered ? panel.connected + " connected   ·   R  Scan   ·   ← →  Tabs" : "Bluetooth unavailable")
        }
    }
}
