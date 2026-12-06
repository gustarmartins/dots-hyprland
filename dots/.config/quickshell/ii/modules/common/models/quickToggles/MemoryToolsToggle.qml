import QtQuick
import qs.services

QuickToggleModel {
    id: root
    name: "Memory Tools"
    icon: "memory"
    hasMenu: true
    toggled: MemoryTools.enabled && MemoryTools.operations.length > 0
    statusText: MemoryTools.statusText
    tooltipText: "Manage memory actions and preferences"
    mainAction: () => {}
    MemoryToolsWatch { active: root.pollingEnabled }
}
