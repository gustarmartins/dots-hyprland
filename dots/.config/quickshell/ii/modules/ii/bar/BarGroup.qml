import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

Item {
    id: root
    property bool vertical: false
    property real padding: 5
    readonly property bool standalonePill: !Config.options.bar.showBackground
    readonly property bool framelessGlass: standalonePill && !!Config.options?.bar.borderless && Appearance.liquidGlass.enabled
    readonly property bool showSurface: !Config.options?.bar.borderless || framelessGlass
    readonly property Item glassSurface: showSurface ? background : null
    readonly property real endPadding: (!vertical && Appearance.liquidGlass.enabled && showSurface) ? (padding + 4) : padding
    readonly property bool legibilityShadow: GraphicsInfo.api !== GraphicsInfo.Software
        && Appearance.liquidGlass.enabled
        && Appearance.liquidGlass.adaptiveContrast

    implicitWidth: vertical ? Appearance.sizes.baseVerticalBarWidth : (gridLayout.implicitWidth + endPadding * 2)
    implicitHeight: vertical ? (gridLayout.implicitHeight + padding * 2) : Appearance.sizes.baseBarHeight
    default property alias items: gridLayout.children

    Loader {
        active: root.showSurface && root.standalonePill && Config.options.bar.floatStyleShadow
        anchors.fill: background
        sourceComponent: StyledRectangularShadow {
            anchors.fill: undefined
            target: background
            radius: background.radius
            color: Appearance.liquidGlass.enabled ? Qt.rgba(0, 0, 0, 0.22) : Appearance.colors.colShadow
            blur: Appearance.liquidGlass.enabled ? 1.1 * Appearance.sizes.elevationMargin : 0.9 * Appearance.sizes.elevationMargin
            spread: Appearance.liquidGlass.enabled ? 0 : 1
            offset: Appearance.liquidGlass.enabled ? Qt.vector2d(0.0, 2.0) : Qt.vector2d(0.0, 1.0)
        }
    }

    GlassSurface {
        id: background
        visible: root.showSurface
        anchors {
            fill: parent
            topMargin: root.vertical ? 0 : 3
            bottomMargin: root.vertical ? 0 : 3
            leftMargin: root.vertical ? 3 : 0
            rightMargin: root.vertical ? 3 : 0
        }
        standalone: root.standalonePill
        liquid: Appearance.liquidGlass.enabled
        intensityScale: root.framelessGlass ? 0.92 : (root.standalonePill ? 1.0 : 0.45)
        baseColor: root.standalonePill
            ? Appearance.liquidGlass.barGlassBaseColor
            : Appearance.m3colors.m3surfaceContainerLow
        surfaceOpacity: root.framelessGlass
            ? Appearance.liquidGlass.barFramelessOpacity
            : (root.standalonePill
                ? Appearance.liquidGlass.barBaseOpacity
                : Appearance.liquidGlass.barInnerPillOpacity)
        radius: Appearance.liquidGlass.enabled
            ? Math.max(Appearance.rounding.small, Math.round(Math.min(width, height) / 2))
            : Appearance.rounding.small
        bevelWidth: root.vertical ? 10 : 12
    }

    GridLayout {
        id: gridLayout
        columns: root.vertical ? 1 : -1
        anchors {
            verticalCenter: root.vertical ? undefined : parent.verticalCenter
            horizontalCenter: root.vertical ? parent.horizontalCenter : undefined
            left: root.vertical ? undefined : parent.left
            right: root.vertical ? undefined : parent.right
            top: root.vertical ? parent.top : undefined
            bottom: root.vertical ? parent.bottom : undefined
            leftMargin: root.vertical ? root.padding : root.endPadding
            rightMargin: root.vertical ? root.padding : root.endPadding
            topMargin: root.padding
            bottomMargin: root.padding
        }
        columnSpacing: 4
        rowSpacing: 12
        layer.enabled: root.legibilityShadow
        layer.effect: MultiEffect {
            autoPaddingEnabled: true
            shadowEnabled: true
            shadowBlur: 0.42
            shadowVerticalOffset: 1
            shadowHorizontalOffset: 0
            shadowOpacity: Appearance.liquidGlass.adaptiveShadowOpacity
            shadowColor: Appearance.liquidGlass.adaptiveShadowColor
        }
    }
}
