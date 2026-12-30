pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io

Item {
    id: agenda
    required property date page
    required property date picked
    readonly property string month: Qt.formatDate(page, "yyyy-MM")
    readonly property string selectedDay: Qt.formatDate(picked, "yyyy-MM-dd")
    property var snapshot: ({})
    readonly property var days: snapshot.month === month ? snapshot.events ?? {} : {}
    readonly property var entries: days[selectedDay] ?? []
    readonly property bool connected: !!snapshot.connected
    readonly property bool pending: query.running || reload.running
    readonly property bool loading: pending && snapshot.month !== month
    property bool error: false
    property bool queued: false
    property bool force: false
    readonly property string python: Quickshell.shellPath("libexec/calendar-python")
    readonly property string script: Quickshell.shellPath("libexec/agenda.py")
    function schedule(refresh = false) {
        if (!visible)
            return;
        force = force || refresh;
        reload.restart();
    }
    function openDay() {
        const d = picked;
        Qt.openUrlExternally("https://calendar.google.com/calendar/u/0/r/day/" + d.getFullYear() + "/" + (d.getMonth() + 1) + "/" + d.getDate());
    }
    signal editorOpened
    function createEvent() {
        const url = eventUrl(picked, new Date());
        if (Qt.openUrlExternally(url)) {
            force = true;
            editorOpened();
        }
    }
    function eventUrl(day, now) {
        const today = day.toDateString() === now.toDateString();
        const minutes = today ? Math.min(1380, 30 * (1 + Math.floor((now.getHours() * 60 + now.getMinutes()) / 30))) : 600;
        const start = new Date(day.getFullYear(), day.getMonth(), day.getDate(), 0, minutes, 0);
        const end = new Date(start.getTime() + 3600000);
        const stamp = t => t.toISOString().replace(/[-:]/g, "").split(".")[0] + "Z";
        return "https://calendar.google.com/calendar/r/eventedit?action=TEMPLATE&dates=" + stamp(start) + "%2F" + stamp(end);
    }
    function connectFeed() {
        Quickshell.execDetached([python, "-B", script, "setup"]);
    }
    onMonthChanged: if (ready)
        schedule()
    onVisibleChanged: if (ready && visible)
        schedule()
    property bool ready: false
    Component.onCompleted: {
        ready = true;
        schedule();
    }
    Timer {
        id: reload
        interval: 100
        onTriggered: {
            if (query.running) {
                agenda.queued = true;
                return;
            }
            agenda.error = false;
            query.command = [agenda.python, "-B", agenda.script, agenda.month].concat(agenda.force ? ["--refresh"] : []);
            agenda.force = false;
            query.running = true;
        }
    }
    Timer {
        running: agenda.visible
        repeat: true
        interval: agenda.connected ? 60000 : 5000
        onTriggered: agenda.schedule()
    }
    Process {
        id: query
        stdout: SplitParser {
            onRead: line => {
                try {
                    const result = JSON.parse(line);
                    if (result.month === agenda.month && JSON.stringify(result) !== JSON.stringify(agenda.snapshot))
                        agenda.snapshot = result;
                } catch (e) {
                    agenda.error = true;
                }
            }
        }
        onExited: (code, status) => {
            if (code !== 0)
                agenda.error = true;
            if (agenda.queued) {
                agenda.queued = false;
                agenda.schedule();
            }
        }
    }
    Card {
        anchors.fill: parent
        Item {
            width: parent.width
            height: 34
            Glyph {
                x: 11
                height: 34
                font.pixelSize: 15
                color: P.deskSky
                text: "󰃭"
            }
            Txt {
                x: 34
                height: 34
                font.pixelSize: 12
                text: "Google Calendar"
                color: "#c8d6ed"
            }
            Txt {
                x: 140
                height: 34
                font.pixelSize: 10
                color: P.deskPeach
                text: agenda.error || agenda.snapshot.failed ? "Offline" : agenda.snapshot.updating ? "Sync…" : ""
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 5
                y: 2
                spacing: 2
                Btn {
                    glyph: "󰐕"
                    width: 30
                    height: 30
                    flatStyle: true
                    selected: true
                    soft: true
                    hint: "New event · " + agenda.selectedDay
                    onClicked: agenda.createEvent()
                }
                Btn {
                    glyph: "󰒓"
                    width: 30
                    height: 30
                    flatStyle: true
                    hint: "Connect another calendar"
                    onClicked: agenda.connectFeed()
                }
                Btn {
                    glyph: "󰑓"
                    width: 30
                    height: 30
                    flatStyle: true
                    enabled: !agenda.pending
                    hint: "Refresh"
                    onClicked: agenda.schedule(true)
                }
                Btn {
                    glyph: "󰏌"
                    width: 30
                    height: 30
                    flatStyle: true
                    hint: "Open day in Google Calendar"
                    onClicked: agenda.openDay()
                }
            }
        }
        ListView {
            id: list
            anchors {
                top: parent.top
                topMargin: 36
                bottom: parent.bottom
                bottomMargin: 6
                left: parent.left
                leftMargin: 6
                right: parent.right
                rightMargin: 6
            }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: agenda.entries
            spacing: 3
            ScrollBar.vertical: ScrollBar {
                policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
            }
            delegate: Rectangle {
                id: entry
                required property var modelData
                width: list.width - 4
                height: 34
                radius: 8
                color: rowHover.hovered ? "#18dae2ff" : "#09dae2ff"
                Rectangle {
                    x: 5
                    y: 7
                    height: 20
                    width: 3
                    radius: 1.5
                    color: entry.modelData.color
                }
                Txt {
                    x: 15
                    width: 90
                    height: 34
                    font.pixelSize: 11
                    color: "#b4bdd7"
                    text: entry.modelData.time
                }
                Txt {
                    x: 107
                    width: parent.width - 113
                    height: 34
                    font.pixelSize: 12
                    text: entry.modelData.title
                }
                HoverHandler {
                    id: rowHover
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    onTapped: agenda.openDay()
                }
                ToolTip.visible: rowHover.hovered && entry.modelData.title.length > 22
                ToolTip.delay: 420
                ToolTip.text: entry.modelData.title.replace(/</g, "‹").replace(/>/g, "›")
            }
        }
        Txt {
            anchors.centerIn: list
            visible: !agenda.entries.length && (agenda.connected || agenda.loading || agenda.error)
            text: agenda.error ? "Calendar unavailable" : agenda.loading ? "Loading…" : agenda.snapshot.failed ? "No cached events" : "No events"
            font.pixelSize: 12
            color: "#afb8d0"
        }
        Btn {
            anchors.centerIn: list
            visible: !agenda.error && !agenda.connected && !agenda.loading
            selected: true
            soft: true
            glyph: "󰌷"
            text: "Connect Google Calendar"
            onClicked: agenda.connectFeed()
        }
    }
}
