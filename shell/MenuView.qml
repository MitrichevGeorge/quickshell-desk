pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell

Item {
    id: menu
    property int tab: 0
    property bool pinned: false
    property var d: ({})
    property string xrayResult: ""
    property var samples: []
    property var xrayLatest: ({})
    readonly property int graphHeight: 68
    property string ping: ""
    property var queue: ({})
    property string job: ""
    property string message: ""
    property bool failed: false
    property bool offline: false
    readonly property bool busy: job.length > 0
    readonly property var labels: ({
            profile: "Power profile",
            lid: "Lid sleep",
            wg: "WireGuard",
            xray: "System proxy",
            xrayTest: "Xray check",
            ping: "Ping",
            bright: "Brightness",
            gamma: "Gamma",
            temp: "Temperature",
            sun: "Color filter"
        })
    signal close
    signal wifi
    signal bluetooth
    signal power
    implicitHeight: 74 + body.contentHeight
    onVisibleChanged: {
        retry.stop();
        watcher.running = visible;
        if (visible)
            body.contentY = 0;
    }
    onTabChanged: body.contentY = 0
    function feedback(msg, bad = false) {
        message = msg;
        failed = bad;
        clear.interval = bad || job === "xrayTest" ? 4500 : 2000;
        clear.restart();
    }
    function act(key, val) {
        queue[key] = String(val);
        dispatch();
    }
    function dispatch() {
        if (job || worker.running || !Object.keys(queue).length)
            return;
        job = Object.keys(queue)[0];
        xrayResult = "";
        if (job === "ping")
            ping = "";
        worker.command = ["python3", "-B", Quickshell.shellPath("libexec/desk.py"), job, queue[job]];
        delete queue[job];
        worker.running = true;
    }
    Process {
        id: watcher
        command: ["python3", "-B", Quickshell.shellPath("libexec/desk.py"), "watch"]
        stdout: SplitParser {
            onRead: line => {
                menu.d = JSON.parse(line);
                menu.offline = false;
                if (!menu.d.wg)
                    menu.ping = "";
            }
        }
        onExited: (code, status) => {
            if (menu.visible && code !== 0) {
                menu.offline = true;
                retry.restart();
            }
        }
    }
    Timer {
        id: retry
        interval: 3000
        onTriggered: if (menu.visible)
            watcher.running = true
    }
    Process {
        id: worker
        stdout: SplitParser {
            onRead: line => {
                if (menu.job === "ping")
                    menu.ping = line;
                else if (menu.job === "xrayTest")
                    menu.xrayResult = line;
                else if (menu.job === "xray") {
                    const state = JSON.parse(line);
                    menu.d = Object.assign({}, menu.d, {
                        xray: state
                    });
                    menu.xrayResult = state.mode === "on" ? "System proxy on" : "System proxy off";
                }
            }
        }
        onExited: (code, status) => {
            const key = menu.job;
            const label = menu.labels[key];
            if (code !== 0)
                menu.feedback(label + (key === "ping" ? " unavailable" : " failed"), true);
            else if (key === "xray" || key === "xrayTest")
                menu.feedback(menu.xrayResult || "Proxy updated");
            else if (key === "ping")
                menu.feedback("Ping  " + menu.ping);
            else if (key === "wg")
                menu.feedback(label + " request sent");
            else if ((key === "temp" || key === "gamma") && !menu.d.sun)
                menu.feedback(label + " saved · filter off");
            else
                menu.feedback(label + " applied");
            menu.job = "";
            Qt.callLater(menu.dispatch);
        }
    }
    Timer {
        id: clear
        onTriggered: menu.message = ""
    }
    Row {
        width: parent.width
        height: 36
        spacing: 6
        Rectangle {
            height: 36
            width: parent.width - 168
            radius: 12
            color: "#550d0f1b"
            Rectangle {
                x: 3 + menu.tab * width
                y: 3
                height: 30
                width: (parent.width - 6) / 2
                radius: 9
                color: P.deskLilac
                Behavior on x {
                    NumberAnimation {
                        duration: 160
                        easing.type: Easing.OutCubic
                    }
                }
            }
            Row {
                x: 3
                y: 3
                Repeater {
                    model: ["System", "Controls"]
                    Btn {
                        id: tabButton
                        required property string modelData
                        required property int index
                        width: 89
                        height: 30
                        text: modelData
                        glyphSize: 14
                        glyph: index ? "󰒓" : "󰍹"
                        selected: menu.tab === index
                        background: Rectangle {
                            radius: 9
                            color: tabButton.hovered && !tabButton.selected ? "#10ffffff" : "transparent"
                        }
                        onClicked: menu.tab = index
                    }
                }
            }
        }
        Btn {
            width: 36
            height: 36
            glyph: "󰖩"
            hint: "Wi-Fi · Super Ctrl W"
            accent: P.deskSky
            onClicked: menu.wifi()
        }
        Btn {
            width: 36
            height: 36
            glyph: selected ? "󰂯" : "󰂲"
            selected: Bluetooth.defaultAdapter?.enabled ?? false
            soft: true
            accent: P.deskSky
            hint: "Bluetooth"
            onClicked: menu.bluetooth()
        }
        Btn {
            width: 36
            height: 36
            glyph: menu.pinned ? "󰐃" : "󰐄"
            selected: menu.pinned
            soft: true
            accent: "#93e5d6"
            hint: menu.pinned ? "Unpin panel" : "Keep panel open"
            onClicked: menu.pinned = !menu.pinned
        }
        Btn {
            width: 36
            height: 36
            glyph: "󰅖"
            accent: P.deskRose
            hint: "Close"
            onClicked: menu.close()
        }
        WheelHandler {
            onWheel: e => menu.tab = e.angleDelta.y > 0 ? 0 : 1
        }
    }
    Flickable {
        id: body
        anchors.fill: parent
        anchors.topMargin: 44
        anchors.bottomMargin: 30
        clip: true
        contentWidth: width
        contentHeight: menu.tab === 0 ? health.y + health.height : 434
        boundsBehavior: Flickable.StopAtBounds
        interactive: height < contentHeight
        Health {
            id: health
            y: systemView.implicitHeight + 6
            width: menu.width
            visible: menu.visible && menu.tab === 0
        }
        SystemView {
            id: systemView
            width: menu.width
            visible: menu.tab === 0
            controller: menu
        }
        DisplayView {
            width: menu.width
            visible: menu.tab === 1
            controller: menu
        }
    }
    Item {
        id: footer
        anchors.bottom: parent.bottom
        width: parent.width
        height: 26
        readonly property bool bad: !menu.busy && (menu.message ? menu.failed : menu.offline)
        readonly property color tint: menu.busy ? P.deskAmber : bad ? P.deskRose : "#89deca"
        Glyph {
            x: 6
            width: 18
            height: 26
            font.pixelSize: menu.busy || menu.message || footer.bad ? 15 : 9
            color: footer.tint
            text: menu.busy ? "󰑐" : footer.bad ? "󰀪" : menu.message ? "󰄬" : ""
            rotation: menu.busy ? spinner : 0
            property real spinner: 0
            NumberAnimation on spinner {
                from: 0
                to: 360
                duration: 900
                loops: Animation.Infinite
                running: menu.busy && menu.visible
            }
        }
        Txt {
            x: 30
            width: uptime.x - x - 8
            height: 26
            color: menu.busy || menu.message || footer.bad ? footer.tint : P.deskMuted
            font.pixelSize: 12
            text: menu.busy ? (menu.job === "ping" ? "Checking latency…" : "Applying " + menu.labels[menu.job].toLowerCase() + "…") : menu.message || (menu.offline ? "Reconnecting…" : "Ready")
        }
        Row {
            id: uptime
            anchors.right: timeLabel.left
            anchors.rightMargin: 12
            spacing: 5
            Glyph {
                height: 26
                text: "󰔛"
                color: P.deskSky
                font.pixelSize: 15
            }
            Txt {
                height: 26
                text: menu.d.uptime ?? "…"
                font.pixelSize: 11
                color: "#bfc8e3"
            }
            HoverHandler {
                id: uptimeHover
            }
            ToolTip.visible: uptimeHover.hovered
            ToolTip.text: "System uptime"
        }
        Txt {
            id: timeLabel
            anchors.right: powerButton.left
            anchors.rightMargin: 10
            height: 26
            color: P.deskMuted
            font.pixelSize: 12
            text: Qt.formatTime(clock.date, "HH:mm")
            SystemClock {
                id: clock
                precision: SystemClock.Minutes
            }
        }
        Btn {
            id: powerButton
            anchors.right: parent.right
            width: 32
            height: 26
            rounding: 9
            glyph: "󰐥"
            glyphSize: 15
            accent: P.deskRose
            selected: true
            soft: true
            hint: "Power menu"
            onClicked: menu.power()
        }
    }
}
