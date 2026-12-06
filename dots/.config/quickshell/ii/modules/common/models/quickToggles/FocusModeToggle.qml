import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common

QuickToggleModel {
    id: root
    name: Translation.tr("Performance")

    readonly property bool active: FocusMode.enabled

    icon: "speed"
    hasMenu: true
    available: true
    toggled: root.active
    statusText: FocusMode.statusText

    mainAction: () => {
        FocusMode.setEnabled(!FocusMode.enabled)
    }

    tooltipText: FocusMode.error || Translation.tr("Performance controls for windows, app classification and hardware")
}
