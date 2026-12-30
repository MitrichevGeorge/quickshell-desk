pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: store
    readonly property var presets: [
        preset("Aurora", ["#683392","#38367e","#006660"], ["#c9afff","#90adff","#75dfd4"]),
        preset("Rose", ["#992151","#74244e","#4d245c"], ["#ffadc2","#ed78a0","#af71bd"]),
        preset("Ocean", ["#2346a1","#173e7e","#005873"], ["#91e2ff","#54abec","#616bcc"]),
        preset("Forest", ["#105755","#16424b","#294d2c"], ["#95e6bd","#54b8a0","#387575"]),
        preset("Ink", ["#10121b","#10121b","#10121b"], ["#d3d5e6","#8589a5","#383b56"])
    ]
    property var saved: []
    property var draft: null
    readonly property var choices: presets.concat(saved, draft ? [draft] : [])
    property int selected: 0
    property int shape: 0
    property int size: 1
    property bool transparent: false
    readonly property var current: choices[selected] || presets[0]
    readonly property string path: Quickshell.stateDir + "/qr-style.json"
    property bool initialized: false
    property bool writeError: false
    property bool invalidFile: false

    function preset(name, inks, swatches) {
        return {name, inks, swatches, angle: 45, paper: "#faf9ff"};
    }
    function cleanName(value) {
        return typeof value === "string" ? value.trim().replace(/\s+/g, " ").slice(0,32) : "";
    }
    function match(name) {
        const key = cleanName(name).toLowerCase();
        if (key === "custom") return -2;
        return choices.findIndex(t => t.name.toLowerCase() === key);
    }
    function named(theme, name) {
        return {name, inks: theme.inks.slice(), angle: theme.angle, paper: theme.paper};
    }
    function valid(t) {
        return t && Array.isArray(t.inks) && t.inks.length === 3 &&
            t.inks.concat([t.paper]).every(c => typeof c === "string" && /^#[a-f0-9]{6}$/i.test(c)) &&
            Number.isInteger(t.angle) && t.angle >= 0 && t.angle < 360;
    }
    function edit(values, angle, paper) {
        const next = {name: "Custom", inks: values, angle, paper};
        if (!valid(next)) return;
        draft = next;
        selected = choices.length - 1;
    }
    function saveAs(name, original) {
        const label = cleanName(name);
        const found = match(label);
        if (!label || (found !== -1 && (found !== original || found < presets.length))) return false;
        const updated = saved.slice();
        const index = found === -1 ? updated.length : found - presets.length;
        updated[index] = named(current, label);
        saved = updated;
        selected = presets.length + index;
        draft = null;
        flush();
        return !writeError;
    }
    function remove(index) {
        if (index < presets.length || index >= presets.length + saved.length) return;
        selected = 0;
        saved = saved.filter((_, i) => i !== index - presets.length);
        draft = null;
        flush();
    }

    // Only visual settings and explicitly named palettes may enter the state file.
    readonly property FileView file: FileView {
        path: store.path
        blockLoading: true
        atomicWrites: true
        blockWrites: true
        printErrors: false
        onSaveFailed: store.writeError = true
        onSaved: store.writeError = false
    }
    readonly property Timer persist: Timer {
        interval: 260
        onTriggered: store.flush()
    }
    function schedule() {
        if (initialized) persist.restart();
    }
    function flush() {
        if (!initialized || invalidFile) return;
        persist.stop();
        file.setText(JSON.stringify({version: 1, active: current.name, shape, size, transparent,
            themes: saved, draft: current === draft ? draft : null}) + "\n");
    }
    function finish() { if (persist.running) flush(); }
    onSelectedChanged: schedule()
    onDraftChanged: schedule()
    onShapeChanged: schedule()
    onSizeChanged: schedule()
    onTransparentChanged: schedule()
    Component.onCompleted: {
        const raw = file.text();
        if (raw) {
            try {
                const state = JSON.parse(raw);
                if (state.version !== 1 || !Array.isArray(state.themes)) throw Error();
                const seen = presets.map(t => t.name.toLowerCase()).concat(["custom"]);
                const themes = [];
                for (const t of state.themes) {
                    const name = cleanName(t?.name);
                    if (!name || !valid(t) || seen.includes(name.toLowerCase())) throw Error();
                    themes.push(named(t, name));
                    seen.push(name.toLowerCase());
                }
                saved = themes;
                if (valid(state.draft)) draft = named(state.draft, "Custom");
                selected = Math.max(0, choices.findIndex(t => t.name === state.active));
                if ([0,1,2].includes(state.size)) size = state.size;
                if ([0,1,2].includes(state.shape)) shape = state.shape;
                transparent = state.transparent === true;
            } catch (_) {
                // Preserve unrecognized or damaged files instead of overwriting them.
                invalidFile = true;
            }
        }
        initialized = true;
    }
}
