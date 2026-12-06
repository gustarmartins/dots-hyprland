import qs.modules.common.models.quickToggles
import QtQuick
import qs.modules.ii.sidebarRight.quickToggles
import qs.modules.common.widgets

AndroidQuickToggleButton {
    id: root
    toggleModel: VrrToggle {}
    mainAction: () => root.openMenu()
    altAction: mainAction
    tooltipText: "Select a display and VRR mode"
    readonly property bool panelSize: width >= 280 && height >= 218
    mouseArea.enabled: !panelSize || editMode
    contentItem: Loader {
        sourceComponent: root.panelSize ? fullPanel : compactPanel
    }
    Component { id: fullPanel; VrrPanel { enabled: !root.editMode } }
    Component {
        id: compactPanel
        Column {
            spacing: 4
            anchors.centerIn: parent
            MaterialSymbol { anchors.horizontalCenter: parent.horizontalCenter; text: "sync"; iconSize: 24; color: root.colText }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "VRR"; color: root.colText; font.pixelSize: 12 }
        }
    }
}
