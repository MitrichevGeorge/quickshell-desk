import QtQuick
import Quickshell
import Quickshell.Io

// Estimate firmware-only backlights when the kernel exports no brightness value.
QtObject {
    id: kbd
    signal show(int level)
    property int step: 0
    property FileView cache: FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/desk-keyboard-step"
        printErrors: false
        blockLoading: true
        blockWrites: true
        atomicWrites: true
    }
    property FileView maximum: FileView {
        path: "/sys/class/leds/" + (Quickshell.env("DESK_KEYBOARD_LED") || "platform::kbd_backlight") + "/max_brightness"
        blockLoading: true
        printErrors: false
    }
    readonly property bool readable: maximum.text().trim() === "2"
    property FileView brightness: FileView {
        path: kbd.readable ? "/sys/class/leds/" + (Quickshell.env("DESK_KEYBOARD_LED") || "platform::kbd_backlight") + "/brightness" : ""
        blockLoading: true
        printErrors: false
    }
    // Firmware can publish the new level just after the key event.
    property Timer settle: Timer {
        interval: 65
        onTriggered: kbd.readLevel()
    }
    Component.onCompleted: {
        const value = cache.text().trim()
        if (/^[012]$/.test(value)) step = Number(value)
    }
    function readLevel() {
        brightness.reload()
        const value = brightness.text().trim()
        if (/^[012]$/.test(value)) sync(Number(value))
        else show(step)
    }
    function sync(n) {
        if (![0, 1, 2].includes(n)) return
        step = n
        cache.setText(String(n))
        show(step)
    }
    function pressed(direction) {
        let next = step
        if (direction === "toggle") next = (step + 1) % 3
        else if (direction === "up") next = Math.min(2, step + 1)
        else if (direction === "down") next = Math.max(0, step - 1)
        else if (direction !== "current") return
        if (readable) {
            step = next
            settle.restart()
        } else sync(next)
    }
}
