import QtQuick
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.widgets

AbstractButton {
    id: pillBtn
    property string iconName: ""
    property string labelText: ""
    property bool active: false
    property bool compact: false
    property string tipText: ""

    implicitHeight: compact ? 26 : 30
    implicitWidth: Math.max(compact ? 26 : 30, pillRow.implicitWidth + (labelText ? 18 : 10))
    hoverEnabled: true

    background: Rectangle {
        radius: pillBtn.height / 2
        color: pillBtn.active
            ? Appearance.m3colors.m3primaryContainer
            : pillBtn.down
                ? Qt.alpha(Appearance.m3colors.m3onSurface, 0.18)
                : pillBtn.hovered
                    ? Qt.alpha(Appearance.m3colors.m3onSurface, 0.12)
                    : Appearance.liquidGlass.panelChipColor
        border.width: 1
        border.color: pillBtn.active
            ? Qt.alpha(Appearance.m3colors.m3primary, 0.72)
            : Appearance.liquidGlass.panelChipBorderColor
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    contentItem: Row {
        id: pillRow
        anchors.centerIn: parent
        spacing: 5
        MaterialSymbol {
            visible: pillBtn.iconName.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: pillBtn.iconName
            iconSize: pillBtn.compact ? 14 : 16
            fill: pillBtn.active ? 1 : 0
            color: pillBtn.active ? Appearance.m3colors.m3onPrimaryContainer : Appearance.m3colors.m3onSurface
        }
        StyledText {
            visible: pillBtn.labelText.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: pillBtn.labelText
            textFormat: Text.PlainText
            font.pixelSize: pillBtn.compact ? 11 : 12
            font.weight: pillBtn.active ? Font.DemiBold : Font.Medium
            color: pillBtn.active ? Appearance.m3colors.m3onPrimaryContainer : Appearance.m3colors.m3onSurface
        }
    }

    StyledToolTip {
        extraVisibleCondition: false
        alternativeVisibleCondition: pillBtn.hovered && pillBtn.tipText.length > 0
        text: pillBtn.tipText
    }
}
