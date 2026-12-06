import qs.modules.ii.bar.weather
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item { // Bar content region
    id: root

    property var screen: root.QsWindow.window?.screen
    property var brightnessMonitor: Brightness.getMonitorForScreen(screen)
    property real useShortenedForm: (Appearance.sizes.barHellaShortenScreenWidthThreshold >= screen?.width) ? 2 : (Appearance.sizes.barShortenScreenWidthThreshold >= screen?.width) ? 1 : 0
    readonly property int centerSideModuleWidth: (useShortenedForm == 2) ? Appearance.sizes.barCenterSideModuleWidthHellaShortened : (useShortenedForm == 1) ? Appearance.sizes.barCenterSideModuleWidthShortened : Appearance.sizes.barCenterSideModuleWidth

    readonly property real barContentMinScale: 0.5
    readonly property bool framelessGlassPills: !Config.options.bar.showBackground
        && Config.options.bar.borderless
        && Appearance.liquidGlass.enabled
    readonly property bool islandVisible: !Config.options.bar.showBackground
        && (!Config.options.bar.borderless || Appearance.liquidGlass.enabled)
    readonly property bool legibilityShadow: GraphicsInfo.api !== GraphicsInfo.Software
        && Appearance.liquidGlass.enabled
        && Appearance.liquidGlass.adaptiveContrast
    readonly property Item barSurface: Config.options.bar.showBackground ? barBackground : null
    readonly property Item leftIslandSurface: leftIslandBg.visible ? leftIslandBg : null
    readonly property Item leftCenterSurface: leftCenterGroup.glassSurface
    readonly property Item middleCenterSurface: middleCenterGroup.glassSurface
    readonly property Item rightCenterSurface: rightCenterGroupContent.glassSurface
    readonly property Item weatherSurface: weatherLoader.item?.glassSurface ?? null
    readonly property Item rightIslandSurface: rightIslandBg.visible ? rightIslandBg : null

    function fitScale(available, needed) {
        return Math.max(barContentMinScale, Math.min(1, available / Math.max(1, needed)));
    }

    component VerticalBarSeparator: Rectangle {
        Layout.topMargin: Appearance.sizes.baseBarHeight / 3
        Layout.bottomMargin: Appearance.sizes.baseBarHeight / 3
        Layout.fillHeight: true
        implicitWidth: 1
        color: Appearance.colors.colOutlineVariant
    }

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
            ? (Appearance.liquidGlass.enabled ? Math.round(height / 2) : Appearance.rounding.windowRounding)
            : 0
        bevelWidth: 14
        border.width: (!useLiquidShader && Config.options.bar.cornerStyle === 1) ? 1 : 0
    }

    FocusedScrollMouseArea { // Left side | scroll to change brightness
        id: barLeftSideMouseArea
        clip: true

        anchors {
            top: parent.top
            bottom: parent.bottom
            left: parent.left
            right: middleSection.left
        }
        implicitWidth: leftSectionRowLayout.implicitWidth
        implicitHeight: Appearance.sizes.baseBarHeight

        onScrollDown: Brightness.decreaseBrightness()
        onScrollUp: Brightness.increaseBrightness()
        onMovedAway: GlobalStates.osdBrightnessOpen = false
        onPressed: event => {
            if (event.button === Qt.LeftButton)
                GlobalStates.sidebarLeftOpen = !GlobalStates.sidebarLeftOpen;
        }

        // Visual content
        ScrollHint {
            reveal: barLeftSideMouseArea.hovered
            icon: Hyprsunset.gamma === 100 ? "light_mode" : "wb_twilight"
            tooltipText: Translation.tr("Scroll to change brightness")
            side: "left"
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
        }

        RowLayout {
            id: leftSectionRowLayout
            anchors.fill: parent
            spacing: 6
            transformOrigin: Item.Left
            scale: root.fitScale(width, implicitWidth)

            Item {
                id: leftIslandWrapper
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: Config.options.bar.cornerStyle === 1
                    ? Appearance.sizes.hyprlandGapsOut + 2
                    : Appearance.rounding.screenRounding - 4
                Layout.fillWidth: false
                Layout.maximumWidth: Math.max(140, barLeftSideMouseArea.width - leftCenterGroup.implicitWidth - 32)
                implicitHeight: Appearance.sizes.baseBarHeight
                implicitWidth: Math.min(Layout.maximumWidth,
                    leftSidebarButton.implicitWidth
                    + (activeWindowWidget.visible ? (leftIslandRow.spacing + activeWindowWidget.implicitWidth) : 0)
                    + (leftIslandBg.visible ? 28 : 10))

                Loader {
                    active: leftIslandBg.visible && Config.options.bar.floatStyleShadow
                    anchors.fill: leftIslandBg
                    sourceComponent: StyledRectangularShadow {
                        anchors.fill: undefined
                        target: leftIslandBg
                        radius: leftIslandBg.radius
                        color: Appearance.liquidGlass.enabled ? Qt.rgba(0, 0, 0, 0.22) : Appearance.colors.colShadow
                        blur: Appearance.liquidGlass.enabled ? 1.1 * Appearance.sizes.elevationMargin : 0.9 * Appearance.sizes.elevationMargin
                        spread: Appearance.liquidGlass.enabled ? 0 : 1
                        offset: Appearance.liquidGlass.enabled ? Qt.vector2d(0.0, 2.0) : Qt.vector2d(0.0, 1.0)
                    }
                }

                GlassSurface {
                    id: leftIslandBg
                    visible: root.islandVisible
                    anchors {
                        fill: parent
                        topMargin: 3
                        bottomMargin: 3
                    }
                    standalone: true
                    liquid: Appearance.liquidGlass.enabled
                    intensityScale: root.framelessGlassPills ? 0.92 : 1.0
                    baseColor: Appearance.liquidGlass.barGlassBaseColor
                    surfaceOpacity: root.framelessGlassPills
                        ? Appearance.liquidGlass.barFramelessOpacity
                        : Appearance.liquidGlass.barBaseOpacity
                    radius: Appearance.liquidGlass.enabled
                        ? Math.max(Appearance.rounding.small, Math.round(height / 2))
                        : Appearance.rounding.small
                    bevelWidth: 12
                }

                RowLayout {
                    id: leftIslandRow
                    anchors {
                        fill: parent
                        topMargin: 4
                        bottomMargin: 4
                        leftMargin: leftIslandBg.visible ? 10 : 2
                        rightMargin: leftIslandBg.visible ? 14 : 4
                    }
                    spacing: 6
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

                    LeftSidebarButton { // Left sidebar button
                        id: leftSidebarButton
                        Layout.alignment: Qt.AlignVCenter
                        colBackground: barLeftSideMouseArea.hovered ? Appearance.colors.colLayer1Hover : ColorUtils.transparentize(Appearance.colors.colLayer1Hover, 1)
                    }

                    ActiveWindow {
                        id: activeWindowWidget
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.maximumWidth: 280
                        Layout.minimumWidth: 0
                        visible: root.useShortenedForm === 0
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
            }

            BarGroup {
                id: leftCenterGroup
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: Appearance.rounding.screenRounding

                Resources {
                    alwaysShowAllResources: root.useShortenedForm === 2
                    Layout.fillWidth: root.useShortenedForm === 2
                }

                Media {
                    visible: root.useShortenedForm < 2
                    Layout.fillWidth: false
                    Layout.maximumWidth: 220
                }
            }
        }
    }

    Row { // Middle section
        id: middleSection
        anchors {
            top: parent.top
            bottom: parent.bottom
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 4

        BarGroup {
            id: middleCenterGroup
            anchors.verticalCenter: parent.verticalCenter
            padding: workspacesWidget.widgetPadding

            Workspaces {
                id: workspacesWidget
                Layout.fillHeight: true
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
    }

    FocusedScrollMouseArea { // Right side | scroll to change volume
        id: barRightSideMouseArea
        clip: true

        anchors {
            top: parent.top
            bottom: parent.bottom
            left: middleSection.right
            right: parent.right
        }
        implicitWidth: rightSectionRowLayout.implicitWidth
        implicitHeight: Appearance.sizes.baseBarHeight

        onScrollDown: Audio.decrementVolume();
        onScrollUp: Audio.incrementVolume();
        onMovedAway: GlobalStates.osdVolumeOpen = false;
        onPressed: event => {
            if (event.button === Qt.LeftButton) {
                GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
            }
        }

        // Visual content
        ScrollHint {
            reveal: barRightSideMouseArea.hovered
            icon: "volume_up"
            tooltipText: Translation.tr("Scroll to change volume")
            side: "right"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
        }

        RowLayout {
            id: rightSectionRowLayout
            anchors.fill: parent
            spacing: 6
            layoutDirection: Qt.RightToLeft
            transformOrigin: Item.Right
            scale: root.fitScale(width, implicitWidth)

            Item {
                id: rightIslandWrapper
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                Layout.rightMargin: Config.options.bar.cornerStyle === 1
                    ? Appearance.sizes.hyprlandGapsOut + 2
                    : Appearance.rounding.screenRounding - 4
                Layout.fillWidth: false
                implicitHeight: Appearance.sizes.baseBarHeight
                implicitWidth: rightIslandRow.implicitWidth + (rightIslandBg.visible ? 18 : 6)

                Loader {
                    active: rightIslandBg.visible && Config.options.bar.floatStyleShadow
                    anchors.fill: rightIslandBg
                    sourceComponent: StyledRectangularShadow {
                        anchors.fill: undefined
                        target: rightIslandBg
                        radius: rightIslandBg.radius
                        color: Appearance.liquidGlass.enabled ? Qt.rgba(0, 0, 0, 0.22) : Appearance.colors.colShadow
                        blur: Appearance.liquidGlass.enabled ? 1.1 * Appearance.sizes.elevationMargin : 0.9 * Appearance.sizes.elevationMargin
                        spread: Appearance.liquidGlass.enabled ? 0 : 1
                        offset: Appearance.liquidGlass.enabled ? Qt.vector2d(0.0, 2.0) : Qt.vector2d(0.0, 1.0)
                    }
                }

                GlassSurface {
                    id: rightIslandBg
                    visible: root.islandVisible
                    anchors {
                        fill: parent
                        topMargin: 3
                        bottomMargin: 3
                    }
                    standalone: true
                    liquid: Appearance.liquidGlass.enabled
                    intensityScale: root.framelessGlassPills ? 0.92 : 1.0
                    baseColor: Appearance.liquidGlass.barGlassBaseColor
                    surfaceOpacity: root.framelessGlassPills
                        ? Appearance.liquidGlass.barFramelessOpacity
                        : Appearance.liquidGlass.barBaseOpacity
                    radius: Appearance.liquidGlass.enabled
                        ? Math.max(Appearance.rounding.small, Math.round(height / 2))
                        : Appearance.rounding.small
                    bevelWidth: 12
                }

                RowLayout {
                    id: rightIslandRow
                    anchors {
                        fill: parent
                        topMargin: 4
                        bottomMargin: 4
                        leftMargin: rightIslandBg.visible ? 10 : 2
                        rightMargin: rightIslandBg.visible ? 8 : 2
                    }
                    spacing: 5
                    layoutDirection: Qt.RightToLeft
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

                    RippleButton { // Right sidebar button
                        id: rightSidebarButton

                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                        Layout.fillWidth: false

                        implicitWidth: indicatorsRowLayout.implicitWidth + 10 * 2
                        implicitHeight: indicatorsRowLayout.implicitHeight + 5 * 2

                        buttonRadius: Appearance.rounding.full
                        colBackground: barRightSideMouseArea.hovered ? Appearance.colors.colLayer1Hover : ColorUtils.transparentize(Appearance.colors.colLayer1Hover, 1)
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        colRipple: Appearance.colors.colLayer1Active
                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                        colRippleToggled: Appearance.colors.colSecondaryContainerActive
                        toggled: GlobalStates.sidebarRightOpen
                        property color colText: toggled
                            ? Appearance.m3colors.m3onSecondaryContainer
                            : (Appearance.liquidGlass.enabled ? Appearance.liquidGlass.barForegroundColor : Appearance.colors.colOnLayer0)

                        Behavior on colText {
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }

                        onPressed: {
                            GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
                        }

                        RowLayout {
                            id: indicatorsRowLayout
                            anchors.centerIn: parent
                            property real realSpacing: 15
                            spacing: 0

                            Revealer {
                                reveal: Audio.sink?.audio?.muted ?? false
                                Layout.fillHeight: true
                                Layout.rightMargin: reveal ? indicatorsRowLayout.realSpacing : 0
                                Behavior on Layout.rightMargin {
                                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                                }
                                MaterialSymbol {
                                    text: "volume_off"
                                    iconSize: Appearance.font.pixelSize.larger
                                    color: rightSidebarButton.colText
                                }
                            }
                            Revealer {
                                reveal: Audio.source?.audio?.muted ?? false
                                Layout.fillHeight: true
                                Layout.rightMargin: reveal ? indicatorsRowLayout.realSpacing : 0
                                Behavior on Layout.rightMargin {
                                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                                }
                                MaterialSymbol {
                                    text: "mic_off"
                                    iconSize: Appearance.font.pixelSize.larger
                                    color: rightSidebarButton.colText
                                }
                            }
                            HyprlandXkbIndicator {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.rightMargin: indicatorsRowLayout.realSpacing
                                color: rightSidebarButton.colText
                            }
                            Revealer {
                                reveal: Notifications.silent || Notifications.unread > 0
                                Layout.fillHeight: true
                                Layout.rightMargin: reveal ? indicatorsRowLayout.realSpacing : 0
                                implicitHeight: reveal ? notificationUnreadCount.implicitHeight : 0
                                implicitWidth: reveal ? notificationUnreadCount.implicitWidth : 0
                                Behavior on Layout.rightMargin {
                                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                                }
                                NotificationUnreadCount {
                                    id: notificationUnreadCount
                                }
                            }
                            MaterialSymbol {
                                text: Network.materialSymbol
                                iconSize: Appearance.font.pixelSize.larger
                                color: rightSidebarButton.colText
                            }
                            MaterialSymbol {
                                Layout.leftMargin: indicatorsRowLayout.realSpacing
                                visible: BluetoothStatus.available
                                text: BluetoothStatus.connected ? "bluetooth_connected" : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
                                iconSize: Appearance.font.pixelSize.larger
                                color: rightSidebarButton.colText
                            }
                        }
                    }

                    SysTray {
                        visible: root.useShortenedForm === 0
                        Layout.fillWidth: false
                        Layout.fillHeight: true
                        invertSide: BarPlacement.anchorFor(root.screen) === "bottom"
                    }
                }
            }

            // Weather
            Loader {
                id: weatherLoader
                Layout.leftMargin: 4
                active: Config.options.bar.weather.enable

                sourceComponent: BarGroup {
                    WeatherBar {}
                }
            }

            MouseArea {
                id: rightCenterGroup
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 4
                implicitWidth: rightCenterGroupContent.implicitWidth
                implicitHeight: rightCenterGroupContent.implicitHeight

                onPressed: {
                    GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
                }

                BarGroup {
                    id: rightCenterGroupContent
                    anchors.fill: parent

                    ClockWidget {
                        showDate: (Config.options.bar.verbose && root.useShortenedForm < 2)
                        Layout.alignment: Qt.AlignVCenter
                        Layout.fillWidth: true
                    }

                    UtilButtons {
                        visible: (Config.options.bar.verbose && root.useShortenedForm === 0)
                        Layout.alignment: Qt.AlignVCenter
                    }

                    BatteryIndicator {
                        visible: (root.useShortenedForm < 2 && Battery.available)
                        Layout.alignment: Qt.AlignVCenter
                    }
                }
            }

            Item { // Spacer — absorbs slack on the left of the right section
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }
    }
}
