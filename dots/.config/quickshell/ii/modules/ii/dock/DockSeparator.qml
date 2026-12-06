import QtQuick
import qs.modules.common

Rectangle {
    required property bool vertical
    required property int cell
    anchors.centerIn: parent
    width: vertical ? Math.round(cell * 0.45) : 1
    height: vertical ? 1 : Math.round(cell * 0.45)
    color: Qt.alpha(Appearance.liquidGlass.barForegroundColor, 0.28)
}
