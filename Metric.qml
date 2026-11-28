import QtQuick
import QtQuick.Layouts

// Label + value on one line, optional graph below.
ColumnLayout {
    id: root

    property string label
    property string value
    property color color: Config.cfg.colors.text
    property var values: null
    property real max: 100
    property real minScale: 1
    property var colorFor: null

    spacing: 1
    Layout.fillWidth: true

    RowLayout {
        Layout.fillWidth: true
        Label {
            text: root.label
            color: Config.cfg.colors.dim
            Layout.fillWidth: true
            elide: Text.ElideRight
        }
        Label {
            text: root.value
            color: root.color
        }
    }

    Graph {
        visible: root.values !== null
        Layout.fillWidth: true
        Layout.preferredHeight: implicitHeight
        values: root.values || []
        max: root.max
        minScale: root.minScale
        color: root.color
        colorFor: root.colorFor
    }
}
