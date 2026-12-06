import qs.modules.common.models.quickToggles

AndroidMemoryActionButton {
    actionIds: ["writeback-selected", "writeback-cold", "writeback-idle", "writeback-huge", "writeback-huge-idle", "writeback-incompressible", "writeback-all", "writeback-quota-reset"]
    toggleModel: ZramWritebackToggle {}
}
