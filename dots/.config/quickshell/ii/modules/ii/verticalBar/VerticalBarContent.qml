import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.bar as Bar

Item { // Bar content region
    id: root

    readonly property bool onRight: BarPlacement.anchorFor(root.screen) === "right"
    property var screen: root.QsWindow.window?.screen
    property var brightnessMonitor: Brightness.getMonitorForScreen(screen)

    // Active window tracking
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(root.QsWindow.window?.screen)
    readonly property Toplevel activeWindow: ToplevelManager.activeToplevel
    property bool focusingThisMonitor: HyprlandData.activeWorkspace?.monitor == monitor?.name
    property var biggestWindow: HyprlandData.biggestWindowForWorkspace(root.monitor?.activeWorkspace?.id)
    property string activeWindowTitle: root.focusingThisMonitor && root.activeWindow?.activated && root.biggestWindow ?
        root.activeWindow?.title :
        (root.biggestWindow?.title) ?? `${Translation.tr("Workspace")} ${monitor?.activeWorkspace?.id ?? 1}`
    property string activeWindowApp: root.focusingThisMonitor && root.activeWindow?.activated && root.biggestWindow ?
        root.activeWindow?.appId :
        (root.biggestWindow?.class) ?? Translation.tr("Desktop")

    component HorizontalBarSeparator: Rectangle {
        Layout.leftMargin: Appearance.sizes.baseBarHeight / 3
        Layout.rightMargin: Appearance.sizes.baseBarHeight / 3
        Layout.fillWidth: true
        implicitHeight: 1
        color: Appearance.colors.colOutlineVariant
    }

    readonly property bool framelessGlassPills: !Config.options.bar.showBackground
        && Config.options.bar.borderless
        && Appearance.liquidGlass.enabled
    readonly property bool islandVisible: !Config.options.bar.showBackground
        && (!Config.options.bar.borderless || Appearance.liquidGlass.enabled)
    readonly property bool legibilityShadow: GraphicsInfo.api !== GraphicsInfo.Software
        && Appearance.liquidGlass.enabled
        && Appearance.liquidGlass.adaptiveContrast
    readonly property Item barSurface: Config.options.bar.showBackground ? barBackground : null
    readonly property Item topIslandSurface: topIslandBg.visible ? topIslandBg : null
    readonly property Item topCenterSurface: topCenterGroup.glassSurface
    readonly property Item middleCenterSurface: middleCenterGroup.glassSurface
    readonly property Item bottomCenterSurface: bottomCenterGroup.glassSurface
    readonly property Item bottomIslandSurface: bottomIslandBg.visible ? bottomIslandBg : null

    // Background shadow
    Loader {
        active: Config.options.bar.showBackground && Config.options.bar.cornerStyle === 1 && Config.options.bar.floatStyleShadow
        anchors.fill: barBackground
        sourceComponent: StyledRectangularShadow {
            anchors.fill: undefined // The loader's anchors act on this, and this should not have any anchor
            target: barBackground
            radius: barBackground.radius
        }
    }
    // Background (completely hidden when showBackground is off — no orphaned outer floating border)
    GlassSurface {
        id: barBackground
        visible: Config.options.bar.showBackground
        anchors {
            fill: parent
            margins: Config.options.bar.cornerStyle === 1 ? (Appearance.sizes.hyprlandGapsOut) : 0
        }
        standalone: true
        baseColor: Appearance.liquidGlass.barGlassBaseColor
        surfaceOpacity: Appearance.liquidGlass.barBaseOpacity
        radius: Config.options.bar.cornerStyle === 1
            ? (Appearance.liquidGlass.enabled ? Math.round(width / 2) : Appearance.rounding.windowRounding)
            : 0
        bevelWidth: 12
        border.width: (!useLiquidShader && Config.options.bar.cornerStyle === 1) ? 1 : 0
    }

    FocusedScrollMouseArea { // Top section | scroll to change brightness
        id: barTopSectionMouseArea
        anchors.top: parent.top
        implicitHeight: topSectionColumnLayout.implicitHeight + (topIslandBg.visible ? 12 : 0)
        implicitWidth: Appearance.sizes.baseVerticalBarWidth
        width: Appearance.sizes.verticalBarWidth

        onScrollDown: Brightness.decreaseBrightness()
        onScrollUp: Brightness.increaseBrightness()
        onMovedAway: GlobalStates.osdBrightnessOpen = false
        onPressed: event => {
            if (event.button === Qt.LeftButton)
                GlobalStates.sidebarLeftOpen = !GlobalStates.sidebarLeftOpen;
        }

        GlassSurface {
            id: topIslandBg
            visible: root.islandVisible
            anchors {
                fill: parent
                leftMargin: 4
                rightMargin: 4
                topMargin: Appearance.sizes.hyprlandGapsOut
                bottomMargin: 2
            }
            standalone: true
            liquid: Appearance.liquidGlass.enabled
            intensityScale: root.framelessGlassPills ? 0.92 : 1.0
            baseColor: Appearance.liquidGlass.barGlassBaseColor
            surfaceOpacity: root.framelessGlassPills
                ? Appearance.liquidGlass.barFramelessOpacity
                : Appearance.liquidGlass.barBaseOpacity
            radius: Appearance.liquidGlass.enabled
                ? Math.max(Appearance.rounding.small, Math.round(width / 2))
                : Appearance.rounding.small
            bevelWidth: 10
        }

        ColumnLayout { // Content
            id: topSectionColumnLayout
            anchors.fill: parent
            spacing: 4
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

            Bar.LeftSidebarButton { // Left sidebar button
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: (Appearance.sizes.baseVerticalBarWidth - implicitWidth) / 2 + Appearance.sizes.hyprlandGapsOut
                colBackground: barTopSectionMouseArea.hovered ? Appearance.colors.colLayer1Hover : ColorUtils.transparentize(Appearance.colors.colLayer1Hover, 1)
            }

            // Active window indicator
            Item {
                id: activeWindowIndicator
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 26
                implicitHeight: 26
                property bool hovered: activeWindowMouseArea.containsMouse

                Rectangle {
                    anchors.fill: parent
                    radius: Appearance.rounding.full
                    color: activeWindowIndicator.hovered ? Appearance.colors.colLayer1Hover : "transparent"

                    Behavior on color {
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "web_asset"
                        iconSize: Appearance.font.pixelSize.normal
                        color: Appearance.colors.colOnLayer0
                    }
                }

                MouseArea {
                    id: activeWindowMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                }

                PopupToolTip {
                    text: `${root.activeWindowApp}\n${root.activeWindowTitle}`
                    extraVisibleCondition: activeWindowIndicator.hovered
                    anchorEdges: root.onRight ? Edges.Left : Edges.Right
                    anchorGravity: anchorEdges
                }
            }
        }
    }

    Item { // Middle section container - constrain between top and bottom
        id: middleSectionContainer
        anchors {
            horizontalCenter: parent.horizontalCenter
            top: barTopSectionMouseArea.bottom
            bottom: barBottomSectionMouseArea.top
        }
        width: parent.width
        clip: true

    Column { // Middle section
        id: middleSection
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(0, (parent.height - height) / 2)
        spacing: 4

        Bar.BarGroup {
            id: topCenterGroup
            vertical: true
            padding: 8
            Resources {
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
            
            HorizontalBarSeparator {}

            VerticalMedia {
                Layout.fillWidth: true
                Layout.fillHeight: false
            }
        }

        HorizontalBarSeparator {
            visible: Config.options?.bar.borderless && !root.framelessGlassPills
        }

        Bar.BarGroup {
            id: middleCenterGroup
            vertical: true
            padding: 6

            Bar.Workspaces {
                id: workspacesWidget
                vertical: true
                MouseArea {
                    // Right-click to toggle overview
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton

                    onPressed: event => {
                        if (event.button === Qt.RightButton) {
                            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
                        }
                    }
                }
            }
        }

        HorizontalBarSeparator {
            visible: Config.options?.bar.borderless && !root.framelessGlassPills
        }

        Bar.BarGroup {
            id: bottomCenterGroup
            vertical: true
            padding: 8
            
            VerticalClockWidget {
                Layout.fillWidth: true
                Layout.fillHeight: false
            }

            HorizontalBarSeparator {
                visible: Battery.available
            }

            BatteryIndicator {
                visible: Battery.available
                Layout.fillWidth: true
                Layout.fillHeight: false
            }
            
        }
    } // end Column middleSection
    } // end Item middleSectionContainer

    FocusedScrollMouseArea { // Bottom section | scroll to change volume
        id: barBottomSectionMouseArea

        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        implicitWidth: Appearance.sizes.baseVerticalBarWidth
        implicitHeight: bottomSectionColumnLayout.implicitHeight + (bottomIslandBg.visible ? 10 : 0)
        
        onScrollDown: Audio.decrementVolume();
        onScrollUp: Audio.incrementVolume();
        onMovedAway: GlobalStates.osdVolumeOpen = false;
        onPressed: event => {
            if (event.button === Qt.LeftButton) {
                GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
            }
        }

        GlassSurface {
            id: bottomIslandBg
            visible: root.islandVisible
            anchors {
                fill: parent
                leftMargin: 4
                rightMargin: 4
                topMargin: 2
                bottomMargin: Appearance.sizes.hyprlandGapsOut
            }
            standalone: true
            liquid: Appearance.liquidGlass.enabled
            intensityScale: root.framelessGlassPills ? 0.92 : 1.0
            baseColor: Appearance.liquidGlass.barGlassBaseColor
            surfaceOpacity: root.framelessGlassPills
                ? Appearance.liquidGlass.barFramelessOpacity
                : Appearance.liquidGlass.barBaseOpacity
            radius: Appearance.liquidGlass.enabled
                ? Math.max(Appearance.rounding.small, Math.round(width / 2))
                : Appearance.rounding.small
            bevelWidth: 10
        }

        ColumnLayout {
            id: bottomSectionColumnLayout
            anchors.fill: parent
            spacing: 4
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

            Item { 
                Layout.fillWidth: true
                Layout.fillHeight: true 
            }

            Bar.SysTray {
                vertical: true
                Layout.fillWidth: true
                Layout.fillHeight: false
                invertSide: root.onRight
            }

            RippleButton { // Right sidebar button
                id: rightSidebarButton

                Layout.alignment: Qt.AlignBottom | Qt.AlignHCenter
                Layout.bottomMargin: Appearance.rounding.screenRounding
                Layout.fillHeight: false

                implicitHeight: indicatorsColumnLayout.implicitHeight + 4 * 2
                implicitWidth: indicatorsColumnLayout.implicitWidth + 6 * 2

                buttonRadius: Appearance.rounding.full
                colBackground: barBottomSectionMouseArea.hovered ? Appearance.colors.colLayer1Hover : ColorUtils.transparentize(Appearance.colors.colLayer1Hover, 1)
                colBackgroundHover: Appearance.colors.colLayer1Hover
                colRipple: Appearance.colors.colLayer1Active
                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                colRippleToggled: Appearance.colors.colSecondaryContainerActive
                toggled: GlobalStates.sidebarRightOpen
                property color colText: toggled ? Appearance.m3colors.m3onSecondaryContainer : Appearance.colors.colOnLayer0

                Behavior on colText {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                onPressed: {
                    GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
                }

                ColumnLayout {
                    id: indicatorsColumnLayout
                    anchors.centerIn: parent
                    property real realSpacing: 6
                    spacing: 0

                    Revealer {
                        vertical: true
                        reveal: Audio.sink?.audio?.muted ?? false
                        Layout.fillWidth: true
                        Layout.bottomMargin: reveal ? indicatorsColumnLayout.realSpacing : 0
                        Behavior on Layout.bottomMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        MaterialSymbol {
                            text: "volume_off"
                            iconSize: Appearance.font.pixelSize.larger
                            color: rightSidebarButton.colText
                        }
                    }
                    Revealer {
                        vertical: true
                        reveal: Audio.source?.audio?.muted ?? false
                        Layout.fillWidth: true
                        Layout.bottomMargin: reveal ? indicatorsColumnLayout.realSpacing : 0
                        Behavior on Layout.topMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        MaterialSymbol {
                            text: "mic_off"
                            iconSize: Appearance.font.pixelSize.larger
                            color: rightSidebarButton.colText
                        }
                    }
                    Bar.HyprlandXkbIndicator {
                        vertical: true
                        Layout.alignment: Qt.AlignHCenter
                        Layout.bottomMargin: indicatorsColumnLayout.realSpacing
                        color: rightSidebarButton.colText
                    }
                    Revealer {
                        vertical: true
                        reveal: Notifications.silent || Notifications.unread > 0
                        Layout.fillWidth: true
                        Layout.bottomMargin: reveal ? indicatorsColumnLayout.realSpacing : 0
                        implicitHeight: reveal ? notificationUnreadCount.implicitHeight : 0
                        implicitWidth: reveal ? notificationUnreadCount.implicitWidth : 0
                        Behavior on Layout.bottomMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Bar.NotificationUnreadCount {
                            id: notificationUnreadCount
                        }
                    }
                    MaterialSymbol {
                        text: Network.materialSymbol
                        iconSize: Appearance.font.pixelSize.larger
                        color: rightSidebarButton.colText
                    }
                    MaterialSymbol {
                        Layout.topMargin: indicatorsColumnLayout.realSpacing
                        visible: BluetoothStatus.available
                        text: BluetoothStatus.connected ? "bluetooth_connected" : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
                        iconSize: Appearance.font.pixelSize.larger
                        color: rightSidebarButton.colText
                    }
                }
            }
        }
    }
}
