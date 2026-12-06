import qs.modules.common.models.quickToggles

AndroidQuickToggleButton {
    id: root
    showDisclosure: true
    toggleModel: FocusModeToggle {}
    mainAction: () => root.openMenu()
}
