import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

RippleButton {
    id: root
    required property int size
    required property int inward
    required property string label
    property string symbol: ""
    property bool showLabel: true
    implicitWidth: size
    implicitHeight: size
    padding: 0
    hoverEnabled: true
    Accessible.name: label
    buttonRadius: Math.min(Appearance.rounding.normal, size / 2)
    colBackgroundHover: Qt.alpha(Appearance.liquidGlass.barForegroundColor, 0.12)
    scale: WorkspaceMotion.isDisabled ? 1 : down ? 0.92 : (hovered && !WorkspaceMotion.isFastStyle ? 1.04 : 1)
    Behavior on scale {
        NumberAnimation {
            duration: WorkspaceMotion.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
        }
    }
    contentItem: MaterialSymbol {
        text: root.symbol
        iconSize: Math.max(16, root.size * 0.48)
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        color: root.toggled ? Appearance.m3colors.m3onPrimary : Appearance.liquidGlass.barForegroundColor
    }
    PopupToolTip {
        text: root.label
        extraVisibleCondition: root.showLabel
        anchorEdges: root.inward
    }
}
