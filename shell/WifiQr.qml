import "Palette.js" as P
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: page
    required property var controller
    readonly property bool loading: generator.running && !rows.length
    property var rows: []
    property string error: ""
    property double deadline: 0
    property int seconds: 60
    property bool contrast: false
    property bool hasPassword: false
    property string revealed: ""
    property string request: ""
    property string notice: ""
    readonly property bool ready: rows.length > 0
    readonly property string footer: loading ? "Preparing QR code…" : notice || (ready ? "Hides in " + seconds + "s" : "Sharing unavailable")
    readonly property var messages: ({
        unsupported: "This network can’t be shared by QR",
        locked: "Password unavailable",
        changed: "Wi-Fi connection changed",
        encoder: "QR encoder unavailable",
        unavailable: "Couldn’t create a QR code"
    })
    function retry() {
        if (!generator.running && !ready && controller.canShare && controller.qrOpen) {
            error = "";
            generator.running = true;
        }
    }
    function clearPrivate() {
        hidePassword.stop();
        clearNotice.stop();
        revealed = request = notice = "";
        hasPassword = false;
        rows = [];
    }
    function ask(action) {
        if (!hasPassword || !ready || request || !generator.running || !controller.qrOpen) return;
        notice = "";
        request = action;
        generator.write(action + "\n");
    }
    function receive(data) {
        if (data.rows?.length) {
            deadline = Date.now() + 60000;
            seconds = 60;
            hasPassword = !!data.protected;
            rows = data.rows;
        } else if (request === "show" && data.password) {
            revealed = data.password;
            hidePassword.restart();
        } else if (request === "copy" && typeof data.copied === "boolean") {
            notice = data.copied ? "Password copied" : "Couldn’t copy password";
            clearNotice.restart();
        } else {
            clearPrivate();
            error = data.error || "unavailable";
            generator.running = false;
        }
        request = "";
    }
    Component.onCompleted: {
        forceActiveFocus();
        retry();
    }
    Component.onDestruction: {
        generator.running = false;
        clearPrivate();
    }
    Process {
        id: generator
        command: ["python3", "-IB", Quickshell.shellPath("libexec/wifi_qr.py"),
                  page.controller.net.device || "", page.controller.shareTarget?.uuid || "",
                  page.controller.sharingActive ? "--controls" : "--saved-controls"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                if (!page.controller.qrOpen || !page.controller.canShare || page.error) return;
                try {
                    page.receive(JSON.parse(line));
                } catch (_) {
                    page.receive({error: "unavailable"});
                }
            }
        }
        onExited: {
            if (!page.error && (!page.ready || page.hasPassword)) {
                page.clearPrivate();
                page.error = "unavailable";
            }
        }
    }
    Timer {
        interval: 15000
        running: page.loading || !!page.request
        onTriggered: page.receive({error: "unavailable"})
    }
    Timer { id: hidePassword; interval: 15000; onTriggered: page.revealed = "" }
    Timer { id: clearNotice; interval: 1800; onTriggered: page.notice = "" }
    Timer {
        interval: 250
        repeat: true
        running: page.ready
        onTriggered: {
            page.seconds = Math.ceil((page.deadline - Date.now()) / 1000);
            if (page.seconds <= 0)
                page.controller.qrOpen = false;
        }
    }
    Shortcut {
        sequence: "Ctrl+C"
        enabled: page.visible && page.hasPassword
        autoRepeat: false
        onActivated: page.ask("copy")
    }

    Column {
        anchors.centerIn: parent
        width: parent.width
        spacing: page.height < 425 ? 4 : 9
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - 22
            height: 48
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 44; height: 44; radius: 14
                color: Qt.alpha(P.deskMint, .10)
                Glyph {
                    anchors.centerIn: parent
                    text: "󰖩"; font.pixelSize: 23; color: P.deskMint
                }
            }
            Txt {
                x: 57; y: 1
                width: parent.width - 104; height: 25
                font.pixelSize: 17; font.weight: Font.Bold
                text: page.controller.shareTarget?.name || "Wi-Fi"
            }
            Txt {
                x: 57; y: 26
                width: parent.width - 104; height: 20
                color: P.deskMuted; font.pixelSize: 12
                text: [page.controller.sharingActive ? (page.ready ? "Scan to join" : "") : "Saved", page.controller.shareTarget?.security].filter(Boolean).join("  ·  ")
            }
            Btn {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 38; height: 38
                glyph: "󰆗"; glyphSize: 19
                visible: page.ready
                selected: page.contrast; soft: true
                hint: page.contrast ? "Use dark background" : "Switch contrast for scanning"
                onClicked: page.contrast = !page.contrast
            }
        }
        Item {
            id: frame
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(100, Math.floor(Math.min(page.width - 8, page.height - 132) / 2) * 2)
            height: width
            Rectangle {
                anchors.fill: parent
                visible: page.contrast && page.ready
                radius: 22
                color: "#ccdaee"
            }
            HoverHandler {
                id: hover
                enabled: page.ready && !page.contrast
            }
            Canvas {
                id: code
                anchors.fill: parent
                visible: page.ready
                property bool maskReady: false
                property real lightX: hover.hovered ? hover.point.position.x : width * .30
                property real lightY: hover.hovered ? hover.point.position.y : height * .32
                property real shine: hover.hovered ? 1 : 0
                Behavior on lightX { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
                Behavior on lightY { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
                Behavior on shine { NumberAnimation { duration: 200; easing.type: Easing.InOutSine } }
                onLightXChanged: if (visible && shine > 0) requestPaint()
                onLightYChanged: if (visible && shine > 0) requestPaint()
                onShineChanged: if (visible) requestPaint()
                onAvailableChanged: maskReady = false
                onCanvasSizeChanged: maskReady = false
                onVisibleChanged: {
                    maskReady = false;
                    if (visible) requestPaint();
                }
                Connections {
                    target: page
                    function onContrastChanged() { code.requestPaint(); }
                }
                function drawMask(ctx) {
                    const a = page.rows, n = a.length;
                    const pitch = width / (n + 8);
                    const edge = i => Math.round((i + 4) * pitch);
                    const dark = (x, y) => y >= 0 && y < n && a[y][x] === "1";
                    ctx.clearRect(0, 0, width, height);
                    ctx.globalCompositeOperation = "source-over";
                    ctx.fillStyle = "#000000";
                    function square(x, y, w, h, r, tl, tr, br, bl) {
                        ctx.moveTo(x + tl * r, y);
                        ctx.lineTo(x + w - tr * r, y);
                        if (tr) ctx.quadraticCurveTo(x + w, y, x + w, y + r);
                        ctx.lineTo(x + w, y + h - br * r);
                        if (br) ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h);
                        ctx.lineTo(x + bl * r, y + h);
                        if (bl) ctx.quadraticCurveTo(x, y + h, x, y + h - r);
                        ctx.lineTo(x, y + tl * r);
                        if (tl) ctx.quadraticCurveTo(x, y, x + r, y);
                        ctx.closePath();
                    }
                    ctx.beginPath();
                    for (let y = 0; y < n; y++) {
                        for (let x = 0; x < n; x++) {
                            if (!dark(x,y) || (y < 7 && (x < 7 || x >= n-7)) || (x < 7 && y >= n-7)) continue;
                            const t = !dark(x,y-1), b = !dark(x,y+1);
                            const l = !dark(x-1,y), r = !dark(x+1,y);
                            square(edge(x), edge(y), edge(x+1)-edge(x), edge(y+1)-edge(y),
                                pitch * .32, t && l, t && r, b && r, b && l);
                        }
                    }
                    ctx.fill();
                    for (const [x, y] of [[0,0], [n-7,0], [0,n-7]]) {
                        for (let i = 0; i < 3; i++) {
                            ctx.beginPath();
                            ctx.globalCompositeOperation = i === 1 ? "destination-out" : "source-over";
                            square(edge(x+i), edge(y+i), edge(x+7-i)-edge(x+i), edge(y+7-i)-edge(y+i),
                                pitch * (1.55 - i * .42), true, true, true, true);
                            ctx.fill();
                        }
                    }
                    maskReady = true;
                }
                onPaint: {
                    if (!page.ready) return;
                    const ctx = getContext("2d");
                    if (!maskReady) drawMask(ctx);
                    // Recolour the cached modules only. The quiet zone and finder
                    // geometry stay fixed as the pointer moves.
                    ctx.globalCompositeOperation = "source-atop";
                    const ink = ctx.createLinearGradient(0, 0, width * .88, height);
                    ink.addColorStop(0, page.contrast ? "#432454" : P.mochaPink);
                    ink.addColorStop(.36, page.contrast ? "#2e235d" : P.deskLilac);
                    ink.addColorStop(.64, page.contrast ? "#192a50" : P.deskSky);
                    ink.addColorStop(1, page.contrast ? "#103f45" : P.deskMint);
                    ctx.fillStyle = ink;
                    ctx.fillRect(0, 0, width, height);
                    if (shine > 0 && !page.contrast) {
                        const light = ctx.createRadialGradient(lightX, lightY, 0, lightX, lightY, width * .44);
                        light.addColorStop(0, Qt.rgba(1, .95, .98, .86 * shine));
                        light.addColorStop(.46, Qt.rgba(.55, 1, .95, .46 * shine));
                        light.addColorStop(1, Qt.rgba(.80, .64, 1, 0));
                        ctx.fillStyle = light;
                        ctx.fillRect(0, 0, width, height);
                    }
                }
            }
            Column {
                visible: !page.ready
                anchors.centerIn: parent
                spacing: 14
                Glyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.pixelSize: 36
                    color: page.error ? P.deskPeach : P.deskLilac
                    text: page.error ? "󰌾" : "󰐲"
                }
                Txt {
                    text: page.error ? page.messages[page.error] : "Preparing…"
                    font.pixelSize: 13
                }
                Btn {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: !!page.error && page.error !== "unsupported"
                    text: "Retry"
                    hint: "Retry · F5"
                    glyph: "󰑓"
                    onClicked: page.retry()
                }
            }
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - 22
            height: 62
            radius: 16
            color: page.ready ? Qt.alpha(P.deskCard, .065) : "transparent"
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                width: 42
                color: P.deskLilac
                text: page.hasPassword ? "󰷖" : "󰄬"
                visible: page.ready
            }
            Text {
                x: 42
                width: actions.x - x - 6
                anchors.verticalCenter: parent.verticalCenter
                visible: page.ready
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
                font.family: page.revealed ? "JetBrainsMono Nerd Font" : "Noto Sans"
                font.features: ({ "liga": 0, "calt": 0 })
                font.pixelSize: !page.revealed ? 14 : page.revealed.length > 44 ? 12 : 14
                font.letterSpacing: page.hasPassword && !page.revealed ? 2 : 0
                color: page.revealed ? P.deskText : P.deskMuted
                text: page.hasPassword ? page.revealed || "••••••••••" : "No password required"
            }
            Row {
                id: actions
                visible: page.hasPassword
                spacing: 5
                anchors.right: parent.right
                anchors.rightMargin: 9
                anchors.verticalCenter: parent.verticalCenter
                Btn {
                    width: 39; height: 39
                    glyph: page.revealed ? "󰛑" : "󰛐"
                    hint: page.revealed ? "Hide password" : "Show password"
                    enabled: !page.request
                    selected: !!page.revealed; soft: true
                    onClicked: {
                        if (page.revealed) {
                            hidePassword.stop();
                            page.revealed = "";
                        } else page.ask("show");
                    }
                }
                Btn {
                    width: 39; height: 39
                    glyph: page.notice === "Password copied" ? "󰄬" : "󰆏"
                    accent: P.deskMint; selected: true; soft: true
                    hint: "Copy password · Ctrl+C"
                    enabled: !page.request
                    onClicked: page.ask("copy")
                }
            }
        }
    }
}
