pragma ComponentBehavior: Bound
import "Palette.js" as P
import QtQuick

Item {
    id: cal
    property date now: new Date()
    property date picked: new Date()
    property date page: new Date()
    property int mode: 0
    readonly property int m: page.getMonth()
    readonly property int yearNumber: page.getFullYear()
    readonly property int start: Math.floor(yearNumber / 12) * 12
    readonly property var en: Qt.locale("en_US")
    implicitHeight: 528
    function reset() {
        now = new Date();
        picked = now;
        page = now;
        mode = 0;
    }
    function shift(n) {
        chooseMonth(yearNumber + (mode === 2 ? 12 * n : mode === 1 ? n : 0), m + (mode === 0 ? n : 0));
    }
    function chooseMonth(year, month) {
        const last = new Date(year, month + 1, 0).getDate();
        page = new Date(year, month, Math.min(picked.getDate(), last));
        picked = page;
    }
    Timer {
        running: cal.visible
        repeat: true
        interval: 1000
        onTriggered: cal.now = new Date()
    }
    Row {
        x: 10
        y: 4
        spacing: 4
        Txt {
            height: 48
            font.pixelSize: 30
            font.weight: Font.Bold
            text: Qt.formatTime(cal.now, "HH:mm")
        }
        Txt {
            height: 48
            topPadding: 10
            font.pixelSize: 15
            color: P.deskLilac
            text: ":" + Qt.formatTime(cal.now, "ss")
        }
    }
    Btn {
        x: 210
        y: 11
        width: 92
        glyph: "󰃭"
        text: "Today"
        selected: true
        soft: true
        onClicked: cal.reset()
    }
    Card {
        id: monthCard
        y: 58
        height: 270
        Row {
            x: 8
            y: 7
            spacing: 4
            Btn {
                width: 34
                glyph: "󰅁"
                flatStyle: true
                hint: "Previous"
                onClicked: cal.shift(-1)
            }
            Btn {
                width: 138
                text: cal.mode === 2 ? cal.start + " – " + (cal.start + 11) : cal.en.standaloneMonthName(cal.m)
                flatStyle: true
                selected: cal.mode === 1
                soft: true
                onClicked: cal.mode = cal.mode === 1 ? 0 : 1
            }
            Btn {
                width: 74
                text: cal.yearNumber
                flatStyle: true
                selected: cal.mode === 2
                soft: true
                onClicked: cal.mode = cal.mode === 2 ? 0 : 2
            }
            Btn {
                width: 34
                glyph: "󰅂"
                flatStyle: true
                hint: "Next"
                onClicked: cal.shift(1)
            }
        }
        Row {
            x: 9
            y: 44
            visible: cal.mode === 0
            Repeater {
                model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
                Txt {
                    required property string modelData
                    required property int index
                    width: 42
                    text: modelData
                    horizontalAlignment: Text.AlignHCenter
                    color: index >= 5 ? P.deskLilac : "#a4acc6"
                    font.pixelSize: 11
                }
            }
        }
        Grid {
            x: 9
            y: cal.mode ? 46 : 65
            columns: cal.mode ? 3 : 7
            Repeater {
                model: cal.mode ? 12 : 42
                Btn {
                    id: cell
                    required property int index
                    property date day: new Date(cal.yearNumber, cal.m, 1 + index - (new Date(cal.yearNumber, cal.m, 1).getDay() + 6) % 7)
                    property bool today: !cal.mode && day.toDateString() === cal.now.toDateString()
                    width: cal.mode ? 98 : 42
                    height: cal.mode ? 54 : 33
                    text: cal.mode === 2 ? cal.start + index : cal.mode === 1 ? cal.en.standaloneMonthName(index, Locale.ShortFormat) : day.getDate()
                    flatStyle: true
                    selected: cal.mode === 2 ? cal.yearNumber === cal.start + index : cal.mode === 1 ? cal.m === index : cal.picked.toDateString() === day.toDateString()
                    accent: today ? P.deskMint : P.deskLilac
                    opacity: !cal.mode && day.getMonth() !== cal.m && !selected ? .4 : 1
                    property var events: cal.mode ? [] : (agenda.days[Qt.formatDate(day, "yyyy-MM-dd")] ?? [])
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height - 6
                        spacing: 2
                        Repeater {
                            model: Math.min(3, cell.events.length)
                            Rectangle {
                                required property int index
                                width: 4
                                height: 4
                                radius: 2
                                color: cell.selected ? P.deskInk : cell.events[index]?.color ?? P.deskSky
                            }
                        }
                    }
                    Rectangle {
                        visible: cell.today && !cell.selected
                        width: 4
                        height: 4
                        radius: 2
                        x: 32
                        y: 5
                        color: P.deskMint
                    }
                    onClicked: {
                        if (cal.mode === 2) {
                            cal.chooseMonth(cal.start + index, cal.m);
                            cal.mode = 1;
                        } else if (cal.mode === 1) {
                            cal.chooseMonth(cal.yearNumber, index);
                            cal.mode = 0;
                        } else {
                            cal.picked = day;
                            cal.page = day;
                        }
                    }
                }
            }
        }
    }
    Glyph {
        x: 11
        y: 337
        height: 31
        color: P.deskMint
        text: "󰸗"
    }
    Txt {
        x: 39
        y: 337
        height: 31
        text: cal.en.toString(cal.picked, "dddd, d MMM yyyy")
        font.pixelSize: 12
    }
    Btn {
        x: 274
        y: 336
        glyph: "󰅖"
        flatStyle: true
        hint: "Close"
        onClicked: cal.dismiss()
    }
    Agenda {
        id: agenda
        onEditorOpened: cal.dismiss()
        y: 375
        width: parent.width
        height: parent.height - y
        page: cal.page
        picked: cal.picked
    }
    signal dismiss
    WheelHandler {
        parent: monthCard
        onWheel: event => cal.shift(event.angleDelta.y > 0 ? -1 : 1)
    }
}
