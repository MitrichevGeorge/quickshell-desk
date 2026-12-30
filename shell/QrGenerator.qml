pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "Palette.js" as P

PanelWindow {
    id: root
    signal dismiss()
    WlrLayershell.namespace: "desk-qr"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusiveZone: 0
    anchors.top: true
    margins.top: Math.min(96, Math.max(12, (screen.height - implicitHeight) / 4))
    implicitWidth: Math.min(724, screen.width - 28)
    implicitHeight: Math.min(compact ? 870 : 486, screen.height - 44)
    color: "transparent"
    readonly property bool compact: width < 664
    QrThemes { id: themesStore }
    property alias paletteIndex: themesStore.selected
    property alias shapeIndex: themesStore.shape
    property alias sizeIndex: themesStore.size
    property alias transparent: themesStore.transparent
    readonly property var theme: themesStore.current
    readonly property int themeCount: themesStore.choices.length
    readonly property string statePath: themesStore.path
    property bool editing: false
    function pastel(color: color): color {
        return Qt.hsla(color.hslHue < 0 ? 0 : color.hslHue, color.hslSaturation, .80, 1);
    }
    function luminance(c: color): real {
        const channel = v => v < .04045 ? v / 12.92 : Math.pow((v + .055) / 1.055, 2.4);
        return .2126 * channel(c.r) + .7152 * channel(c.g) + .0722 * channel(c.b);
    }
    readonly property bool lowContrast: {
        const paper = luminance(transparent ? "#ffffff" : theme.paper);
        const ratio = c => (paper+.05)/(luminance(c)+.05);
        return !theme.inks.every(c => ratio(c) >= 3) && !theme.inks.every(c => ratio(c) <= 1/3);
    }
    readonly property string inkKey: theme.inks.join("") + "/" + theme.angle
    property color accent: theme.swatches?.[0] ?? pastel(theme.inks[0])
    Behavior on accent { ColorAnimation { duration: 170 } }
    readonly property var shapes: ["Round", "Square", "Dots"]
    readonly property var sizes: [512, 1024, 2048]
    function openEditor() {
        editing = true;
        editor.start();
        scroller.contentY = 0;
    }
    function closeEditor(message) {
        editing = false;
        themesStore.finish();
        input.forceActiveFocus();
        Qt.callLater(strip.reveal);
        if (message) {
            notice = message;
            clearNotice.restart();
        }
    }
    property int revision: 0
    property int rendered: -1
    property int pending: -1
    property string copying: ""
    property string queuedCopy: ""
    property string notice: ""
    property string error: ""
    property bool failed: false
    property int textVersion: 0
    property bool progressVisible: false
    readonly property bool exportable: validText && !error
    readonly property bool validText: bytes > 0 && bytes <= 1663
    readonly property int bytes: {
        if (input.length > 1663) return 1664;
        try { return encodeURIComponent(input.text).replace(/%[0-9A-F]{2}/g, "x").length; }
        catch (_) { return 1664; }
    }
    readonly property bool canExport: visible && exportable && !copying && !queuedCopy
    readonly property bool ready: canExport && rendered === revision
    readonly property string footer: themesStore.invalidFile ? "Settings unreadable · File preserved" :
        themesStore.writeError ? "Could not save settings" : error || notice || (lowContrast ? "Low contrast · Check scannability" : !input.length ? (editing ? "Sample QR · Back to enter text" : "Enter text or a link") :
        progressVisible ? (copying || queuedCopy ? "Copying…" : "Updating preview…") :
        transparent ? "Transparent · Use on light backgrounds" : sizes[sizeIndex] + " × " + sizes[sizeIndex] + " px")

    function prefill(content) {
        input.text = content;
        input.cursorPosition = input.length;
        input.forceActiveFocus();
    }
    function resetStyle() {
        if (editing) closeEditor("");
        themesStore.draft = null;
        paletteIndex = 0;
        shapeIndex = 0;
        sizeIndex = 1;
        transparent = false;
    }
    function resetFeedback() {
        notice = queuedCopy = "";
        failed = false;
        clearNotice.stop();
    }
    function updatePreview(typing = false) {
        if (!visible) return;
        revision++;
        resetFeedback();
        error = "";
        debounce.interval = typing ? 85 : 12;
        debounce.restart();
    }
    function sendPreview() {
        if (!visible || !worker.running || pending >= 0) return;
        if (bytes > 1663) {
            ink.clear();
            error = "Too long · Limit 1,663 UTF-8 bytes";
            return;
        }
        pending = revision;
        worker.write(JSON.stringify({
            op: "preview", seq: revision, text: input.text,
            shape: shapes[shapeIndex], inks: theme.inks, angle: theme.angle
        }) + "\n");
    }
    function copy(format) {
        if (!canExport) return;
        // A fast paste followed by Enter must never export the previous code.
        if (rendered !== revision) {
            queuedCopy = format;
            return;
        }
        notice = "";
        failed = false;
        copying = format;
        worker.write(JSON.stringify({op: format, seq: revision, size: sizes[sizeIndex], clear: transparent, paper: theme.paper}) + "\n");
    }
    function receive(message) {
        if (!visible) return;
        // While a dense code renders, coalesce rapid edits into one latest request.
        if (message.seq === pending) {
            pending = -1;
            if (message.seq !== revision) {
                if (!debounce.running) sendPreview();
                return;
            }
        }
        if (message.copied || (message.error && copying)) {
            copying = "";
            if (message.seq !== revision) return;
            failed = !!message.error;
            notice = message.error || (message.copied === "source" ? "SVG source" : message.copied.toUpperCase()) + " copied";
            clearNotice.restart();
        } else if (message.seq === revision) {
            error = message.error || "";
            if (message.image) ink.show(message.image, message.seq);
            else ink.clear();
            rendered = revision;
            const format = queuedCopy;
            queuedCopy = "";
            if (format && !error) copy(format);
        }
    }
    onPaletteIndexChanged: if (visible && !editing) Qt.callLater(strip.reveal)
    onInkKeyChanged: updatePreview()
    onThemeChanged: if (visible) resetFeedback()
    onShapeIndexChanged: updatePreview()
    onSizeIndexChanged: resetFeedback()
    onTransparentChanged: resetFeedback()
    onVisibleChanged: {
        if (visible) {
            progressVisible = false;
            Qt.callLater(strip.reveal);
            scroller.contentY = 0;
            input.forceActiveFocus();
            worker.running = true;
            updatePreview();
        } else {
            themesStore.finish();
            editing = false;
            debounce.stop();
            progressVisible = false;
            clearNotice.stop();
            worker.running = false;
            pending = rendered = -1;
            input.text = "";
            ink.clear();
            copying = queuedCopy = notice = error = "";
        }
    }
    Timer { id: debounce; interval: 85; onTriggered: root.sendPreview() }
    Timer {
        interval: 320
        running: root.visible && root.validText && !root.error && !root.ready
        onTriggered: root.progressVisible = true
    }
    onReadyChanged: if (ready) progressVisible = false
    Timer { id: clearNotice; interval: 2000; onTriggered: root.notice = "" }
    Process {
        id: worker
        command: ["python3", "-IB", Quickshell.shellPath("libexec/qr_tool.py")]
        stdinEnabled: true
        onStarted: if (root.visible) debounce.restart()
        stdout: SplitParser {
            onRead: line => {
                try { root.receive(JSON.parse(line)); }
                catch (_) {
                    root.pending = -1;
                    root.error = "Preview unavailable";
                    root.copying = root.queuedCopy = "";
                }
            }
        }
        onExited: if (root.visible) {
            root.error = "Generator stopped · Reopen to retry";
            root.copying = "";
        }
    }
    Shortcut { enabled: root.visible; sequence: "Esc"; onActivated: root.editing ? root.closeEditor("") : root.dismiss() }
    Shortcut { enabled: root.visible; sequence: "Ctrl+E"; autoRepeat: false; onActivated: root.editing ? root.closeEditor("") : root.openEditor() }
    Shortcut { enabled: root.canExport; sequence: "Ctrl+Return"; autoRepeat: false; onActivated: root.copy("png") }
    Shortcut { enabled: root.canExport; sequence: "Ctrl+Shift+Return"; autoRepeat: false; onActivated: root.copy("svg") }
    Shortcut { enabled: root.visible; sequence: "Ctrl+L"; onActivated: { if (root.editing) root.closeEditor(""); input.forceActiveFocus(); input.selectAll(); } }

    component Options: Rectangle {
        id: options
        required property var entries
        required property int current
        property bool showShapes: false
        readonly property real cell: (width - 6) / entries.length
        signal pick(int value)
        height: 36; radius: 11
        color: "#0de5e8ff"
        Rectangle {
            x: 3 + options.cell * options.current; y: 3
            width: options.cell; height: parent.height - 6; radius: 8
            color: Qt.alpha(root.accent, .17)
            border.color: Qt.alpha(root.accent, .15)
            Behavior on x {
                enabled: root.visible
                NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
            }
        }
        Repeater {
            model: options.entries
            Button {
                id: choice
                required property int index
                required property var modelData
                readonly property bool chosen: options.current === index
                property color ink: chosen ? root.accent : hovered ? P.deskText : P.deskMuted
                Behavior on ink { ColorAnimation { duration: 115 } }
                x: 3 + index * options.cell
                width: options.cell; height: options.height
                padding: 0
                hoverEnabled: true
                Accessible.name: String(modelData)
                Accessible.role: Accessible.RadioButton
                Accessible.checked: chosen
                onClicked: options.pick(index)
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    anchors.fill: parent; anchors.margins: 3; radius: 8
                    color: choice.hovered && !choice.chosen ? "#0cffffff" : "transparent"
                    border.color: choice.visualFocus ? root.accent : "transparent"
                    Behavior on color { ColorAnimation { duration: 110 } }
                }
                contentItem: Item {
                    Row {
                        anchors.centerIn: parent; spacing: 7
                        Grid {
                            visible: options.showShapes
                            anchors.verticalCenter: parent.verticalCenter
                            columns: 2; spacing: 2
                            Repeater {
                                model: 4
                                Rectangle {
                                    width: 5; height: 5
                                    radius: [1.6, 0, 2.5][choice.index]
                                    color: choice.ink
                                }
                            }
                        }
                        Txt {
                            text: String(choice.modelData)
                            font.pixelSize: 12; font.weight: Font.DemiBold
                            color: choice.ink
                        }
                    }
                }
            }
        }
    }

    Glass {
        anchors.fill: parent
        Row {
            x: 18; y: 13; height: 36; spacing: 9
            Glyph { width: 26; height: 36; text: "󰐲"; color: root.accent; font.pixelSize: 24 }
            Txt { height: 36; text: "QR generator"; font.pixelSize: 19; font.weight: Font.DemiBold }
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 16
            y: 13; spacing: 7
            Btn { width: 36; height: 36; glyph: "󰑐"; hint: "Reset style"; onClicked: root.resetStyle() }
            Btn { width: 36; height: 36; glyph: "󰅖"; hint: "Close · Esc"; onClicked: root.dismiss() }
        }
        Flickable {
            id: scroller
            anchors.fill: parent
            anchors.leftMargin: 18; anchors.rightMargin: 18
            anchors.topMargin: 61; anchors.bottomMargin: 47
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: root.compact ? output.y + output.height : 376
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            Item {
                id: settings
                visible: !root.editing
                width: root.compact ? scroller.width : scroller.width - output.width - 24
                height: 376
                Txt { height: 30; text: "Text or link"; font.weight: Font.DemiBold }
                Txt {
                    x: 88; height: 30; font.pixelSize: 11
                    color: root.bytes > 1663 ? P.deskRose : P.deskMuted
                    text: !input.length ? "" : root.bytes > 1663 ? "Too long" : root.bytes + " B"
                }
                Row {
                    anchors.right: parent.right
                    spacing: 5
                    Btn {
                        visible: !!input.length
                        height: 30; width: 30; glyph: "󰅖"; glyphSize: 14
                        hint: "Clear text"; flatStyle: true
                        onClicked: { input.clear(); input.forceActiveFocus(); }
                    }
                    Btn {
                        text: "Paste"; glyph: "󰅍"; height: 30; glyphSize: 14
                        hint: "Paste · Ctrl+V"
                        onClicked: { input.forceActiveFocus(); input.paste(); }
                    }
                }
                Rectangle {
                    y: 38; width: parent.width; height: 89; radius: 13
                    color: input.activeFocus ? "#252b44" : "#20253b"
                    border.color: Qt.alpha(root.accent, input.activeFocus ? .46 : .09)
                    Behavior on color { ColorAnimation { duration: 155 } }
                    Behavior on border.color { ColorAnimation { duration: 155 } }
                    ScrollView {
                        anchors.fill: parent
                        anchors.margins: 5
                        clip: true
                        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                        TextArea {
                            id: input
                            Accessible.name: "QR text or link"
                            focus: true
                            width: parent.width
                            wrapMode: TextEdit.WrapAnywhere
                            textFormat: TextEdit.PlainText
                            placeholderText: "Paste a URL or type anything…"
                            placeholderTextColor: P.deskMuted
                            color: P.deskText
                            font.family: "Noto Sans"; font.pixelSize: 14
                            selectionColor: P.nightSelection
                            selectByMouse: true
                            padding: 8
                            background: null
                            onTextChanged: {
                                root.textVersion++;
                                root.updatePreview(true);
                            }
                        }
                    }
                }
                Row {
                    y: 139; height: 30; spacing: 6
                    Txt { height: 30; width: 48; text: "Theme"; font.weight: Font.DemiBold }
                    Btn {
                        text: "Edit"; height: 29; width: 64
                        glyph: "󰏘"; glyphSize: 15; selected: true; soft: true; accent: root.accent
                        hint: "Edit colors and gradient · Ctrl+E"
                        onClicked: root.openEditor()
                    }
                    Btn {
                        visible: root.themeCount > 5
                        enabled: strip.contentX > 1
                        glyph: "󰅁"; glyphSize: 15; width: 26; height: 29
                        hint: "Previous themes"
                        onClicked: strip.scroll(-1)
                    }
                    Btn {
                        visible: root.themeCount > 5
                        enabled: strip.contentX < strip.contentWidth - strip.width - 1
                        glyph: "󰅂"; glyphSize: 15; width: 26; height: 29
                        hint: "More themes"
                        onClicked: strip.scroll(1)
                    }
                }
                Button {
                    id: transparency
                    y: 139; height: 30; width: settings.width < 311 ? 36 : 123
                    anchors.right: parent.right
                    padding: 0; horizontalPadding: 0
                    hoverEnabled: true
                    Accessible.name: "Transparent background"
                    Accessible.role: Accessible.CheckBox
                    Accessible.checked: root.transparent
                    onClicked: root.transparent = !root.transparent
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: null
                    contentItem: Row {
                        spacing: 8
                        Txt {
                            visible: settings.width >= 311
                            height: 30; width: 81
                            horizontalAlignment: Text.AlignRight
                            text: "Transparent"; font.pixelSize: 12
                            color: transparency.hovered || root.transparent ? P.deskText : P.deskMuted
                            Behavior on color { ColorAnimation { duration: 130 } }
                        }
                        Rectangle {
                            y: 7; height: 17; width: 30; radius: 9
                            color: root.transparent ? root.accent : transparency.hovered ? "#59607f" : "#40465f"
                            border.color: transparency.visualFocus ? P.deskText : "transparent"
                            Behavior on color { ColorAnimation { duration: 155 } }
                            Rectangle {
                                x: root.transparent ? 16 : 3; y: 3
                                width: 11; height: 11; radius: 6
                                color: root.transparent ? P.deskInk : P.deskText
                                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 135 } }
                            }
                        }
                    }
                }
                Flickable {
                    id: strip
                    y: 174; height: 60; width: parent.width
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    flickableDirection: Flickable.HorizontalFlick
                    readonly property real step: (width + 7) / 5
                    contentWidth: Math.max(width, root.themeCount * step - 7)
                    contentHeight: height
                    function move(x) {
                        slide.stop();
                        slide.to = Math.max(0, Math.min(contentWidth - width, x));
                        if (root.visible && !root.editing) slide.start();
                        else contentX = slide.to;
                    }
                    function scroll(dir) { move(contentX + step * 4 * dir); }
                    function reveal() {
                        const x = step * root.paletteIndex;
                        if (x + step - 7 > contentX + width) move(x + step - 7 - width);
                        else if (x < contentX) move(x);
                    }
                    onWidthChanged: Qt.callLater(reveal)
                    onMovementStarted: slide.stop()
                    NumberAnimation { id: slide; target: strip; property: "contentX"; duration: 175; easing.type: Easing.OutCubic }
                    WheelHandler {
                        enabled: root.themeCount > 5
                        onWheel: e => {
                            if (e.angleDelta.y) strip.move(strip.contentX + (e.angleDelta.y > 0 ? -1 : 1) * strip.step);
                        }
                    }
                    Repeater {
                        model: root.themeCount
                        Button {
                            id: swatch
                            required property int index
                            readonly property var entry: themesStore.choices[index] || themesStore.presets[0]
                            readonly property var samples: entry.swatches || entry.inks
                            readonly property bool selected: root.paletteIndex === index
                            readonly property color tint: entry.swatches?.[0] ?? root.pastel(entry.inks[0])
                            x: index * strip.step
                            width: strip.step - 7
                            height: strip.height; padding: 0
                            Accessible.name: entry.name
                            ToolTip.visible: hovered && entry.name.length > 7
                            ToolTip.delay: 450; ToolTip.text: entry.name
                            onVisualFocusChanged: if (visualFocus) strip.move(x - 2*strip.step)
                            Accessible.role: Accessible.RadioButton
                            Accessible.checked: selected
                            hoverEnabled: true
                            onClicked: root.paletteIndex = index
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 12
                                color: Qt.alpha(swatch.tint, swatch.down ? .23 : swatch.selected ? .145 : swatch.hovered ? .11 : .055)
                                border.color: Qt.alpha(swatch.tint, swatch.visualFocus ? 1 : swatch.selected ? .78 : swatch.hovered ? .32 : .075)
                                Behavior on color { ColorAnimation { duration: 145 } }
                                Behavior on border.color { ColorAnimation { duration: 145 } }
                            }
                            contentItem: Item {
                                Item {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: swatch.hovered && !swatch.down ? 9 : 11
                                    width: 42; height: 20
                                    Behavior on y { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }
                                    Repeater {
                                        model: 3
                                        Rectangle {
                                            required property int index
                                            x: index * 11; z: 3 - index
                                            width: 20; height: 20; radius: 10
                                            color: swatch.samples[index]
                                            border.color: "#3715192c"
                                        }
                                    }
                                    Glyph {
                                        z: 4; width: 20; height: 20
                                        text: "󰄬"; font.pixelSize: 13; font.weight: Font.Bold
                                        color: root.luminance(swatch.samples[0]) > .33 ? P.deskInk : "#ffffff"
                                        opacity: swatch.selected ? 1 : 0
                                        Behavior on opacity { NumberAnimation { duration: 115 } }
                                    }
                                }
                                Txt {
                                    y: 33; height: 20; width: parent.width
                                    text: swatch.entry.name
                                    horizontalAlignment: Text.AlignHCenter
                                    font.pixelSize: 11; font.weight: Font.DemiBold
                                    color: swatch.selected ? swatch.tint : swatch.hovered ? P.deskText : P.deskMuted
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                }
                            }
                        }
                    }
                }
                Txt { y: 241; height: 22; text: "Shape"; font.weight: Font.DemiBold }
                Options {
                    y: 269; width: parent.width
                    showShapes: true; entries: root.shapes; current: root.shapeIndex
                    onPick: i => root.shapeIndex = i
                }
                Txt { y: 314; height: 22; text: "Size"; font.weight: Font.DemiBold }
                Options {
                    y: 340; width: parent.width
                    entries: root.sizes.map(n => n + " px"); current: root.sizeIndex
                    onPick: i => root.sizeIndex = i
                }
            }
            QrThemeEditor {
                id: editor
                width: settings.width; height: settings.height
                visible: root.editing
                themes: themesStore
                accent: root.accent
                onDone: message => root.closeEditor(message)
            }
            Item {
                id: output
                x: root.compact ? (scroller.width - width) / 2 : scroller.width - width
                y: root.compact ? settings.height + 16 : 0
                width: Math.min(312, scroller.width)
                height: width + 64
                Rectangle {
                    width: parent.width; height: width; radius: 18
                    color: "#faf9ff"
                    Item {
                        id: ink
                        anchors.fill: parent
                        property Item front: null
                        property int version: -1
                        property real blend: 1
                        function buffer(index: int): var { return frames.itemAt(index); }
                        function clear() {
                            fade.stop();
                            blend = 1;
                            front = null;
                            for (let i = 0; i < frames.count; ++i) {
                                const frame = buffer(i);
                                if (frame) frame.source = "";
                            }
                        }
                        function show(data, seq) {
                            // Load off-screen. Never clear or dim the visible code while typing.
                            fade.stop();
                            blend = 1;
                            const next = buffer(front === buffer(0) ? 1 : 0);
                            next.source = "";
                            next.sequence = seq;
                            next.sample = !input.length;
                            next.source = "data:image/png;base64," + data;
                        }
                        function present(frame) {
                            if (!root.visible || frame.sequence !== root.revision) return;
                            const animate = front && version === root.textVersion;
                            version = root.textVersion;
                            front = frame;
                            if (animate) fade.restart();
                            else blend = 1;
                        }
                        NumberAnimation {
                            id: fade
                            target: ink; property: "blend"
                            from: 0; to: 1; duration: 165; easing.type: Easing.InOutQuad
                        }
                        Repeater {
                            id: frames
                            model: 2
                            delegate: Rectangle {
                                id: frame
                                property int sequence: -1
                                property bool sample: false
                                property alias source: image.source
                                anchors.fill: parent
                                radius: 18; color: root.transparent ? "#faf9ff" : root.theme.paper
                                Behavior on color { ColorAnimation { duration: 140 } }
                                z: ink.front === frame ? 1 : 0
                                // Composite the paper and the code together. Blending just
                                // the ink changes the weight of the anti-aliased edges.
                                layer.enabled: z === 1 && ink.blend < 1
                                opacity: z === 1 ? ink.blend : ink.front && ink.blend < 1 ? 1 : 0
                                Canvas {
                                    anchors.fill: parent
                                    opacity: root.transparent ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.InOutQuad } }
                                    onVisibleChanged: if (visible && available) requestPaint()
                                    onAvailableChanged: if (visible && available) requestPaint()
                                    onPaint: {
                                        const ctx = getContext("2d");
                                        ctx.clearRect(0,0,width,height);
                                        ctx.fillStyle = "#e4e4ee";
                                        for (let y=0;y<height;y+=12)
                                            for (let x=0;x<width;x+=12)
                                                if ((x+y)%24 && (x>14 && x<width-26 || y>14 && y<height-26))
                                                    ctx.fillRect(x,y,12,12);
                                    }
                                }
                                Image {
                                    id: image
                                    anchors.fill: parent; anchors.margins: 7
                                    cache: false; asynchronous: true; smooth: true
                                    opacity: frame.sample ? (root.editing ? 1 : .17) : input.length ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: 130 } }
                                    onStatusChanged: {
                                        if (status === Image.Ready) ink.present(frame);
                                        else if (status === Image.Error && frame.sequence === root.revision) {
                                            ink.clear();
                                            root.error = "Preview unavailable";
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Txt {
                        visible: (!input.length && !root.editing) || !!root.error
                        anchors.centerIn: parent
                        font.pixelSize: 15; font.weight: Font.Bold
                        color: P.nightBase
                        text: root.error ? "Preview unavailable" : "Preview"
                        Rectangle {
                            z: -1; anchors.centerIn: parent
                            width: parent.width + 30; height: 38; radius: 11; color: "#faf9ff"
                        }
                    }
                }
                Row {
                    anchors.bottom: parent.bottom
                    width: parent.width; spacing: 8
                    Btn {
                        width: (output.width - 8)/2; height: 46
                        glyph: "󰆏"; text: "Copy PNG"; labelSize: 13
                        selected: true; accent: root.accent; enabled: root.canExport
                        opacity: root.exportable ? 1 : .4
                        Behavior on opacity { NumberAnimation { duration: 125 } }
                        hint: "Copy PNG · Ctrl+Enter"
                        onClicked: root.copy("png")
                    }
                    Btn {
                        width: (output.width - 8)/2; height: 46
                        glyph: "󰘦"; text: "Copy SVG"; labelSize: 13
                        selected: true; soft: true; accent: P.deskMint; enabled: root.canExport
                        opacity: root.exportable ? 1 : .4
                        Behavior on opacity { NumberAnimation { duration: 125 } }
                        hint: "Copy SVG · Ctrl+Shift+Enter\nRight-click for SVG source"
                        onClicked: root.copy("svg")
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: root.copy("source") }
                    }
                }
            }
        }
        Glyph {
            x: 17; anchors.bottom: parent.bottom; anchors.bottomMargin: 12
            width: 20; height: 22; font.pixelSize: 15
            text: root.error || root.failed || themesStore.invalidFile || themesStore.writeError || root.lowContrast ? "󰀪" : root.notice ? "󰄬" : "󰐲"
            color: root.error || root.failed || themesStore.invalidFile || themesStore.writeError || root.lowContrast ? P.deskRose : P.deskMint
        }
        Txt {
            x: 43; width: parent.width - (root.compact ? 68 : 334)
            anchors.bottom: parent.bottom; anchors.bottomMargin: 12
            height: 22; font.pixelSize: 12; text: root.footer
            color: root.error || root.failed || themesStore.invalidFile || themesStore.writeError || root.lowContrast ? P.deskRose : root.notice ? P.deskMint : P.deskMuted
        }
        Txt {
            visible: !root.compact
            anchors.right: parent.right; anchors.rightMargin: 18
            anchors.bottom: parent.bottom; anchors.bottomMargin: 12
            height: 22; font.pixelSize: 11; color: P.deskMuted
            text: root.editing ? "Ctrl S  Save theme      Esc  Back" : "Ctrl ↵  PNG      Ctrl Shift ↵  SVG      Esc  Close"
        }
    }
}
