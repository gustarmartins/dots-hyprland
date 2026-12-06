import qs.modules.common.models.quickToggles

AndroidQuickToggleButton {
    id: root
    showDisclosure: true
    toggleModel: MemoryToolsToggle {}
    mainAction: () => root.openMenu()
}
