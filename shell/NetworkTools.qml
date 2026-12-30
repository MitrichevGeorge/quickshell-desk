pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "Palette.js" as P

PanelWindow {
    id: root
    required property string mode
    signal dismiss()
    WlrLayershell.namespace: "desk-nettools"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    anchors.top: true
    margins.top: 12
    implicitWidth: Math.min(720, screen.width - 32)
    implicitHeight: Math.min(availability ? 606 : 430, screen.height - 44)
    exclusiveZone: 0
    color: "transparent"
    property var results: ({})
    property var speed: ({})
    property string route: "Direct"
    property string activeRoute: "Direct"
    readonly property bool compare: route === "Compare"
    readonly property int total: compare ? 192 : 96
    property var pair: ({})
    function selectRoute(value) {
        if (value === route) return
        route = value
        schedule()
    }
    function describe(data) {
        if (!data) return "—"
        return data.ok + "/" + data.attempt + "   " + (data.ok ? data.ms + " ms" : Object.keys(data.codes)[0])
    }
    readonly property bool availability: mode === "netcheck"
    readonly property bool narrow: width < 600
    property string state: ""
    property bool busy: false
    property bool failed: false
    property real progress: 0
    property int attempts: 0
    property var traces: ({download: [], upload: []})
    readonly property bool waitingForRate: visible && busy && !availability
        && (!speed.phase || !traces[speed.phase]?.length)
    function schedule() {
        stop()
        if (visible) start()
    }
    function start() {
        if (!visible || busy) return
        pair = ({}); activeRoute = route
        results = ({}); speed = ({}); traces = ({download: [], upload: []})
        attempts = 0; progress = 0; failed = false
        contentScroller.contentY = 0
        state = mode === "speedtest" ? "Finding server" : "Checking"
        busy = true
        // Paint the new run now, even while the previous process is exiting.
        launch.restart()
    }
    function stop() {
        launch.stop()
        busy = false
        if (worker.running) worker.running = false
        state = "Stopped"
    }
    function finish(error) {
        busy = false
        failed = !!error
        state = error || "Complete"
        if (!error) progress = 1
    }
    function receive(d) {
        if (!busy || launch.running) return
        if (d.done || d.type === "done" || d.error) { finish(d.error); return }
        if (availability) {
            const key = d.route + "/" + d.group + "/" + d.name
            const prev = results[key]
            d.hits = (prev?.hits ?? []).concat([d.ok > (prev?.ok ?? 0)])
            const next = Object.assign({}, results)
            next[key] = d
            results = next
            progress = ++attempts / total
        } else {
            if (d.route && activeRoute !== d.route) {
                activeRoute = d.route
                traces = ({download: [], upload: []})
            }
            speed = Object.assign({}, pair[activeRoute] || {}, d)
            const values = Object.assign({}, pair)
            values[activeRoute] = speed
            pair = values
            if (!d.phase) return
            state = (compare ? activeRoute + " · " : "") + (d.phase === "download" ? "Downloading" : "Uploading")
            // The first ticks contain null until bytes arrive. They are not zero-speed samples.
            if (!(d[d.phase] > 0)) return
            progress = compare ? ((activeRoute === "Xray" ? 1 : 0) + d.progress)/2 : d.progress
            const next = Object.assign({}, traces)
            next[d.phase] = next[d.phase].concat([d[d.phase]]).slice(-26)
            traces = next
        }
    }
    onVisibleChanged: {
        if (!visible) route = "Direct"
        schedule()
    }
    onModeChanged: if (visible) schedule()
    Timer {
        id: launch
        interval: 60
        onTriggered: {
            if (!root.visible || !root.busy) return
            if (worker.running) { restart(); return }
            worker.command = ["python3", "-uB", Quickshell.shellPath(root.availability ? "libexec/net_checks.py" : "libexec/net_speed.py"), root.route]
            worker.running = true
        }
    }
    Process {
        id: worker
        stdout: SplitParser { onRead: line => {
            try { root.receive(JSON.parse(line)) }
            catch (e) { root.finish("Invalid test result"); worker.running = false }
        } }
        onExited: if (root.busy && !launch.running) root.finish("Test interrupted")
    }
    Shortcut { enabled: root.visible; sequence: "Esc"; onActivated: root.dismiss() }
    Shortcut { enabled: root.visible; sequence: "R"; autoRepeat: false; onActivated: root.schedule() }
    Shortcut { enabled: root.visible; sequence: "1"; onActivated: root.selectRoute("Direct") }
    Shortcut { enabled: root.visible; sequence: "2"; onActivated: root.selectRoute("Xray") }
    Shortcut { enabled: root.visible; sequence: "3"; onActivated: root.selectRoute("Compare") }
    Glass {
        anchors.fill: parent
        focus: true
        Keys.onSpacePressed: event => { if (!event.isAutoRepeat) root.busy ? root.stop() : root.start() }
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat && !root.busy) root.start() }
        Keys.onDownPressed: contentScroller.contentY = Math.min(contentScroller.contentHeight - contentScroller.height, contentScroller.contentY + 45)
        Keys.onUpPressed: contentScroller.contentY = Math.max(0, contentScroller.contentY - 45)
        Column {
            anchors.fill: parent; anchors.margins: 16; spacing: 10
            Row {
                width: parent.width; height: 36; spacing: 8
                Glyph { width: 26; height: 36; font.pixelSize: 22; text: root.availability ? "󰖟" : "󰓅"; color: P.deskLilac }
                Txt { width: parent.width - 178; height: 36; font.pixelSize: 19; font.weight: Font.DemiBold; text: root.availability ? (root.narrow ? "Network" : "Network availability") : "Speed test" }
                Btn { width: 94; height: 36; text: root.busy ? "Stop" : "Retry"; glyph: root.busy ? "󰓛" : "󰑐"; selected: true; soft: root.busy; onClicked: root.busy ? root.stop() : root.start() }
                Btn { width: 34; height: 36; glyph: "󰅖"; hint: "Close  ·  Esc"; onClicked: root.dismiss() }
            }
            Row {
                height: 34; width: parent.width; spacing: 5
                Repeater {
                    model: ["Direct", "Xray", "Compare"]
                    delegate: Btn {
                        required property int index
                        required property string modelData
                        width: root.narrow ? (parent.width - 10)/3 : 104
                        height: 34
                        text: modelData
                        glyph: ["󰖟","󰖂","󰓩"][index]
                        selected: root.route === modelData
                        hint: modelData + "  ·  " + (index + 1)
                        onClicked: root.selectRoute(modelData)
                    }
                }
                Txt {
                    visible: !root.narrow
                    width: parent.width - 327; height: 34
                    horizontalAlignment: Text.AlignRight
                    font.pixelSize: 12; color: P.deskMuted
                    text: root.availability ? "6 tries per service   ·   Mean time" : "LibreSpeed   ·   " + (root.speed.server || "Auto")
                }
            }
            Flickable {
                id: contentScroller
                width: parent.width; height: parent.height - 136
                clip: true; contentWidth: width
                contentHeight: Math.max(height, root.availability ? (root.narrow ? 810 : 400) : 218)
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                Grid {
                    width: contentScroller.width; height: contentScroller.contentHeight
                    columns: root.narrow ? 1 : 2; spacing: 10
                    visible: root.availability
                    Repeater {
                        model: ["RU", "Global"]
                        delegate: Rectangle {
                            id: group
                            required property string modelData
                            width: root.narrow ? parent.width : (parent.width - 10)/2
                            height: root.narrow ? (parent.height - 10)/2 : parent.height
                            radius: 16; color: "#0affffff"
                            readonly property var names: modelData === "RU" ? ["Yandex", "VK", "Gosuslugi", "Mail.ru", "RBC", "T-Bank", "Sber", "Kaspersky"] : ["Google", "YouTube", "Cloudflare", "GitHub", "Wikipedia", "Microsoft", "Apple", "DuckDuckGo"]
                            function count(route) {
                                return names.filter(n => root.results[route + "/" + modelData + "/" + n]?.ok > 0).length
                            }
                            Column {
                                anchors.fill: parent; anchors.margins: 10; spacing: 4
                                Item {
                                    width: parent.width; height: 32
                                    Txt { x: 8; height: parent.height; text: group.modelData === "RU" ? "Russia" : root.compare ? "Global" : "International"; color: P.deskLilac; font.pixelSize: 15; font.weight: Font.DemiBold }
                                    Txt { anchors.right: parent.right; anchors.rightMargin: 10; height: parent.height; visible: !root.compare; text: group.count(root.route) + " / 8"; color: P.deskMint }
                                    Row {
                                        visible: root.compare; anchors.right: parent.right; height: parent.height
                                        Repeater {
                                            model: ["Direct","Xray"]
                                            Txt {
                                                required property string modelData
                                                width: 96; height: parent.height; horizontalAlignment: Text.AlignHCenter
                                                font.pixelSize: 12; color: modelData === "Direct" ? P.deskSky : P.deskMint
                                                text: modelData + "  " + group.count(modelData) + "/8"
                                            }
                                        }
                                    }
                                }
                                Repeater {
                                    model: group.names
                                    delegate: Rectangle {
                                        id: entry
                                        required property string modelData
                                        readonly property string key: "/" + group.modelData + "/" + modelData
                                        readonly property var d: root.results[root.route + key]
                                        width: group.width - 20; height: (group.height - 84)/8; radius: 9
                                        color: hover.hovered ? "#18ffffff" : "#09ffffff"
                                        Txt { x: 10; width: parent.width - (root.compare ? 205 : 165); height: parent.height; text: entry.modelData }
                                        Row {
                                            visible: !root.compare
                                            x: parent.width - 151; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                            Repeater {
                                                model: 6
                                                Rectangle {
                                                    required property int index
                                                    width: 8; height: 13; radius: 3
                                                    color: !entry.d || index >= entry.d.attempt ? "#22ffffff" : entry.d.hits[index] ? P.deskMint : P.deskRose
                                                }
                                            }
                                        }
                                        Txt {
                                            anchors.right: parent.right; anchors.rightMargin: 10; height: parent.height; font.pixelSize: 12
                                            visible: !root.compare
                                            color: entry.d && !entry.d.ok ? P.deskRose : P.deskMuted
                                            text: !entry.d ? "—" : entry.d.ok ? entry.d.ms + " ms" : Object.keys(entry.d.codes)[0]
                                        }
                                        Row {
                                            visible: root.compare; anchors.right: parent.right; height: parent.height
                                            Repeater {
                                                model: ["Direct", "Xray"]
                                                Column {
                                                    id: half
                                                    required property string modelData
                                                    readonly property var dataPoint: root.results[modelData + entry.key]
                                                    width: 96; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                                    Txt {
                                                        width: 96; height: 16; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 11
                                                        text: root.describe(half.dataPoint)
                                                        color: half.dataPoint && !half.dataPoint.ok ? P.deskRose : half.modelData === "Direct" ? P.deskSky : P.deskMint
                                                    }
                                                    Row {
                                                        anchors.horizontalCenter: parent.horizontalCenter; spacing: 3
                                                        Repeater {
                                                            model: 6
                                                            Rectangle {
                                                                required property int index
                                                                width: 9; height: 4; radius: 2
                                                                color: !half.dataPoint || index >= half.dataPoint.attempt ? "#22ffffff" : !half.dataPoint.hits[index] ? P.deskRose : half.modelData === "Direct" ? P.deskSky : P.deskMint
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        ToolTip.visible: hover.hovered && (!!entry.d || root.compare)
                                        ToolTip.delay: 250
                                        ToolTip.text: root.compare ? ["Direct","Xray"].map(r => r + "   " + root.describe(root.results[r + entry.key])).join("\n") : entry.d ? entry.d.ok + "/" + entry.d.attempt + " successful   ·   " + Object.entries(entry.d.codes).map(([k,v]) => k + " × " + v).join("   ") : ""
                                        HoverHandler { id: hover }
                                    }
                                }
                            }
                        }
                    }
                }
                Grid {
                    width: contentScroller.width; height: contentScroller.contentHeight
                    visible: !root.availability && !root.compare; columns: 2; spacing: 10
                    Repeater {
                        model: ["download", "upload", "ping", "jitter"]
                        delegate: Rectangle {
                            id: metric
                            required property string modelData
                            required property int index
                            readonly property var value: root.speed[modelData]
                            readonly property color accent: [P.deskMint, P.deskLilac, P.deskSky, P.deskAmber][index]
                            readonly property var points: root.traces[modelData] || []
                            readonly property real peak: Math.max(1, ...points)
                            width: (parent.width - 10)/2; height: index < 2 ? parent.height - 82 : 72
                            color: Qt.alpha(accent, .065); radius: 15
                            Row {
                                x: 14; y: 9; spacing: 7
                                Glyph { text: ["󰇚", "󰕒", "󰓅", "󰘚"][metric.index]; color: metric.accent; height: 22 }
                                Txt { text: ["Download", "Upload", "Latency", "Jitter"][metric.index]; height: 22; color: P.deskMuted }
                            }
                            Row {
                                x: 14; y: 31; spacing: 6
                                Txt { id: numberLabel; color: metric.accent; font.pixelSize: metric.index < 2 && metric.width > 200 ? 34 : 21; font.weight: Font.DemiBold; text: metric.value == null ? "—" : metric.value.toFixed(1) }
                                Txt { anchors.baseline: numberLabel.baseline; color: P.deskMuted; font.pixelSize: 12; text: metric.index < 2 ? "Mbps" : "ms" }
                            }
                            Row {
                                visible: metric.index < 2; x: 14; y: 82; width: parent.width - 28; height: Math.max(1, parent.height - 96); spacing: 3
                                Repeater {
                                    model: 26
                                    Rectangle {
                                        required property int index
                                        width: (parent.width - 75)/26; anchors.bottom: parent.bottom
                                        height: Math.max(3, parent.height * (metric.points[index] || 0) / metric.peak)
                                        radius: 3; color: Qt.alpha(metric.accent, metric.points[index] ? .78 : .18)
                                        Behavior on height {
                                            enabled: root.busy && metric.visible && metric.points.length > 0
                                            NumberAnimation { duration: 115; easing.type: Easing.OutCubic }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Column {
                    visible: !root.availability && root.compare
                    width: contentScroller.width; height: contentScroller.contentHeight; spacing: 6
                    Repeater {
                        model: ["", "download", "upload", "ping", "jitter"]
                        delegate: Rectangle {
                            id: stat
                            required property string modelData
                            required property int index
                            readonly property var direct: root.pair.Direct?.[modelData]
                            readonly property var xray: root.pair.Xray?.[modelData]
                            readonly property bool ready: direct != null && xray != null && direct > 0
                            readonly property real delta: ready ? Math.round((xray / direct - 1) * 100) : 0
                            width: parent.width; height: index ? (parent.height - 52)/4 : 28
                            radius: 12; color: index ? "#0cffffff" : "transparent"
                            Row {
                                anchors.fill: parent
                                Txt {
                                    width: parent.width * .30; height: parent.height; leftPadding: 8
                                    font.pixelSize: root.narrow ? 11 : 13; color: stat.index ? P.deskText : P.deskMuted
                                    text: [root.narrow ? root.speed.server || "Auto" : "Metric","Download","Upload","Latency","Jitter"][stat.index]
                                }
                                Repeater {
                                    model: ["Direct","Xray"]
                                    delegate: Item {
                                        id: cell
                                        required property string modelData
                                        readonly property var value: root.pair[modelData]?.[stat.modelData]
                                        readonly property color ink: modelData === "Direct" ? P.deskSky : P.deskMint
                                        width: stat.width * .26; height: stat.height
                                        Txt {
                                            anchors.centerIn: parent; anchors.verticalCenterOffset: stat.index ? -3 : 0
                                            color: cell.ink; font.pixelSize: root.narrow ? 11 : stat.index ? 17 : 13
                                            text: !stat.index ? cell.modelData : cell.value == null ? "—" : cell.value.toFixed(1) + (stat.index < 3 ? " Mbps" : " ms")
                                        }
                                        Rectangle {
                                            visible: !!stat.index
                                            anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 8
                                            width: parent.width * .78; height: 3; radius: 2; color: "#18ffffff"
                                            Rectangle {
                                                height: 3; radius: 2; color: cell.ink
                                                width: parent.width * (cell.value || 0) / Math.max(stat.direct || 0,stat.xray || 0,.001)
                                            }
                                        }
                                    }
                                }
                                Txt {
                                    width: parent.width * .18; height: parent.height; horizontalAlignment: Text.AlignHCenter
                                    font.pixelSize: root.narrow ? 11 : 13
                                    color: !stat.delta ? P.deskMuted : (stat.delta > 0) === (stat.index < 3) ? P.deskMint : P.deskRose
                                    text: !stat.index ? "Δ Xray" : !stat.ready ? "—" : (stat.delta > 0 ? "+" : "") + stat.delta + "%"
                                }
                            }
                        }
                    }
                }
            }
            Rectangle {
                id: track
                width: parent.width; height: 4; radius: 2; color: "#18ffffff"
                Rectangle {
                    id: fill
                    width: parent.width * root.progress; height: 4; radius: 2
                    color: root.failed ? P.deskRose : P.deskLilac
                    Behavior on width {
                        enabled: root.progress > 0
                        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                    }
                }
                Item {
                    id: sweep
                    // Keep the completed portion intact between transfers and routes.
                    readonly property real room: Math.max(0, track.width - fill.width)
                    property real position: 0
                    width: Math.min(room, Math.max(54, room * .28))
                    height: track.height
                    x: fill.width + (room - width) * position
                    visible: root.busy && !root.availability && opacity > 0 && room > 0
                    opacity: 0
                    states: State {
                        name: "waiting"; when: root.waitingForRate
                        PropertyChanges { sweep.opacity: 1 }
                    }
                    transitions: [
                        Transition {
                            to: "waiting"
                            NumberAnimation { property: "opacity"; duration: root.progress > 0 ? 420 : 120; easing.type: Easing.InQuad }
                        },
                        Transition {
                            from: "waiting"
                            NumberAnimation { property: "opacity"; duration: 90; easing.type: Easing.OutQuad }
                        }
                    ]
                    SequentialAnimation on position {
                        running: sweep.visible
                        loops: Animation.Infinite
                        NumberAnimation { from: 0; to: 1; duration: 1120; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1; to: 0; duration: 1120; easing.type: Easing.InOutSine }
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width; height: 10; radius: 5
                        color: Qt.alpha(P.deskSky, .09)
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: P.deskLilac }
                            GradientStop { position: .5; color: P.deskSky }
                            GradientStop { position: 1; color: P.deskMint }
                        }
                    }
                }
            }
            Item {
                width: parent.width; height: 22
                Txt { width: parent.width - tips.width - 5; height: parent.height; font.pixelSize: 12; color: root.failed ? P.deskRose : P.deskMint; text: root.state + (root.availability ? "   " + root.attempts + "/" + root.total : "") }
                Txt { id: tips; anchors.right: parent.right; height: parent.height; font.pixelSize: 12; color: P.deskMuted; text: root.narrow ? "R  Retry    Esc  Close" : "1–3  Route      Space  " + (root.busy ? "Stop" : "Start") + "      R  Restart      Esc  Close" }
            }
        }
    }
}
