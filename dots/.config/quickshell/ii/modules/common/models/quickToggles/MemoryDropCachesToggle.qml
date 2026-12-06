import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.models.quickToggles
import qs.services

QuickToggleModel {
    name: Translation.tr("Drop Caches")
    icon: "delete_sweep"
    hasStatusText: false
    toggled: false
    mainActionRequiresHold: true
    mainHoldDurationMs: 900
    mainHoldLabel: Translation.tr("Drop caches")
    mainAction: () => {
        MemoryTools.run("drop-caches")
    }
    tooltipText: Translation.tr("Hold left-click: drop clean page cache, dentries, and inodes (vm.drop_caches=3).")
}
