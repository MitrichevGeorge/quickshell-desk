pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import "Palette.js" as P
import "Launch.js" as L

FloatingWindow {
    id: root
    title: "Desk Launcher"
    color: Qt.alpha(P.nightBase, .91)
    implicitWidth: Math.min(740, Screen.width - 32)
    implicitHeight: Math.min(548, Screen.height - 74)
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    signal navigate(string panel)
    signal createQr(string content)
    readonly property string mono: "JetBrainsMono Nerd Font"
    readonly property string fontName: "Inter"
    readonly property string cacheDir: Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")
    readonly property var iconOverrides: ({
        "libreoffice-draw": "/usr/share/icons/Papirus/64x64/apps/libreoffice-draw.svg",
        "libreoffice-startcenter": "/usr/share/icons/Papirus/64x64/apps/libreoffice-startcenter.svg"
    })
    property var counts: ({})
    property var apps: []
    property var sections: []
    property var actions: []
    property var results: []
    property string section: "All"
    property var contextApp: null
    readonly property var layouts: [
        ["Dwindle", "󰙀", "Recursive splits"],
        ["Master", "󰕰", "Main window and stack"],
        ["Scrolling", "󰹹", "Scrolling columns"],
        ["Monocle", "󰍹", "One window at a time"]
    ]
    property string activeLayout: ""
    property string pendingLayout: ""
    property string layoutError: ""
    function readLayout() {
        if (!layoutQuery.running && !layoutApply.running)
            layoutQuery.running = true;
    }
    Process {
        id: layoutQuery
        command: ["hyprctl", "-j", "getoption", "general:layout"]
        stdout: StdioCollector { id: layoutInfo }
        onExited: code => {
            let value = "";
            try {
                if (code === 0)
                    value = JSON.parse(layoutInfo.text).str || "";
            } catch (e) {}
            if (layoutApply.running)
                return;
            root.activeLayout = value;
            const requested = root.pendingLayout;
            root.pendingLayout = "";
            if (!root.contextApp?.layoutMenu)
                return;
            if (requested && requested === value) {
                root.navigate("");
                return;
            }
            root.layoutError = requested ? "Could not switch layout" : value ? "" : "Current layout unavailable";
            root.filter(true);
        }
    }
    Process {
        id: layoutApply
        onExited: () => Qt.callLater(root.readLayout)
    }
    property int selected: 0
    readonly property var current: results[selected] ?? null
    readonly property bool webMode: input.text.trim().startsWith("?")
    readonly property string verb: current?.verb ?? "Open"
    readonly property string effective: contextApp ? "" : webMode ? "Web" : input.text.trim().startsWith(">") ? "Actions" : input.text.trim().startsWith("@") ? "Windows" : section
    property bool settingUp: false
    property var queryHistory: []
    property int historyPosition: -1
    property string historyDraft: ""
    property bool historyNavigating: false
    function rememberQuery() {
        const value = input.text.trim();
        const query = value.replace(/^\?\s*/, "");
        if (!value || /^>?\s*qr\s+/i.test(value) || (/[?#]/.test(query) && L.address(query)))
            return;
        queryHistory = queryHistory.filter(q => q !== value).concat([value]).slice(-50);
    }
    function browseHistory(direction) {
        if (!queryHistory.length || contextApp)
            return;
        if (historyPosition < 0) {
            if (direction > 0)
                return;
            historyDraft = input.text;
            historyPosition = queryHistory.length;
        }
        historyPosition = Math.max(0, Math.min(queryHistory.length, historyPosition + direction));
        historyNavigating = true;
        if (historyPosition === queryHistory.length) {
            input.text = historyDraft;
            historyPosition = -1;
        } else
            input.text = queryHistory[historyPosition];
        historyNavigating = false;
        input.cursorPosition = input.text.length;
    }
    function webRows(query) {
        return ["Google", "Yandex", "DuckDuckGo"].map(engine => row("Search " + engine + " for  “" + query + "”", "Web · " + engine, "󰖟", "", {
                web: query,
                engine,
                icon: ({Google: "google", Yandex: Quickshell.shellPath("assets/yandex-search.png"), DuckDuckGo: "/usr/share/icons/Papirus/64x64/apps/duckduckgo.svg"})[engine],
                verb: "Search"
            }));
    }
    function qrRow(content) {
        return row("Create QR code", "QR generator", "󰐲", "", {
            panel: "qr", content, verb: "Create"
        });
    }
    property var exchange: ({})
    property string exchangeRequested: ""
    property string exchangeRunning: ""
    Timer {
        id: currencyDelay
        interval: 450
        onTriggered: root.fetchCurrency()
    }
    Process {
        id: currencyProcess
        stdout: SplitParser {
            onRead: line => {
                try {
                    const data = JSON.parse(line);
                    root.exchange = data;
                } catch (e) {
                    root.exchange = {
                        base: root.exchangeRunning.split("/")[0],
                        quote: root.exchangeRunning.split("/")[1],
                        error: "Rate unavailable"
                    };
                }
            }
        }
        onExited: (code, status) => {
            if (code !== 0)
                root.exchange = {
                    base: root.exchangeRunning.split("/")[0],
                    quote: root.exchangeRunning.split("/")[1],
                    error: "Rate unavailable"
                };
            root.filter(true);
            if (root.exchangeRequested && root.exchangeRequested !== root.exchangeRunning)
                currencyDelay.restart();
        }
    }
    Timer {
        id: currencyRetry
        interval: 30000
        onTriggered: {
            if (root.visible && root.exchangeRequested) {
                root.exchange = ({});
                root.fetchCurrency();
                root.filter(true);
            }
        }
    }
    function fetchCurrency() {
        const pair = L.currency(input.text);
        if (!visible || !pair || pair.base === pair.quote || currencyProcess.running)
            return;
        exchangeRunning = pair.key;
        currencyProcess.command = ["python3", "-B", Quickshell.shellPath("libexec/currency.py"), pair.base, pair.quote];
        currencyProcess.running = true;
    }
    function openMode(mode) {
        settingUp = true;
        contextApp = null;
        section = mode === "windows" ? "Windows" : mode === "actions" ? "Actions" : "All";
        input.text = mode === "web" ? "? " : "";
        input.cursorPosition = input.text.length;
        settingUp = false;
        filter();
        input.forceActiveFocus();
    }
    function selectGroup(group) {
        contextApp = null;
        section = group;
        if (/^[?>@]/.test(input.text.trim()))
            input.clear();
        filter();
        input.forceActiveFocus();
    }
    function cycle(dir) {
        const pos = sections.indexOf(effective);
        selectGroup(sections[(pos + dir + sections.length) % sections.length]);
    }
    function row(label, group, glyph, tag, extras) {
        return Object.assign({
            label,
            group,
            glyph,
            name: L.plain(label),
            tags: L.plain(tag + " " + group)
        }, extras);
    }
    function rebuild() {
        const rows = [];
        const order = new Map(Object.keys(counts).map((id, i) => [id, i]));
        for (const app of DesktopEntries.applications.values) {
            if (!app || app.noDisplay || !app.name)
                continue;
            const id = app.id.replace(/\.desktop$/, "");
            const tags = [id, app.genericName, app.startupClass, ...app.keywords].join(" ");
            rows.push(row(app.name, L.category(Array.from(app.categories)), "󰣆", tags, {
                app,
                id,
                icon: root.iconOverrides[app.icon] ?? app.icon,
                count: Number(counts[id]) || 0
            }));
        }
        rows.sort((a, b) => b.count - a.count || ((order.get(a.id) ?? 1e6) - (order.get(b.id) ?? 1e6)) || a.name.localeCompare(b.name));
        apps = rows;
        sections = L.groups.filter(g => ["All", "Actions", "Windows"].includes(g) || rows.some(r => r.group === g));
        if (!sections.includes(section))
            section = "All";
        if (contextApp && !contextApp.app && !contextApp.layoutMenu)
            contextApp = null;
        if (visible)
            filter();
    }
    function windowRows() {
        const rows = [];
        const hiddenTag = Quickshell.env("DESK_HIDE_TAG") || "desk-hidden";
        const hidden = Hyprland.toplevels.values.filter(t => (t.lastIpcObject?.tags ?? []).includes(hiddenTag)).map(t => t.wayland);
        for (const win of ToplevelManager.toplevels.values) {
            if (!win || !win.title || hidden.includes(win) || (win.title === root.title && win.appId === Quickshell.appId))
                continue;
            const entry = DesktopEntries.heuristicLookup(win.appId);
            rows.push(row(win.title, "Windows", "󰖲", win.appId, {
                win,
                icon: entry?.icon ?? win.appId,
                verb: "Switch"
            }));
        }
        return rows;
    }
    function filter(preserveSelection = false) {
        if (settingUp || !visible)
            return;
        const previousSelection = selected;
        const raw = input.text.trim();
        const q = raw.replace(/^[?>@]\s*/, "");
        const link = !contextApp && (webMode || effective === "All") ? L.address(q) : "";
        const qrInput = !contextApp && ["All", "Actions"].includes(effective) && /^qr\s+/i.test(q) && !/^qr generator$/i.test(q);
        let rows = [];
        if (contextApp?.layoutMenu) {
            for (const [label, glyph, hint] of layouts) {
                const layout = label.toLowerCase();
                rows.push(row(label, "Actions", glyph, "", {
                    layout, hint, verb: layout === activeLayout ? "Close" : "Switch"
                }));
            }
        } else if (contextApp && contextApp.app) {
            const r = contextApp;
            rows.push(row("Open " + r.label, "Actions", "󰏌", "", {
                launch: r
            }));
            for (const a of r.app.actions)
                if (a && a.name && a.command.length)
                    rows.push(row(a.name, "Actions", "󰌑", "", {
                        launch: r,
                        desktopAction: a,
                        verb: "Run"
                    }));
            rows.push(row("Copy app name", "Actions", "󰆏", "", {
                copy: r.label,
                verb: "Copy"
            }));
            rows.push(row("Copy desktop ID", "Actions", "󰈔", "", {
                copy: r.id + ".desktop",
                verb: "Copy"
            }));
        } else if (link || qrInput) {
            currencyDelay.stop();
            currencyRetry.stop();
            exchangeRequested = "";
            if (link)
                rows.push(row(link, "Open in browser", "󰖟", "", {
                    web: link, engine: "Open", verb: "Open", icon: "web-browser"
                }));
            rows.push(qrRow(link || q.replace(/^qr\s+/i, "")));
        } else if (webMode) {
            if (q)
                rows = webRows(q);
        } else {
            if (effective === "All") {
                rows = q ? apps.concat(actions, windowRows()) : apps;
            } else if (effective === "Windows")
                rows = windowRows();
            else if (effective === "Actions")
                rows = actions;
            else
                rows = apps.filter(r => r.group === section);
            rows = L.search(rows, q);
            if (/^qr$/i.test(q)) {
                const generator = rows.findIndex(item => item.panel === "qr");
                if (generator > 0) rows.unshift(rows.splice(generator, 1)[0]);
            }
            const pair = effective === "All" && q ? L.currency(q) : null;
            if (pair) {
                if (exchangeRequested !== pair.key) currencyRetry.stop();
                exchangeRequested = pair.key;
                const match = exchange.base === pair.base && exchange.quote === pair.quote;
                if (pair.base === pair.quote || (match && exchange.rate)) {
                    if (pair.base === pair.quote) currencyRetry.stop();
                    else if (!currencyRetry.running) {
                        currencyRetry.interval = exchange.offline ? 30000 : Math.max(1000, Math.min(43200000, exchange.fetched * 1000 + 43200000 - Date.now()));
                        currencyRetry.start();
                    }
                    const value = pair.base === pair.quote ? pair.amount : pair.amount * exchange.rate;
                    const result = Number(value.toPrecision(10)).toString() + " " + pair.quote;
                    const label = pair.base === pair.quote ? "Currency" : "Frankfurter · " + exchange.date + (exchange.offline ? " · Offline" : "");
                    rows.unshift(row(result, label, "󰇁", "", {
                        copy: result,
                        verb: "Copy"
                    }));
                } else if (match && exchange.error) {
                    if (!currencyRetry.running) {
                        currencyRetry.interval = 30000;
                        currencyRetry.start();
                    }
                    rows.unshift(row("Rate unavailable", "Currency · Offline", "󰅙", "", {
                        disabled: true
                    }));
                } else {
                    rows.unshift(row("Loading exchange rate…", "Frankfurter", "󰇁", "", {
                        disabled: true
                    }));
                    if (!currencyProcess.running && !currencyDelay.running)
                        currencyDelay.restart();
                }
            } else {
                exchangeRequested = "";
                currencyDelay.stop();
                currencyRetry.stop();
            }
            if (effective === "All" && q)
                rows.splice(Math.min(5, rows.length), 0, ...webRows(q));
            const answer = effective === "All" && q && !pair ? L.value(q) : "";
            if (answer)
                rows.unshift(row(answer, "Calculator", "󰃬", "", {
                    copy: answer,
                    verb: "Copy"
                }));
        }
        results = rows;
        selected = preserveSelection ? Math.max(0, Math.min(previousSelection, rows.length - 1)) : 0;
        if (preserveSelection && rows.length)
            list.positionViewAtIndex(selected, ListView.Contain);
        else
            list.positionViewAtBeginning();
    }
    function move(step) {
        if (!results.length)
            return;
        selected = Math.abs(step) === 1 ? (selected + step + results.length) % results.length : Math.max(0, Math.min(results.length - 1, selected + step));
        list.positionViewAtIndex(selected, ListView.Contain);
    }
    function more(item) {
        if (!item?.app && !item?.layoutMenu)
            return;
        contextApp = item;
        if (item.layoutMenu) {
            layoutError = "";
            activeLayout = "";
            readLayout();
        }
        filter();
        input.forceActiveFocus();
    }
    function startApp(item, action) {
        const app = item.app;
        if (!app)
            return;
        const cmd = ["python3", "-B", Quickshell.shellPath("libexec/launch_app.py"), "/usr/bin/env"];
        if (app.workingDirectory)
            cmd.push("-C", app.workingDirectory);
        cmd.push("--");
        if (app.runInTerminal)
            cmd.push(Quickshell.env("DESK_TERMINAL") || "kitty", "-e");
        const args = Array.from(action ? action.command : app.command);
        Quickshell.execDetached(cmd.concat(args.length ? args : ["gtk-launch", "--", item.id]));
        counts[item.id] = (Number(counts[item.id]) || 0) + 1;
        history.setText(JSON.stringify(counts));
        Qt.callLater(root.rebuild);
    }
    function choose(i) {
        const r = results[i];
        if (!visible || !r || r.disabled)
            return;
        if (r.layoutMenu) {
            more(r);
            return;
        }
        if (r.layout) {
            if (layoutApply.running || layoutQuery.running || pendingLayout || !layouts.some(l => l[0].toLowerCase() === r.layout))
                return;
            if (r.layout === activeLayout) {
                navigate("");
                return;
            }
            pendingLayout = r.layout;
            layoutError = "";
            layoutApply.command = ["hyprctl", "eval", 'hl.config({general={layout="' + r.layout + '"}})'];
            layoutApply.running = true;
            return;
        }
        rememberQuery();
        if (r.mode) {
            openMode(r.mode);
            return;
        }
        if (r.panel === "qr") {
            createQr(r.content || "");
            return;
        }
        navigate(r.panel ?? "");
        if (r.app || r.launch)
            startApp(r.launch ?? r, r.desktopAction);
        else if (r.copy !== undefined)
            Quickshell.execDetached(["wl-copy", "--", r.copy]);
        else if (r.web)
            Quickshell.execDetached(["python3", "-B", Quickshell.shellPath("libexec/web_search.py"), r.engine, r.web]);
        else if (r.command)
            Quickshell.execDetached(r.command);
        else if (r.win) {
            const target = Hyprland.toplevels.values.find(t => t.wayland === r.win);
            const rawAddress = target?.address ?? "";
            const address = rawAddress.startsWith("0x") ? rawAddress : "0x" + rawAddress;
            const workspace = target?.lastIpcObject?.workspace?.name ?? "";
            if (/^0x[0-9a-f]+$/i.test(address) && workspace && !workspace.startsWith("special:")) {
                const lua = 'local m=hl.get_active_monitor(); if m and m.active_special_workspace then m:set_special_workspace(nil) end; hl.dispatch(hl.dsp.focus({window="address:' + address + '"}))';
                Quickshell.execDetached(["hyprctl", "eval", lua]);
            } else
                r.win.activate();
        }
    }
    onClosed: navigate("")
    onVisibleChanged: if (!visible) {
        rememberQuery();
        currencyRetry.stop();
        historyPosition = -1;
        historyDraft = "";
        settingUp = true;
        input.clear();
        contextApp = null;
        results = [];
        settingUp = false;
    }
    Component.onCompleted: {
        const rows = [];
        for (const a of L.panels)
            rows.push(row(a[0], "Actions", a[1], a[3], {
                panel: a[2]
            }));
        rows.push(row("Hyprland layout", "Actions", "󰕰",
            "change switch tiling windows dwindle master scrolling monocle раскладка окна тайлинг лейаут", {
                layoutMenu: true,
                verb: "Choose"
            }));
        rows.push(row("Web search", "Actions", "󰖟", "google web поиск", {
            mode: "web"
        }));
        for (const a of L.commands)
            rows.push(row(a[0], "Actions", a[1], a[3], {
                command: a[2],
                verb: "Run"
            }));
        actions = rows;
        try {
            counts = JSON.parse(history.text()) || ({});
        } catch (e) {
            counts = ({});
        }
        rebuild();
    }
    FileView {
        id: history
        path: root.cacheDir + "/desk-launcher.json"
        blockLoading: true
        atomicWrites: true
        printErrors: false
    }
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            Qt.callLater(root.rebuild);
        }
    }
    Item {
        anchors.fill: parent
        property bool activeNow: Window.active
        onActiveNowChanged: {
            if (activeNow)
                input.forceActiveFocus();
            else if (root.visible)
                root.navigate("");
        }
        Rectangle {
            x: 10
            y: 10
            height: 54
            width: parent.width - 20
            radius: 15
            color: P.nightSurface
            Text {
                x: 16
                anchors.verticalCenter: parent.verticalCenter
                text: root.webMode ? "󰖟" : root.effective === "Actions" ? "󰓅" : ""
                font.family: root.mono
                font.pixelSize: 19
                color: P.deskSky
            }
            TextField {
                id: input
                x: 44
                width: parent.width - 98
                height: parent.height
                font.family: root.mono
                font.pixelSize: 16
                focus: true
                maximumLength: 400
                padding: 0
                selectByMouse: true
                readOnly: !!root.contextApp
                background: null
                color: P.deskText
                placeholderText: root.section === "All" ? "Search apps, windows and actions" : "Search " + root.section.toLowerCase()
                placeholderTextColor: P.nightDim
                selectionColor: P.nightSelection
                selectedTextColor: "white"
                verticalAlignment: TextInput.AlignVCenter
                onTextChanged: {
                    if (!root.historyNavigating && !root.settingUp)
                        root.historyPosition = -1;
                    root.filter();
                }
                onAccepted: root.choose(root.selected)
                Keys.priority: Keys.BeforeItem
                Keys.onPressed: e => {
                    const ctrl = e.modifiers & Qt.ControlModifier;
                    const alt = e.modifiers & Qt.AltModifier;
                    if (alt && !ctrl && (e.key === Qt.Key_Up || e.key === Qt.Key_Down))
                        root.browseHistory(e.key === Qt.Key_Up ? -1 : 1);
                    else if (e.key === Qt.Key_Escape || (root.contextApp && e.key === Qt.Key_Backspace)) {
                        if (root.contextApp) {
                            root.contextApp = null;
                            root.filter();
                        } else
                            root.navigate("");
                    } else if (e.key === Qt.Key_Down || (ctrl && e.key === Qt.Key_N))
                        root.move(1);
                    else if (e.key === Qt.Key_Up || (ctrl && e.key === Qt.Key_P))
                        root.move(-1);
                    else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab)
                        root.cycle(e.key === Qt.Key_Backtab || e.modifiers & Qt.ShiftModifier ? -1 : 1);
                    else if (e.key === Qt.Key_PageDown || e.key === Qt.Key_PageUp)
                        root.move((e.key === Qt.Key_PageDown ? 1 : -1) * Math.floor(list.height / 56));
                    else if (ctrl && e.key === Qt.Key_U) {
                        root.contextApp = null;
                        clear();
                        root.filter();
                    } else if (ctrl && e.key === Qt.Key_K) {
                        if (root.contextApp) {
                            root.contextApp = null;
                            root.filter();
                        } else if (root.current?.app || root.current?.layoutMenu)
                            root.more(root.current);
                        else
                            root.openMode("actions");
                    } else if (ctrl && e.key >= Qt.Key_1 && e.key <= Qt.Key_9)
                        root.choose(e.key - Qt.Key_1);
                    else
                        return;
                    e.accepted = true;
                }
            }
            Text {
                anchors.right: parent.right
                width: 54
                height: parent.height
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: input.text.length ? "󰭜" : "Esc"
                font.family: root.mono
                font.pixelSize: input.text.length ? 18 : 12
                color: clearMouse.containsMouse ? P.deskRose : P.deskMuted
                MouseArea {
                    id: clearMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.contextApp) {
                            root.contextApp = null;
                            root.filter();
                        } else if (input.text)
                            input.clear();
                        else
                            root.navigate("");
                        input.forceActiveFocus();
                    }
                }
            }
        }
        Flickable {
            id: tabs
            x: 12
            y: 71
            width: parent.width - 24
            height: 32
            clip: true
            contentWidth: tabRow.width
            contentHeight: height
            boundsBehavior: Flickable.StopAtBounds
            visible: !root.contextApp && !root.webMode
            Row {
                id: tabRow
                spacing: 3
                Repeater {
                    model: root.sections
                    delegate: Rectangle {
                        id: chip
                        required property string modelData
                        readonly property bool active: root.effective === modelData
                        width: tabText.implicitWidth + Math.max(20, Math.floor((tabs.width - 374) / root.sections.length))
                        height: 32
                        radius: 10
                        color: active ? P.deskLilac : tabMouse.containsMouse ? P.nightHover : "transparent"
                        onActiveChanged: if (active)
                            Qt.callLater(() => {
                                if (chip.x < tabs.contentX)
                                    tabs.contentX = chip.x;
                                else if (chip.x + chip.width > tabs.contentX + tabs.width)
                                    tabs.contentX = chip.x + chip.width - tabs.width;
                            })
                        Text {
                            id: tabText
                            anchors.centerIn: parent
                            text: chip.modelData
                            font.family: root.fontName
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: chip.active ? P.deskInk : P.deskMuted
                        }
                        MouseArea {
                            id: tabMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selectGroup(chip.modelData)
                        }
                    }
                }
            }
        }
        Text {
            x: 24
            y: 71
            width: parent.width - 48
            height: 32
            visible: !tabs.visible
            text: root.contextApp ? "‹   " + root.contextApp.label + (root.contextApp.layoutMenu ? "   ·   " + (root.layoutError || (root.pendingLayout ? "Applying…" : "All workspaces")) : "") : "Web search"
            color: P.deskLilac
            font.family: root.fontName
            font.pixelSize: 14
            textFormat: Text.PlainText
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.contextApp) {
                        root.contextApp = null;
                        root.filter();
                    } else
                        root.openMode("launcher");
                }
            }
        }
        ListView {
            id: list
            anchors.fill: parent
            anchors.margins: 10
            anchors.topMargin: 110
            anchors.bottomMargin: 46
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.results.length
            currentIndex: -1
            cacheBuffer: 56
            reuseItems: true
            delegate: Item {
                id: cell
                required property int index
                readonly property var entry: root.results[index]
                readonly property bool chosen: index === root.selected
                width: list.width
                height: 56
                Rectangle {
                    y: 2
                    width: parent.width
                    height: 52
                    radius: 13
                    color: cell.chosen ? P.nightSelection : mouse.containsMouse ? P.nightHover : "transparent"
                    Rectangle {
                        x: 0
                        y: 15
                        height: 22
                        width: 3
                        radius: 2
                        color: P.deskLilac
                        visible: cell.chosen
                    }
                }
                Image {
                    id: icon
                    x: 15
                    y: 12
                    width: 32
                    height: 32
                    sourceSize: Qt.size(32, 32)
                    fillMode: Image.PreserveAspectFit
                    readonly property string key: cell.entry?.icon ?? ""
                    source: !key ? "" : key.startsWith("/") ? "file://" + key : Quickshell.iconPath(key, "application-x-executable")
                }
                Text {
                    visible: icon.status !== Image.Ready
                    x: 15
                    width: 32
                    height: 56
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: cell.entry?.glyph ?? ""
                    font.family: root.mono
                    font.pixelSize: 23
                    color: cell.entry?.copy ? P.deskMint : P.deskLilac
                }
                Text {
                    x: 62
                    width: parent.width - 201
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.family: root.mono
                    font.pixelSize: 15
                    color: cell.chosen ? P.deskText : P.nightText
                    text: cell.entry?.label ?? ""
                    verticalAlignment: Text.AlignVCenter
                    height: cell.entry?.layout ? 38 : 56
                }
                Txt {
                    x: 62; y: 29; height: 19; width: parent.width - 201
                    visible: !!cell.entry?.layout
                    text: cell.entry?.hint ?? ""
                    font.pixelSize: 12
                    color: P.deskMuted
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    height: 56
                    verticalAlignment: Text.AlignVCenter
                    readonly property bool active: !!cell.entry?.layout && cell.entry.layout === root.activeLayout
                    text: active ? "Active    ·    Ctrl  " + (cell.index + 1) : root.effective === "All" || root.webMode ? (cell.entry?.group ?? "") : cell.index < 9 ? "Ctrl  " + (cell.index + 1) : ""
                    font.family: root.fontName
                    font.pixelSize: 12
                    color: active ? P.deskMint : cell.chosen ? P.deskText : P.nightDim
                }
                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: e => {
                        if (e.button === Qt.RightButton)
                            root.more(cell.entry);
                        else
                            root.choose(cell.index);
                    }
                }
            }
        }
        Text {
            anchors.centerIn: parent
            visible: root.results.length === 0
            text: root.webMode ? "Type a search query" : "No matches"
            color: P.deskMuted
            font.family: root.mono
            font.pixelSize: 15
        }
        Rectangle {
            x: 20
            y: parent.height - 40
            height: 1
            width: parent.width - 40
            color: Qt.alpha(P.deskCard, .11)
        }
        Row {
            x: 22
            y: parent.height - 40
            height: 40
            spacing: 16
            Repeater {
                model: root.contextApp ? ["Esc   Back"] : root.webMode ? ["?   Web search"] : ["↑ ↓   Select", "Tab   Section", "Alt ↑   History", (root.current?.app || root.current?.layoutMenu) ? "Ctrl K   Actions" : "?   Web"]
                delegate: Text {
                    required property string modelData
                    height: 40
                    verticalAlignment: Text.AlignVCenter
                    text: modelData
                    font.family: root.fontName
                    font.pixelSize: 12
                    color: P.deskMuted
                }
            }
        }
        Text {
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            anchors.rightMargin: 22
            height: 40
            verticalAlignment: Text.AlignVCenter
            visible: !!root.current
            text: root.verb + "   ↵"
            font.family: root.fontName
            font.pixelSize: 13
            font.weight: Font.DemiBold
            color: P.deskLilac
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.choose(root.selected)
            }
        }
    }
}
