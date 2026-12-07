import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

AbstractButton {
    id: ctxBtn
    property string iconName: ""
    property string labelText: ""
    property bool destructive: false
    Layout.fillWidth: true
    implicitHeight: 32
    hoverEnabled: true

    background: Rectangle {
        radius: 10
        color: ctxBtn.down
            ? Qt.alpha(ctxBtn.destructive ? Appearance.m3colors.m3error : Appearance.m3colors.m3primary, 0.24)
            : ctxBtn.hovered
                ? Qt.alpha(ctxBtn.destructive ? Appearance.m3colors.m3error : Appearance.m3colors.m3onSurface, 0.12)
                : "transparent"
    }
    contentItem: RowLayout {
        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
        spacing: 9
        MaterialSymbol {
            text: ctxBtn.iconName
            iconSize: 16
            color: ctxBtn.destructive ? Appearance.m3colors.m3error : Appearance.m3colors.m3onSurface
        }
        StyledText {
            Layout.fillWidth: true
            text: ctxBtn.labelText
            textFormat: Text.PlainText
            font.pixelSize: 12
            font.weight: Font.Medium
            elide: Text.ElideRight
            color: ctxBtn.destructive ? Appearance.m3colors.m3error : Appearance.m3colors.m3onSurface
        }
    }
}
