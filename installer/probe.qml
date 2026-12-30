import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Wayland

ShellRoot {
    Component.onCompleted: Qt.callLater(Qt.quit)
}
