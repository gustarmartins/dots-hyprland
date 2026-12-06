pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

PanelWindow {
    id: panel
    required property var placement
    readonly property bool vertical: placement.vertical
    readonly property string edge: placement.edge
    readonly property int gap: placement.gap
    readonly property int size: placement.thickness
    readonly property int lane: size + gap * 2
    readonly property int cell: size - 6
    readonly property int length: Math.min(Math.max(0, span - 2 * gap), cell * 3 + apps.naturalLength + 14)
    readonly property int along: placement.alignment === "start" ? gap : placement.alignment === "end"
        ? Math.max(0, span - length - gap) : Math.round((span - length) / 2)
    readonly property int span: vertical ? height : width
    readonly property bool reveal: placement.forceVisible || placement.emptyWorkspace || apps.previewOpen
        || (placement.canHover && hover.hovered)
    readonly property int trigger: Math.max(1, Math.min(size, Config.options.dock.hoverRegionHeight))
    readonly property int insideEdge: edge === "top" ? Edges.Bottom : edge === "bottom" ? Edges.Top
        : edge === "left" ? Edges.Right : Edges.Left
    readonly property int motionMs: WorkspaceMotion.duration
    property bool entered: false
    Component.onCompleted: Qt.callLater(() => entered = true)
    property real progress: entered && reveal ? 1 : 0
    Behavior on progress {
        NumberAnimation {
            duration: panel.reveal ? panel.motionMs : Math.round(panel.motionMs * 0.78)
            easing.type: panel.reveal ? WorkspaceMotion.enterCurve : WorkspaceMotion.exitCurve
            easing.overshoot: WorkspaceMotion.springOvershoot
        }
    }

    screen: placement.modelData
    anchors.top: vertical || edge === "top"
    anchors.bottom: vertical || edge === "bottom"
    anchors.left: !vertical || edge === "left"
    anchors.right: !vertical || edge === "right"
    margins.top: anchors.top && placement.barEdge === "top" ? placement.barDepth : 0
    margins.bottom: anchors.bottom && placement.barEdge === "bottom" ? placement.barDepth : 0
    margins.left: anchors.left && placement.barEdge === "left" ? placement.barDepth : 0
    margins.right: anchors.right && placement.barEdge === "right" ? placement.barDepth : 0
    implicitWidth: vertical ? lane : 1
    implicitHeight: vertical ? 1 : lane
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell:dock"
    WlrLayershell.layer: placement.fullscreen ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    color: "transparent"
    mask: Region { item: hit }
    SurfaceRegion { id: blur; surface: glass }
    BackgroundEffect.blurRegion: reveal && glass.glassEnabled && !placement.fullscreen ? blur : null

    Item {
        id: hit
        readonly property int depth: panel.reveal ? panel.lane : panel.placement.canHover ? panel.trigger : 0
        x: !panel.vertical ? panel.along : panel.edge === "right" ? panel.width - depth : 0
        y: panel.vertical ? panel.along : panel.edge === "bottom" ? panel.height - depth : 0
        width: panel.vertical ? depth : panel.length
        height: panel.vertical ? panel.length : depth
    }
    HoverHandler {
        id: hover
        blocking: false
    }

    Rectangle {
        // A small grip marks the reveal target, including along a shared bar edge.
        readonly property int shortSide: Math.min(3, panel.trigger)
        x: panel.vertical ? (panel.edge === "right" ? panel.width - shortSide : 0) : panel.along + (panel.length - width) / 2
        y: !panel.vertical ? (panel.edge === "bottom" ? panel.height - shortSide : 0) : panel.along + (panel.length - height) / 2
        width: panel.vertical ? shortSide : Math.min(42, panel.length)
        height: panel.vertical ? Math.min(42, panel.length) : shortSide
        radius: shortSide
        color: Appearance.liquidGlass.barForegroundColor
        opacity: panel.placement.canHover && Config.options.dock.showHandle ? (1 - panel.progress) * 0.55 : 0
    }
    Item {
        id: shelf
        readonly property real travel: (panel.size + panel.gap) * (1 - Math.min(1.05, panel.progress))
        transform: Scale {
            origin.x: shelf.width / 2; origin.y: shelf.height / 2
            readonly property real stretch: 1 - (WorkspaceMotion.isLiquidGlass ? 0.20 : 0.06) * (1 - panel.progress)
            xScale: panel.vertical ? 1 : stretch
            yScale: panel.vertical ? stretch : 1
        }
        x: panel.vertical ? panel.gap + (panel.edge === "left" ? -travel : travel) : panel.along
        y: panel.vertical ? panel.along : panel.gap + (panel.edge === "top" ? -travel : travel)
        width: panel.vertical ? panel.size : panel.length
        height: panel.vertical ? panel.length : panel.size
        opacity: Math.min(1, panel.progress * 1.4)
        visible: opacity > 0

        GlassSurface {
            id: glass
            anchors.fill: parent
            baseColor: Appearance.liquidGlass.barGlassBaseColor
            surfaceOpacity: Appearance.liquidGlass.barBaseOpacity
            radius: Math.min(24, panel.size / 2)
        }
        DockButton {
            id: pin
            x: 3; y: 3
            size: panel.cell
            symbol: "keep"
            toggled: panel.placement.pinned
            label: toggled ? "Unpin dock on this display" : "Pin dock on this display"
            inward: panel.insideEdge
            onClicked: panel.placement.togglePin()
        }
        DockButton {
            id: timerButton
            x: panel.vertical ? 3 : pin.x + pin.width
            y: panel.vertical ? pin.y + pin.height : 3
            size: panel.cell
            symbol: "timer"
            toggled: panel.placement.temporary
            label: toggled ? "End temporary visibility" : "Show for one minute"
            inward: panel.insideEdge
            onClicked: panel.placement.peek(toggled ? 0 : 60)
        }
        DockApps {
            id: apps
            placement: panel.placement
            cell: panel.cell
            inward: panel.insideEdge
            x: panel.vertical ? 3 : timerButton.x + timerButton.width + 3
            y: panel.vertical ? timerButton.y + timerButton.height + 3 : 3
            width: panel.vertical ? cell : Math.max(0, overview.x - x - 3)
            height: panel.vertical ? Math.max(0, overview.y - y - 3) : cell
        }
        DockButton {
            id: overview
            objectName: "dock-overview"
            size: panel.cell
            x: panel.vertical ? 3 : parent.width - width - 3
            y: panel.vertical ? parent.height - height - 3 : 3
            inward: panel.insideEdge
            label: "Workspace overview"
            symbol: "apps"
            onClicked: GlobalStates.toggleOverviewFromDock(panel.screen)
        }
    }
}
