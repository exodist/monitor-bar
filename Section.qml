import QtQuick
import QtQuick.Layouts

// Section heading with a rule under it.
ColumnLayout {
    property string title
    spacing: 2
    Layout.fillWidth: true
    Layout.topMargin: 4

    Label {
        text: parent.title
        color: Config.cfg.colors.dim
        font.bold: true
        font.pixelSize: Config.cfg.fontSize - 1
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Config.cfg.colors.separator
    }
}
