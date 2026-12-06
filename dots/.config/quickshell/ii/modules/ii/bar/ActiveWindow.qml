import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Item {
    id: root
    clip: true
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(root.QsWindow.window?.screen)
    readonly property Toplevel activeWindow: ToplevelManager.activeToplevel

    property string activeWindowAddress: `0x${activeWindow?.HyprlandToplevel?.address}`
    property bool focusingThisMonitor: HyprlandData.activeWorkspace?.monitor == monitor?.name
    property var biggestWindow: HyprlandData.biggestWindowForWorkspace(root.monitor?.activeWorkspace?.id)

    implicitWidth: Math.min(280, Math.max(appText.implicitWidth, titleText.implicitWidth))
    implicitHeight: colLayout.implicitHeight

    ColumnLayout {
        id: colLayout

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: -4

        StyledText {
            id: appText
            Layout.fillWidth: true
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Appearance.liquidGlass.enabled ? Font.Medium : Font.Normal
            color: Appearance.liquidGlass.enabled ? Appearance.liquidGlass.barSubtleForegroundColor : Appearance.colors.colSubtext
            elide: Text.ElideRight
            text: root.focusingThisMonitor && root.activeWindow?.activated && root.biggestWindow ? 
                root.activeWindow?.appId :
                (root.biggestWindow?.class) ?? Translation.tr("Desktop")

        }

        StyledText {
            id: titleText
            Layout.fillWidth: true
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Appearance.liquidGlass.enabled ? Font.DemiBold : Font.Normal
            color: Appearance.liquidGlass.enabled ? Appearance.liquidGlass.barForegroundColor : Appearance.colors.colOnLayer0
            elide: Text.ElideRight
            text: root.focusingThisMonitor && root.activeWindow?.activated && root.biggestWindow ? 
                root.activeWindow?.title :
                (root.biggestWindow?.title) ?? `${Translation.tr("Workspace")} ${monitor?.activeWorkspace?.id ?? 1}`
        }

    }

}
