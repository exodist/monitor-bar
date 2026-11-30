import QtQuick
import QtQuick.Layouts

// Section heading with a rule under it, and an optional value on the right.
ColumnLayout {
    id: root
    property string title
    property string value
    spacing: 2
    Layout.fillWidth: true
    Layout.topMargin: 4

    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: root.title
            color: Config.cfg.colors.dim
            font.bold: true
            font.pixelSize: Config.cfg.fontSize - 1
        }
        Label {
            visible: root.value !== ""
            text: root.value
            color: Config.cfg.colors.dim
            font.pixelSize: Config.cfg.fontSize - 1
        }
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Config.cfg.colors.separator
    }
}
