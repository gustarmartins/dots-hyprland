import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Scope {
    id: bar
    property bool showBarBackground: Config.options.bar.showBackground

    Variants {
        model: BarPlacement.screensFor(true)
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
                readonly property bool onRight: BarPlacement.edgeFor(barLoader.outputName) === "right"
                readonly property bool autoHide: BarPlacement.autoHideFor(barLoader.outputName)
                screen: barLoader.modelData
                visible: !barLoader.fullscreen || superShow

                property var brightnessMonitor: Brightness.getMonitorForScreen(barLoader.modelData)
                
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
                    ? dockZone : Math.max(dockZone, Appearance.sizes.baseVerticalBarWidth + (Config.options.bar.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0))
                WlrLayershell.namespace: "quickshell:verticalBar"
                // WlrLayershell.layer: WlrLayer.Overlay // TODO enable this when bar can hide when fullscreen
                readonly property bool useHugCorners: bar.showBarBackground && Config.options.bar.cornerStyle === 0
                implicitWidth: Appearance.sizes.verticalBarWidth + (useHugCorners ? Appearance.rounding.screenRounding : 0)
                mask: Region {
                    item: hoverMaskRegion
                }
                readonly property bool glassBlurActive: !barLoader.fullscreen
                    && (!barRoot.autoHide || barRoot.mustShow)
                    && Config.options.appearance.transparency.enable
                    && DesktopEffects.settings.blur !== false
                    && (Config.options.bar.showBackground || !Config.options.bar.borderless || Appearance.liquidGlass.enabled)
                Region {
                    id: verticalBarBlurRegion
                    SurfaceRegion { surface: Config.options.bar.showBackground ? barContent.barSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.topIslandSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.topCenterSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.middleCenterSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.bottomCenterSurface : null }
                    SurfaceRegion { surface: !Config.options.bar.showBackground ? barContent.bottomIslandSurface : null }
                }
                BackgroundEffect.blurRegion: barRoot.glassBlurActive ? verticalBarBlurRegion : null
                color: "transparent"

                // Positioning
                anchors {
                    left: !barRoot.onRight
                    right: barRoot.onRight
                    top: true
                    bottom: true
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
                    anchors.fill: parent

                    Item {
                        id: hoverMaskRegion
                        anchors {
                            fill: barContent
                            leftMargin: -Config.options.bar.autoHide.hoverRegionWidth
                            rightMargin: -Config.options.bar.autoHide.hoverRegionWidth
                        }
                    }

                    VerticalBarContent {
                        id: barContent
                        
                        implicitWidth: Appearance.sizes.verticalBarWidth
                        anchors {
                            top: parent.top
                            bottom: parent.bottom
                            left: parent.left
                            right: undefined
                            leftMargin: (barRoot.autoHide && !mustShow) ? -Appearance.sizes.verticalBarWidth : 0
                            rightMargin: 0
                        }
                        Behavior on anchors.leftMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Behavior on anchors.rightMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }

                        states: State {
                            name: "right"
                            when: barRoot.onRight
                            AnchorChanges {
                                target: barContent
                                anchors {
                                    top: parent.top
                                    bottom: parent.bottom
                                    left: undefined
                                    right: parent.right
                                }
                            }
                            PropertyChanges {
                                target: barContent
                                anchors.leftMargin: 0
                                anchors.rightMargin: (barRoot.autoHide && !mustShow) ? -Appearance.sizes.verticalBarWidth : 0
                            }
                        }
                    }

                    // Round decorators
                    Loader {
                        id: roundDecorators
                        anchors {
                            top: parent.top
                            bottom: parent.bottom
                            left: barContent.right
                            right: undefined
                        }
                        width: Appearance.rounding.screenRounding
                        active: showBarBackground && Config.options.bar.cornerStyle === 0 // Hug

                        states: State {
                            name: "right"
                            when: barRoot.onRight
                            AnchorChanges {
                                target: roundDecorators
                                anchors {
                                    top: parent.top
                                    bottom: parent.bottom
                                    left: undefined
                                    right: barContent.left
                                }
                            }
                        }

                        sourceComponent: Item {
                            implicitHeight: Appearance.rounding.screenRounding
                            RoundCorner {
                                id: topCorner
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    top: parent.top
                                }

                                implicitSize: Appearance.rounding.screenRounding
                                color: showBarBackground ? Appearance.colors.colLayer0 : "transparent"

                                corner: RoundCorner.CornerEnum.TopLeft
                                states: State {
                                    name: "bottom"
                                    when: barRoot.onRight
                                    PropertyChanges {
                                        topCorner.corner: RoundCorner.CornerEnum.TopRight
                                    }
                                }
                            }
                            RoundCorner {
                                id: bottomCorner
                                anchors {
                                    bottom: parent.bottom
                                    left: !barRoot.onRight ? parent.left : undefined
                                    right: barRoot.onRight ? parent.right : undefined
                                }
                                implicitSize: Appearance.rounding.screenRounding
                                color: showBarBackground ? Appearance.colors.colLayer0 : "transparent"

                                corner: RoundCorner.CornerEnum.BottomLeft
                                states: State {
                                    name: "bottom"
                                    when: barRoot.onRight
                                    PropertyChanges {
                                        bottomCorner.corner: RoundCorner.CornerEnum.BottomRight
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

}
