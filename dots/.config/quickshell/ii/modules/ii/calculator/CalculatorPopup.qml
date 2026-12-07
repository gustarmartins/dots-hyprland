pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    Loader {
        id: calcLoader
        active: GlobalStates.calculatorOpen

        sourceComponent: PanelWindow {
            id: panelWindow
            readonly property string edge: BarPlacement.anchorFor(screen)
            visible: true

            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            implicitWidth: card.implicitWidth + Appearance.sizes.elevationMargin * 2
            implicitHeight: card.implicitHeight + Appearance.sizes.elevationMargin * 2
            color: "transparent"
            WlrLayershell.namespace: "quickshell:calculator"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

            anchors {
                top: panelWindow.edge !== "bottom"
                bottom: panelWindow.edge === "bottom"
                right: true
            }
            margins {
                top: panelWindow.edge === "top" ? Appearance.sizes.barHeight + 4 : 16
                bottom: panelWindow.edge === "bottom" ? Appearance.sizes.barHeight + 4 : 16
                right: panelWindow.edge === "right" ? Appearance.sizes.barHeight + 8 : 16
            }

            mask: Region {
                item: card
            }

            Component.onCompleted: {
                GlobalFocusGrab.addDismissable(panelWindow);
                Qt.callLater(() => calcContent.focusInput());
            }
            Component.onDestruction: {
                GlobalFocusGrab.removeDismissable(panelWindow);
            }
            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    GlobalStates.calculatorOpen = false;
                }
            }

            StyledRectangularShadow {
                target: card
                radius: card.radius
            }

            GlassSurface {
                id: card
                anchors.centerIn: parent
                surfaceRole: "panel"
                surfaceOpacity: (DesktopEffects.settings.panel_opacity ?? 94) / 100
                radius: Appearance.rounding.windowRounding
                implicitWidth: col.implicitWidth + 24
                implicitHeight: col.implicitHeight + 24

                ColumnLayout {
                    id: col
                    anchors.centerIn: parent
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        MaterialSymbol {
                            text: "calculate"
                            iconSize: 20
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            text: Translation.tr("Calculator")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer0
                        }
                        Item { Layout.fillWidth: true }
                        RippleButton {
                            implicitWidth: 28
                            implicitHeight: 28
                            buttonRadius: Appearance.rounding.full
                            colBackground: "transparent"
                            onClicked: GlobalStates.calculatorOpen = false
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 18
                                color: Appearance.colors.colOnLayer0
                            }
                        }
                    }

                    CalculatorContent {
                        id: calcContent
                        compact: true
                        onCloseRequested: GlobalStates.calculatorOpen = false
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "calculator"
        function toggle(): void { GlobalStates.calculatorOpen = !GlobalStates.calculatorOpen; }
        function open(): void { GlobalStates.calculatorOpen = true; }
        function close(): void { GlobalStates.calculatorOpen = false; }
    }

    GlobalShortcut {
        name: "calculatorToggle"
        description: "Toggles calculator popup on press"
        onPressed: GlobalStates.calculatorOpen = !GlobalStates.calculatorOpen
    }
    GlobalShortcut {
        name: "calculatorOpen"
        description: "Opens calculator popup on press"
        onPressed: GlobalStates.calculatorOpen = true
    }
    GlobalShortcut {
        name: "calculatorClose"
        description: "Closes calculator popup on press"
        onPressed: GlobalStates.calculatorOpen = false
    }
}
