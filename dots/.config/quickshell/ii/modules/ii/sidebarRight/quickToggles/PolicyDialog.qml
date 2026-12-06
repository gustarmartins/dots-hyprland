import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets

WindowDialog {
    id: root
    required property string page
    backgroundWidth: Math.min(width - 16, 550)
    backgroundHeight: Math.min(height - 16, 690)
    ScrollView {
        id: scroll
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: availableWidth
        Loader {
            width: scroll.availableWidth
            source: {
                const pages = {memoryTools:"MemoryToolsPanel.qml", performance:"PerformancePanel.qml", buildQuota:"BuildQuotaPanel.qml"};
                return pages[root.page] ? Qt.resolvedUrl(pages[root.page]) : "";
            }
        }
    }
}
