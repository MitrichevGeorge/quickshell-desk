import "Palette.js" as P
import QtQuick
import QtQuick.Controls.Basic

TextField {
    id: field
    property string glyph: "󰍉"
    property bool secret: false
    property bool reveal: false
    onLengthChanged: if (!length) reveal = false
    onVisibleChanged: if (!visible) reveal = false
    color: "#edf0ff"
    placeholderTextColor: "#a5abc6"
    font.family: "Noto Sans"
    font.pixelSize: 13
    selectionColor: "#7863b7"
    selectedTextColor: "#ffffff"
    selectByMouse: true
    leftPadding: 39
    rightPadding: 40
    height: 38
    echoMode: secret && !reveal ? TextInput.Password : TextInput.Normal
    inputMethodHints: secret ? Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase : Qt.ImhNoPredictiveText
    background: Rectangle {
        radius: 12
        color: field.activeFocus ? "#33334c" : "#17b4c6ff"
        Glyph {
            width: 38
            height: parent.height
            color: field.activeFocus ? P.deskLilac : "#a8b1ce"
            text: field.glyph
        }
    }
    // Keep the action above the editor so clicks do not move its caret.
    Btn {
        anchors.right: parent.right
        anchors.rightMargin: 2
        anchors.verticalCenter: parent.verticalCenter
        width: 36
        height: 34
        flatStyle: true
        focusPolicy: field.secret ? Qt.TabFocus : Qt.NoFocus
        visible: field.length > 0
        glyph: field.secret ? (field.reveal ? "󰈉" : "󰈈") : "󰅖"
        hint: field.secret ? (field.reveal ? "Hide password" : "Show password") : "Clear"
        onClicked: {
            if (field.secret)
                field.reveal = !field.reveal;
            else
                field.clear();
            field.forceActiveFocus();
        }
    }
}
