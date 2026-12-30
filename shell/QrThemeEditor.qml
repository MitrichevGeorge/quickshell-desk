pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "Palette.js" as P

Item {
    id: editor
    required property QrThemes themes
    required property color accent
    signal done(string message)
    property int original: -1
    property var initial: null
    property bool initialClear: false
    property int stopIndex: 0
    property real hue: 0
    property real sat: 0
    property real value: 0
    readonly property var colors: themes.current.inks.concat([themes.current.paper])
    readonly property color picked: colors[stopIndex]
    readonly property bool existing: original >= themes.presets.length && original < themes.presets.length + themes.saved.length
    readonly property string label: themes.cleanName(nameField.text)
    readonly property bool update: existing && label.toLowerCase() === initial?.name.toLowerCase()
    readonly property bool conflict: !update && themes.match(label) !== -1
    readonly property bool canSave: !!label && !conflict && !themes.invalidFile

    function start() {
        initial = themes.current;
        original = themes.selected;
        initialClear = themes.transparent;
        nameField.text = existing ? initial.name : "";
        confirm.stop();
        select(0);
        back.forceActiveFocus();
    }
    function select(index) {
        stopIndex = index;
        syncColor();
        if (index === 3 && themes.transparent) themes.transparent = false;
    }
    function syncColor() {
        hue = picked.hsvHue < 0 ? 0 : picked.hsvHue;
        sat = picked.hsvSaturation;
        value = picked.hsvValue;
        hex.text = picked.toString().slice(1).toUpperCase();
    }
    function applyColor(c) {
        if (c === colors[stopIndex]) return;
        const inks = themes.current.inks.slice();
        if (stopIndex !== 3) inks[stopIndex] = c;
        themes.edit(inks, themes.current.angle, stopIndex === 3 ? c : themes.current.paper);
    }
    function pick(h, s, v) {
        hue = Math.max(0, Math.min(1, h));
        sat = Math.max(0, Math.min(1, s));
        value = Math.max(0, Math.min(1, v));
        const c = Qt.hsva(hue, sat, value, 1).toString();
        applyColor(c);
        hex.text = c.slice(1).toUpperCase();
    }
    function turn(degrees) {
        const angle = ((Math.round(degrees) % 360) + 360) % 360;
        if (themes.current.angle !== angle)
            themes.edit(themes.current.inks, angle, themes.current.paper);
    }
    function save() {
        if (!canSave) { nameField.forceActiveFocus(); return; }
        if (themes.saveAs(label, original)) done("Theme saved");
    }
    function undo() {
        if (initial.name === "Custom") themes.edit(initial.inks, initial.angle, initial.paper);
        else { themes.selected = original; themes.draft = null; }
        themes.transparent = initialClear;
        confirm.stop();
        stopIndex = 0;
        syncColor();
    }
    Timer { id: confirm; interval: 2600 }
    Shortcut { enabled: editor.visible; sequence: "Ctrl+S"; onActivated: editor.save() }
    Btn {
        id: back
        width: 34; height: 34; glyph: "󰁍"
        hint: "Use colors and return · Esc"
        onClicked: editor.done("")
    }
    Txt { x: 45; height: 34; text: "Gradient"; font.pixelSize: 15; font.weight: Font.DemiBold }
    Row {
        anchors.right: parent.right; spacing: 6
        Btn {
            visible: editor.existing; width: confirm.running ? 90 : 34; height: 34
            glyph: "󰆴"; text: confirm.running ? "Delete?" : ""
            hint: "Delete theme"; selected: confirm.running; accent: P.deskRose; soft: true
            onClicked: {
                if (!confirm.running) { confirm.start(); return; }
                editor.themes.remove(editor.original);
                editor.done("Theme removed");
            }
        }
        Btn { width: 34; height: 34; glyph: "󰕌"; hint: "Restore original colors"; onClicked: editor.undo() }
    }
    Row {
        y: 46; spacing: 6; width: parent.width
        Repeater {
            model: ["Start", "Middle", "End", "Paper"]
            Button {
                id: stop
                required property int index
                required property string modelData
                readonly property bool chosen: editor.stopIndex === index
                width: (editor.width - 18) / 4; height: 36; padding: 0
                Accessible.name: modelData + " color"; Accessible.checked: chosen
                hoverEnabled: true
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                onClicked: editor.select(index)
                background: Rectangle {
                    radius: 10
                    color: Qt.alpha(editor.accent, stop.chosen ? .14 : stop.hovered ? .095 : .05)
                    border.color: Qt.alpha(editor.accent, stop.visualFocus ? 1 : stop.chosen ? .7 : .06)
                    Behavior on color { ColorAnimation { duration: 130 } }
                }
                contentItem: Item {
                    Row {
                        anchors.centerIn: parent; spacing: 5
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 15; height: 15; radius: 8
                            color: editor.colors[stop.index]; border.color: "#56ffffff"
                        }
                        Txt {
                            text: stop.modelData; font.pixelSize: 11; font.weight: Font.DemiBold
                            color: stop.chosen ? editor.accent : P.deskText
                        }
                    }
                }
            }
        }
    }

    Item {
        id: plane
        y: 96; width: parent.width - 133; height: 116
        Rectangle { anchors.fill: parent; radius: 9; color: Qt.hsva(editor.hue,1,1,1) }
        Rectangle {
            anchors.fill: parent; radius: 9
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#ffffff" }
                GradientStop { position: 1; color: "#00ffffff" }
            }
        }
        Rectangle {
            anchors.fill: parent; radius: 9
            gradient: Gradient {
                GradientStop { position: 0; color: "#00000000" }
                GradientStop { position: 1; color: "#000000" }
            }
        }
        Rectangle {
            width: 14; height: 14; radius: 7; color: editor.picked
            x: editor.sat * (parent.width - 8) - 3
            y: (1 - editor.value) * (parent.height - 8) - 3
            border.width: 2; border.color: "white"
            Rectangle {
                anchors.fill: parent; anchors.margins: -1; radius: 8
                color: "transparent"; border.color: "#80000000"
            }
        }
        MouseArea {
            anchors.fill: parent; cursorShape: Qt.CrossCursor
            function move(m) { editor.pick(editor.hue, (m.x-4)/(width-8), 1-(m.y-4)/(height-8)); }
            onPressed: m => { forceActiveFocus(); move(m); }
            onPositionChanged: m => { if (pressed) move(m); }
            Keys.onLeftPressed: editor.pick(editor.hue,editor.sat-.01,editor.value)
            Keys.onRightPressed: editor.pick(editor.hue,editor.sat+.01,editor.value)
            Keys.onUpPressed: editor.pick(editor.hue,editor.sat,editor.value+.01)
            Keys.onDownPressed: editor.pick(editor.hue,editor.sat,editor.value-.01)
        }
    }
    Rectangle {
        x: plane.width + 12; y: plane.y
        width: 16; height: plane.height; radius: 8
        gradient: Gradient {
            GradientStop { position: 0; color: "#ff0000" }
            GradientStop { position: 1/6; color: "#ffff00" }
            GradientStop { position: 2/6; color: "#00ff00" }
            GradientStop { position: 3/6; color: "#00ffff" }
            GradientStop { position: 4/6; color: "#0000ff" }
            GradientStop { position: 5/6; color: "#ff00ff" }
            GradientStop { position: 1; color: "#ff0000" }
        }
        Rectangle {
            x: -3; y: editor.hue * (parent.height - 8)
            width: 22; height: 8; radius: 4; color: "transparent"
            border.width: 2; border.color: "white"
        }
        MouseArea {
            anchors.fill: parent; anchors.leftMargin: -4; anchors.rightMargin: -4
            cursorShape: Qt.PointingHandCursor
            function move(m) { editor.pick((m.y-4)/(height-8),editor.sat,editor.value); }
            onPressed: m => { forceActiveFocus(); move(m); }
            onPositionChanged: m => { if (pressed) move(m); }
            Keys.onUpPressed: editor.pick(editor.hue-.005, editor.sat,editor.value)
            Keys.onDownPressed: editor.pick(editor.hue+.005, editor.sat,editor.value)
        }
    }
    component Field: TextField {
        id: field
        property bool invalid: false
        color: P.deskText; placeholderTextColor: P.deskMuted
        font.family: "Noto Sans"; font.pixelSize: 13
        padding: 9; selectByMouse: true
        selectionColor: P.nightSelection
        background: Rectangle {
            radius: 10; color: "#222940"
            border.color: field.invalid ? P.deskRose : Qt.alpha(editor.accent,field.activeFocus ? .6 : .1)
        }
    }
    Rectangle {
        anchors.right: parent.right; width: 93; y: plane.y; height: 71; radius: 10
        color: editor.picked; border.color: "#30ffffff"
    }
    Field {
        id: hex
        y: 175; height: 37; width: 93; anchors.right: parent.right
        Accessible.name: "Hex color"
        horizontalAlignment: TextInput.AlignHCenter
        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13
        maximumLength: 7
        placeholderText: "#RRGGBB"
        invalid: !/^#?[0-9a-f]{6}$/i.test(text)
        onTextEdited: {
            if (!/^#?[0-9a-f]{6}$/i.test(text)) return;
            editor.applyColor("#" + text.replace(/^#/,"").toLowerCase());
            editor.hue = Math.max(0, editor.picked.hsvHue);
            editor.sat = editor.picked.hsvSaturation;
            editor.value = editor.picked.hsvValue;
        }
        onEditingFinished: editor.syncColor()
        onAccepted: back.forceActiveFocus()
    }

    Rectangle {
        id: dial
        y: 231; width: 50; height: 50; radius: 25
        color: Qt.alpha(editor.accent,.09); border.color: Qt.alpha(editor.accent,.32)
        Glyph {
            anchors.centerIn: parent
            text: "󰁔"; rotation: editor.themes.current.angle
            font.pixelSize: 25; color: editor.accent
        }
        MouseArea {
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            function move(m) {
                const a = Math.atan2(m.y-height/2,m.x-width/2)*180/Math.PI;
                editor.turn(m.modifiers & Qt.ShiftModifier ? Math.round(a/45)*45 : a);
            }
            onPressed: m => { forceActiveFocus(); move(m); }
            onPositionChanged: m => { if (pressed) move(m); }
            onWheel: e => editor.turn(editor.themes.current.angle + (e.angleDelta.y>0 ? 15 : -15))
            Keys.onLeftPressed: editor.turn(editor.themes.current.angle - 1)
            Keys.onRightPressed: editor.turn(editor.themes.current.angle + 1)
        }
    }
    Txt { x: 62; y: 226; height: 23; text: "Direction"; font.pixelSize: 12; color: P.deskMuted }
    Slider {
        id: angle
        x: 60; y: 249; height: 33; width: parent.width - 174
        Accessible.name: "Gradient direction"
        from: 0; to: 359; stepSize: 1
        value: editor.themes.current.angle
        onMoved: editor.turn(value)
        padding: 2
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            x: angle.leftPadding; y: (angle.height-height)/2
            width: angle.availableWidth; height: 10; radius: 5
            border.color: "#34ffffff"
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: editor.colors[0] }
                GradientStop { position: .5; color: editor.colors[1] }
                GradientStop { position: 1; color: editor.colors[2] }
            }
        }
        handle: Rectangle {
            x: angle.leftPadding + angle.visualPosition * (angle.availableWidth - width)
            y: (angle.height-height)/2
            width: 16; height: 16; radius: 8; color: editor.accent
            border.width: 2; border.color: P.deskText
        }
    }
    Field {
        id: degrees
        x: parent.width - 102; y: 237; width: 59; height: 38
        Accessible.name: "Angle in degrees"
        validator: IntValidator { bottom: 0; top: 360 }
        maximumLength: 3
        rightPadding: 18; horizontalAlignment: TextInput.AlignHCenter
        text: String(editor.themes.current.angle)
        onTextEdited: if (text.length && Number(text) <= 360) editor.turn(Number(text))
        onActiveFocusChanged: if (!activeFocus) text = Qt.binding(() => String(editor.themes.current.angle))
        onAccepted: back.forceActiveFocus()
        Txt { anchors.right: parent.right; anchors.rightMargin: 8; height: parent.height; text: "°"; color: P.deskMuted }
    }
    Btn {
        anchors.right: parent.right; y: 237; width: 36; height: 38
        glyph: "󰁯"; hint: "Reverse gradient · 180°"
        onClicked: editor.turn(editor.themes.current.angle + 180)
    }
    Txt {
        y: 297; height: 27; width: parent.width
        text: editor.conflict ? "Name already in use" : editor.existing ? "Change the name to save a copy" : "Theme name"
        color: editor.conflict ? P.deskRose : P.deskMuted
        font.pixelSize: 12
    }
    Field {
        id: nameField
        y: 331; width: parent.width - saveButton.width - 8; height: 44
        Accessible.name: "Theme name"
        placeholderText: "My gradient"
        invalid: editor.conflict
        maximumLength: 32
        onAccepted: editor.save()
    }
    Btn {
        id: saveButton
        y: 331; width: 102; height: 44; anchors.right: parent.right
        glyph: "󰆓"; text: editor.update ? "Update" : "Save"
        selected: true; accent: editor.accent
        enabled: editor.canSave; hint: "Save theme · Ctrl+S"
        onClicked: editor.save()
    }
}
