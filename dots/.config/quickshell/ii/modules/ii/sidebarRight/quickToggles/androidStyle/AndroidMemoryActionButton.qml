import QtQuick
import qs.services
import qs.modules.settings

AndroidQuickToggleButton {
    id: root
    required property var actionIds
    MemoryToolsWatch { active: root.toggleModel?.pollingEnabled ?? false }
    readonly property bool hasOperation: MemoryTools.enabled && MemoryTools.operations.some(op => root.actionIds.includes(op.action))
    SettingsButton {
        anchors.fill: parent
        z: 10
        visible: root.hasOperation && !root.editMode
        objectName: "memoryManage-" + root.buttonData.type
        text: root.expandedSize ? "Manage " + root.name : "Manage"
        Accessible.name: "Manage running " + root.name + " action"
        onClicked: root.openMenu()
    }
}
