import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import Qt.labs.synchronizer
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: overviewScope
    property bool dontAutoCancelSearch: false

    PanelWindow {
        id: panelWindow
        property string searchingText: ""
        readonly property HyprlandMonitor monitor: Hyprland.monitorFor(panelWindow.screen)
        property bool monitorIsFocused: (Hyprland.focusedMonitor?.id == monitor?.id)
        screen: GlobalStates.overviewScreen
        visible: GlobalStates.overviewOpen

        // Ephemeral session position when rememberPosition is disabled, plus live drag delta.
        property real sessionOffsetX: 0
        property real sessionOffsetY: 0
        property real liveDragDeltaX: 0
        property real liveDragDeltaY: 0
        property bool draggingOverview: false
        property bool recenteringOverview: false
        Timer {
            id: recenterAnimTimer
            interval: 260
            onTriggered: panelWindow.recenteringOverview = false
        }

        readonly property bool draggableEnabled: Config.options.overview.draggable !== false
        readonly property bool rememberPos: Config.options.overview.rememberPosition !== false
        readonly property real storedOffsetX: draggableEnabled
            ? (rememberPos ? (Config.options.overview.offsetX || 0) : sessionOffsetX)
            : 0
        readonly property real storedOffsetY: draggableEnabled
            ? (rememberPos ? (Config.options.overview.offsetY || 0) : sessionOffsetY)
            : 0
        readonly property bool isOffsetFromCenter: Math.abs(storedOffsetX + liveDragDeltaX) > 2 || Math.abs(storedOffsetY + liveDragDeltaY) > 2

        function clampedOverviewX(rawOffsetX) {
            const margin = 12;
            const w = overviewMorphContainer.implicitWidth || 400;
            const centered = Math.round((panelWindow.width - w) / 2);
            const target = centered + rawOffsetX;
            const maxX = Math.max(margin, panelWindow.width - w - margin);
            return Math.round(Math.max(margin, Math.min(maxX, target)));
        }
        function clampedOverviewY(rawOffsetY) {
            const margin = 12;
            const h = overviewLoader.implicitHeight || 260;
            const defaultTop = Math.round(searchWidget.y + searchWidget.implicitHeight + 12);
            const target = defaultTop + rawOffsetY;
            const maxY = Math.max(margin, panelWindow.height - h - margin);
            return Math.round(Math.max(margin, Math.min(maxY, target)));
        }
        function commitDragOffset(dx, dy) {
            const w = overviewMorphContainer.implicitWidth || 400;
            const centered = Math.round((panelWindow.width - w) / 2);
            const defaultTop = Math.round(searchWidget.y + searchWidget.implicitHeight + 12);
            const finalX = clampedOverviewX(storedOffsetX + dx) - centered;
            const finalY = clampedOverviewY(storedOffsetY + dy) - defaultTop;
            // Gentle magnetic snap back to exact center when released within 16px of origin.
            const snappedX = Math.abs(finalX) < 16 && Math.abs(finalY) < 16 ? 0 : finalX;
            const snappedY = Math.abs(finalX) < 16 && Math.abs(finalY) < 16 ? 0 : finalY;
            liveDragDeltaX = 0;
            liveDragDeltaY = 0;
            draggingOverview = false;
            if (rememberPos) {
                Config.options.overview.offsetX = snappedX;
                Config.options.overview.offsetY = snappedY;
            } else {
                sessionOffsetX = snappedX;
                sessionOffsetY = snappedY;
            }
        }
        function resetOverviewPosition() {
            recenteringOverview = true;
            recenterAnimTimer.restart();
            liveDragDeltaX = 0;
            liveDragDeltaY = 0;
            draggingOverview = false;
            sessionOffsetX = 0;
            sessionOffsetY = 0;
            Config.options.overview.offsetX = 0;
            Config.options.overview.offsetY = 0;
        }

        WlrLayershell.namespace: "quickshell:overview"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: GlobalStates.overviewOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"

        mask: Region {
            item: GlobalStates.overviewOpen ? rootLayer : null
        }

        Region {
            id: overviewBlurRegions
            SurfaceRegion {
                surface: GlobalStates.overviewOpen ? searchWidget.glassSurface : null
            }
            Region {
                readonly property Item s: GlobalStates.overviewOpen && panelWindow.searchingText === ""
                    ? (overviewLoader.item?.glassSurface ?? null)
                    : null
                x: s ? Math.round(overviewMorphContainer.x + overviewLoader.x + s.x) : 0
                y: s ? Math.round(overviewMorphContainer.y + overviewLoader.y + s.y) : 0
                width: s ? Math.round(s.width) : 0
                height: s ? Math.round(s.height) : 0
                radius: Math.round(s?.radius ?? 0)
            }
        }
        BackgroundEffect.blurRegion: GlobalStates.overviewOpen && Config.options.appearance.transparency.enable
            && DesktopEffects.settings.blur !== false
            ? overviewBlurRegions : null

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        Connections {
            target: GlobalStates
            function onOverviewOpenChanged() {
                if (!GlobalStates.overviewOpen) {
                    searchWidget.disableExpandAnimation();
                    overviewScope.dontAutoCancelSearch = false;
                    panelWindow.liveDragDeltaX = 0;
                    panelWindow.liveDragDeltaY = 0;
                    panelWindow.draggingOverview = false;
                    if (!panelWindow.rememberPos) {
                        panelWindow.sessionOffsetX = 0;
                        panelWindow.sessionOffsetY = 0;
                    }
                    GlobalFocusGrab.removeDismissable(panelWindow);
                } else {
                    if (!overviewScope.dontAutoCancelSearch) {
                        searchWidget.cancelSearch();
                    }
                    GlobalFocusGrab.addDismissable(panelWindow);
                }
            }
        }

        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                GlobalStates.overviewOpen = false;
            }
        }
        implicitWidth: Math.max(searchWidget.implicitWidth, overviewMorphContainer.implicitWidth)
        implicitHeight: searchWidget.implicitHeight + 28 + overviewMorphContainer.implicitHeight

        function setSearchingText(text) {
            searchWidget.setSearchingText(text);
            searchWidget.focusFirstItem();
        }

        Item {
            id: rootLayer
            anchors.fill: parent
            visible: GlobalStates.overviewOpen

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    if (overviewLoader.item?.handleEscape && overviewLoader.item.handleEscape()) {
                        event.accepted = true;
                        return;
                    }
                    GlobalStates.overviewOpen = false;
                    event.accepted = true;
                }
            }

            // Soft ambient backdrop scrim: calms bright white apps behind Liquid Glass so cards & text pop.
            Rectangle {
                id: backdropScrim
                anchors.fill: parent
                readonly property real targetDim: Math.max(0, Math.min(0.75, Config.options.overview.backdropDim ?? 0.28))
                readonly property real effectiveDim: Appearance.m3colors.darkmode ? targetDim : (targetDim * 0.72)
                color: Qt.rgba(0.03, 0.035, 0.055, effectiveDim)
                opacity: GlobalStates.overviewOpen && targetDim > 0.001 ? 1.0 : 0.0
                Behavior on opacity {
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: GlobalStates.overviewOpen = false
                }
            }

            Item {
                id: overviewMorphContainer
                z: 10

                readonly property bool gridShown: GlobalStates.overviewOpen && panelWindow.searchingText === ""
                property real morph: gridShown ? 1.0 : 0.0

                Behavior on morph {
                    enabled: WorkspaceMotion.duration > 0 && GlobalStates.overviewOpen
                    NumberAnimation {
                        duration: overviewMorphContainer.gridShown
                            ? WorkspaceMotion.duration
                            : Math.round(WorkspaceMotion.duration * 0.78)
                        easing.type: overviewMorphContainer.gridShown
                            ? WorkspaceMotion.enterCurve
                            : WorkspaceMotion.exitCurve
                        easing.overshoot: WorkspaceMotion.springOvershoot
                    }
                }

                x: panelWindow.clampedOverviewX(panelWindow.storedOffsetX + panelWindow.liveDragDeltaX)
                y: panelWindow.clampedOverviewY(panelWindow.storedOffsetY + panelWindow.liveDragDeltaY)

                Behavior on x {
                    enabled: panelWindow.recenteringOverview && !panelWindow.draggingOverview && GlobalStates.overviewOpen
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }
                Behavior on y {
                    enabled: panelWindow.recenteringOverview && !panelWindow.draggingOverview && GlobalStates.overviewOpen
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }

                // Target width ratio so Liquid Glass funnels cleanly into the search pill width.
                readonly property real funnelXRatio: Math.max(0.32, Math.min(0.68,
                    (searchWidget.implicitWidth || 480) / Math.max(1, overviewLoader.implicitWidth || 1200)))
                readonly property real minScaleX: WorkspaceMotion.isLiquidGlass ? funnelXRatio : (WorkspaceMotion.isFastStyle ? 0.94 : 0.88)
                readonly property real minScaleY: WorkspaceMotion.isLiquidGlass ? 0.16 : (WorkspaceMotion.isFastStyle ? 0.82 : 0.65)
                readonly property real tuckOffsetY: WorkspaceMotion.isLiquidGlass ? -28 : (WorkspaceMotion.isFastStyle ? -10 : -18)

                visible: morph > 0.01
                implicitWidth: overviewLoader.implicitWidth
                implicitHeight: Math.max(0, overviewLoader.implicitHeight * Math.min(1.0, Math.max(0.0, morph)))
                width: implicitWidth
                height: implicitHeight
                opacity: Math.max(0.0, Math.min(1.0, WorkspaceMotion.isLiquidGlass ? Math.pow(Math.max(0.0, morph), 1.35) : morph))

                transform: [
                    Scale {
                        origin.x: overviewMorphContainer.width / 2
                        origin.y: 0
                        xScale: overviewMorphContainer.minScaleX + (1.0 - overviewMorphContainer.minScaleX) * Math.min(1.05, Math.max(0.0, overviewMorphContainer.morph))
                        yScale: overviewMorphContainer.minScaleY + (1.0 - overviewMorphContainer.minScaleY) * Math.min(1.05, Math.max(0.0, overviewMorphContainer.morph))
                    },
                    Translate {
                        y: (1.0 - Math.min(1.0, Math.max(0.0, overviewMorphContainer.morph))) * overviewMorphContainer.tuckOffsetY
                    }
                ]

                OverviewContentLoader {
                    id: overviewLoader
                    anchors.horizontalCenter: parent.horizontalCenter
                    shown: GlobalStates.overviewOpen
                    featureEnabled: Config?.options.overview.enable ?? true
                    sourceComponent: OverviewWidget {
                        screen: panelWindow.screen
                        gridShown: overviewMorphContainer.gridShown
                        panelDraggedFromCenter: panelWindow.isOffsetFromCenter
                        onPanelDragStarted: {
                            panelWindow.draggingOverview = true;
                            panelWindow.liveDragDeltaX = 0;
                            panelWindow.liveDragDeltaY = 0;
                        }
                        onPanelDragMoved: (dx, dy) => {
                            panelWindow.liveDragDeltaX = dx;
                            panelWindow.liveDragDeltaY = dy;
                        }
                        onPanelDragFinished: (dx, dy) => {
                            panelWindow.commitDragOffset(dx, dy);
                        }
                        onRecenterRequested: panelWindow.resetOverviewPosition()
                    }
                }
            }

            SearchWidget {
                id: searchWidget
                z: 20
                anchors {
                    horizontalCenter: parent.horizontalCenter
                    top: parent.top
                    topMargin: 16
                }
                Synchronizer on searchingText {
                    property alias source: panelWindow.searchingText
                }
            }
        }
    }

    function toggleClipboard() {
        if (GlobalStates.overviewOpen && overviewScope.dontAutoCancelSearch) {
            GlobalStates.overviewOpen = false;
            return;
        }
        Cliphist.refresh();
        overviewScope.dontAutoCancelSearch = true;
        panelWindow.setSearchingText(Config.options.search.prefix.clipboard);
        GlobalStates.overviewOpen = true;
    }

    function toggleEmojis() {
        if (GlobalStates.overviewOpen && overviewScope.dontAutoCancelSearch) {
            GlobalStates.overviewOpen = false;
            return;
        }
        overviewScope.dontAutoCancelSearch = true;
        panelWindow.setSearchingText(Config.options.search.prefix.emojis);
        GlobalStates.overviewOpen = true;
    }

    IpcHandler {
        target: "search"

        function toggle() {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
        function workspacesToggle() {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
        function close() {
            GlobalStates.overviewOpen = false;
        }
        function open() {
            GlobalStates.overviewOpen = true;
        }
        function toggleReleaseInterrupt() {
            GlobalStates.superReleaseMightTrigger = false;
        }
        function clipboardToggle() {
            overviewScope.toggleClipboard();
        }
        function resetOverviewPosition() {
            panelWindow.resetOverviewPosition();
        }
    }

    GlobalShortcut {
        name: "launcherTap"
        description: "Toggle the overview on a clean Super tap"
        onReleased: GlobalStates.overviewOpen = !GlobalStates.overviewOpen
    }
    GlobalShortcut {
        name: "searchToggle"
        description: "Toggles search on press"

        onPressed: {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesOpen"
        description: "Opens overview on press"

        onPressed: {
            GlobalStates.overviewOpen = true;
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesClose"
        description: "Closes overview on press"

        onPressed: {
            GlobalStates.overviewOpen = false;
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesToggle"
        description: "Toggles overview on press"

        onPressed: {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "searchToggleRelease"
        description: "Toggles search on release"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = true;
        }

        onReleased: {
            if (!GlobalStates.superReleaseMightTrigger) {
                GlobalStates.superReleaseMightTrigger = true;
                return;
            }
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "searchToggleReleaseInterrupt"
        description: "Interrupts possibility of search being toggled on release. " + "This is necessary because GlobalShortcut.onReleased in quickshell triggers whether or not you press something else while holding the key. " + "To make sure this works consistently, use binditn = MODKEYS, catchall in an automatically triggered submap that includes everything."

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
        }
    }
    GlobalShortcut {
        name: "overviewClipboardToggle"
        description: "Toggle clipboard query on overview widget"

        onPressed: {
            overviewScope.toggleClipboard();
        }
    }

    GlobalShortcut {
        name: "overviewEmojiToggle"
        description: "Toggle emoji query on overview widget"

        onPressed: {
            overviewScope.toggleEmojis();
        }
    }
}
