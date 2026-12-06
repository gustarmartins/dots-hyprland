import qs.modules.common.models.quickToggles
import qs.services

AndroidQuickToggleButton {
    id: root
    showDisclosure: true
    toggleModel: BuildQuotaToggle {}
    compactStatusText: !BuildQuota.known ? "Unknown" : !BuildQuota.enabled ? "Off"
        : BuildQuota.state.strategy === "fixed" ? "On · fixed" : "On · adaptive"
    mainAction: () => root.openMenu()
}
