pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

Item { // Window
    id: root
    property var toplevel
    property var windowData
    property var monitorData
    property var scale
    property real scaleX: scale
    property real scaleY: scale
    property bool gridShown: true
    property bool restrictToWorkspace: true
    property real maxTileWidth: 10000
    property real maxTileHeight: 10000
    property bool dimmedByFilter: false
    property bool matchedByFilter: false

    property real widthRatio: {
        const widgetWidth = widgetMonitor && (widgetMonitor.transform & 1) ? widgetMonitor.height : (widgetMonitor?.width || 1920);
        const monitorWidth = monitorData && (monitorData.transform & 1) ? monitorData.height : (monitorData?.width || 1920);
        return (widgetWidth * (monitorData?.scale || 1)) / Math.max(1, monitorWidth * (widgetMonitor?.scale || 1));
    }
    property real heightRatio: {
        const widgetHeight = widgetMonitor && (widgetMonitor.transform & 1) ? widgetMonitor.width : (widgetMonitor?.height || 1080);
        const monitorHeight = monitorData && (monitorData.transform & 1) ? monitorData.width : (monitorData?.height || 1080);
        return (widgetHeight * (monitorData?.scale || 1)) / Math.max(1, monitorHeight * (widgetMonitor?.scale || 1));
    }
    property real rawLocalX: Math.max(((windowData?.at?.[0] ?? 0) - (monitorData?.x ?? 0) - (monitorData?.reserved?.[0] ?? 0)) * widthRatio * root.scaleX, 0)
    property real rawLocalY: Math.max(((windowData?.at?.[1] ?? 0) - (monitorData?.y ?? 0) - (monitorData?.reserved?.[1] ?? 0)) * heightRatio * root.scaleY, 0)
    property real initX: Math.min(rawLocalX, Math.max(0, maxTileWidth - 12)) + xOffset
    property real initY: Math.min(rawLocalY, Math.max(0, maxTileHeight - 12)) + yOffset
    property real xOffset: 0
    property real yOffset: 0
    property var widgetMonitor
    property int widgetMonitorId: widgetMonitor?.id ?? -1

    property real targetWindowWidth: {
        const raw = (windowData?.size?.[0] ?? 0) * root.scaleX * widthRatio;
        return Math.max(12, Math.min(raw, Math.max(12, maxTileWidth - Math.min(rawLocalX, maxTileWidth - 12))));
    }
    property real targetWindowHeight: {
        const raw = (windowData?.size?.[1] ?? 0) * root.scaleY * heightRatio;
        return Math.max(12, Math.min(raw, Math.max(12, maxTileHeight - Math.min(rawLocalY, maxTileHeight - 12))));
    }
    property bool hovered: false
    property bool pressed: false

    property bool centerIcons: Config.options.overview.centerIcons
    property real iconGapRatio: 0.06
    property real iconToWindowRatio: centerIcons ? 0.23 : 0.15
    property real xwaylandIndicatorToIconRatio: 0.35
    property real iconToWindowRatioCompact: 0.56
    readonly property string appClass: windowData?.class ?? ""
    readonly property string windowTitle: windowData?.title ?? appClass
    property string iconPath: Quickshell.iconPath(AppSearch.guessIcon(appClass), "image-missing")
    property bool compactMode: Appearance.font.pixelSize.smaller * 4 > targetWindowHeight || Appearance.font.pixelSize.smaller * 4 > targetWindowWidth
    readonly property bool showTitleChip: (Config.options.overview.showWindowTitles ?? true)
        && ((targetWindowWidth >= 148 && targetWindowHeight >= 86)
            || (root.hovered && targetWindowWidth >= 78 && targetWindowHeight >= 46))

    property bool indicateXWayland: windowData?.xwayland ?? false
    readonly property bool isFloating: Boolean(windowData?.floating)
    readonly property bool isPinned: Boolean(windowData?.pinned)
    readonly property bool isFullscreen: (windowData?.fullscreen ?? 0) > 0 || (windowData?.fullscreenClient ?? 0) > 0
    readonly property bool onOtherMonitor: windowData && widgetMonitorId >= 0 && windowData.monitor !== widgetMonitorId

    x: initX
    y: initY
    width: targetWindowWidth
    height: targetWindowHeight
    opacity: dimmedByFilter ? 0.22 : (onOtherMonitor ? 0.80 : 1.0)
    Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

    property real topLeftRadius
    property real topRightRadius
    property real bottomLeftRadius
    property real bottomRightRadius

    layer.enabled: true
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: root.width
            height: root.height
            topLeftRadius: root.topLeftRadius
            topRightRadius: root.topRightRadius
            bottomRightRadius: root.bottomRightRadius
            bottomLeftRadius: root.bottomLeftRadius
        }
    }

    Behavior on x {
        enabled: !root.pressed
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }
    Behavior on y {
        enabled: !root.pressed
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }
    Behavior on width {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }
    Behavior on height {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }

    ScreencopyView {
        id: windowPreview
        anchors.fill: parent
        captureSource: GlobalStates.overviewOpen && root.gridShown && root.visible ? root.toplevel : null
        // A workspace thumbnail needs one frame per opening. Full-size live copies
        // of every animated client contend with the compositor while navigating.
        live: false

        // Color overlay & crisp interactive border
        Rectangle {
            anchors.fill: parent
            topLeftRadius: root.topLeftRadius
            topRightRadius: root.topRightRadius
            bottomRightRadius: root.bottomRightRadius
            bottomLeftRadius: root.bottomLeftRadius
            color: root.pressed ? ColorUtils.transparentize(Appearance.colors.colLayer2Active, 0.45)
                : root.hovered ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.82)
                : root.matchedByFilter ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.88)
                : "transparent"
            border.color: root.matchedByFilter ? Appearance.m3colors.m3primary
                : root.hovered ? Qt.alpha(Appearance.m3colors.m3primary, 0.92)
                : Qt.alpha(Appearance.m3colors.m3outline, 0.45)
            border.width: (root.hovered || root.matchedByFilter) ? 2 : 1
            Behavior on color { ColorAnimation { duration: 130 } }
            Behavior on border.color { ColorAnimation { duration: 130 } }
        }

        // Compact status icons (floating / pinned / fullscreen) tucked top-right away from top-left workspace pill
        Row {
            visible: (root.isFloating || root.isPinned || root.isFullscreen) && root.targetWindowWidth >= 76 && root.targetWindowHeight >= 44
            anchors {
                top: parent.top
                right: parent.right
                topMargin: 5
                rightMargin: ((Config.options.overview.showQuickClose ?? true) && root.hovered) ? 28 : 5
            }
            spacing: 3
            Repeater {
                model: [
                    root.isPinned ? "keep" : "",
                    root.isFloating ? "picture_in_picture_alt" : "",
                    root.isFullscreen ? "fullscreen" : ""
                ].filter(s => s !== "")
                delegate: Rectangle {
                    required property string modelData
                    width: 18; height: 18; radius: 6
                    color: Qt.alpha(Appearance.m3colors.m3surfaceContainerLowest, 0.84)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.16)
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: modelData
                        iconSize: 12
                        color: Appearance.m3colors.m3primary
                    }
                }
            }
        }

        StyledImage {
            id: windowIcon
            property real baseSize: Math.min(root.targetWindowWidth, root.targetWindowHeight)
            anchors {
                top: root.centerIcons ? undefined : parent.top
                left: root.centerIcons ? undefined : parent.left
                centerIn: root.centerIcons ? parent : undefined
                verticalCenterOffset: (root.centerIcons && root.showTitleChip) ? -8 : 0
                margins: baseSize * root.iconGapRatio
            }
            property real iconSize: Math.max(14, Math.min(54,
                baseSize * (root.compactMode ? root.iconToWindowRatioCompact : root.iconToWindowRatio)))
            mipmap: true
            Layout.alignment: Qt.AlignHCenter
            source: root.iconPath
            width: iconSize
            height: iconSize

            Behavior on width {
                animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
            }
            Behavior on height {
                animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
            }
        }

        // Sleek bottom window title strip on readable-sized thumbnails
        Rectangle {
            visible: root.showTitleChip && root.windowTitle.length > 0
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                leftMargin: 4
                rightMargin: 4
                bottomMargin: 4
            }
            height: 20
            radius: 7
            color: Qt.alpha(Appearance.m3colors.m3surfaceContainerLowest, root.hovered ? 0.94 : 0.80)
            border.width: 1
            border.color: root.hovered ? Qt.alpha(Appearance.m3colors.m3primary, 0.55) : Qt.rgba(1, 1, 1, 0.12)

            StyledText {
                anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                verticalAlignment: Text.AlignVCenter
                text: root.windowTitle
                textFormat: Text.PlainText
                font.pixelSize: 10
                font.weight: root.hovered ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
                color: Appearance.m3colors.m3onSurface
            }
        }
    }
}
