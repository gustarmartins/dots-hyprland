import QtQuick
import qs.services

QuickToggleModel {
    id: root
    name: "Build Quota"
    icon: "construction"
    hasMenu: true
    toggled: BuildQuota.enabled
    statusText: BuildQuota.statusText
    tooltipText: "Inspect build protection, jobs and queue"
    mainAction: () => {}
    property bool watching: false
    function watch() {
        if (watching === pollingEnabled) return;
        watching = pollingEnabled;
        BuildQuota.watchers += watching ? 1 : -1;
    }
    Component.onCompleted: watch()
    onPollingEnabledChanged: watch()
    Component.onDestruction: if (watching) BuildQuota.watchers--
}
