pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Scope {
    id: bar
    property bool showBarBackground: Config.options.bar.showBackground

    Variants {
        model: BarPlacement.screensFor(false)
        LazyLoader {
            id: barLoader
            required property ShellScreen modelData
            readonly property string outputName: modelData?.name ?? ""
            property bool fullscreen: HyprlandData.monitorHasFullscreen(outputName)
            property bool superRevealEnabled: Config?.options?.bar?.autoHide?.showWhenPressingSuper?.enable ?? true
            active: outputName.length > 0 && GlobalStates.barOpen && !GlobalStates.screenLocked
                && (!fullscreen || (GlobalStates.superDown && superRevealEnabled))
            component: PanelWindow { // Bar window
                id: barRoot
                readonly property bool atBottom: BarPlacement.edgeFor(barLoader.outputName) === "bottom"
                readonly property bool autoHide: BarPlacement.autoHideFor(barLoader.outputName)
                screen: barLoader.modelData
                visible: !barLoader.fullscreen || superShow

                Timer {
                    id: showBarTimer
                    interval: (Config?.options.bar.autoHide.showWhenPressingSuper.delay ?? 100)
                    repeat: false
                    onTriggered: {
                        barRoot.superShow = true
                        // Peeking at a hidden bar must not also open the overview on release.
                        if (barRoot.autoHide || barLoader.fullscreen)
                            GlobalStates.superReleaseMightTrigger = false
                    }
                }
                Connections {
                    target: GlobalStates
                    function onSuperDownChanged() {
                        if (!Config?.options.bar.autoHide.showWhenPressingSuper.enable) return;
                        if (GlobalStates.superDown) showBarTimer.restart();
                        else {
                            showBarTimer.stop();
                            barRoot.superShow = false;
                        }
                    }
                }
                property bool superShow: false
                property bool mustShow: hoverRegion.containsMouse || superShow
                exclusionMode: ExclusionMode.Ignore
                readonly property int dockZone: DockPlacement.barZones[barLoader.outputName] ?? 0
                exclusiveZone: (barRoot.autoHide && (!mustShow || !Config.options.bar.autoHide.pushWindows))
                    ? dockZone : Math.max(dockZone, Appearance.sizes.baseBarHeight + (Config.options.bar.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0))
                WlrLayershell.namespace: "quickshell:bar"
                readonly property bool useHugCorners: bar.showBarBackground && Config.options.bar.cornerStyle === 0
                implicitHeight: Appearance.sizes.barHeight + (useHugCorners ? Appearance.rounding.screenRounding : 0)
                mask: Region {
                    item: hoverMaskRegion
                }
                readonly property bool glassBlurActive: !barLoader.fullscreen
                    && (!barRoot.autoHide || barRoot.mustShow)
                    && Config.options.appearance.transparency.enable
                    && DesktopEffects.settings.blur !== false
                    && (Config.options.bar.showBackground || !Config.options.bar.borderless || Appearance.liquidGlass.enabled)
                Region {
                    id: barBlurRegion
                    SurfaceRegion { surface: Config.options.bar.showBackground ? barContent.barSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.leftIslandSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.leftCenterSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.middleCenterSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.rightCenterSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.weatherSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.rightIslandSurface : null }
                }
                BackgroundEffect.blurRegion: barRoot.glassBlurActive ? barBlurRegion : null
                color: "transparent"

                // Positioning
                anchors {
                    top: !barRoot.atBottom
                    bottom: barRoot.atBottom
                    left: true
                    right: true
                }

                margins {
                    right: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.right) * -1
                    bottom: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.bottom) * -1
                }

                // Include in focus grab
                Component.onCompleted: {
                    if (barLoader.fullscreen && GlobalStates.superDown && barLoader.superRevealEnabled)
                        showBarTimer.restart();
                    GlobalFocusGrab.addPersistent(barRoot);
                }
                Component.onDestruction: {
                    GlobalFocusGrab.removePersistent(barRoot);
                }

                MouseArea  {
                    id: hoverRegion
                    hoverEnabled: true
                    anchors {
                        fill: parent
                        rightMargin: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.right) * 1
                        bottomMargin: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.bottom) * 1
                    }

                    Item {
                        id: hoverMaskRegion
                        anchors {
                            fill: barContent
                            topMargin: -Config.options.bar.autoHide.hoverRegionWidth
                            bottomMargin: -Config.options.bar.autoHide.hoverRegionWidth
                        }
                    }

                    BarContent {
                        id: barContent
                        
                        implicitHeight: Appearance.sizes.barHeight
                        anchors {
                            right: parent.right
                            left: parent.left
                            top: parent.top
                            bottom: undefined
                            topMargin: (barRoot.autoHide && !mustShow) ? -Appearance.sizes.barHeight : 0
                            bottomMargin: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.bottom) * -1
                            rightMargin: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.right) * -1
                        }
                        Behavior on anchors.topMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Behavior on anchors.bottomMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }

                        states: State {
                            name: "bottom"
                            when: barRoot.atBottom
                            AnchorChanges {
                                target: barContent
                                anchors {
                                    right: parent.right
                                    left: parent.left
                                    top: undefined
                                    bottom: parent.bottom
                                }
                            }
                            PropertyChanges {
                                target: barContent
                                anchors.topMargin: 0
                                anchors.bottomMargin: (barRoot.autoHide && !mustShow) ? -Appearance.sizes.barHeight : 0
                            }
                        }
                    }

                    // Round decorators
                    Loader {
                        id: roundDecorators
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: barContent.bottom
                            bottom: undefined
                        }
                        height: Appearance.rounding.screenRounding
                        active: showBarBackground && Config.options.bar.cornerStyle === 0 // Hug

                        states: State {
                            name: "bottom"
                            when: barRoot.atBottom
                            AnchorChanges {
                                target: roundDecorators
                                anchors {
                                    right: parent.right
                                    left: parent.left
                                    top: undefined
                                    bottom: barContent.top
                                }
                            }
                        }

                        sourceComponent: Item {
                            implicitHeight: Appearance.rounding.screenRounding
                            RoundCorner {
                                id: leftCorner
                                anchors {
                                    top: parent.top
                                    bottom: parent.bottom
                                    left: parent.left
                                }

                                implicitSize: Appearance.rounding.screenRounding
                                color: showBarBackground ? Appearance.colors.colLayer0 : "transparent"

                                corner: RoundCorner.CornerEnum.TopLeft
                                states: State {
                                    name: "bottom"
                                    when: barRoot.atBottom
                                    PropertyChanges {
                                        leftCorner.corner: RoundCorner.CornerEnum.BottomLeft
                                    }
                                }
                            }
                            RoundCorner {
                                id: rightCorner
                                anchors {
                                    right: parent.right
                                    top: !barRoot.atBottom ? parent.top : undefined
                                    bottom: barRoot.atBottom ? parent.bottom : undefined
                                }
                                implicitSize: Appearance.rounding.screenRounding
                                color: showBarBackground ? Appearance.colors.colLayer0 : "transparent"

                                corner: RoundCorner.CornerEnum.TopRight
                                states: State {
                                    name: "bottom"
                                    when: barRoot.atBottom
                                    PropertyChanges {
                                        rightCorner.corner: RoundCorner.CornerEnum.BottomRight
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "bar"

        function toggle(): void {
            GlobalStates.barOpen = !GlobalStates.barOpen
        }

        function close(): void {
            GlobalStates.barOpen = false
        }

        function open(): void {
            GlobalStates.barOpen = true
        }
    }

    GlobalShortcut {
        name: "barToggle"
        description: "Toggles bar on press"

        onPressed: {
            GlobalStates.barOpen = !GlobalStates.barOpen;
        }
    }

    GlobalShortcut {
        name: "barOpen"
        description: "Opens bar on press"

        onPressed: {
            GlobalStates.barOpen = true;
        }
    }

    GlobalShortcut {
        name: "barClose"
        description: "Closes bar on press"

        onPressed: {
            GlobalStates.barOpen = false;
        }
    }
}
