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

        WlrLayershell.namespace: "quickshell:overview"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: GlobalStates.overviewOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"

        mask: Region {
            item: GlobalStates.overviewOpen ? columnLayout : null
        }
        SurfaceRegion {
            id: overviewBlurRegion
            surface: GlobalStates.overviewOpen && panelWindow.searchingText === ""
                ? (overviewLoader.item?.glassSurface ?? null)
                : null
        }
        BackgroundEffect.blurRegion: GlobalStates.overviewOpen && Config.options.appearance.transparency.enable
            && DesktopEffects.settings.blur !== false
            && panelWindow.searchingText === "" && overviewLoader.item?.glassSurface ? overviewBlurRegion : null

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
        implicitWidth: columnLayout.implicitWidth
        implicitHeight: columnLayout.implicitHeight

        function setSearchingText(text) {
            searchWidget.setSearchingText(text);
            searchWidget.focusFirstItem();
        }

        Column {
            id: columnLayout
            visible: GlobalStates.overviewOpen
            anchors {
                horizontalCenter: parent.horizontalCenter
                top: parent.top
                topMargin: 16
            }
            spacing: 12

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    GlobalStates.overviewOpen = false;
                }
            }

            SearchWidget {
                id: searchWidget
                anchors.horizontalCenter: parent.horizontalCenter
                Synchronizer on searchingText {
                    property alias source: panelWindow.searchingText
                }
            }

            Item {
                id: overviewMorphContainer
                anchors.horizontalCenter: parent.horizontalCenter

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

                // Target width ratio so Liquid Glass funnels cleanly into the search pill width.
                readonly property real funnelXRatio: Math.max(0.32, Math.min(0.68,
                    (searchWidget.implicitWidth || 480) / Math.max(1, overviewLoader.implicitWidth || 1200)))
                readonly property real minScaleX: WorkspaceMotion.isLiquidGlass ? funnelXRatio : (WorkspaceMotion.isFastStyle ? 0.94 : 0.88)
                readonly property real minScaleY: WorkspaceMotion.isLiquidGlass ? 0.16 : (WorkspaceMotion.isFastStyle ? 0.82 : 0.65)
                readonly property real tuckOffsetY: WorkspaceMotion.isLiquidGlass ? -28 : (WorkspaceMotion.isFastStyle ? -10 : -18)

                visible: morph > 0.01
                implicitWidth: overviewLoader.implicitWidth
                implicitHeight: Math.max(0, overviewLoader.implicitHeight * Math.min(1.0, Math.max(0.0, morph)))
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
                    }
                }
            }
        }
    }

    function toggleClipboard() {
        if (GlobalStates.overviewOpen && overviewScope.dontAutoCancelSearch) {
            GlobalStates.overviewOpen = false;
            return;
        }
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
